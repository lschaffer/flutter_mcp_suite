import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryStorageDelegate extends McpPlaygroundStorageDelegate {
  @override
  Future<LlmConfig?> loadLlmConfig() async => null;

  @override
  Future<void> saveLlmConfig(LlmConfig config) async {}

  @override
  Future<({List<LlmConfig> configs, String? selectedId})?>
      loadLlmConfigs() async => null;

  @override
  Future<void> saveLlmConfigs(
    List<LlmConfig> configs, {
    String? selectedId,
  }) async {}

  @override
  Future<List<McpServerConfig>> loadServers() async => const [];

  @override
  Future<void> saveServers(List<McpServerConfig> servers) async {}

  @override
  Future<List<SavedPlaygroundSetup>> loadSetups() async => const [];

  @override
  Future<void> saveSetups(List<SavedPlaygroundSetup> setups) async {}
}

class _FakeClaudeCodeService extends ClaudeCodeService {
  final StreamController<ClaudeCodeEvent> _ctrl =
      StreamController<ClaudeCodeEvent>.broadcast();
  bool _running = false;
  final List<String> sentPrompts = [];
  final List<({String id, bool approved, bool always})> permissionReplies = [];

  @override
  Stream<ClaudeCodeEvent> get events => _ctrl.stream;

  @override
  bool get isRunning => _running;

  @override
  Future<ClaudeCodeDetectedInfo> probeCli({
    String? customPath,
    String? workspaceDir,
  }) async {
    const liveModels = [
      ClaudeModelOption(
        name: 'default',
        model: 'claude-opus-5-5',
        resolvedModel: 'claude-opus-5-5',
        displayName: 'Default (recommended)',
        description: 'Opus 5.5 · Best for everyday, complex tasks',
        isDefault: true,
        supportsEffort: true,
        supportedEffortLevels: ['low', 'medium', 'high', 'xhigh', 'max'],
      ),
      ClaudeModelOption(
        name: 'sonnet',
        model: 'claude-sonnet-5',
        resolvedModel: 'claude-sonnet-5',
        displayName: 'Sonnet',
        description: 'Sonnet 5 · Efficient for routine tasks',
        supportsEffort: true,
        supportedEffortLevels: ['low', 'medium', 'high', 'xhigh', 'max'],
      ),
      ClaudeModelOption(
        name: 'haiku',
        model: 'claude-haiku-4-5-20251001',
        resolvedModel: 'claude-haiku-4-5-20251001',
        displayName: 'Haiku',
        description: 'Haiku 4.5 · Fastest for quick answers',
        supportsEffort: false,
        supportedEffortLevels: [],
      ),
    ];
    state.models = List<ClaudeModelOption>.from(liveModels);
    emit(const ClaudeModelsEvent(liveModels));
    return const ClaudeCodeDetectedInfo(
      available: true,
      path: r'C:\fake\claude.exe',
      version: '2.1.281',
      loggedIn: true,
    );
  }

  void emit(ClaudeCodeEvent event) => _ctrl.add(event);

  @override
  Future<void> start({
    required String workspaceDir,
    String mode = 'code',
    List<McpServerConfig> mcpServers = const [],
  }) async {
    _running = true;
    emit(
      const ClaudeReadyEvent(
        model: 'claude-opus-5-5',
        toolsCount: 38,
        sessionId: 'fake-sess-1',
      ),
    );
  }

  @override
  void sendPrompt(
    String text, {
    List<({String mimeType, String base64Data})> images = const [],
    List<String> contextFiles = const [],
  }) {
    sentPrompts.add(text);
  }

  @override
  void respondPermission(
    String requestId, {
    required bool approved,
    bool always = false,
    Map<String, dynamic>? updatedInput,
  }) {
    permissionReplies.add((id: requestId, approved: approved, always: always));
  }

  @override
  void cancel() {}

  @override
  Future<void> dispose() async {
    await _ctrl.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Todo #30: Claude Code CLI provider UI & controller routing', () {
    testWidgets(
      'LlmConfigForm shows Claude Code only on desktop platforms and hides incompatible fields',
      (tester) async {
        final modelCtrl = TextEditingController();
        final apiKeyCtrl = TextEditingController();
        final baseUrlCtrl = TextEditingController();

        // Mobile (Android) -> hidden
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LlmConfigForm(
                  provider: LlmProvider.none,
                  onProviderChanged: (_) {},
                  modelCtrl: modelCtrl,
                  apiKeyCtrl: apiKeyCtrl,
                  baseUrlCtrl: baseUrlCtrl,
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>));
        await tester.pumpAndSettle();
        expect(find.text(LlmProvider.claudeCode.displayName), findsNothing);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // Desktop (Windows) -> shown + renders dedicated ClaudeCodeConfigPanel
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LlmConfigForm(
                  key: const ValueKey('desktop_claude_form'),
                  provider: LlmProvider.claudeCode,
                  onProviderChanged: (_) {},
                  modelCtrl: modelCtrl,
                  apiKeyCtrl: apiKeyCtrl,
                  baseUrlCtrl: baseUrlCtrl,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Claude Code CLI Settings'), findsOneWidget);
        expect(
          find.text('Permission Rules (.claude/settings.local.json)'),
          findsOneWidget,
        );
        expect(find.text('API Key'), findsNothing);
        expect(find.text('Base Endpoint URL (optional)'), findsNothing);
      },
    );

    testWidgets(
      'ClaudeCodeConfigPanel hides effort selector for Haiku and persists .claude/settings.local.json rules',
      (tester) async {
        final tempDir = Directory.systemTemp.createTempSync('cc_rules_test_');
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });

        final settingsFile = File(
          p.join(tempDir.path, '.claude', 'settings.local.json'),
        );
        settingsFile.parent.createSync(recursive: true);
        settingsFile.writeAsStringSync(
          jsonEncode({
            'customKey': 'keep-me',
            'permissions': {
              'allow': ['Read(//c/projects/**)'],
            },
          }),
        );

        SharedPreferences.setMockInitialValues({});
        final fakeSvc = _FakeClaudeCodeService();
        final controller = PlaygroundController(
          storageDelegate: _InMemoryStorageDelegate(),
          initialLlmConfig: const LlmConfig(
            provider: LlmProvider.claudeCode,
            model: 'haiku',
            apiKey: '',
          ),
          claudeCodeService: fakeSvc,
        );
        addTearDown(() async {
          controller.dispose();
          await fakeSvc.dispose();
        });
        controller.workspaceDirectory = tempDir.path;

        final modelCtrl = TextEditingController(text: 'haiku');
        final effortCtrl = TextEditingController();
        final cliPathCtrl = TextEditingController();
        final addDirsCtrl = TextEditingController();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ClaudeCodeConfigPanel(
                  modelCtrl: modelCtrl,
                  reasoningEffortCtrl: effortCtrl,
                  claudeCliPathCtrl: cliPathCtrl,
                  claudeAdditionalDirsCtrl: addDirsCtrl,
                  controller: controller,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        // Auto-probed live model versions are displayed
        expect(find.text('Haiku (claude-haiku-4-5-20251001)'), findsOneWidget);
        expect(
          controller.formatClaudeModelLabel('default'),
          'Default (recommended) (claude-opus-5-5)',
        );
        expect(find.text('v2.1.281'), findsOneWidget);
        expect(find.text('Logged in'), findsOneWidget);

        // Haiku does not support reasoning effort
        expect(
          find.text('Reasoning Effort: Not supported by this model'),
          findsOneWidget,
        );
        expect(find.text('Read(//c/projects/**)'), findsOneWidget);

        // Add new rule and verify persisted JSON preserves customKey
        await tester.enterText(
          find.byType(TextField).last,
          'Bash(dart test:*)',
        );
        await tester.ensureVisible(find.text('+ Add'));
        await tester.pump();
        await tester.tap(find.text('+ Add'));
        await tester.pump();

        expect(find.text('Bash(dart test:*)'), findsOneWidget);
        final saved =
            jsonDecode(settingsFile.readAsStringSync()) as Map<String, dynamic>;
        expect(saved['customKey'], 'keep-me');
        expect(
          (saved['permissions'] as Map)['allow'],
          containsAll(['Read(//c/projects/**)', 'Bash(dart test:*)']),
        );

        // Remove rule
        await tester.ensureVisible(find.byTooltip('Remove rule').last);
        await tester.pump();
        await tester.tap(find.byTooltip('Remove rule').last);
        await tester.pump();
        expect(find.text('Bash(dart test:*)'), findsNothing);
      },
    );

    testWidgets(
      'AgentInspector renders Claude Usage Limits (5h & 7d) and hides API pricing in claudeCode mode',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final fakeSvc = _FakeClaudeCodeService();
        final ctrl = PlaygroundController(
          storageDelegate: _InMemoryStorageDelegate(),
          initialLlmConfig: const LlmConfig(
            provider: LlmProvider.claudeCode,
            model: 'opus',
            apiKey: '',
          ),
          claudeCodeService: fakeSvc,
        );
        addTearDown(() async {
          ctrl.dispose();
          await fakeSvc.dispose();
        });

        await ctrl.probeClaudeCode();
        fakeSvc.emit(
          const ClaudeReadyEvent(
            model: 'claude-opus-5-5',
            toolsCount: 38,
            sessionId: 's1',
          ),
        );
        fakeSvc.emit(
          const ClaudeRateLimitEvent(
            ClaudeRateLimitInfo(
              status: 'allowed',
              fiveHour: ClaudeRateLimitWindow(
                utilization: 0.12,
                resetsAt: 1766170000,
              ),
              sevenDay: ClaudeRateLimitWindow(
                utilization: 0.04,
                resetsAt: 1766500000,
              ),
              updatedAtMs: 1000,
            ),
          ),
        );
        fakeSvc.emit(
          const ClaudeUsageEvent(
            promptTokens: 500,
            completionTokens: 200,
            totalTokens: 700,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 700,
                child: AgentInspector(controller: ctrl),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Claude Usage Limits (Pro / Max)'), findsOneWidget);
        expect(find.text('5-Hour Session Window'), findsOneWidget);
        expect(find.text('12%'), findsOneWidget);
        expect(find.text('Weekly Limit (7 Days)'), findsOneWidget);
        expect(find.text('4%'), findsOneWidget);
        expect(find.text('700 tok'), findsOneWidget);
        expect(find.text('38 tools'), findsOneWidget);
        expect(find.textContaining('Price/1M'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    test(
      'PlaygroundController routes sendMessage, streaming, permissions, and usage through ClaudeCodeService',
      () async {
        SharedPreferences.setMockInitialValues({});
        final fakeSvc = _FakeClaudeCodeService();
        final ctrl = PlaygroundController(
          storageDelegate: _InMemoryStorageDelegate(),
          initialLlmConfig: const LlmConfig(
            provider: LlmProvider.claudeCode,
            model: 'opus',
            apiKey: '',
          ),
          claudeCodeService: fakeSvc,
        );
        addTearDown(() async {
          ctrl.dispose();
          await fakeSvc.dispose();
        });

        final sendFuture = ctrl.sendMessage('Inspect project');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(fakeSvc.sentPrompts, ['Inspect project']);

        fakeSvc.emit(const ClaudeChunkEvent('Analyzing '));
        fakeSvc.emit(
          const ClaudePermissionRequestEvent(
            requestId: 'req_99',
            toolName: 'Bash',
            input: {'command': 'git status'},
            riskLevel: ToolRiskLevel.execute,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(ctrl.pendingToolApproval?.toolName, 'Bash');
        ctrl.respondToToolApproval(ToolApprovalDecision.accept);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(fakeSvc.permissionReplies, [
          (id: 'req_99', approved: true, always: false),
        ]);

        fakeSvc.emit(const ClaudeChunkEvent('done.'));
        fakeSvc.emit(
          const ClaudeUsageEvent(
            promptTokens: 100,
            completionTokens: 25,
            totalTokens: 125,
            estimatedCostUsd: 0.005,
          ),
        );
        fakeSvc.emit(const ClaudeDoneEvent(sessionId: 'fake-sess-1'));
        await sendFuture;

        expect(ctrl.claudeTotalTokens, 125);
        expect(ctrl.claudeEstimatedCostUsd, closeTo(0.005, 0.0001));
        expect(
          ctrl.messages.any(
            (m) =>
                m.role == ChatRole.assistant && m.content == 'Analyzing done.',
          ),
          isTrue,
        );
      },
    );
  });
}
