import 'oauth_provider_config.dart';
import 'oauth_service.dart';
import 'token_store.dart';

/// Stateful SSO/OAuth session helper bound to a specific [provider] and
/// [oauthService].
///
/// Checks token expiry, refreshes transparently via `refresh_token` grant, and
/// exposes ready-to-attach credentials for callers or UI layers.
class AuthSession {
  final OAuthProviderConfig provider;
  final OAuthService oauthService;

  const AuthSession({required this.provider, required this.oauthService});

  /// Loads stored tokens, refreshing automatically when [refresh] is true and
  /// the access token is expired or within its 30s clock-skew buffer.
  Future<StoredTokens?> getTokens({bool refresh = true}) {
    if (refresh) {
      return oauthService.refreshIfNeeded(provider);
    }
    return oauthService.getStoredTokens(provider);
  }

  /// Returns a valid access token string (refreshing if needed), or `null`
  /// when unauthenticated or expired without a valid refresh token.
  Future<String?> getValidAccessToken() =>
      oauthService.validAccessToken(provider);

  /// Resolves the HTTP `Authorization` header value, preferring OAuth tokens
  /// and falling back to [fallbackApiKey] if supplied.
  Future<String?> authorizationHeader({String? fallbackApiKey}) =>
      oauthService.authorizationHeader(provider, apiKey: fallbackApiKey);

  /// Returns true if a non-expired (or refreshable) OAuth token is present.
  Future<bool> get isAuthenticated async =>
      (await getValidAccessToken()) != null;

  /// Clears stored tokens for [provider].
  Future<void> logout() => oauthService.logout(provider);
}
