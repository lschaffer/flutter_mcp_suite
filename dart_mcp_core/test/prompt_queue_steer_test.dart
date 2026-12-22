import 'dart:async';
import 'dart:convert';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class _SlowSteerTool extends McpLocalTool {
  final void Function() onExecute;

  _SlowSteerTool({required this.onExecute});

  @override
  String get name => 'check_status';

  @override
  String get description => 'Returns build status.';

  @override
  Map<String, dynamic> get inputSchema => const {
        'type': 'object',
        'properties': {},
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    onExecute();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return MCPToolResult.text('ok');
  }
}

void main() {
  test('McpAgentEngine.injectUserMessage steers mid-turn between tool iterations and emits AgentSteerInjectedEvent', () async {
    final engine = McpAgentEngine(enableLogging: false);
    final steerEvents = <AgentSteerInjectedEvent>[];
    final sub = engine.agentEvents.listen((event) {
      if (event is AgentSteerInjectedEvent) steerEvents.add(event);
    });
    addTearDown(() async {
      await sub.cancel();
      await engine.dispose();
    });

    final capturedBodies = <Map<String, dynamic>>[];
    int callCount = 0;

    final prevFactory = LLMService.httpClientFactory;
    LLMService.httpClientFactory = () => MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          capturedBodies.add(body);
          callCount++;
          if (callCount == 1) {
            return http.Response(
              jsonEncode({
                'id': 'chatcmpl-1',
                'object': 'chat.completion',
                'choices': [
                  {
                    'index': 0,
                    'message': {
                      'role': 'assistant',
                      'content': null,
                      'tool_calls': [
                        {
                          'id': 'call_1',
                          'type': 'function',
                          'function': {
                            'name': 'check_status',
                            'arguments': '{}',
                          },
                        },
                      ],
                    },
                    'finish_reason': 'tool_calls',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({
              'id': 'chatcmpl-2',
              'object': 'chat.completion',
              'choices': [
                {
                  'index': 0,
                  'message': {
                    'role': 'assistant',
                    'content': 'Adjusted plan based on steering.',
                  },
                  'finish_reason': 'stop',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });
    addTearDown(() => LLMService.httpClientFactory = prevFactory);

    expect(
      engine.injectUserMessage('steer_agent', 'Ignored when idle'),
      isFalse,
    );

    bool injected = false;
    final agent = Agent(
      key: 'steer_agent',
      name: 'Steer Test Agent',
      llmConfig: const LlmConfig(
        provider: LlmProvider.openaiCompatible,
        baseUrl: 'http://127.0.0.1:9999/v1',
        model: 'test-model',
        apiKey: 'local',
        useStreaming: false,
      ),
      prompts: const [SubPromptStep(text: 'Start checking status')],
      dartTools: [
        _SlowSteerTool(
          onExecute: () {
            injected = engine.injectUserMessage(
              'steer_agent',
              'Actually focus on Linux only.',
            );
          },
        ),
      ],
    );

    engine.setAgents([agent]);
    final result = await engine.run('steer_agent');
    expect(injected, isTrue);
    expect(result, 'Adjusted plan based on steering.');
    expect(steerEvents.map((e) => e.message), [
      'Actually focus on Linux only.',
    ]);
    expect(capturedBodies.length, 2);
    final secondMsgs = capturedBodies[1]['messages'] as List;
    expect(
      secondMsgs.any(
        (m) =>
            m is Map &&
            m['role'] == 'user' &&
            m['content'] == 'Actually focus on Linux only.',
      ),
      isTrue,
    );
  });
}
