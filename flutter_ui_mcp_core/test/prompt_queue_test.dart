import 'dart:async';
import 'dart:convert';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage extends McpPlaygroundStorageDelegate {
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

class _SteerableClaudeService extends ClaudeCodeService {
  final StreamController<ClaudeCodeEvent> _ctrl =
      StreamController<ClaudeCodeEvent>.broadcast();
  bool _running = false;
  final List<String> sentPrompts = [];
  final List<String> steeredPrompts = [];

  @override
  Stream<ClaudeCodeEvent> get events => _ctrl.stream;

  @override
  bool get isRunning => _running;

  void emit(ClaudeCodeEvent ev) => _ctrl.add(ev);

  @override
  Future<void> start({
    required String workspaceDir,
    String mode = 'code',
    List<McpServerConfig> mcpServers = const [],
  }) async {
    _running = true;
    emit(const ClaudeReadyEvent(model: 'opus', toolsCount: 10));
  }

  @override
  void sendPrompt(
    String text, {
    List<({String mimeType, String base64Data})> images = const [],
    List<String> contextFiles = const [],
  }) {
    state.isTurnActive = true;
    sentPrompts.add(text);
  }

  @override
  bool steerPrompt(
    String text, {
    List<({String mimeType, String base64Data})> images = const [],
    List<String> contextFiles = const [],
  }) {
    if (!_running || !state.isTurnActive) return false;
    steeredPrompts.add(text);
    return true;
  }

  @override
  void cancel() {
    state.isTurnActive = false;
  }

  @override
  Future<void> dispose() async {
    await _ctrl.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Todo #34: Prompt Queue & Mid-Turn Steering', () {
    test('enqueue, reorder up/down, remove, and clear queue operations', () async {
      SharedPreferences.setMockInitialValues({});
      final ctrl = PlaygroundController(storageDelegate: _MemStorage());
      addTearDown(ctrl.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final a = ctrl.enqueuePrompt('First');
      final b = ctrl.enqueuePrompt('Second');
      final c = ctrl.enqueuePrompt('Third');
      expect(ctrl.promptQueue.map((q) => q.text).toList(), [
        'First',
        'Second',
        'Third',
      ]);

      ctrl.moveQueuedPromptUp(a.id); // no-op at top
      expect(ctrl.promptQueue.map((q) => q.text).toList(), [
        'First',
        'Second',
        'Third',
      ]);

      ctrl.moveQueuedPromptUp(c.id);
      expect(ctrl.promptQueue.map((q) => q.text).toList(), [
        'First',
        'Third',
        'Second',
      ]);

      ctrl.moveQueuedPromptDown(a.id);
      expect(ctrl.promptQueue.map((q) => q.text).toList(), [
        'Third',
        'First',
        'Second',
      ]);

      ctrl.moveQueuedPromptDown(b.id); // no-op at bottom
      expect(ctrl.promptQueue.map((q) => q.text).toList(), [
        'Third',
        'First',
        'Second',
      ]);

      ctrl.removeQueuedPrompt(a.id);
      expect(ctrl.promptQueue.map((q) => q.text).toList(), ['Third', 'Second']);

      ctrl.clearPromptQueue();
      expect(ctrl.promptQueue, isEmpty);
    });

    test('sendMessage queues while generating and auto-drains after normal completion', () async {
      SharedPreferences.setMockInitialValues({});
      final fakeSvc = _SteerableClaudeService();
      final ctrl = PlaygroundController(
        storageDelegate: _MemStorage(),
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

      final firstTurn = ctrl.sendMessage('Turn 1');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ctrl.isGenerating, isTrue);

      await ctrl.sendMessage('Turn 2');
      await ctrl.sendMessage('Turn 3');
      expect(ctrl.promptQueue.map((q) => q.text).toList(), [
        'Turn 2',
        'Turn 3',
      ]);

      fakeSvc.emit(const ClaudeChunkEvent('Reply 1'));
      fakeSvc.emit(const ClaudeDoneEvent(sessionId: 's1'));
      await firstTurn;
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(fakeSvc.sentPrompts, ['Turn 1', 'Turn 2']);
      expect(ctrl.promptQueue.map((q) => q.text).toList(), ['Turn 3']);

      fakeSvc.emit(const ClaudeChunkEvent('Reply 2'));
      fakeSvc.emit(const ClaudeDoneEvent(sessionId: 's1'));
      await Future<void>.delayed(const Duration(milliseconds: 40));

      expect(fakeSvc.sentPrompts, ['Turn 1', 'Turn 2', 'Turn 3']);
      expect(ctrl.promptQueue, isEmpty);

      fakeSvc.emit(const ClaudeChunkEvent('Reply 3'));
      fakeSvc.emit(const ClaudeDoneEvent(sessionId: 's1'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    test('cancelGeneration preserves queued items', () async {
      SharedPreferences.setMockInitialValues({});
      final fakeSvc = _SteerableClaudeService();
      final ctrl = PlaygroundController(
        storageDelegate: _MemStorage(),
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

      final firstTurn = ctrl.sendMessage('Long turn');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await ctrl.sendMessage('Keep me queued');
      expect(ctrl.promptQueue.length, 1);

      ctrl.cancelGeneration();
      await firstTurn;
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(fakeSvc.sentPrompts, ['Long turn']);
      expect(ctrl.promptQueue.map((q) => q.text).toList(), ['Keep me queued']);
    });

    test('sendQueuedPromptNow steers active Claude Code turn via steerPrompt', () async {
      SharedPreferences.setMockInitialValues({});
      final fakeSvc = _SteerableClaudeService();
      final ctrl = PlaygroundController(
        storageDelegate: _MemStorage(),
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

      final turn = ctrl.sendMessage('Initial task');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final q = ctrl.enqueuePrompt('Switch to Windows fix');

      await ctrl.sendQueuedPromptNow(q.id);
      expect(ctrl.promptQueue, isEmpty);
      expect(fakeSvc.steeredPrompts, ['Switch to Windows fix']);
      expect(
        ctrl.messages.any(
          (m) =>
              m.role == ChatRole.user && m.content == 'Switch to Windows fix',
        ),
        isTrue,
      );

      fakeSvc.emit(const ClaudeDoneEvent(sessionId: 's1'));
      await turn;
    });

    test('sendQueuedPromptNow steers active standard LLM loop immediately', () async {
      SharedPreferences.setMockInitialValues({});
      final prevFactory = LLMService.httpClientFactory;
      final bodies = <Map<String, dynamic>>[];
      int call = 0;

      LLMService.httpClientFactory = () => MockClient((req) async {
            bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
            call++;
            if (call == 1) {
              // Simulate a slow turn so we can steer mid-flight before reply finishes
              await Future<void>.delayed(const Duration(milliseconds: 80));
            }
            final content = call == 1
                ? 'First draft'
                : 'Final steered response';
            return http.Response(
              jsonEncode({
                'id': 'c$call',
                'object': 'chat.completion',
                'choices': [
                  {
                    'index': 0,
                    'message': {'role': 'assistant', 'content': content},
                    'finish_reason': 'stop',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          });
      addTearDown(() => LLMService.httpClientFactory = prevFactory);

      final ctrl = PlaygroundController(
        storageDelegate: _MemStorage(),
        initialLlmConfig: const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          baseUrl: 'http://127.0.0.1:9999/v1',
          model: 'test-model',
          apiKey: 'local',
          useStreaming: false,
        ),
      );
      addTearDown(ctrl.dispose);

      final turnFuture = ctrl.sendMessage('Initial question');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final q = ctrl.enqueuePrompt('Keep it short');
      await ctrl.sendQueuedPromptNow(q.id);
      await turnFuture;

      expect(call, 2);
      final secondMsgs = bodies[1]['messages'] as List;
      expect(
        secondMsgs.any(
          (m) => m is Map && m['role'] == 'user' && m['content'] == 'Keep it short',
        ),
        isTrue,
      );
      expect(
        ctrl.messages.any((m) => m.content == 'Final steered response'),
        isTrue,
      );
    });

    testWidgets(
      'PromptQueuePanel and McpChatInputBar remain active while generating with queue controls',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final ctrl = PlaygroundController(storageDelegate: _MemStorage());
        addTearDown(ctrl.dispose);

        ctrl.enqueuePrompt('Prompt A');
        ctrl.enqueuePrompt('Prompt B');

        final inputCtrl = TextEditingController();
        addTearDown(inputCtrl.dispose);
        var sentCount = 0;
        var cancelCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  McpChatInputBar(
                    controller: inputCtrl,
                    isGenerating: true,
                    playgroundController: ctrl,
                    onSend: () => sentCount++,
                    onCancel: () => cancelCount++,
                  ),
                ],
              ),
            ),
          ),
        );

        expect(find.text('Queued (2)'), findsOneWidget);
        expect(find.text('Prompt A'), findsOneWidget);
        expect(find.text('Prompt B'), findsOneWidget);
        expect(
          find.text('Add a follow-up to the queue...'),
          findsOneWidget,
        );
        expect(find.byTooltip('Stop generation'), findsOneWidget);
        expect(find.byTooltip('Add to queue'), findsOneWidget);

        // First item's Move up is disabled; second item's Move down is disabled
        final moveUpButtons = tester
            .widgetList<IconButton>(
              find.widgetWithIcon(IconButton, Icons.arrow_upward_rounded),
            )
            .toList();
        expect(moveUpButtons[0].onPressed, isNull);
        expect(moveUpButtons[1].onPressed, isNotNull);

        final moveDownButtons = tester
            .widgetList<IconButton>(
              find.widgetWithIcon(IconButton, Icons.arrow_downward_rounded),
            )
            .toList();
        expect(moveDownButtons[0].onPressed, isNotNull);
        expect(moveDownButtons[1].onPressed, isNull);

        // Reorder via Move up on second item
        await tester.tap(find.byTooltip('Move up').at(1));
        await tester.pump();
        expect(ctrl.promptQueue.map((q) => q.text).toList(), [
          'Prompt B',
          'Prompt A',
        ]);

        // Composer remains editable while generating & Queue button enables on text
        await tester.enterText(find.byType(TextField), 'Prompt C');
        await tester.pump();
        await tester.tap(find.byTooltip('Add to queue'));
        await tester.pump();
        expect(sentCount, 1);

        // Stop button fires cancel callback
        await tester.tap(find.byTooltip('Stop generation'));
        await tester.pump();
        expect(cancelCount, 1);

        // Remove first item
        await tester.tap(find.byTooltip('Remove').first);
        await tester.pump();
        expect(ctrl.promptQueue.map((q) => q.text).toList(), ['Prompt A']);
      },
    );
  });
}
