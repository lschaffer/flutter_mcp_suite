import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';

class _FakeReadFileTool extends McpLocalTool {
  int readCount = 0;
  String fileContent = 'initial tasks';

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
    readTool.fileContent = (arguments['content'] as String?) ?? 'updated tasks';
    return MCPToolResult(
      content: [MCPContent(type: 'text', text: 'Updated')],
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
  group('ToolLoopGuard', () {
    late ToolLoopGuard guard;

    setUp(() {
      guard = ToolLoopGuard();
    });

    test('allows first and second call', () {
      final eval1 = guard.evaluate('read_file', {'path': 'main.dart'});
      expect(eval1.action, equals(LoopAction.allow));
      expect(eval1.repeatCount, equals(1));

      final eval2 = guard.evaluate('read_file', {'path': 'main.dart'});
      expect(eval2.action, equals(LoopAction.allow));
      expect(eval2.repeatCount, equals(2));
    });

    test('warns at 3 consecutive identical calls', () {
      guard.evaluate('read_file', {'path': 'main.dart'});
      guard.evaluate('read_file', {'path': 'main.dart'});
      final eval3 = guard.evaluate('read_file', {'path': 'main.dart'});

      expect(eval3.action, equals(LoopAction.warn));
      expect(eval3.repeatCount, equals(3));
      expect(eval3.message, contains('[LOOP WARNING]'));
      expect(eval3.message, contains('3 times consecutively'));
    });

    test('blocks at 4 or more consecutive identical calls', () {
      guard.evaluate('read_file', {'path': 'main.dart'});
      guard.evaluate('read_file', {'path': 'main.dart'});
      guard.evaluate('read_file', {'path': 'main.dart'});
      final eval4 = guard.evaluate('read_file', {'path': 'main.dart'});

      expect(eval4.action, equals(LoopAction.block));
      expect(eval4.repeatCount, equals(4));
      expect(eval4.message, contains('[EXECUTION BLOCKED]'));
      expect(eval4.isBlocked, isTrue);

      final eval5 = guard.evaluate('read_file', {'path': 'main.dart'});
      expect(eval5.action, equals(LoopAction.block));
      expect(eval5.repeatCount, equals(5));
    });

    test('resets repetition counter when arguments change', () {
      guard.evaluate('read_file', {'path': 'main.dart'});
      guard.evaluate('read_file', {'path': 'main.dart'});
      guard.evaluate('read_file', {'path': 'main.dart'}); // 3x

      // Modify arguments
      final evalDifferentArg = guard.evaluate('read_file', {'path': 'other.dart'});
      expect(evalDifferentArg.action, equals(LoopAction.allow));
      expect(evalDifferentArg.repeatCount, equals(1));

      // Call original again: counter was reset
      final evalBack = guard.evaluate('read_file', {'path': 'main.dart'});
      expect(evalBack.action, equals(LoopAction.allow));
      expect(evalBack.repeatCount, equals(1));
    });

    test('resets repetition counter when tool name changes', () {
      guard.evaluate('read_file', {'path': 'main.dart'});
      guard.evaluate('read_file', {'path': 'main.dart'});
      guard.evaluate('read_file', {'path': 'main.dart'});

      // Different tool
      final evalDiffTool = guard.evaluate('write_file', {'path': 'main.dart'});
      expect(evalDiffTool.action, equals(LoopAction.allow));
      expect(evalDiffTool.repeatCount, equals(1));
    });

    test('detects 2-step alternating loop (A -> B -> A -> B -> A -> B)', () {
      guard.evaluate('tool_a', {'q': 1});
      guard.evaluate('tool_b', {'q': 2});
      guard.evaluate('tool_a', {'q': 1});
      guard.evaluate('tool_b', {'q': 2});
      guard.evaluate('tool_a', {'q': 1});
      final evalAlt = guard.evaluate('tool_b', {'q': 2});

      expect(evalAlt.action, equals(LoopAction.warn));
      expect(evalAlt.message, contains('[ALTERNATING LOOP WARNING]'));
    });
  });

  group('McpExecutionLimits', () {
    test('defaults match specifications', () {
      const limits = McpExecutionLimits();
      expect(limits.maxTurns, equals(500));
      expect(limits.turnLimit, equals(0));
      expect(limits.maxToolCalls, equals(30));
      expect(limits.maxToolIterations, equals(30));
    });

    test('json serialization roundtrip', () {
      const limits = McpExecutionLimits(
        maxTurns: 300,
        turnLimit: 25,
        maxToolCalls: 15,
      );
      final json = limits.toJson();
      final restored = McpExecutionLimits.fromJson(json);

      expect(restored.maxTurns, equals(300));
      expect(restored.turnLimit, equals(25));
      expect(restored.maxToolCalls, equals(15));
    });

    test('json deserialization accepts alternative key names', () {
      final json = {
        'max_tool_iterations': 50,
        'maxTurns': 100,
        'turnLimit': 10,
      };
      final restored = McpExecutionLimits.fromJson(json);
      expect(restored.maxToolCalls, equals(50));
      expect(restored.maxTurns, equals(100));
      expect(restored.turnLimit, equals(10));
    });
  });

  group('Todo #26: McpAgentEngine allows repeated tool signatures unless blocked by ToolLoopGuard', () {
    tearDown(() {
      LLMService.httpClientFactory = null;
      LLMService.clearCache();
    });

    test('allows calling fs_read_file twice with identical args before and after an edit without stripping tools', () async {
      final readTool = _FakeReadFileTool();
      final writeTool = _FakeWriteFileTool(readTool);
      final capturedToolCounts = <int>[];
      int turn = 0;

      LLMService.clearCache();
      LLMService.httpClientFactory = () => MockClient((req) async {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final tools = body['tools'] as List?;
            capturedToolCounts.add(tools?.length ?? 0);
            turn++;
            if (turn == 1) {
              return _openAiToolCallResponse(
                id: 'call_read_1',
                name: 'fs_read_file',
                arguments: {'path': 'tasks.md'},
              );
            } else if (turn == 2) {
              return _openAiToolCallResponse(
                id: 'call_write_1',
                name: 'fs_write_file',
                arguments: {'path': 'tasks.md', 'content': 'updated tasks v2'},
              );
            } else if (turn == 3) {
              return _openAiToolCallResponse(
                id: 'call_read_2',
                name: 'fs_read_file',
                arguments: {'path': 'tasks.md'},
              );
            }
            return _openAiTextResponse('Verified updated tasks v2.');
          });

      final engine = McpAgentEngine();
      engine.setAgents([
        Agent(
          key: 'reread_agent',
          name: 'Re-read Agent',
          llmConfig: const LlmConfig(
            provider: LlmProvider.openai,
            apiKey: 'test-reread-key',
            model: 'gpt-4o-mini',
            maxToolIterations: 0,
          ),
          dartTools: [readTool, writeTool],
          prompts: [const SubPromptStep(text: 'Read, update, and re-read tasks.md')],
        ),
      ]);

      final events = await engine.runAsync('reread_agent').toList();

      expect(readTool.readCount, equals(2));
      expect(capturedToolCounts, equals([2, 2, 2, 2]));
      final finalEvent = events.whereType<AgentFinalResultEvent>().single;
      expect(finalEvent.response, equals('Verified updated tasks v2.'));
      expect(
        finalEvent.trajectory.any(
          (m) =>
              m.role == ChatRole.tool &&
              m.toolName == 'fs_read_file' &&
              m.content.contains('updated tasks v2'),
        ),
        isTrue,
      );
    });

    test('allows two consecutive identical fs_read_file calls without forceNoToolCalls', () async {
      final readTool = _FakeReadFileTool();
      final capturedToolCounts = <int>[];
      int turn = 0;

      LLMService.clearCache();
      LLMService.httpClientFactory = () => MockClient((req) async {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final tools = body['tools'] as List?;
            capturedToolCounts.add(tools?.length ?? 0);
            turn++;
            if (turn <= 2) {
              return _openAiToolCallResponse(
                id: 'call_consec_$turn',
                name: 'fs_read_file',
                arguments: {'path': 'tasks.md'},
              );
            }
            return _openAiTextResponse('Done after two reads.');
          });

      final engine = McpAgentEngine();
      engine.setAgents([
        Agent(
          key: 'consec_read_agent',
          name: 'Consec Read Agent',
          llmConfig: const LlmConfig(
            provider: LlmProvider.openai,
            apiKey: 'test-consec-key',
            model: 'gpt-4o-mini',
            maxToolIterations: 0,
          ),
          dartTools: [readTool],
          prompts: [const SubPromptStep(text: 'Check tasks twice')],
        ),
      ]);

      final events = await engine.runAsync('consec_read_agent').toList();

      expect(readTool.readCount, equals(2));
      expect(capturedToolCounts, equals([1, 1, 1]));
      expect(
        events.whereType<AgentFinalResultEvent>().single.response,
        equals('Done after two reads.'),
      );
    });

    test('ToolLoopGuard still blocks true consecutive infinite loops on the 4th identical call', () async {
      final readTool = _FakeReadFileTool();
      final capturedToolCounts = <int>[];
      int turn = 0;

      LLMService.clearCache();
      LLMService.httpClientFactory = () => MockClient((req) async {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final tools = body['tools'] as List?;
            capturedToolCounts.add(tools?.length ?? 0);
            turn++;
            if (turn <= 4) {
              return _openAiToolCallResponse(
                id: 'call_loop_$turn',
                name: 'fs_read_file',
                arguments: {'path': 'tasks.md'},
              );
            }
            return _openAiTextResponse('Halted after loop guard.');
          });

      final engine = McpAgentEngine();
      engine.setAgents([
        Agent(
          key: 'loop_block_agent',
          name: 'Loop Block Agent',
          llmConfig: const LlmConfig(
            provider: LlmProvider.openai,
            apiKey: 'test-loop-key',
            model: 'gpt-4o-mini',
            maxToolIterations: 0,
          ),
          dartTools: [readTool],
          prompts: [const SubPromptStep(text: 'Repeat indefinitely')],
        ),
      ]);

      final events = await engine.runAsync('loop_block_agent').toList();

      expect(readTool.readCount, equals(3));
      // Turns 1..4 send tools; turn 5 has tools stripped after 4th-call LoopAction.block
      expect(capturedToolCounts, equals([1, 1, 1, 1, 0]));
      final finalEvent = events.whereType<AgentFinalResultEvent>().single;
      expect(finalEvent.response, equals('Halted after loop guard.'));
      expect(
        finalEvent.trajectory.any(
          (m) => m.content.contains('[EXECUTION BLOCKED]'),
        ),
        isTrue,
      );
    });
  });
}
