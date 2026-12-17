import 'package:dart_mcp_core/dart_mcp_core.dart';

import '../utils/platform_io/platform_io.dart';

/// Platform-adaptive [TokenStore] for Flutter applications.
///
/// - On mobile/desktop (`dart.library.io`), stores JSON token files inside the
///   resolved app/CLI auth directory via [FileTokenStore].
/// - On Web/WASM (or when directory resolution is unavailable), falls back
///   gracefully to [InMemoryTokenStore].
///
/// Host applications that require hardware-backed keychain/keystore storage
/// may implement [TokenStore] and pass it to [FlutterAuthRegistry.configure].
class AppTokenStore implements TokenStore {
  TokenStore? _delegate;

  Future<TokenStore> _resolveDelegate() async {
    if (_delegate != null) return _delegate!;
    final dir = await resolveAppAuthDirectory();
    _delegate = (dir != null && dir.isNotEmpty)
        ? FileTokenStore(baseDir: dir)
        : InMemoryTokenStore();
    return _delegate!;
  }

  @override
  Future<StoredTokens?> load(String providerId) async {
    final delegate = await _resolveDelegate();
    return delegate.load(providerId);
  }

  @override
  Future<void> save(String providerId, StoredTokens tokens) async {
    final delegate = await _resolveDelegate();
    await delegate.save(providerId, tokens);
  }

  @override
  Future<void> delete(String providerId) async {
    final delegate = await _resolveDelegate();
    await delegate.delete(providerId);
  }
}

/// Process-wide registry coordinating [TokenStore] and [OAuthService] between
/// [PlaygroundController], settings widgets, and `dart_mcp_core`'s [LLMService].
class FlutterAuthRegistry {
  static TokenStore? _tokenStore;
  static OAuthService? _oauthService;

  /// Active [TokenStore] (defaults to [AppTokenStore]).
  static TokenStore get tokenStore => _tokenStore ??= AppTokenStore();

  /// Active [OAuthService] backed by [tokenStore].
  static OAuthService get oauthService =>
      _oauthService ??= OAuthService(tokenStore: tokenStore);

  /// Configures custom host auth implementations (e.g. secure storage) and
  /// wires [LLMService.oauthService].
  static void configure({
    TokenStore? tokenStore,
    OAuthService? oauthService,
  }) {
    if (tokenStore != null) {
      _tokenStore = tokenStore;
    }
    if (oauthService != null) {
      _oauthService = oauthService;
    } else if (tokenStore != null) {
      _oauthService = OAuthService(tokenStore: _tokenStore);
    }
    LLMService.oauthService = FlutterAuthRegistry.oauthService;
  }

  /// Ensures [LLMService.oauthService] points to a valid [OAuthService]
  /// without overriding an explicit host assignment.
  static void ensureInitialized() {
    LLMService.oauthService ??= oauthService;
  }

  /// Resets cached registry state and clears [LLMService.oauthService] (tests).
  static void reset() {
    _tokenStore = null;
    _oauthService = null;
    LLMService.oauthService = null;
  }
}
