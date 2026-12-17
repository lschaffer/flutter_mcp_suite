import 'token_store.dart';

/// Web/WASM stub for [FileTokenStore] when `dart:io` is unavailable.
///
/// Hosts running on Web/WASM should pass an [InMemoryTokenStore] or a
/// platform-specific [TokenStore] implementation.
class FileTokenStore implements TokenStore {
  final String baseDir;
  final String envOverrideKey;

  FileTokenStore({String? baseDir, this.envOverrideKey = 'TEALKIT_AUTH_DIR'})
    : baseDir = baseDir ?? '.tealkit/auth';

  @override
  Future<StoredTokens?> load(String providerId) {
    throw UnsupportedError(
      'FileTokenStore requires dart:io; supply an InMemoryTokenStore or custom TokenStore on Web/WASM.',
    );
  }

  @override
  Future<void> save(String providerId, StoredTokens tokens) {
    throw UnsupportedError(
      'FileTokenStore requires dart:io; supply an InMemoryTokenStore or custom TokenStore on Web/WASM.',
    );
  }

  @override
  Future<void> delete(String providerId) {
    throw UnsupportedError(
      'FileTokenStore requires dart:io; supply an InMemoryTokenStore or custom TokenStore on Web/WASM.',
    );
  }
}

/// Creates the platform-default [TokenStore] (`InMemoryTokenStore` on Web/WASM).
TokenStore createDefaultTokenStore() => InMemoryTokenStore();
