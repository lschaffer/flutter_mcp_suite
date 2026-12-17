import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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

class _FakeReadFileTool extends McpLocalTool {
  int readCount = 0;
  String fileContent = 'initial content';

  @override
  String get name => 'fs_read_file';

  @override
  String get description => 'Read a file';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.read;

  @override
  Map<String, dynamic> get inputSchema => const {
        'type': 'object',
        'properties': {'path': {'type': 'string'}},
        'required': ['path'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    readCount++;
    return MCPToolResult(
      content: [MCPContent(type: 'text', text: fileContent)],
    );
  }
}

class _FakeWriteFileTool extends McpLocalTool {
  final _FakeReadFileTool readTool;

  _FakeWriteFileTool(this.readTool);

  @override
  String get name => 'fs_write_file';

  @override
  String get description => 'Write a file';

  @override
  ToolRiskLevel get riskLevel => ToolRiskLevel.write;

  @override
  Map<String, dynamic> get inputSchema => const {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'content': {'type': 'string'},
        },
        'required': ['path', 'content'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    readTool.fileContent = (arguments['content'] as String?) ?? 'edited content';
    return MCPToolResult(
      content: [MCPContent(type: 'text', text: 'Updated file')],
    );
  }
}

http.Response _openAiToolCallResponse({
  required String id,
  required String name,
  required Map<String, dynamic> arguments,
}) {
  return http.Response(
    jsonEncode({
      'id': 'chatcmpl-$id',
      'object': 'chat.completion',
      'created': 1700000000,
      'model': 'gpt-4o-mini',
      'choices': [
        {
          'index': 0,
          'message': {
            'role': 'assistant',
            'content': null,
            'tool_calls': [
              {
                'id': id,
                'type': 'function',
                'function': {
                  'name': name,
                  'arguments': jsonEncode(arguments),
                },
              },
            ],
          },
          'finish_reason': 'tool_calls',
        },
      ],
      'usage': {'prompt_tokens': 10, 'completion_tokens': 5, 'total_tokens': 15},
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}

http.Response _openAiTextResponse(String text) {
  return http.Response(
    jsonEncode({
      'id': 'chatcmpl-final',
      'object': 'chat.completion',
      'created': 1700000001,
      'model': 'gpt-4o-mini',
      'choices': [
        {
          'index': 0,
          'message': {'role': 'assistant', 'content': text},
          'finish_reason': 'stop',
        },
      ],
      'usage': {'prompt_tokens': 12, 'completion_tokens': 6, 'total_tokens': 18},
    }),
    200,
    headers: {'content-type': 'application/json'},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    LLMService.httpClientFactory = null;
    LLMService.clearCache();
  });

  group('Todo #26: PlaygroundController repeated tool call & ToolLoopGuard', () {
    test(
      'allows calling fs_read_file twice with identical args before and after an edit without stripping tools',
      () async {
        final readTool = _FakeReadFileTool();
        final writeTool = _FakeWriteFileTool(readTool);
        final capturedToolNames = <List<String>>[];
        int turn = 0;

        LLMService.clearCache();
        LLMService.httpClientFactory = () => MockClient((req) async {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              final tools = (body['tools'] as List? ?? const [])
                  .map((t) => (t['function']?['name'] ?? '').toString())
                  .toList();
              capturedToolNames.add(tools);
              turn++;
              if (turn == 1) {
                return _openAiToolCallResponse(
                  id: 'ctrl_read_1',
                  name: 'fs_read_file',
                  arguments: {'path': 'tasks.md'},
                );
              } else if (turn == 2) {
                return _openAiToolCallResponse(
                  id: 'ctrl_write_1',
                  name: 'fs_write_file',
                  arguments: {'path': 'tasks.md', 'content': 'edited v2'},
                );
              } else if (turn == 3) {
                return _openAiToolCallResponse(
                  id: 'ctrl_read_2',
                  name: 'fs_read_file',
                  arguments: {'path': 'tasks.md'},
                );
              }
              return _openAiTextResponse('Confirmed edited v2.');
            });

        SharedPreferences.setMockInitialValues({});
        final controller = PlaygroundController(
          storageDelegate: _InMemoryStorageDelegate(),
          initialLlmConfig: const LlmConfig(
            provider: LlmProvider.openai,
            apiKey: 'test-ctrl-reread-key',
            model: 'gpt-4o-mini',
            maxToolIterations: 0,
          ),
          customLocalTools: [readTool, writeTool],
        );
        addTearDown(controller.dispose);
        controller.toggleToolEnabled('fs_read_file', true);
        controller.toggleToolEnabled('fs_write_file', true);
        controller.permissions = ToolPermissionSettings(
          autoApproveRead: true,
          autoApproveWrite: true,
        );

        await controller.sendMessage('Read, edit, and re-read tasks.md');

        expect(readTool.readCount, equals(2));
        expect(capturedToolNames, hasLength(4));
        for (final names in capturedToolNames) {
          expect(names, containsAll(['fs_read_file', 'fs_write_file']));
        }
        expect(
          controller.messages.any(
            (m) => m.role == ChatRole.assistant && m.content == 'Confirmed edited v2.',
          ),
          isTrue,
        );
      },
    );

    test(
      'ToolLoopGuard still blocks 4 consecutive identical calls in PlaygroundController',
      () async {
        final readTool = _FakeReadFileTool();
        final capturedToolNames = <List<String>>[];
        int turn = 0;

        LLMService.clearCache();
        LLMService.httpClientFactory = () => MockClient((req) async {
              final body = jsonDecode(req.body) as Map<String, dynamic>;
              final tools = (body['tools'] as List? ?? const [])
                  .map((t) => (t['function']?['name'] ?? '').toString())
                  .toList();
              capturedToolNames.add(tools);
              turn++;
              if (turn <= 4) {
                return _openAiToolCallResponse(
                  id: 'ctrl_loop_$turn',
                  name: 'fs_read_file',
                  arguments: {'path': 'tasks.md'},
                );
              }
              return _openAiTextResponse('Loop halted cleanly.');
            });

        SharedPreferences.setMockInitialValues({});
        final controller = PlaygroundController(
          storageDelegate: _InMemoryStorageDelegate(),
          initialLlmConfig: const LlmConfig(
            provider: LlmProvider.openai,
            apiKey: 'test-ctrl-loop-key',
            model: 'gpt-4o-mini',
            maxToolIterations: 0,
          ),
          customLocalTools: [readTool],
        );
        addTearDown(controller.dispose);
        controller.toggleToolEnabled('fs_read_file', true);
        controller.permissions = ToolPermissionSettings(autoApproveRead: true);

        await controller.sendMessage('Loop forever');

        expect(readTool.readCount, equals(3));
        expect(capturedToolNames, hasLength(5));
        for (int i = 0; i < 4; i++) {
          expect(capturedToolNames[i], contains('fs_read_file'));
        }
        expect(capturedToolNames[4], isEmpty);
        expect(
          controller.messages.any(
            (m) => m.content.contains('[EXECUTION BLOCKED]'),
          ),
          isTrue,
        );
      },
    );
  });

  group('Todo #28: ChatBubble DocumentPart deduplication & size display', () {
    testWidgets(
      'deduplicates extracted DocumentPart when MessageAttachment with matching filename exists (no duplicate 0 KB chip)',
      (tester) async {
        final msg = ChatMessage(
          id: 'u1',
          role: ChatRole.user,
          content: 'Please summarize this document.',
          timestamp: DateTime.now(),
          attachments: [
            MessageAttachment(
              id: 'att-1',
              name: 'doc.pdf',
              path: '/tmp/doc.pdf',
              mimeType: 'application/pdf',
              bytes: Uint8List(12 * 1024),
              size: 12 * 1024,
            ),
          ],
          parts: [
            const TextPart('Please summarize this document.'),
            const DocumentPart(
              fileName: 'DOC.PDF',
              mimeType: 'application/pdf',
              textContent: 'Extracted text from doc.pdf',
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ChatBubble(message: msg),
              ),
            ),
          ),
        );

        expect(find.text('doc.pdf'), findsOneWidget);
        expect(find.text('DOC.PDF'), findsNothing);
        expect(find.text('12 KB'), findsOneWidget);
        expect(find.text('0 KB'), findsNothing);
      },
    );

    testWidgets(
      'standalone text-only DocumentPart renders char count or ~KB instead of 0 KB',
      (tester) async {
        final shortTextMsg = ChatMessage(
          id: 'u2',
          role: ChatRole.user,
          content: 'Check notes',
          timestamp: DateTime.now(),
          parts: const [
            DocumentPart(
              fileName: 'notes.txt',
              mimeType: 'text/plain',
              textContent: 'Hello world!',
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ChatBubble(message: shortTextMsg),
              ),
            ),
          ),
        );

        expect(find.text('notes.txt'), findsOneWidget);
        expect(find.text('12 chars'), findsOneWidget);
        expect(find.text('0 KB'), findsNothing);

        final largeTextMsg = ChatMessage(
          id: 'u3',
          role: ChatRole.user,
          content: 'Check large text',
          timestamp: DateTime.now(),
          parts: [
            DocumentPart(
              fileName: 'report.txt',
              mimeType: 'text/plain',
              textContent: 'A' * 2048,
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ChatBubble(message: largeTextMsg),
              ),
            ),
          ),
        );

        expect(find.text('report.txt'), findsOneWidget);
        expect(find.text('~2 KB'), findsOneWidget);
        expect(find.text('0 KB'), findsNothing);
      },
    );
  });
}
