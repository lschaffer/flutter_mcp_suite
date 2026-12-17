import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'oauth_provider_config.dart';
import 'token_store.dart';

/// Result of a device-code authorization attempt.
class DeviceCodeResult {
  /// URL the user must visit.
  final String verificationUrl;

  /// Code the user must enter (may be empty if verification_uri_complete used).
  final String? userCode;

  /// URL with the user code pre-filled — attempt to open this when possible.
  final String? verificationUrlComplete;

  /// Device code returned by the authorization endpoint (needed for polling).
  final String deviceCode;

  /// Polling interval in seconds (RFC 8628 default 5).
  final Duration interval;

  const DeviceCodeResult({
    required this.verificationUrl,
    required this.deviceCode,
    required this.interval,
    this.userCode,
    this.verificationUrlComplete,
  });
}

/// Exception thrown when the OAuth flow fails.
class OAuthException implements Exception {
  final String message;
  final String? errorCode;
  OAuthException(this.message, {this.errorCode});

  @override
  String toString() =>
      errorCode != null ? 'OAuthException($errorCode): $message' : message;
}

/// Core SSO/OAuth layer for LLM providers.
///
/// Implements:
///  * RFC 8628 device-code flow ([startDeviceCode], [pollForToken])
///  * Authorization-code + PKCE token exchange ([exchangeAuthorizationCode])
///  * Refresh-token grant ([refreshIfNeeded], [validAccessToken])
///  * Token persistence via [TokenStore]
class OAuthService {
  final http.Client _client;
  final TokenStore store;
  final Future<void> Function(Duration) _delay;

  OAuthService({
    http.Client? client,
    TokenStore? tokenStore,
    Future<void> Function(Duration)? delay,
  }) : _client = client ?? http.Client(),
       store = tokenStore ?? createDefaultTokenStore(),
       _delay = delay ?? Future<void>.delayed;

  Map<String, dynamic> _decodeJsonObject(String body, {required String context}) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    throw OAuthException(
      'Invalid JSON response during $context.',
      errorCode: 'invalid_response',
    );
  }

  StoredTokens _parseTokenPayload(
    Map<String, dynamic> json, {
    String? deviceCode,
    String? fallbackRefreshToken,
    String? fallbackTokenType,
    List<String> fallbackScopes = const [],
  }) {
    final expiresIn = (json['expires_in'] as num?)?.toInt();
    final scopeRaw = json['scope'] as String?;
    final parsedScopes = scopeRaw != null
        ? scopeRaw.split(' ').where((s) => s.isNotEmpty).toList()
        : fallbackScopes;
    return StoredTokens(
      accessToken: json['access_token'] as String,
      refreshToken: (json['refresh_token'] as String?) ?? fallbackRefreshToken,
      tokenType: (json['token_type'] as String?) ?? fallbackTokenType ?? 'Bearer',
      expiresAt: expiresIn != null
          ? DateTime.now().millisecondsSinceEpoch ~/ 1000 + expiresIn
          : null,
      deviceCode: deviceCode,
      scopes: parsedScopes,
      updatedAt: DateTime.now(),
    );
  }

  /// Kicks off a device-code flow. Returns the URL/user-code the user must
  /// interact with. Then call [pollForToken] with the returned data.
  Future<DeviceCodeResult> startDeviceCode(OAuthProviderConfig provider) async {
    final url = provider.deviceAuthUrl;
    if (url == null || url.isEmpty) {
      throw OAuthException(
        'Provider ${provider.id} does not support device-code flow.',
        errorCode: 'unsupported',
      );
    }
    final resp = await _client.post(
      Uri.parse(url),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': provider.clientId,
        'scope': provider.scopes.join(' '),
      },
    );
    if (resp.statusCode != 200) {
      throw OAuthException(
        'Device authorization failed (HTTP ${resp.statusCode}).',
        errorCode: 'device_authorize_failed',
      );
    }
    final json = _decodeJsonObject(resp.body, context: 'device authorization');
    final verificationUrl =
        (json['verification_uri'] ??
                json['verification_url'] ??
                json['verificationUrl'])
            as String?;
    if (verificationUrl == null) {
      throw OAuthException(
        'Missing verification_uri in device response.',
        errorCode: 'invalid_response',
      );
    }
    return DeviceCodeResult(
      verificationUrl: verificationUrl,
      deviceCode: (json['device_code'] ?? json['deviceCode'] ?? '') as String,
      userCode: (json['user_code'] ?? json['userCode']) as String?,
      verificationUrlComplete:
          (json['verification_uri_complete'] ?? json['verificationUrlComplete'])
              as String?,
      interval: Duration(seconds: (json['interval'] as num?)?.toInt() ?? 5),
    );
  }

  /// Polls the token endpoint until the user completes authorization.
  /// Throws [OAuthException] on `access_denied`, `expired_token`, or `timeout`.
  Future<StoredTokens> pollForToken(
    OAuthProviderConfig provider,
    DeviceCodeResult device, {
    Duration? timeout,
    void Function(String status)? onStatus,
  }) async {
    final deadline = DateTime.now().add(timeout ?? const Duration(minutes: 10));
    return _poll(
      provider,
      device.deviceCode,
      deadline,
      device.interval,
      onStatus,
    );
  }

  Future<StoredTokens> _poll(
    OAuthProviderConfig provider,
    String? deviceCode,
    DateTime deadline,
    Duration interval,
    void Function(String)? onStatus,
  ) async {
    while (DateTime.now().isBefore(deadline)) {
      await _delay(interval);
      if (!DateTime.now().isBefore(deadline)) {
        break;
      }
      final resp = await _client.post(
        Uri.parse(provider.tokenUrl),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
          'device_code': deviceCode ?? '',
          'client_id': provider.clientId,
        },
      );
      final Map<String, dynamic> json;
      try {
        json = _decodeJsonObject(resp.body, context: 'device token polling');
      } catch (e) {
        if (resp.statusCode >= 500) {
          throw OAuthException(
            'Token endpoint HTTP ${resp.statusCode}.',
            errorCode: 'server_error',
          );
        }
        rethrow;
      }
      if (resp.statusCode == 200 && json['access_token'] != null) {
        final tokens = _parseTokenPayload(json, deviceCode: deviceCode);
        await store.save(provider.id, tokens);
        return tokens;
      }
      final err = json['error'] as String?;
      switch (err) {
        case 'authorization_pending':
          onStatus?.call('authorization_pending');
          break;
        case 'slow_down':
          interval = Duration(seconds: (interval.inSeconds + 5).clamp(5, 60));
          onStatus?.call('slow_down');
          break;
        case 'access_denied':
          throw OAuthException(
            'User denied the authorization request.',
            errorCode: err,
          );
        case 'expired_token':
          throw OAuthException(
            'Device code expired before authorization.',
            errorCode: err,
          );
        default:
          if (err != null) {
            throw OAuthException(
              'Token endpoint error: ${json['error_description'] ?? err}',
              errorCode: err,
            );
          }
          if (resp.statusCode != 200) {
            throw OAuthException(
              'Token endpoint failed (HTTP ${resp.statusCode}).',
              errorCode: 'token_error',
            );
          }
      }
    }
    throw OAuthException(
      'Timed out waiting for authorization.',
      errorCode: 'timeout',
    );
  }

  /// Exchanges an authorization [code] + PKCE [codeVerifier] for tokens at
  /// [provider.tokenUrl] and persists them via [store].
  Future<StoredTokens> exchangeAuthorizationCode(
    OAuthProviderConfig provider, {
    required String code,
    required String redirectUri,
    required String codeVerifier,
  }) async {
    final resp = await _client.post(
      Uri.parse(provider.tokenUrl),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': redirectUri,
        'client_id': provider.clientId,
        'code_verifier': codeVerifier,
      },
    );
    final json = _decodeJsonObject(resp.body, context: 'authorization code exchange');
    if (resp.statusCode != 200 || json['access_token'] == null) {
      final err = json['error'] as String?;
      throw OAuthException(
        'Authorization code exchange failed: ${json['error_description'] ?? err ?? 'HTTP ${resp.statusCode}'}',
        errorCode: err ?? 'token_exchange_failed',
      );
    }
    final tokens = _parseTokenPayload(json);
    await store.save(provider.id, tokens);
    return tokens;
  }

  /// Convenience: full device-code flow (start + poll) in one call.
  Future<StoredTokens> deviceCodeLogin(
    OAuthProviderConfig provider, {
    Duration? timeout,
    void Function(String status)? onStatus,
  }) async {
    final device = await startDeviceCode(provider);
    onStatus?.call(
      'Open ${device.verificationUrl} and enter code: ${device.userCode}',
    );
    return pollForToken(provider, device, timeout: timeout, onStatus: onStatus);
  }

  /// Loads stored tokens for a provider. If the access token is expired but a
  /// refresh token exists, performs the refresh grant and persists the result.
  ///
  /// Returns null when no tokens are stored.
  Future<StoredTokens?> refreshIfNeeded(OAuthProviderConfig provider) async {
    var tokens = await store.load(provider.id);
    if (tokens == null) return null;
    if (!tokens.isExpired) return tokens;
    final refresh = tokens.refreshToken;
    if (refresh == null || refresh.isEmpty) return tokens; // can't refresh
    try {
      final resp = await _client.post(
        Uri.parse(provider.tokenUrl),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'grant_type': 'refresh_token',
          'client_id': provider.clientId,
          'refresh_token': refresh,
        },
      );
      if (resp.statusCode != 200) return tokens;
      final json = _decodeJsonObject(resp.body, context: 'token refresh');
      if (json['access_token'] == null) return tokens;
      final newTokens = _parseTokenPayload(
        json,
        deviceCode: tokens.deviceCode,
        fallbackRefreshToken: tokens.refreshToken,
        fallbackTokenType: tokens.tokenType,
        fallbackScopes: tokens.scopes,
      );
      await store.save(provider.id, newTokens);
      tokens = newTokens;
    } catch (_) {
      return tokens; // network failure — fall back to stored token
    }
    return tokens;
  }

  /// Returns a valid (non-expired, refreshed if needed) OAuth access token for
  /// [provider], or `null` if none is stored or refresh failed while expired.
  Future<String?> validAccessToken(OAuthProviderConfig provider) async {
    final tokens = await refreshIfNeeded(provider);
    if (tokens != null && !tokens.isExpired) {
      return tokens.accessToken;
    }
    return null;
  }

  /// Resolves the Authorization header value for a provider.
  /// Prefers OAuth tokens (refreshing if needed); falls back to [apiKey].
  ///
  /// Returns null if no credentials available at all.
  Future<String?> authorizationHeader(
    OAuthProviderConfig provider, {
    String? apiKey,
  }) async {
    final tokens = await refreshIfNeeded(provider);
    if (tokens != null && !tokens.isExpired) {
      final type = tokens.tokenType ?? 'Bearer';
      return '$type ${tokens.accessToken}';
    }
    if (apiKey != null && apiKey.isNotEmpty) return 'Bearer $apiKey';
    return null;
  }

  /// Logs out — removes stored tokens.
  Future<void> logout(OAuthProviderConfig provider) => store.delete(provider.id);

  Future<StoredTokens?> getStoredTokens(OAuthProviderConfig provider) =>
      store.load(provider.id);
}
