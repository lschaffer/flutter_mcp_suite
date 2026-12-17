import 'dart:convert';
import 'dart:io';

import 'token_store.dart';

/// File-backed [TokenStore].
///
/// Layout: `<baseDir>/<providerId>.json` written with mode 600.
/// Default base dir: `~/.tealkit/auth`, overridable via constructor or the
/// [envOverrideKey] environment variable (defaults to `TEALKIT_AUTH_DIR`).
class FileTokenStore implements TokenStore {
  final String baseDir;
  final String envOverrideKey;

  FileTokenStore({String? baseDir, this.envOverrideKey = 'TEALKIT_AUTH_DIR'})
    : baseDir = baseDir ?? _defaultBaseDir(envOverrideKey);

  static String _defaultBaseDir(String envOverrideKey) {
    final env = Platform.environment[envOverrideKey];
    if (env != null && env.isNotEmpty) return env;
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return '.tealkit/auth';
    return '$home/.tealkit/auth';
  }

  String _pathFor(String providerId) {
    // Sanitize provider id for the filesystem.
    final safe = providerId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return '$baseDir/$safe.json';
  }

  @override
  Future<StoredTokens?> load(String providerId) async {
    final file = File(_pathFor(providerId));
    if (!await file.exists()) return null;
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, dynamic>) return null;
      final tokens = StoredTokens.fromJson(json);
      if (tokens.accessToken.isEmpty) return null;
      return tokens;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(String providerId, StoredTokens tokens) async {
    final dir = Directory(baseDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File(_pathFor(providerId));
    final tmpPath = '${file.path}.tmp';
    await File(tmpPath).writeAsString(
      const JsonEncoder.withIndent('  ').convert(tokens.toJson()),
    );
    // Restrictive permissions (POSIX only; ignore on other platforms).
    try {
      if (!Platform.isWindows) {
        await Process.run('chmod', <String>['600', tmpPath]);
      }
    } catch (_) {/* best effort */}
    await File(tmpPath).rename(file.path);
  }

  @override
  Future<void> delete(String providerId) async {
    final file = File(_pathFor(providerId));
    if (await file.exists()) await file.delete();
  }
}

/// Creates the platform-default [TokenStore] (`FileTokenStore` on native IO).
TokenStore createDefaultTokenStore() => FileTokenStore();
