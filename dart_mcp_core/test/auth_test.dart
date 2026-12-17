import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  tearDown(() {
    LLMService.oauthService = null;
    LLMService.httpClientFactory = null;
    LLMService.clearCache();
  });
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

  group('LlmConfig oauthConfig & resolution', () {
    test('roundtrips custom oauthConfig and resolves presets cleanly', () {
      const customOAuth = OAuthProviderConfig(
        id: 'corp_oidc',
        displayName: 'Corp OIDC',
        clientId: 'client_123',
        authorizeUrl: 'https://sso.corp.example/authorize',
        deviceAuthUrl: 'https://sso.corp.example/device',
        tokenUrl: 'https://sso.corp.example/token',
        scopes: ['openid', 'profile'],
        redirectPort: 9123,
      );

      final cfg = LlmConfig(
        id: 'sso_custom',
        name: 'Custom SSO',
        provider: LlmProvider.openaiCompatible,
        baseUrl: 'https://llm.corp.example/v1',
        model: 'corp-model',
        apiKey: '',
        authMethod: AuthMethod.oauthAuthorizationCode,
        oauthConfig: customOAuth,
      );

      expect(cfg.isConfigured, isTrue);
      expect(cfg.resolvedOAuthProviderConfig?.id, 'corp_oidc');

      final restored = LlmConfig.fromJson(cfg.toJson());
      expect(restored.authMethod, AuthMethod.oauthAuthorizationCode);
      expect(restored.oauthConfig?.clientId, 'client_123');
      expect(restored.oauthConfig?.redirectPort, 9123);

      final presetCfg = LlmConfig(
        provider: LlmProvider.claude,
        model: 'claude-sonnet-4-6',
        apiKey: '',
        authMethod: AuthMethod.oauthDeviceCode,
        oauthProviderId: 'anthropic',
      );
      expect(presetCfg.resolvedOAuthProviderConfig?.id, 'anthropic');
    });
  });

  group('OAuthService device-code polling & token refresh', () {
    const provider = OAuthProviderConfig(
      id: 'test_oauth',
      displayName: 'Test OAuth',
      clientId: 'cid_1',
      deviceAuthUrl: 'https://auth.example.com/device/code',
      tokenUrl: 'https://auth.example.com/oauth/token',
      scopes: ['read', 'write'],
    );

    test('handles authorization_pending, slow_down backoff, and token save', () async {
      final delays = <Duration>[];
      final statuses = <String>[];
      var pollCount = 0;

      final client = MockClient((req) async {
        if (req.url.path == '/device/code') {
          return http.Response(
            jsonEncode({
              'device_code': 'dev_123',
              'user_code': 'ABCD-1234',
              'verification_uri': 'https://auth.example.com/activate',
              'interval': 1,
            }),
            200,
          );
        }
        pollCount++;
        if (pollCount == 1) {
          return http.Response(
            jsonEncode({'error': 'authorization_pending'}),
            400,
          );
        }
        if (pollCount == 2) {
          return http.Response(
            jsonEncode({'error': 'slow_down'}),
            400,
          );
        }
        return http.Response(
          jsonEncode({
            'access_token': 'fresh_at_1',
            'refresh_token': 'rt_1',
            'token_type': 'Bearer',
            'expires_in': 3600,
            'scope': 'read write',
          }),
          200,
        );
      });

      final store = InMemoryTokenStore();
      final oauth = OAuthService(
        client: client,
        tokenStore: store,
        delay: (d) async {
          delays.add(d);
        },
      );

      final tokens = await oauth.deviceCodeLogin(
        provider,
        onStatus: statuses.add,
      );

      expect(tokens.accessToken, equals('fresh_at_1'));
      expect(tokens.refreshToken, equals('rt_1'));
      expect(delays, equals([
        const Duration(seconds: 1),
        const Duration(seconds: 1),
        const Duration(seconds: 6), // bumped by +5s after slow_down
      ]));
      expect(statuses, contains('authorization_pending'));
      expect(statuses, contains('slow_down'));
      expect((await store.load(provider.id))?.accessToken, equals('fresh_at_1'));
    });

    test('throws OAuthException on access_denied, expired_token, and timeout', () async {
      for (final err in ['access_denied', 'expired_token']) {
        final oauth = OAuthService(
          client: MockClient((req) async => http.Response(jsonEncode({'error': err}), 400)),
          tokenStore: InMemoryTokenStore(),
          delay: (_) async {},
        );
        await expectLater(
          () => oauth.pollForToken(
            provider,
            const DeviceCodeResult(
              verificationUrl: 'https://auth.example.com/activate',
              deviceCode: 'dev_err',
              interval: Duration(milliseconds: 1),
            ),
          ),
          throwsA(
            isA<OAuthException>().having((e) => e.errorCode, 'errorCode', err),
          ),
        );
      }

      // Timeout case
      final oauthTimeout = OAuthService(
        client: MockClient(
          (req) async => http.Response(
            jsonEncode({'error': 'authorization_pending'}),
            400,
          ),
        ),
        tokenStore: InMemoryTokenStore(),
        delay: (_) async => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await expectLater(
        () => oauthTimeout.pollForToken(
          provider,
          const DeviceCodeResult(
            verificationUrl: 'https://auth.example.com/activate',
            deviceCode: 'dev_timeout',
            interval: Duration(milliseconds: 1),
          ),
          timeout: const Duration(milliseconds: 15),
        ),
        throwsA(
          isA<OAuthException>().having((e) => e.errorCode, 'errorCode', 'timeout'),
        ),
      );
    });

    test('refreshIfNeeded refreshes expired tokens and AuthSession wraps state', () async {
      var refreshHttpCalls = 0;
      final store = InMemoryTokenStore();
      await store.save(
        provider.id,
        StoredTokens(
          accessToken: 'expired_at',
          refreshToken: 'rt_old',
          expiresAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 120,
          updatedAt: DateTime.now(),
        ),
      );

      final oauth = OAuthService(
        tokenStore: store,
        client: MockClient((req) async {
          refreshHttpCalls++;
          expect(req.bodyFields['grant_type'], equals('refresh_token'));
          expect(req.bodyFields['refresh_token'], equals('rt_old'));
          return http.Response(
            jsonEncode({
              'access_token': 'refreshed_at',
              'refresh_token': 'rt_new',
              'expires_in': 3600,
            }),
            200,
          );
        }),
      );

      final session = AuthSession(provider: provider, oauthService: oauth);
      expect(await session.isAuthenticated, isTrue);
      expect(refreshHttpCalls, equals(1));
      expect(await session.getValidAccessToken(), equals('refreshed_at'));
      // Already valid now -> must not hit token endpoint a second time.
      expect(refreshHttpCalls, equals(1));
      expect(
        await session.authorizationHeader(fallbackApiKey: 'sk-fallback'),
        equals('Bearer refreshed_at'),
      );
    });
  });

  group('AuthorizationCodeFlow PKCE loopback', () {
    test('completes loopback callback and exchanges PKCE code for tokens', () async {
      String? capturedVerifier;
      String? capturedRedirectUri;
      final store = InMemoryTokenStore();

      final oauth = OAuthService(
        tokenStore: store,
        client: MockClient((req) async {
          expect(req.bodyFields['grant_type'], equals('authorization_code'));
          expect(req.bodyFields['code'], equals('auth_code_xyz'));
          capturedVerifier = req.bodyFields['code_verifier'];
          capturedRedirectUri = req.bodyFields['redirect_uri'];
          return http.Response(
            jsonEncode({
              'access_token': 'pkce_at_1',
              'refresh_token': 'pkce_rt_1',
              'expires_in': 3600,
            }),
            200,
          );
        }),
      );

      final provider = const OAuthProviderConfig(
        id: 'pkce_test',
        displayName: 'PKCE Test',
        clientId: 'pkce_cid',
        authorizeUrl: 'https://auth.example.com/authorize',
        tokenUrl: 'https://auth.example.com/token',
        scopes: ['openid'],
        redirectPort: 0,
      );

      late Uri launchedUri;
      final tokens = await AuthorizationCodeFlow().authenticate(
        provider,
        oauthService: oauth,
        onOpenBrowser: (uri) async {
          launchedUri = uri;
          expect(uri.queryParameters['code_challenge_method'], equals('S256'));
          final state = uri.queryParameters['state']!;
          final callback = Uri.parse(uri.queryParameters['redirect_uri']!).replace(
            queryParameters: {'code': 'auth_code_xyz', 'state': state},
          );
          final cbResp = await http.get(callback);
          expect(cbResp.statusCode, equals(200));
        },
      );

      expect(tokens.accessToken, equals('pkce_at_1'));
      expect(capturedRedirectUri, startsWith('http://127.0.0.1:'));
      expect(
        pkceChallenge(capturedVerifier!),
        equals(launchedUri.queryParameters['code_challenge']),
      );
      expect((await store.load('pkce_test'))?.accessToken, equals('pkce_at_1'));
    });
  });

  group('LLMService OAuth header & AuthProvider wiring', () {
    test('Anthropic uses x-api-key for apiKey and refreshed Bearer + oauth-beta for oauthDeviceCode', () async {
      final capturedHeaders = <Map<String, String>>[];

      final store = InMemoryTokenStore();
      await store.save(
        'anthropic',
        StoredTokens(
          accessToken: 'old_expired_token',
          refreshToken: 'rt_ant_1',
          expiresAt: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 60,
          updatedAt: DateTime.now(),
        ),
      );

      LLMService.oauthService = OAuthService(
        tokenStore: store,
        client: MockClient((req) async {
          return http.Response(
            jsonEncode({
              'access_token': 'fresh_ant_oauth_token',
              'refresh_token': 'rt_ant_2',
              'expires_in': 3600,
            }),
            200,
          );
        }),
      );

      LLMService.httpClientFactory = () => MockClient((req) async {
        capturedHeaders.add(
          req.headers.map((k, v) => MapEntry(k.toLowerCase(), v)),
        );
        return http.Response(
          jsonEncode({
            'id': 'msg_oauth_1',
            'type': 'message',
            'role': 'assistant',
            'model': 'claude-sonnet-4-6',
            'content': [
              {'type': 'text', 'text': 'OK'},
            ],
            'stop_reason': 'end_turn',
            'usage': {'input_tokens': 5, 'output_tokens': 1},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      // 1. Standard apiKey path
      await LLMService.generate(
        config: const LlmConfig(
          provider: LlmProvider.claude,
          model: 'claude-sonnet-4-6',
          apiKey: 'sk-ant-static',
          authMethod: AuthMethod.apiKey,
        ),
        messages: [ChatMessage.user('Hi')],
        tools: const [],
      );

      // 2. OAuth path (expired stored token auto-refreshed)
      await LLMService.generate(
        config: const LlmConfig(
          provider: LlmProvider.claude,
          model: 'claude-sonnet-4-6',
          apiKey: '',
          authMethod: AuthMethod.oauthDeviceCode,
          oauthProviderId: 'anthropic',
        ),
        messages: [ChatMessage.user('Hi via OAuth')],
        tools: const [],
      );

      expect(capturedHeaders, hasLength(2));
      expect(capturedHeaders[0]['x-api-key'], equals('sk-ant-static'));
      expect(capturedHeaders[0].containsKey('authorization'), isFalse);

      expect(
        capturedHeaders[1]['authorization'],
        equals('Bearer fresh_ant_oauth_token'),
      );
      expect(capturedHeaders[1]['anthropic-beta'], contains('oauth-2025-04-20'));
      expect(capturedHeaders[1].containsKey('x-api-key'), isFalse);
    });

    test('OpenAI-compatible & Gemini send OAuth Bearer tokens and skip static API keys', () async {
      final capturedOpenAiHeaders = <Map<String, String>>[];
      final capturedGeminiHeaders = <Map<String, String>>[];

      final store = InMemoryTokenStore();
      await store.save(
        'openai',
        StoredTokens(
          accessToken: 'oauth_openai_tok',
          updatedAt: DateTime.now(),
        ),
      );
      await store.save(
        'corp_gemini_oidc',
        StoredTokens(
          accessToken: 'oauth_gemini_tok',
          updatedAt: DateTime.now(),
        ),
      );

      LLMService.oauthService = OAuthService(tokenStore: store);

      LLMService.httpClientFactory = () => MockClient((req) async {
        final lowerHeaders =
            req.headers.map((k, v) => MapEntry(k.toLowerCase(), v));
        if (req.url.path.contains('chat/completions')) {
          capturedOpenAiHeaders.add(lowerHeaders);
          return http.Response(
            jsonEncode({
              'id': 'chatcmpl-oauth',
              'object': 'chat.completion',
              'created': 1700000000,
              'model': 'gpt-5',
              'choices': [
                {
                  'index': 0,
                  'message': {'role': 'assistant', 'content': 'OK'},
                  'finish_reason': 'stop',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        capturedGeminiHeaders.add(lowerHeaders);
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'role': 'model',
                  'parts': [
                    {'text': 'Gemini OK'},
                  ],
                },
                'finishReason': 'STOP',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await LLMService.generate(
        config: const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          baseUrl: 'https://api.example.com/v1',
          model: 'gpt-5',
          apiKey: 'stale-static-key',
          authMethod: AuthMethod.oauthDeviceCode,
          oauthProviderId: 'openai',
        ),
        messages: [ChatMessage.user('Hi OpenAI')],
        tools: const [],
      );

      await LLMService.generate(
        config: const LlmConfig(
          provider: LlmProvider.gemini,
          model: 'gemini-2.5-flash',
          apiKey: 'static-goog-key',
          authMethod: AuthMethod.oauthDeviceCode,
          oauthConfig: OAuthProviderConfig(
            id: 'corp_gemini_oidc',
            displayName: 'Gemini SSO',
            clientId: 'cid_g',
            tokenUrl: 'https://auth.example.com/token',
          ),
        ),
        messages: [ChatMessage.user('Hi Gemini')],
        tools: const [],
      );

      expect(capturedOpenAiHeaders, hasLength(1));
      expect(
        capturedOpenAiHeaders[0]['authorization'],
        equals('Bearer oauth_openai_tok'),
      );

      expect(capturedGeminiHeaders, hasLength(1));
      expect(
        capturedGeminiHeaders[0]['authorization'],
        equals('Bearer oauth_gemini_tok'),
      );
      expect(capturedGeminiHeaders[0].containsKey('x-goog-api-key'), isFalse);
    });
  });
}
