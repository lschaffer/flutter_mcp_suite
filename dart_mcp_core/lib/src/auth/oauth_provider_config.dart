/// Configuration for a single OAuth provider (SSO endpoints + scopes).
///
/// Includes built-in presets for Anthropic (device code), OpenAI
/// (device code login flow), and a generic OIDC provider.
class OAuthProviderConfig {
  /// Unique key used for token storage (e.g. `anthropic`, `openai`, `oidc`).
  final String id;

  /// Human-friendly name shown in UIs.
  final String displayName;

  /// OAuth client_id issued by the provider.
  final String clientId;

  /// Device authorization endpoint (RFC 8628 §3.1). Required for device-code flow.
  final String? deviceAuthUrl;

  /// Authorization endpoint (authorization-code + PKCE flow).
  final String? authorizeUrl;

  /// Token endpoint (used by both flows).
  final String tokenUrl;

  /// Optional revocation endpoint.
  final String? revocationUrl;

  /// Requested scopes.
  final List<String> scopes;

  /// Local port for the authorization-code redirect listener (UI flows).
  final int redirectPort;

  const OAuthProviderConfig({
    required this.id,
    required this.displayName,
    required this.clientId,
    this.deviceAuthUrl,
    this.authorizeUrl,
    required this.tokenUrl,
    this.revocationUrl,
    this.scopes = const [],
    this.redirectPort = 8765,
  });

  bool get supportsDeviceCode =>
      deviceAuthUrl != null && deviceAuthUrl!.isNotEmpty;

  bool get supportsAuthorizationCode =>
      authorizeUrl != null && authorizeUrl!.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'clientId': clientId,
        'deviceAuthUrl': deviceAuthUrl,
        'authorizeUrl': authorizeUrl,
        'tokenUrl': tokenUrl,
        'revocationUrl': revocationUrl,
        'scopes': scopes,
        'redirectPort': redirectPort,
      };

  factory OAuthProviderConfig.fromJson(Map<String, dynamic> json) =>
      OAuthProviderConfig(
        id: json['id'] as String,
        displayName: json['displayName'] as String? ?? json['id'] as String,
        clientId: json['clientId'] as String? ?? '',
        deviceAuthUrl: json['deviceAuthUrl'] as String?,
        authorizeUrl: json['authorizeUrl'] as String?,
        tokenUrl: json['tokenUrl'] as String? ?? '',
        revocationUrl: json['revocationUrl'] as String?,
        scopes:
            (json['scopes'] as List?)?.map((e) => e.toString()).toList() ?? [],
        redirectPort: json['redirectPort'] as int? ?? 8765,
      );

  // ── Built-in presets ────────────────────────────────────────────

  /// Anthropic Claude device-code SSO (same endpoints the Claude Code CLI uses).
  static const OAuthProviderConfig anthropic = OAuthProviderConfig(
    id: 'anthropic',
    displayName: 'Anthropic Claude',
    clientId: '9D1E60BD0CA53C72A142',
    deviceAuthUrl: 'https://claude.ai/api/oauth/device_authorize',
    tokenUrl: 'https://claude.ai/api/oauth/token',
    scopes: ['org:create_api_key', 'user:profile', 'user:inference'],
  );

  /// OpenAI device-code login flow (Codex / ChatGPT auth).
  static const OAuthProviderConfig openai = OAuthProviderConfig(
    id: 'openai',
    displayName: 'OpenAI (ChatGPT Login)',
    clientId: 'app_EMoameeeaKIedGhK',
    deviceAuthUrl: 'https://auth.openai.com/api/devices',
    tokenUrl: 'https://auth.openai.com/oauth/token',
    scopes: ['openid', 'profile', 'email', 'offline_access'],
  );

  /// Generic OIDC provider — endpoints must be supplied by the caller.
  static OAuthProviderConfig genericOidc({
    required String clientId,
    required String issuer,
    List<String> scopes = const ['openid', 'profile', 'email', 'offline_access'],
  }) =>
      OAuthProviderConfig(
        id: 'oidc',
        displayName: 'Generic OIDC',
        clientId: clientId,
        authorizeUrl: '$issuer/authorize',
        deviceAuthUrl: '$issuer/device/code',
        tokenUrl: '$issuer/token',
        revocationUrl: '$issuer/revoke',
        scopes: scopes,
      );

  /// Look up a preset by provider id.
  static OAuthProviderConfig? presetFor(String providerId) {
    switch (providerId.toLowerCase()) {
      case 'anthropic':
      case 'claude':
        return anthropic;
      case 'openai':
        return openai;
      default:
        return null;
    }
  }
}
