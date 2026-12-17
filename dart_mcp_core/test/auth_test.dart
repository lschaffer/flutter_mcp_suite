import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp_core/dart_mcp_core.dart';

import 'package:test/test.dart';

void main() {
  group('AuthMethod', () {
    test('configKey roundtrip', () {
      for (final m in AuthMethod.values) {
        expect(AuthMethod.fromConfigKey(m.configKey), m);
      }
      expect(AuthMethod.fromConfigKey(null), AuthMethod.apiKey);
      expect(AuthMethod.fromConfigKey('garbage'), AuthMethod.apiKey);
      expect(AuthMethod.fromConfigKey('oauth_device_code'),
          AuthMethod.oauthDeviceCode);
    });
  });

  group('OAuthProviderConfig', () {
    test('anthropic preset populated', () {
      final p = OAuthProviderConfig.anthropic;
      expect(p.id, 'anthropic');
      expect(p.deviceAuthUrl, isNotEmpty);
      expect(p.tokenUrl, isNotEmpty);
      expect(p.scopes, isNotEmpty);
      expect(p.supportsDeviceCode, isTrue);
      expect(OAuthProviderConfig.presetFor('claude')!.id, 'anthropic');
      expect(OAuthProviderConfig.presetFor('unknown'), isNull);
    });

    test('openai preset populated', () {
      final p = OAuthProviderConfig.openai;
      expect(p.id, 'openai');
      expect(p.deviceAuthUrl, isNotEmpty);
    });
  });

  group('LlmConfig authMethod', () {
    test('defaults to apiKey', () {
      final cfg = LlmConfig(
        id: 't1',
        name: 'Test',
        provider: LlmProvider.claude,
        model: 'claude-3',
        apiKey: 'sk-test',
      );
      expect(cfg.authMethod, AuthMethod.apiKey);
      expect(cfg.isConfigured, isTrue);
    });

    test('oauth config requires providerId', () {
      final cfg = LlmConfig(
        id: 't2',
        name: 'Test OAuth',
        provider: LlmProvider.claude,
        model: 'claude-3',
        apiKey: '',
        authMethod: AuthMethod.oauthDeviceCode,
        oauthProviderId: 'anthropic',
      );
      expect(cfg.isConfigured, isTrue); // valid via oauth provider
    });

    test('copyWith preserves auth fields; json roundtrip', () {
      final cfg = LlmConfig(
        id: 't3',
        name: 'Test',
        provider: LlmProvider.claude,
        model: 'claude-3',
        apiKey: 'k',
      );
      final oauth = cfg.copyWith(authMethod: AuthMethod.oauthDeviceCode,
          oauthProviderId: 'openai');
      expect(oauth.authMethod, AuthMethod.oauthDeviceCode);
      expect(oauth.oauthProviderId, 'openai');

      final json = oauth.toJson();
      final back = LlmConfig.fromJson(json);
      expect(back.authMethod, AuthMethod.oauthDeviceCode);
      expect(back.oauthProviderId, 'openai');
    });
  });

  group('InMemoryTokenStore', () {
    test('save/load/delete with expiry', () async {
      final s = InMemoryTokenStore();
      final t = StoredTokens(
        accessToken: 'at',
        refreshToken: 'rt',
        expiresAt: DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000,
        updatedAt: DateTime.now(),
      );
      expect(t.isExpired, isFalse);
      await s.save('p', t);
      expect((await s.load('p'))!.accessToken, 'at');
      await s.delete('p');
      expect(await s.load('p'), isNull);
    });

    test('expired tokens detected', () {
      final t = StoredTokens(
        accessToken: 'at',
        expiresAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 10,
        updatedAt: DateTime.now(),
      );
      expect(t.isExpired, isTrue);
    });
  });

  group('FileTokenStore', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('tok'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('persists tokens to file', () async {
      final s = FileTokenStore(baseDir: tmp.path);
      await s.save('testp',
          StoredTokens(accessToken: 'abc', refreshToken: 'r', updatedAt: DateTime.now()));
      final f = File('${tmp.path}/testp.json');
      expect(f.existsSync(), isTrue);
      final raw = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      expect(raw['access_token'], 'abc');
      final loaded = await s.load('testp');
      expect(loaded!.refreshToken, 'r');
      await s.delete('testp');
      expect(f.existsSync(), isFalse);
    });
  });
}
