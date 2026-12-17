/// SSO / OAuth authentication layer for LLM providers (todo.md item 23).
///
/// Exports:
///  * [AuthMethod] — selected on [LlmConfig] (`apiKey` | `oauthDeviceCode` |
///    `oauthAuthorizationCode`).
///  * [OAuthProviderConfig] — provider endpoint/scopes configuration with
///    built-in presets (Anthropic device-code, OpenAI, generic OIDC).
///  * [TokenStore] / [FileTokenStore] / [InMemoryTokenStore] — persistent
///    token storage (`~/.tealkit/auth/<provider>.json`, chmod 600) and
///    in-memory backing for tests.
///  * [OAuthService] — RFC 8628 device-code flow, PKCE code exchange,
///    refresh-token grant, and Authorization-header resolution.
///  * [AuthSession] — stateful session wrapper bound to a provider & [OAuthService].
///  * [AuthorizationCodeFlow] — PKCE loopback OAuth flow on desktop/mobile IO.
library;

export 'auth_method.dart';
export 'auth_session.dart';
export 'authorization_code_flow.dart';
export 'oauth_provider_config.dart';
export 'token_store.dart';
export 'oauth_service.dart';
