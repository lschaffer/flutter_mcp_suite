import 'dart:async';
import 'dart:io';

import 'oauth_provider_config.dart';
import 'oauth_service.dart';
import 'token_store.dart';

/// Native IO implementation of OAuth 2.0 Authorization Code flow with PKCE and
/// a localhost loopback HTTP callback listener.
class AuthorizationCodeFlow {
  /// Always `true` on native desktop/mobile platforms with `dart:io`.
  static bool get isSupported => true;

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

  /// Launches a localhost loopback HTTP server, invokes [onOpenBrowser] with
  /// the PKCE authorization URI, waits for the OAuth callback, and exchanges
  /// the authorization code for tokens persisted via [oauthService].
  Future<StoredTokens> authenticate(
    OAuthProviderConfig provider, {
    required FutureOr<void> Function(Uri authorizeUri) onOpenBrowser,
    OAuthService? oauthService,
    Duration timeout = const Duration(minutes: 5),
  }) async {
    if (!provider.supportsAuthorizationCode) {
      throw OAuthException(
        'Provider ${provider.id} does not support authorization-code flow.',
        errorCode: 'unsupported',
      );
    }

    final verifier = generatePkceVerifier();
    final challenge = pkceChallenge(verifier);
    final state = generatePkceVerifier(length: 24);
    final service = oauthService ?? OAuthService();

    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      provider.redirectPort,
    );
    final redirectUri = 'http://127.0.0.1:${server.port}/callback';
    final authUri = buildAuthorizationUri(
      provider,
      redirectUri: redirectUri,
      codeChallenge: challenge,
      state: state,
    );

    final completer = Completer<String>();
    late StreamSubscription<HttpRequest> sub;

    sub = server.listen((request) async {
      if (request.uri.path != '/callback' && request.uri.path != '/') {
        request.response
          ..statusCode = HttpStatus.notFound
          ..write('Not found');
        await request.response.close();
        return;
      }

      final q = request.uri.queryParameters;
      final error = q['error'];
      if (error != null && error.isNotEmpty) {
        request.response
          ..statusCode = HttpStatus.badRequest
          ..headers.contentType = ContentType.html
          ..write(
            '<html><body><h3>Authentication Failed</h3>'
            '<p>Error: $error</p>'
            '<p>You may close this window.</p></body></html>',
          );
        await request.response.close();
        if (!completer.isCompleted) {
          completer.completeError(
            OAuthException(
              q['error_description'] ?? 'Authorization denied: $error',
              errorCode: error,
            ),
          );
        }
        return;
      }

      final returnedState = q['state'];
      final code = q['code'];
      if (returnedState != state) {
        request.response
          ..statusCode = HttpStatus.badRequest
          ..headers.contentType = ContentType.html
          ..write(
            '<html><body><h3>Invalid State</h3>'
            '<p>OAuth state mismatch. Please retry.</p></body></html>',
          );
        await request.response.close();
        if (!completer.isCompleted) {
          completer.completeError(
            OAuthException(
              'OAuth state mismatch.',
              errorCode: 'invalid_state',
            ),
          );
        }
        return;
      }

      if (code == null || code.isEmpty) {
        request.response
          ..statusCode = HttpStatus.badRequest
          ..headers.contentType = ContentType.html
          ..write(
            '<html><body><h3>Missing Authorization Code</h3>'
            '<p>No code was returned by the provider.</p></body></html>',
          );
        await request.response.close();
        if (!completer.isCompleted) {
          completer.completeError(
            OAuthException(
              'Missing authorization code in callback.',
              errorCode: 'missing_code',
            ),
          );
        }
        return;
      }

      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.html
        ..write(
          '<html><body><h3>Authentication Complete</h3>'
          '<p>You may close this browser tab and return to the application.</p>'
          '</body></html>',
        );
      await request.response.close();
      if (!completer.isCompleted) {
        completer.complete(code);
      }
    });

    try {
      await onOpenBrowser(authUri);
      final code = await completer.future.timeout(
        timeout,
        onTimeout: () => throw OAuthException(
          'Timed out waiting for OAuth browser callback.',
          errorCode: 'timeout',
        ),
      );
      return await service.exchangeAuthorizationCode(
        provider,
        code: code,
        redirectUri: redirectUri,
        codeVerifier: verifier,
      );
    } finally {
      await sub.cancel();
      await server.close(force: true);
    }
  }
}
