import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Persisted OAuth tokens for one provider.
class StoredTokens {
  final String accessToken;
  final String? refreshToken;
  final String? tokenType;
  /// Expiry as unix epoch seconds (null if unknown).
  final int? expiresAt;
  /// RFC 8628 device code (kept so refresh flows can re-authorize if needed).
  final String? deviceCode;
  /// Scopes actually granted.
  final List<String> scopes;
  final DateTime updatedAt;

  const StoredTokens({
    required this.accessToken,
    this.refreshToken,
    this.tokenType,
    this.expiresAt,
    this.deviceCode,
    this.scopes = const [],
    required this.updatedAt,
  });

  factory StoredTokens.fromJson(Map<String, dynamic> json) => StoredTokens(
        accessToken: json['access_token'] as String,
        refreshToken: json['refresh_token'] as String?,
        tokenType: json['token_type'] as String?,
        expiresAt: json['expires_at'] as int?,
        deviceCode: json['device_code'] as String?,
        scopes:
            (json['scopes'] as List?)?.map((e) => e.toString()).toList() ?? [],
        updatedAt: json['updated_at'] != null
            ? DateTime.tryParse(json['updated_at'] as String) ??
                DateTime.now()
            : DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'access_token': accessToken,
        if (refreshToken != null) 'refresh_token': refreshToken,
        if (tokenType != null) 'token_type': tokenType,
        if (expiresAt != null) 'expires_at': expiresAt,
        if (deviceCode != null) 'device_code': deviceCode,
        if (scopes.isNotEmpty) 'scopes': scopes,
        'updated_at': updatedAt.toIso8601String(),
      };

  /// True if the access token is expired (or expires within [buffer]).
  /// Tokens with unknown expiry are treated as non-expired.
  bool get isExpired {
    if (expiresAt == null) return false;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now >= expiresAt! - 30; // 30s clock-skew buffer
  }
}

/// Abstract storage for OAuth tokens so host apps (tealkit CLI, cli.vscode,
/// Flutter UI) can plug in their own secure storage.
abstract class TokenStore {
  Future<StoredTokens?> load(String providerId);
  Future<void> save(String providerId, StoredTokens tokens);
  Future<void> delete(String providerId);
}

/// File-backed [TokenStore].
///
/// Layout: `<baseDir>/<providerId>.json` written with mode 600.
/// Default base dir: `~/.tealkit/auth`, overridable via constructor or the
/// `TEALKIT_AUTH_DIR` environment variable (also used by tests via tmp dirs).
class FileTokenStore implements TokenStore {
  final String baseDir;
  final String envOverrideKey;

  FileTokenStore({String? baseDir, this.envOverrideKey = 'TEALKIT_AUTH_DIR'})
      : baseDir = baseDir ?? _defaultBaseDir();

  static String _defaultBaseDir() {
    final env = Platform.environment['TEALKIT_AUTH_DIR'];
    if (env != null && env.isNotEmpty) return env;
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null || home.isEmpty) return '.tealkit/auth';
    return '$home/.tealkit/auth';
  }

  String _pathFor(String providerId) {
    // Sanitize provider id for the filesystem.
    final safe =
        providerId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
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

/// In-memory [TokenStore] — useful for tests and ephemeral sessions.
class InMemoryTokenStore implements TokenStore {
  final Map<String, StoredTokens> _tokens = {};

  @override
  Future<StoredTokens?> load(String providerId) async => _tokens[providerId];

  @override
  Future<void> save(String providerId, StoredTokens tokens) async =>
      _tokens[providerId] = tokens;

  @override
  Future<void> delete(String providerId) async => _tokens.remove(providerId);
}

// ── PKCE helper (shared by authorization-code flow) ─────────────

/// Generates RFC 7636 PKCE code_verifier / challenge pairs.
String generatePkceVerifier({int length = 64}) {
  final rand = Random.secure();
  const chars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  return List.generate(length, (_) => chars[rand.nextInt(chars.length)])
      .join();
}

String pkceChallenge(String verifier) =>
    base64Url
        .encode(sha256Bytes(utf8.encode(verifier)))
        .replaceAll('=', '');

/// Minimal SHA-256 (avoids adding crypto dependency in core).
List<int> sha256Bytes(List<int> data) {
  // SHA-256 constants
  final k = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  var h = [
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];
  final bitLen = data.length * 8;
  // Padding
  final msg = List<int>.from(data)..add(0x80);
  while (msg.length % 64 != 56) {
    msg.add(0);
  }
  for (var i = 7; i >= 0; i--) {
    msg.add((bitLen >> (8 * i)) & 0xff);
  }
  // Process blocks
  final w = List<int>.filled(64, 0);
  int rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;
  for (var block = 0; block < msg.length; block += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = (msg[block + i * 4] << 24) |
          (msg[block + i * 4 + 1] << 16) |
          (msg[block + i * 4 + 2] << 8) |
          msg[block + i * 4 + 3];
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ (~e & g);
      final temp1 = (hh + s1 + ch + k[i] + w[i]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }
  final out = <int>[];
  for (final word in h) {
    out.addAll([(word >> 24) & 0xff, (word >> 16) & 0xff, (word >> 8) & 0xff, word & 0xff]);
  }
  return out;
}
