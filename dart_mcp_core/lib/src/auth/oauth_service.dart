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
///  * Refresh-token grant ([refreshIfNeeded])
///  * Token persistence via [TokenStore]
class OAuthService {
  final http.Client _client;
  final TokenStore store;

  OAuthService({http.Client? client, TokenStore? tokenStore})
      : _client = client ?? http.Client(),
        store = tokenStore ?? FileTokenStore();

  /// Kicks off a device-code flow. Returns the URL/user-code the user must
  /// interact with. Then call [pollForToken] with the returned data.
  Future<DeviceCodeResult> startDeviceCode(OAuthProviderConfig provider) async {
    final url = provider.deviceAuthUrl;
    if (url == null || url.isEmpty) {
      throw OAuthException(
          'Provider ${provider.id} does not support device-code flow.',
          errorCode: 'unsupported');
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
    final json = jsonDecode(resp.body) as Map<String, dynamic>;
    final verificationUrl = (json['verification_uri'] ??
            json['verification_url'] ??
            json['verificationUrl']) as String?;
    if (verificationUrl == null) {
      throw OAuthException('Missing verification_uri in device response.',
          errorCode: 'invalid_response');
    }
    return DeviceCodeResult(
      verificationUrl: verificationUrl,
      deviceCode: (json['device_code'] ?? json['deviceCode'] ?? '') as String,
      userCode: (json['user_code'] ?? json['userCode']) as String?,
      verificationUrlComplete:
          (json['verification_uri_complete'] ?? json['verificationUrlComplete'])
              as String?,
      interval:
          Duration(seconds: (json['interval'] as int?) ?? 5),
    );
  }

  /// Polls the token endpoint until the user completes authorization.
  /// Throws [OAuthException] on `access_denied` or `expired_token`.
  Future<StoredTokens> pollForToken(
    OAuthProviderConfig provider,
    DeviceCodeResult device,
    {Duration? timeout, void Function(String status)? onStatus})
  async {
    final deadline = DateTime.now().add(timeout ?? const Duration(minutes: 10));
    return _poll(provider, device.deviceCode, deadline, device.interval, onStatus);
  }

  Future<StoredTokens> _poll(
      OAuthProviderConfig provider, String? deviceCode,
      DateTime deadline, Duration interval,
      void Function(String)? onStatus) async {
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(interval);
      final resp = await _client.post(
        Uri.parse(provider.tokenUrl),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
          'device_code': deviceCode ?? '',
          'client_id': provider.clientId,
        },
      );
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      if (resp.statusCode == 200 && json['access_token'] != null) {
        final expiresIn = json['expires_in'] as int?;
        final tokens = StoredTokens(
          accessToken: json['access_token'] as String,
          refreshToken: json['refresh_token'] as String?,
          tokenType: json['token_type'] as String? ?? 'Bearer',
          expiresAt: expiresIn != null
              ? DateTime.now().millisecondsSinceEpoch ~/ 1000 + expiresIn
              : null,
          deviceCode: deviceCode,
          scopes: (json['scope'] as String?)
                  ?.split(' ')
                  .where((s) => s.isNotEmpty)
                  .toList() ??
              const [],
          updatedAt: DateTime.now(),
        );
        await store.save(provider.id, tokens);
        return tokens;
      }
      final err = json['error'] as String?;
      switch (err) {
        case 'authorization_pending':
          onStatus?.call('authorization_pending');
          break;
        case 'slow_down':
          interval = Duration(
              seconds: (interval.inSeconds + 5).clamp(5, 60));
          onStatus?.call('slow_down');
          break;
        case 'access_denied':
          throw OAuthException('User denied the authorization request.',
              errorCode: err);
        case 'expired_token':
          throw OAuthException('Device code expired before authorization.',
              errorCode: err);
        default:
          if (err != null) {
            throw OAuthException(
                'Token endpoint error: ${json['error_description'] ?? err}',
                errorCode: err);
          }
      }
    }
    throw OAuthException('Timed out waiting for authorization.',
        errorCode: 'timeout');
  }

  /// Convenience: full device-code flow (start + poll) in one call.
  Future<StoredTokens> deviceCodeLogin(
    OAuthProviderConfig provider, {
    Duration? timeout,
    void Function(String status)? onStatus,
  }) async {
    final device = await startDeviceCode(provider);
    onStatus?.call(
        'Open ${device.verificationUrl} and enter code: ${device.userCode}');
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
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      if (json['access_token'] == null) return tokens;
      final expiresIn = json['expires_in'] as int?;
      final newTokens = StoredTokens(
        accessToken: json['access_token'] as String,
        refreshToken:
            (json['refresh_token'] as String?) ?? tokens.refreshToken,
        tokenType: json['token_type'] as String? ?? tokens.tokenType,
        expiresAt: expiresIn != null
            ? DateTime.now().millisecondsSinceEpoch ~/ 1000 + expiresIn
            : null,
        deviceCode: tokens.deviceCode,
        scopes: tokens.scopes,
        updatedAt: DateTime.now(),
      );
      await store.save(provider.id, newTokens);
      tokens = newTokens;
    } catch (_) {
      return tokens; // network failure — fall back to stored token
    }
    return tokens;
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
