import 'dart:async';
import 'dart:convert';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryStorageDelegate extends McpPlaygroundStorageDelegate {
  List<LlmConfig> profiles = [];
  String? selectedId;
  LlmConfig? singleConfig;

  @override
  Future<LlmConfig?> loadLlmConfig() async => singleConfig;

  @override
  Future<void> saveLlmConfig(LlmConfig config) async {
    singleConfig = config;
  }

  @override
  Future<({List<LlmConfig> configs, String? selectedId})?>
  loadLlmConfigs() async {
    return (configs: List<LlmConfig>.from(profiles), selectedId: selectedId);
  }

  @override
  Future<void> saveLlmConfigs(
    List<LlmConfig> configs, {
    String? selectedId,
  }) async {
    profiles = List<LlmConfig>.from(configs);
    this.selectedId = selectedId;
  }

  @override
  Future<List<McpServerConfig>> loadServers() async => const [];

  @override
  Future<void> saveServers(List<McpServerConfig> servers) async {}

  @override
  Future<List<SavedPlaygroundSetup>> loadSetups() async => const [];

  @override
  Future<void> saveSetups(List<SavedPlaygroundSetup> setups) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    FlutterAuthRegistry.reset();
    LLMService.httpClientFactory = null;
    LLMService.clearCache();
  });

  group('Todo #25: SsoLoginDialog states & Flutter SSO Settings UI', () {
    testWidgets(
      'SsoLoginDialog shows pending device code + URL, launches browser, uses SteppedThinkingSpinner, and transitions to complete',
      (tester) async {
        final store = InMemoryTokenStore();
        final pollGate = Completer<void>();
        Uri? launchedUri;

        final oauth = OAuthService(
          tokenStore: store,
          delay: (_) => pollGate.future,
          client: MockClient((req) async {
            if (req.url.path.endsWith('/device_authorize')) {
              return http.Response(
                jsonEncode({
                  'device_code': 'dev_abc',
                  'user_code': 'WXYZ-9876',
                  'verification_uri': 'https://claude.ai/activate',
                  'interval': 1,
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({
                'access_token': 'sso_tok_complete',
                'refresh_token': 'sso_rt_complete',
                'expires_in': 3600,
              }),
              200,
            );
          }),
        );

        StoredTokens? dialogResult;
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    dialogResult = await SsoLoginDialog.show(
                      context,
                      providerConfig: OAuthProviderConfig.anthropic,
                      oauthService: oauth,
                      onLaunchUrl: (uri) async {
                        launchedUri = uri;
                        return true;
                      },
                    );
                  },
                  child: const Text('Start SSO'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Start SSO'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Pending state UI checks
        expect(find.text('WXYZ-9876'), findsOneWidget);
        expect(find.text('https://claude.ai/activate'), findsOneWidget);
        expect(find.text('Copy Code'), findsOneWidget);
        expect(find.text('Open Browser'), findsOneWidget);
        expect(find.byType(SteppedThinkingSpinner), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        await tester.tap(find.text('Open Browser'));
        await tester.pump();
        expect(launchedUri.toString(), equals('https://claude.ai/activate'));

        // Complete polling
        pollGate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Signed in to Anthropic Claude'), findsOneWidget);
        expect(find.text('Done'), findsOneWidget);

        await tester.tap(find.text('Done'));
        await tester.pump();

        expect(dialogResult?.accessToken, equals('sso_tok_complete'));
        expect(
          (await store.load('anthropic'))?.accessToken,
          equals('sso_tok_complete'),
        );
      },
    );

    testWidgets(
      'SsoLoginDialog renders error state on access_denied and recovers on Retry',
      (tester) async {
        final store = InMemoryTokenStore();
        int tokenAttempt = 0;

        final oauth = OAuthService(
          tokenStore: store,
          delay: (_) async {},
          client: MockClient((req) async {
            if (req.url.path.endsWith('/device_authorize')) {
              return http.Response(
                jsonEncode({
                  'device_code': 'dev_retry',
                  'user_code': 'RETRY-123',
                  'verification_uri': 'https://claude.ai/activate',
                  'interval': 1,
                }),
                200,
              );
            }
            tokenAttempt++;
            if (tokenAttempt == 1) {
              return http.Response(
                jsonEncode({'error': 'access_denied'}),
                400,
              );
            }
            return http.Response(
              jsonEncode({
                'access_token': 'sso_tok_after_retry',
                'expires_in': 3600,
              }),
              200,
            );
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SsoLoginDialog(
                providerConfig: OAuthProviderConfig.anthropic,
                oauthService: oauth,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Close'), findsOneWidget);
        expect(find.textContaining('access_denied'), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Signed in to Anthropic Claude'), findsOneWidget);
        expect(find.text('Done'), findsOneWidget);
      },
    );

    testWidgets(
      'SsoLoginDialog falls back to device-code when oauthAuthorizationCode is requested on mobile/web',
      (tester) async {
        final store = InMemoryTokenStore();
        final pollGate = Completer<void>();

        const providerWithBoth = OAuthProviderConfig(
          id: 'dual_provider',
          displayName: 'Dual Provider',
          clientId: 'cid_dual',
          authorizeUrl: 'https://auth.example.com/authorize',
          deviceAuthUrl: 'https://auth.example.com/device',
          tokenUrl: 'https://auth.example.com/token',
        );

        final oauth = OAuthService(
          tokenStore: store,
          delay: (_) => pollGate.future,
          client: MockClient((req) async {
            if (req.url.path.endsWith('/device')) {
              return http.Response(
                jsonEncode({
                  'device_code': 'dev_mob',
                  'user_code': 'MOB-5555',
                  'verification_uri': 'https://auth.example.com/activate',
                  'interval': 1,
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({'access_token': 'mob_tok', 'expires_in': 3600}),
              200,
            );
          }),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SsoLoginDialog(
                providerConfig: providerWithBoth,
                authMethod: AuthMethod.oauthAuthorizationCode,
                oauthService: oauth,
                forceDesktopLoopbackSupport: false,
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Using device-code login on this platform.'), findsOneWidget);
        expect(find.text('MOB-5555'), findsOneWidget);

        pollGate.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Signed in to Dual Provider'), findsOneWidget);
      },
    );

    testWidgets(
      'LlmConfigForm hides SSO Login toggle for claude, gemini, and openai when no custom oauthConfig is provided',
      (tester) async {
        final modelCtrl = TextEditingController();
        final apiKeyCtrl = TextEditingController();
        final baseUrlCtrl = TextEditingController();

        for (final provider in [
          LlmProvider.claude,
          LlmProvider.gemini,
          LlmProvider.openai,
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: LlmConfigForm(
                    key: ValueKey(provider),
                    provider: provider,
                    onProviderChanged: (_) {},
                    modelCtrl: modelCtrl,
                    apiKeyCtrl: apiKeyCtrl,
                    baseUrlCtrl: baseUrlCtrl,
                    authMethod: AuthMethod.apiKey,
                    onAuthMethodChanged: (_) {},
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(
            find.text('SSO Login'),
            findsNothing,
            reason:
                '${provider.name} should not show SSO Login without explicit oauthConfig',
          );
          expect(find.text('API Key'), findsOneWidget);
        }
      },
    );

    testWidgets(
      'LlmConfigForm switches between API Key and SSO Login when explicit oauthConfig is provided',
      (tester) async {
        final corpOidc = OAuthProviderConfig.genericOidc(
          clientId: 'corp-client',
          issuer: 'https://sso.example.com',
        );
        final store = InMemoryTokenStore();
        await store.save(
          corpOidc.id,
          StoredTokens(
            accessToken: 'existing_tok',
            updatedAt: DateTime.now(),
          ),
        );
        final oauth = OAuthService(tokenStore: store);

        AuthMethod currentMethod = AuthMethod.apiKey;
        String? currentOAuthProviderId;
        final modelCtrl = TextEditingController(text: 'claude-sonnet-4-6');
        final apiKeyCtrl = TextEditingController(text: 'sk-static');
        final baseUrlCtrl = TextEditingController(
          text: 'https://proxy.example.com/anthropic',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => SingleChildScrollView(
                  child: LlmConfigForm(
                    provider: LlmProvider.claude,
                    onProviderChanged: (_) {},
                    modelCtrl: modelCtrl,
                    apiKeyCtrl: apiKeyCtrl,
                    baseUrlCtrl: baseUrlCtrl,
                    authMethod: currentMethod,
                    onAuthMethodChanged: (m) =>
                        setState(() => currentMethod = m),
                    oauthProviderId: currentOAuthProviderId,
                    onOAuthProviderIdChanged: (id) =>
                        setState(() => currentOAuthProviderId = id),
                    oauthConfig: corpOidc,
                    oauthService: oauth,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Authentication'), findsOneWidget);
        expect(find.text('API Key'), findsNWidgets(2)); // Chip + TextField label
        expect(find.text('SSO Login'), findsOneWidget);

        await tester.tap(find.text('SSO Login'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(currentMethod, equals(AuthMethod.oauthDeviceCode));
        expect(currentOAuthProviderId, equals('oidc'));
        expect(find.text('Signed in (Generic OIDC)'), findsOneWidget);
        expect(find.text('Re-authenticate'), findsOneWidget);
        expect(find.text('Sign Out'), findsOneWidget);

        await tester.tap(find.text('Sign Out'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Not signed in (Generic OIDC)'), findsOneWidget);
        expect(find.text('Sign in with SSO'), findsOneWidget);
      },
    );

    testWidgets(
      'LlmProfilesTab saves SSO profile with badge and FlutterAuthRegistry wires LLMService.oauthService',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final corpOidc = OAuthProviderConfig.genericOidc(
          clientId: 'corp-client',
          issuer: 'https://sso.example.com',
        );
        final storage = _InMemoryStorageDelegate();
        final store = InMemoryTokenStore();
        final oauth = OAuthService(tokenStore: store);

        final controller = PlaygroundController(
          storageDelegate: storage,
          tokenStore: store,
          oauthService: oauth,
        );
        expect(LLMService.oauthService, same(oauth));
        expect(controller.oauthService, same(oauth));

        await controller.saveProfile(
          LlmConfig(
            id: 'corp-1',
            name: 'Corp Gateway',
            provider: LlmProvider.openaiCompatible,
            model: 'gpt-5',
            apiKey: '',
            baseUrl: 'https://llm.corp.example.com/v1',
            oauthProviderId: corpOidc.id,
            oauthConfig: corpOidc,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LlmProfilesTab(controller: controller),
            ),
          ),
        );
        await tester.pump();

        // Edit the profile carrying explicit oauthConfig
        await tester.tap(find.byTooltip('Edit Profile'));
        await tester.pump();

        // Select SSO Login
        await tester.tap(find.text('SSO Login'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Save Profile
        await tester.scrollUntilVisible(
          find.text('Save Profile'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        await tester.tap(find.text('Save Profile'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(storage.profiles, hasLength(1));
        expect(
          storage.profiles.first.authMethod,
          equals(AuthMethod.oauthDeviceCode),
        );
        expect(storage.profiles.first.oauthProviderId, equals('oidc'));
        expect(storage.profiles.first.oauthConfig?.id, equals('oidc'));
        expect(find.text('SSO'), findsOneWidget);
      },
    );
  });
}
