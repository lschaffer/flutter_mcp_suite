/// How an LLM provider authenticates requests.
///
/// Used by [LlmConfig] to select between static API keys and
/// OAuth-based SSO flows managed by the auth layer.
enum AuthMethod {
  /// Static API key (default — existing behavior).
  apiKey,

  /// OAuth 2.0 Device Authorization Grant (RFC 8628) — the "claude login" /
  /// device-code flow. Best for CLIs and headless environments.
  oauthDeviceCode,

  /// OAuth 2.0 Authorization Code flow with PKCE — used inside Flutter UIs
  /// where a local redirect server (or deep link) can capture the callback.
  oauthAuthorizationCode;

  String get configKey {
    switch (this) {
      case AuthMethod.apiKey:
        return 'api_key';
      case AuthMethod.oauthDeviceCode:
        return 'oauth_device_code';
      case AuthMethod.oauthAuthorizationCode:
        return 'oauth_authorization_code';
    }
  }

  static AuthMethod fromConfigKey(String? key) {
    if (key == null) return AuthMethod.apiKey;
    final clean = key.trim().toLowerCase();
    return AuthMethod.values.firstWhere(
      (v) => v.configKey == clean,
      orElse: () => AuthMethod.apiKey,
    );
  }

  String get displayName {
    switch (this) {
      case AuthMethod.apiKey:
        return 'API Key';
      case AuthMethod.oauthDeviceCode:
        return 'OAuth Device Code';
      case AuthMethod.oauthAuthorizationCode:
        return 'OAuth Authorization Code';
    }
  }
}
