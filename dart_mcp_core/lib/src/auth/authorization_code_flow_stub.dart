import 'dart:async';

import 'oauth_provider_config.dart';
import 'oauth_service.dart';
import 'token_store.dart';

/// Web/WASM stub for [AuthorizationCodeFlow] (loopback HTTP servers require
/// `dart:io`; Web apps must use device-code flow or host redirects).
class AuthorizationCodeFlow {
  /// Always `false` on Web/WASM where `dart:io` loopback servers are unsupported.
  static bool get isSupported => false;

  /// Builds the PKCE authorization URI for [provider].
  static Uri buildAuthorizationUri(
    OAuthProviderConfig provider, {
    required String redirectUri,
    required String codeChallenge,
    String? state,
  }) {
    final authorizeUrl = provider.authorizeUrl;
    if (authorizeUrl == null || authorizeUrl.isEmpty) {
      throw OAuthException(
        'Provider ${provider.id} does not support authorization-code flow.',
        errorCode: 'unsupported',
      );
    }
    final base = Uri.parse(authorizeUrl);
    final params = <String, String>{
      ...base.queryParameters,
      'response_type': 'code',
      'client_id': provider.clientId,
      'redirect_uri': redirectUri,
      'code_challenge': codeChallenge,
      'code_challenge_method': 'S256',
      if (provider.scopes.isNotEmpty) 'scope': provider.scopes.join(' '),
      if (state != null && state.isNotEmpty) 'state': state,
    };
    return base.replace(queryParameters: params);
  }

  /// Unsupported on Web/WASM targets.
  Future<StoredTokens> authenticate(
    OAuthProviderConfig provider, {
    required FutureOr<void> Function(Uri authorizeUri) onOpenBrowser,
    OAuthService? oauthService,
    Duration timeout = const Duration(minutes: 5),
  }) {
    throw UnsupportedError(
      'Loopback AuthorizationCodeFlow requires dart:io; use device-code flow on Web/WASM.',
    );
  }
}
