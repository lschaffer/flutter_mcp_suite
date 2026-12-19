import 'dart:async';
import 'dart:convert';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart';
import 'package:http/http.dart' as http;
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

class _StreamHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request) handler;

  _StreamHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      handler(request);
}

class _StubStreamingController extends PlaygroundController {
  final bool generating;
  final String? status;
  final List<ChatMessage> stubMessages;

  _StubStreamingController({
    required this.generating,
    this.status,
    this.stubMessages = const [],
  }) : super(storageDelegate: _InMemoryStorageDelegate());

  @override
  bool get isGenerating => generating;

  @override
  String? get streamingStatus => status;

  @override
  List<ChatMessage> get messages => stubMessages;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    LLMService.httpClientFactory = null;
    LLMService.clearCache();
  });

  group('Todo #29: Live Hypura prefill progress UI & controller state', () {
    test(
      'PlaygroundController.streamingStatus updates on [Hypura] chunks, clears on textDelta, and resets after completion',
      () async {
        final streamCtrl = StreamController<List<int>>();
        LLMService.clearCache();
        LLMService.httpClientFactory = () => _StreamHttpClient((_) async {
              return http.StreamedResponse(
                streamCtrl.stream,
                200,
                headers: {'content-type': 'text/event-stream'},
              );
            });

        SharedPreferences.setMockInitialValues({});
        final controller = PlaygroundController(
          storageDelegate: _InMemoryStorageDelegate(),
          initialLlmConfig: const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            baseUrl: 'http://127.0.0.1:8082/v1',
            model: 'qwen4-35b-a3b-q4_k_m',
            apiKey: '',
            useStreaming: true,
          ),
        );
        addTearDown(controller.dispose);

        final observedStatuses = <String?>[];
        controller.addListener(() {
          observedStatuses.add(controller.streamingStatus);
        });

        final sendFuture = controller.sendMessage('Summarize repo');

        // Emit Hypura prefill status chunk
        streamCtrl.add(
          utf8.encode(
            'data: ${jsonEncode({
                  'id': 'c1',
                  'object': 'chat.completion.chunk',
                  'created': 1766143000,
                  'model': 'qwen4-35b-a3b-q4_k_m',
                  'choices': [
                    {
                      'index': 0,
                      'delta': {
                        'reasoning_content':
                            '[Hypura] Prefill: 10240/40863 tokens (25%, 59.8 tok/s, ETA ~8m 32s)\n',
                      },
                      'finish_reason': null,
                    },
                  ],
                })}\n\n',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));

        // Emit first text token -> clears streamingStatus
        streamCtrl.add(
          utf8.encode(
            'data: ${jsonEncode({
                  'id': 'c2',
                  'object': 'chat.completion.chunk',
                  'created': 1766143001,
                  'model': 'qwen4-35b-a3b-q4_k_m',
                  'choices': [
                    {
                      'index': 0,
                      'delta': {'content': 'Done.'},
                      'finish_reason': 'stop',
                    },
                  ],
                })}\n\ndata: [DONE]\n\n',
          ),
        );
        await streamCtrl.close();
        await sendFuture;

        expect(
          observedStatuses,
          contains(
            'Prefill: 10240/40863 tokens (25%, 59.8 tok/s, ETA ~8m 32s)',
          ),
        );
        expect(controller.streamingStatus, isNull);
        expect(
          controller.messages.any(
            (m) => m.role == ChatRole.assistant && m.content == 'Done.',
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'ChatBubble shows controller.streamingStatus beside SteppedTypingIndicator only when active and empty',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final statusText = 'Prefill: 5120/20480 tokens (25%, 64.0 tok/s)';
        final emptyAssistantMsg = ChatMessage(
          id: 'a1',
          role: ChatRole.assistant,
          content: '',
          timestamp: DateTime.now(),
        );
        final ctrl = _StubStreamingController(
          generating: true,
          status: statusText,
          stubMessages: [emptyAssistantMsg],
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChatBubble(
                message: emptyAssistantMsg,
                controller: ctrl,
              ),
            ),
          ),
        );

        expect(find.byType(SteppedTypingIndicator), findsOneWidget);
        expect(find.text(statusText), findsOneWidget);

        // Once text starts arriving, typing indicator and status line are hidden.
        final contentAssistantMsg = emptyAssistantMsg.copyWith(content: 'Hi!');
        final contentCtrl = _StubStreamingController(
          generating: true,
          status: statusText,
          stubMessages: [contentAssistantMsg],
        );
        addTearDown(contentCtrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChatBubble(
                message: contentAssistantMsg,
                controller: contentCtrl,
              ),
            ),
          ),
        );

        expect(find.byType(SteppedTypingIndicator), findsNothing);
        expect(find.text(statusText), findsNothing);
      },
    );

    testWidgets(
      'AgentInspector displays streamingStatus without overflow on 340px panel',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final statusText =
            'Prefill: 10240/40863 tokens (25%, 59.8 tok/s, ETA ~8m 32s)';
        final ctrl = _StubStreamingController(
          generating: true,
          status: statusText,
        );
        addTearDown(ctrl.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 340,
                height: 600,
                child: AgentInspector(controller: ctrl),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text(statusText), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
