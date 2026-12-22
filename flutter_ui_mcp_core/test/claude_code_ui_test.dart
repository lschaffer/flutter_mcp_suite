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
  final List<({String id, bool approved, bool always, Map<String, dynamic>? updatedInput})>
      permissionReplies = [];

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
    permissionReplies.add((
      id: requestId,
      approved: approved,
      always: always,
      updatedInput: updatedInput,
    ));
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
          (id: 'req_99', approved: true, always: false, updatedInput: null),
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

    testWidgets(
      'ClaudeCodeConfigPanel offers npm install confirmation dialog when CLI is missing and re-probes on success',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final missingSvc = _FakeMissingClaudeCodeService();
        final ctrl = PlaygroundController(
          storageDelegate: _InMemoryStorageDelegate(),
          initialLlmConfig: const LlmConfig(
            provider: LlmProvider.claudeCode,
            model: 'default',
            apiKey: '',
          ),
          claudeCodeService: missingSvc,
        );
        addTearDown(() async {
          ctrl.dispose();
          await missingSvc.dispose();
        });

        final modelCtrl = TextEditingController();
        final effortCtrl = TextEditingController();
        final cliPathCtrl = TextEditingController();
        final dirsCtrl = TextEditingController();
        var installCalled = false;
        String? capturedNpmPath;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ClaudeCodeConfigPanel(
                  modelCtrl: modelCtrl,
                  reasoningEffortCtrl: effortCtrl,
                  claudeCliPathCtrl: cliPathCtrl,
                  claudeAdditionalDirsCtrl: dirsCtrl,
                  controller: ctrl,
                  findNpmCliPathOverride: () => r'C:\Program Files\nodejs\npm.cmd',
                  installRunnerOverride: ({npmPath, onOutput}) async {
                    installCalled = true;
                    capturedNpmPath = npmPath;
                    onOutput?.call('added 1 package in 1s');
                    return (
                      success: true,
                      exitCode: 0,
                      output: 'added 1 package in 1s',
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('CLI not found'), findsOneWidget);
        expect(find.text('Install Claude CLI'), findsOneWidget);
        final probesBeforeInstall = missingSvc.probeCount;

        await tester.tap(find.text('Install Claude CLI'));
        await tester.pumpAndSettle();

        expect(find.text('Claude Code CLI Not Found'), findsOneWidget);
        expect(
          find.text('npm install -g @anthropic-ai/claude-code'),
          findsOneWidget,
        );
        expect(find.text('Install with npm'), findsOneWidget);

        await tester.tap(find.text('Install with npm'));
        await tester.pumpAndSettle();

        expect(installCalled, isTrue);
        expect(capturedNpmPath, r'C:\Program Files\nodejs\npm.cmd');
        expect(find.text('added 1 package in 1s'), findsOneWidget);

        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();

        expect(missingSvc.probeCount, greaterThan(probesBeforeInstall));
      },
    );

    testWidgets(
      'showClaudeCliInstallDialog shows manual install instructions when npm is missing',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showClaudeCliInstallDialog(
                    context,
                    findNpmCliPathOverride: () => null,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Claude Code CLI Not Found'), findsOneWidget);
        expect(find.text('irm https://claude.ai/install.ps1 | iex'), findsOneWidget);
        expect(find.textContaining('Node.js'), findsOneWidget);
        expect(find.text('Install with npm'), findsNothing);

        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      },
    );

    test(
      'PlaygroundController routes Claude Code AskUserQuestion to onAskUserQuestion callback and returns updatedInput.answers',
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

        const questionText =
            'Task 5.3 says the grep for metal/macos/apple must find nothing. How far should 5.3 go?';
        const input = <String, dynamic>{
          'questions': [
            {
              'question': questionText,
              'header': 'macOS scope',
              'multiSelect': false,
              'options': [
                {
                  'label': 'Keep macOS target (Recommended)',
                  'description': 'Keep cfg-gated macOS/Apple Silicon code.',
                },
                {
                  'label': 'Full removal',
                  'description': 'Delete Apple Silicon table and macOS branches.',
                },
              ],
            },
          ],
        };

        List<Map<String, dynamic>>? receivedQuestions;
        ctrl.onAskUserQuestion = (questions) async {
          receivedQuestions = questions;
          return const {questionText: 'Keep macOS target (Recommended)'};
        };

        final sendFuture = ctrl.sendMessage('Continue task 5.3');
        await Future<void>.delayed(const Duration(milliseconds: 20));

        fakeSvc.emit(
          const ClaudePermissionRequestEvent(
            requestId: 'req_ask_1',
            toolName: 'AskUserQuestion',
            input: input,
            riskLevel: ToolRiskLevel.read,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(receivedQuestions, isNotNull);
        expect(receivedQuestions!.single['header'], 'macOS scope');
        expect(fakeSvc.permissionReplies.length, 1);
        final reply = fakeSvc.permissionReplies.single;
        expect(reply.id, 'req_ask_1');
        expect(reply.approved, isTrue);
        expect(reply.always, isFalse);
        expect(reply.updatedInput?['answers'], {
          questionText: 'Keep macOS target (Recommended)',
        });

        fakeSvc.emit(const ClaudeDoneEvent(sessionId: 'fake-sess-1'));
        await sendFuture;
      },
    );

    testWidgets(
      'PendingToolApprovalCard renders inline AskUserQuestion card and supports option selection, custom answer, and dismiss',
      (tester) async {
        const questionText =
            'Task 5.3 says the grep for metal/macos/apple must find nothing. How far should 5.3 go?';
        const input = <String, dynamic>{
          'questions': [
            {
              'question': questionText,
              'header': 'macOS scope',
              'multiSelect': false,
              'options': [
                {
                  'label': 'Keep macOS target (Recommended)',
                  'description': 'Keep cfg-gated macOS/Apple Silicon code.',
                },
                {
                  'label': 'Full removal',
                  'description': 'Delete Apple Silicon table and macOS branches.',
                },
              ],
            },
          ],
        };

        // 1. Option selection + submit
        final completer1 = Completer<Map<String, String>?>();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PendingToolApprovalCard(
                  key: const ValueKey('ask_card_1'),
                  approval: PendingToolApproval(
                    id: 'ask_ui_1',
                    toolName: 'AskUserQuestion',
                    arguments: input,
                    riskLevel: ToolRiskLevel.read,
                    completer: Completer<ToolApprovalDecision>(),
                    answersCompleter: completer1,
                  ),
                  onDecision: (_) {},
                ),
              ),
            ),
          ),
        );
        expect(find.text('Claude Code Question'), findsOneWidget);
        expect(find.text('macOS scope'), findsOneWidget);
        expect(find.text('Keep macOS target (Recommended)'), findsOneWidget);
        expect(find.text('Full removal'), findsOneWidget);

        await tester.tap(find.text('Full removal'));
        await tester.pump();
        await tester.tap(find.text('Submit Answer'));
        await tester.pump();
        expect(await completer1.future, {questionText: 'Full removal'});

        // 2. Custom answer overrides selected option
        final completer2 = Completer<Map<String, String>?>();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PendingToolApprovalCard(
                  key: const ValueKey('ask_card_2'),
                  approval: PendingToolApproval(
                    id: 'ask_ui_2',
                    toolName: 'AskUserQuestion',
                    arguments: input,
                    riskLevel: ToolRiskLevel.read,
                    completer: Completer<ToolApprovalDecision>(),
                    answersCompleter: completer2,
                  ),
                  onDecision: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.enterText(
          find.byType(TextField),
          'Keep macOS but update tasks.md',
        );
        await tester.tap(find.text('Submit Answer'));
        await tester.pump();
        expect(await completer2.future, {
          questionText: 'Keep macOS but update tasks.md',
        });

        // 3. Dismiss completes with null
        final completer3 = Completer<Map<String, String>?>();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PendingToolApprovalCard(
                  key: const ValueKey('ask_card_3'),
                  approval: PendingToolApproval(
                    id: 'ask_ui_3',
                    toolName: 'AskUserQuestion',
                    arguments: input,
                    riskLevel: ToolRiskLevel.read,
                    completer: Completer<ToolApprovalDecision>(),
                    answersCompleter: completer3,
                  ),
                  onDecision: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Dismiss'));
        await tester.pump();
        expect(await completer3.future, isNull);
      },
    );
  });

  group('Todo #35: Intermediate narration splitting, compact ChatBubble & bg auto-continue', () {
    test('multi-tool Claude turn splits intermediate narration above each tool call without re-displaying it', () async {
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

      final turn = ctrl.sendMessage('Run multi-step refactor');
      await Future<void>.delayed(const Duration(milliseconds: 20));

      fakeSvc.emit(const ClaudeChunkEvent('Checking phase 1 files.'));
      fakeSvc.emit(
        const ClaudeToolUseEvent(
          toolId: 't1',
          toolName: 'Read',
          input: {'path': 'a.dart'},
        ),
      );
      fakeSvc.emit(
        const ClaudeToolResultEvent(
          toolId: 't1',
          toolName: 'Read',
          isError: false,
          output: 'file a',
        ),
      );
      fakeSvc.emit(const ClaudeChunkEvent('Now checking phase 2 files.'));
      fakeSvc.emit(
        const ClaudeToolUseEvent(
          toolId: 't2',
          toolName: 'Read',
          input: {'path': 'b.dart'},
        ),
      );
      fakeSvc.emit(
        const ClaudeToolResultEvent(
          toolId: 't2',
          toolName: 'Read',
          isError: false,
          output: 'file b',
        ),
      );
      fakeSvc.emit(const ClaudeChunkEvent('All done — here is the final summary.'));
      fakeSvc.emit(const ClaudeDoneEvent(sessionId: 'fake-sess-1'));
      await turn;

      final assistantMsgs = ctrl.messages
          .where(
            (m) => m.role == ChatRole.assistant && m.type == MessageType.text,
          )
          .toList();
      expect(assistantMsgs.length, 3);
      expect(assistantMsgs[0].content, 'Checking phase 1 files.');
      expect(assistantMsgs[0].isIntermediate, isTrue);
      expect(assistantMsgs[1].content, 'Now checking phase 2 files.');
      expect(assistantMsgs[1].isIntermediate, isTrue);
      expect(
        assistantMsgs[2].content,
        'All done — here is the final summary.',
      );
      expect(assistantMsgs[2].isIntermediate, isFalse);

      // Verify ordering: note1 < t1 < note2 < t2 < final
      final idxNote1 = ctrl.messages.indexOf(assistantMsgs[0]);
      final idxT1 = ctrl.messages.indexWhere((m) => m.id == 't1');
      final idxNote2 = ctrl.messages.indexOf(assistantMsgs[1]);
      final idxT2 = ctrl.messages.indexWhere((m) => m.id == 't2');
      final idxFinal = ctrl.messages.indexOf(assistantMsgs[2]);
      expect(idxNote1 < idxT1, isTrue);
      expect(idxT1 < idxNote2, isTrue);
      expect(idxNote2 < idxT2, isTrue);
      expect(idxT2 < idxFinal, isTrue);
    });

    testWidgets(
      'ChatBubble renders isIntermediate message as compact 3-line Step note card with expand and zoom_in magnifier',
      (tester) async {
        final msg = ChatMessage.assistant(
          'Line 1 narration\nLine 2 narration\nLine 3 narration\nLine 4 hidden when collapsed',
          isIntermediate: true,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChatBubble(message: msg),
            ),
          ),
        );

        expect(find.text('Step note'), findsOneWidget);
        expect(find.byIcon(Icons.zoom_in), findsOneWidget);
        final collapsedText = tester.widget<Text>(find.textContaining('Line 1'));
        expect(collapsedText.maxLines, 3);
        expect(collapsedText.overflow, TextOverflow.ellipsis);

        // Expand inline
        await tester.tap(find.byTooltip('Expand'));
        await tester.pump();
        expect(find.byType(SelectableText), findsOneWidget);

        // Open full-screen dialog via zoom_in magnifier
        await tester.tap(find.byIcon(Icons.zoom_in));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
      },
    );

    test('PlaygroundController tracks background tasks and attaches to idle auto-continuation', () async {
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

      final firstTurn = ctrl.sendMessage('Run background test');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      const bgTask = ClaudeBackgroundTaskInfo(
        taskId: 'bg_1',
        description: 'cargo test',
        startedAtMs: 1,
        updatedAtMs: 1,
      );
      fakeSvc.emit(
        const ClaudeBackgroundTaskStartedEvent(
          task: bgTask,
          activeTasks: [bgTask],
        ),
      );
      fakeSvc.emit(const ClaudeChunkEvent('Waiting for background test.'));
      fakeSvc.emit(const ClaudeDoneEvent(sessionId: 'fake-sess-1'));
      await firstTurn;

      expect(ctrl.claudeBackgroundTasks.length, 1);
      expect(ctrl.isGenerating, isFalse);

      fakeSvc.emit(
        const ClaudeBackgroundTaskDoneEvent(
          taskId: 'bg_1',
          description: 'cargo test',
          status: 'completed',
          summary: 'ok',
          remainingCount: 0,
          activeTasks: [],
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(ctrl.claudeBackgroundTasks, isEmpty);

      // Simulate ClaudeCodeService idle auto-continuation waking up
      fakeSvc.emit(const ClaudeStartEvent());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ctrl.isGenerating, isTrue);

      fakeSvc.emit(const ClaudeChunkEvent('Tests passed — rebuilding now.'));
      fakeSvc.emit(const ClaudeDoneEvent(sessionId: 'fake-sess-1'));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(ctrl.isGenerating, isFalse);
      expect(
        ctrl.messages.any(
          (m) => m.content == 'Tests passed — rebuilding now.',
        ),
        isTrue,
      );
    });
  });
}

class _FakeMissingClaudeCodeService extends ClaudeCodeService {
  int probeCount = 0;

  @override
  Future<ClaudeCodeDetectedInfo> probeCli({
    String? customPath,
    String? workspaceDir,
  }) async {
    probeCount++;
    return const ClaudeCodeDetectedInfo(available: false);
  }
}
