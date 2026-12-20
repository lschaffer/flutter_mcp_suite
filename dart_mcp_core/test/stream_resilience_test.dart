import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';

class _FakeStreamHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  handler;

  _FakeStreamHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      handler(request);
}

void main() {
  tearDown(() {
    LLMService.httpClientFactory = null;
    LLMService.embeddedHandler = null;
    LLMService.embeddedStreamHandler = null;
    LLMService.clearCache();
  });

  group('LlmConfig timeout defaults', () {
    test('defaults timeoutSeconds to 180 and remains configurable', () {
      const defaultConfig = LlmConfig(
        provider: LlmProvider.openai,
        model: 'gpt-4o-mini',
        apiKey: 'sk-test',
      );
      expect(defaultConfig.timeoutSeconds, 180);
      expect(defaultConfig.timeout, const Duration(seconds: 180));

      final fromEmptyJson = LlmConfig.fromJson(const {});
      expect(fromEmptyJson.timeoutSeconds, 180);
      expect(fromEmptyJson.timeout, const Duration(seconds: 180));

      const customConfig = LlmConfig(
        provider: LlmProvider.openai,
        model: 'gpt-4o-mini',
        apiKey: 'sk-test',
        timeoutSeconds: 45,
      );
      expect(customConfig.timeoutSeconds, 45);
      expect(customConfig.timeout, const Duration(seconds: 45));

      final restored = LlmConfig.fromJson(customConfig.toJson());
      expect(restored.timeoutSeconds, 45);
    });
  });

  group('McpAgentEngine stream resilience & retry', () {
    test(
      'retries on stalled socket / TimeoutException and succeeds on attempt 2',
      () async {
        int attempts = 0;
        LLMService.embeddedStreamHandler = ({
          required config,
          required messages,
          required tools,
          systemPrompt,
        }) async* {
          attempts++;
          if (attempts == 1) {
            // Simulate a stalled stream that exceeds the 1s timeout with 0 bytes.
            await Future<void>.delayed(const Duration(seconds: 3));
            yield const LLMStreamChunk(textDelta: 'too late');
          } else {
            yield const LLMStreamChunk(textDelta: 'Recovered ');
            yield const LLMStreamChunk(textDelta: 'answer');
            yield const LLMStreamChunk(
              textDelta: '',
              isDone: true,
              finalResponse: LLMResponse(text: 'Recovered answer'),
            );
          }
        };

        final engine = McpAgentEngine(
          maxLlmRetries: 2,
          llmRetryBaseDelay: Duration.zero,
        );

        engine.setAgents([
          Agent(
            key: 'retry_timeout_agent',
            name: 'Retry Timeout Agent',
            llmConfig: const LlmConfig(
              provider: LlmProvider.embedded,
              model: 'mock-model',
              apiKey: '',
              useStreaming: true,
              timeoutSeconds: 1,
            ),
            prompts: [const SubPromptStep(text: 'Hello')],
          ),
        ]);

        final events = await engine.runAsync('retry_timeout_agent').toList();

        expect(attempts, 2);
        final finalEvent = events.whereType<AgentFinalResultEvent>().single;
        expect(finalEvent.response, 'Recovered answer');
        expect(
          events.whereType<AgentLogEvent>().any(
            (e) => e.message.contains('retrying (attempt 2/3)'),
          ),
          isTrue,
        );
      },
    );

    test(
      'retries instead of returning truncated fragment when SSE stream drops mid-flight',
      () async {
        int attempts = 0;
        LLMService.embeddedStreamHandler = ({
          required config,
          required messages,
          required tools,
          systemPrompt,
        }) async* {
          attempts++;
          if (attempts == 1) {
            // Emit a 1-word fragment and end abruptly without isDone: true.
            yield const LLMStreamChunk(textDelta: 'One');
            return;
          }
          yield const LLMStreamChunk(textDelta: 'Complete full response.');
          yield const LLMStreamChunk(
            textDelta: '',
            isDone: true,
            finalResponse: LLMResponse(text: 'Complete full response.'),
          );
        };

        final engine = McpAgentEngine(
          maxLlmRetries: 2,
          llmRetryBaseDelay: Duration.zero,
        );

        engine.setAgents([
          Agent(
            key: 'truncated_stream_agent',
            name: 'Truncated Stream Agent',
            llmConfig: const LlmConfig(
              provider: LlmProvider.embedded,
              model: 'mock-model',
              apiKey: '',
              useStreaming: true,
            ),
            prompts: [const SubPromptStep(text: 'Explain')],
          ),
        ]);

        final events = await engine.runAsync('truncated_stream_agent').toList();

        expect(attempts, 2);
        final finalEvent = events.whereType<AgentFinalResultEvent>().single;
        expect(finalEvent.response, 'Complete full response.');
        expect(
          events.whereType<AgentLogEvent>().any(
            (e) => e.message.contains('retrying (attempt 2/3)'),
          ),
          isTrue,
        );
      },
    );

    test(
      'surfaces error after retries are exhausted on persistent incomplete streams',
      () async {
        int attempts = 0;
        LLMService.embeddedStreamHandler = ({
          required config,
          required messages,
          required tools,
          systemPrompt,
        }) async* {
          attempts++;
          yield const LLMStreamChunk(textDelta: 'One');
          // Abrupt EOF without isDone: true on every attempt.
        };

        final engine = McpAgentEngine(
          maxLlmRetries: 1,
          llmRetryBaseDelay: Duration.zero,
        );

        engine.setAgents([
          Agent(
            key: 'exhausted_stream_agent',
            name: 'Exhausted Stream Agent',
            llmConfig: const LlmConfig(
              provider: LlmProvider.embedded,
              model: 'mock-model',
              apiKey: '',
              useStreaming: true,
            ),
            prompts: [const SubPromptStep(text: 'Explain')],
          ),
        ]);

        final events = <AgentEvent>[];
        Object? streamError;
        try {
          await for (final event in engine.runAsync('exhausted_stream_agent')) {
            events.add(event);
          }
        } catch (e) {
          streamError = e;
        }

        expect(attempts, 2);
        expect(streamError, isA<IncompleteStreamException>());
        final errorEvents = events.whereType<AgentErrorEvent>().toList();
        expect(errorEvents, isNotEmpty);
        expect(errorEvents.first.error, isA<IncompleteStreamException>());
        expect(events.whereType<AgentFinalResultEvent>(), isEmpty);
      },
    );

    test(
      'forwards heartbeat / reasoning statusMessage chunks as AgentLogEvent',
      () async {
        LLMService.embeddedStreamHandler = ({
          required config,
          required messages,
          required tools,
          systemPrompt,
        }) async* {
          yield const LLMStreamChunk(
            textDelta: '',
            statusMessage: 'Model reasoning...',
          );
          yield const LLMStreamChunk(
            textDelta: '',
            statusMessage: 'Preparing tool call...',
          );
          yield const LLMStreamChunk(textDelta: 'Done!');
          yield const LLMStreamChunk(
            textDelta: '',
            isDone: true,
            finalResponse: LLMResponse(text: 'Done!'),
          );
        };

        final engine = McpAgentEngine(llmRetryBaseDelay: Duration.zero);

        engine.setAgents([
          Agent(
            key: 'heartbeat_agent',
            name: 'Heartbeat Agent',
            llmConfig: const LlmConfig(
              provider: LlmProvider.embedded,
              model: 'mock-model',
              apiKey: '',
              useStreaming: true,
            ),
            prompts: [const SubPromptStep(text: 'Think')],
          ),
        ]);

        final events = await engine.runAsync('heartbeat_agent').toList();

        final finalEvent = events.whereType<AgentFinalResultEvent>().single;
        expect(finalEvent.response, 'Done!');
        final logMessages = events
            .whereType<AgentLogEvent>()
            .map((e) => e.message)
            .toList();
        expect(logMessages, contains('Model reasoning...'));
        expect(logMessages, contains('Preparing tool call...'));
      },
    );

    test(
      'retries non-streaming calls on transient 503 error and succeeds',
      () async {
        int attempts = 0;
        LLMService.embeddedHandler = ({
          required config,
          required messages,
          required tools,
          systemPrompt,
        }) async {
          attempts++;
          if (attempts == 1) {
            throw Exception('HTTP 503 Service Unavailable');
          }
          return const LLMResponse(text: 'Non-stream success');
        };

        final engine = McpAgentEngine(
          maxLlmRetries: 2,
          llmRetryBaseDelay: Duration.zero,
        );

        engine.setAgents([
          Agent(
            key: 'non_stream_retry_agent',
            name: 'Non-stream Retry Agent',
            llmConfig: const LlmConfig(
              provider: LlmProvider.embedded,
              model: 'mock-model',
              apiKey: '',
              useStreaming: false,
            ),
            prompts: [const SubPromptStep(text: 'Ping')],
          ),
        ]);

        final events = await engine.runAsync('non_stream_retry_agent').toList();
        expect(attempts, 2);
        final finalEvent = events.whereType<AgentFinalResultEvent>().single;
        expect(finalEvent.response, 'Non-stream success');
      },
    );

    test(
      'triggers inter-chunk stall timeout when stream stalls mid-sentence after emitting tokens (ignoring empty keep-alive chunks)',
      () async {
        int attempts = 0;
        LLMService.embeddedStreamHandler = ({
          required config,
          required messages,
          required tools,
          systemPrompt,
        }) async* {
          attempts++;
          if (attempts == 1) {
            yield const LLMStreamChunk(textDelta: 'material_ui for ');
            yield const LLMStreamChunk(textDelta: 'Adaptive');
            // Empty keep-alive chunks must NOT reset the inter-chunk stall timer.
            for (int k = 0; k < 5; k++) {
              await Future<void>.delayed(const Duration(milliseconds: 60));
              yield const LLMStreamChunk(textDelta: '');
            }
          } else {
            yield const LLMStreamChunk(textDelta: 'Full recovered response');
            yield const LLMStreamChunk(
              textDelta: '',
              isDone: true,
              finalResponse: LLMResponse(text: 'Full recovered response'),
            );
          }
        };

        final engine = McpAgentEngine(
          maxLlmRetries: 2,
          llmRetryBaseDelay: Duration.zero,
          streamInterChunkTimeout: const Duration(milliseconds: 150),
        );

        engine.setAgents([
          Agent(
            key: 'inter_chunk_stall_agent',
            name: 'Inter-Chunk Stall Agent',
            llmConfig: const LlmConfig(
              provider: LlmProvider.embedded,
              model: 'mock-model',
              apiKey: '',
              useStreaming: true,
              timeoutSeconds: 180,
            ),
            prompts: [const SubPromptStep(text: 'Write guide')],
          ),
        ]);

        final events = await engine.runAsync('inter_chunk_stall_agent').toList();

        expect(attempts, 2);
        final finalEvent = events.whereType<AgentFinalResultEvent>().single;
        expect(finalEvent.response, 'Full recovered response');
        expect(
          events.whereType<AgentLogEvent>().any(
            (e) => e.message.contains('retrying (attempt 2/3)'),
          ),
          isTrue,
        );
      },
    );
  });

  group('Todo #22: Length Truncation & Reasoning Exhaustion Handling', () {
    test(
      'reasoning-only stream with finish_reason="length" skips redundant non-streaming fallback and reports finishReason + hadReasoning',
      () async {
        int httpRequestCount = 0;

        LLMService.httpClientFactory = () => _FakeStreamHttpClient((req) async {
          httpRequestCount++;
          final sse = [
            'data: ${jsonEncode({
              'id': 'chatcmpl-len-1',
              'object': 'chat.completion.chunk',
              'created': 1700000100,
              'model': 'zai-org/GLM-5.3',
              'choices': [
                {
                  'index': 0,
                  'delta': {
                    'role': 'assistant',
                    'reasoning_content': 'Step 1: analyzing schema...',
                  },
                  'finish_reason': null,
                },
              ],
            })}\n\n',
            'data: ${jsonEncode({
              'id': 'chatcmpl-len-1',
              'object': 'chat.completion.chunk',
              'created': 1700000100,
              'model': 'zai-org/GLM-5.3',
              'choices': [
                {
                  'index': 0,
                  'delta': {
                    'reasoning_content': ' still thinking through edge cases...',
                  },
                  'finish_reason': 'length',
                },
              ],
              'usage': {
                'prompt_tokens': 120,
                'completion_tokens': 8192,
                'total_tokens': 8312,
              },
            })}\n\n',
            'data: [DONE]\n\n',
          ].join();

          return http.StreamedResponse(
            Stream.value(utf8.encode(sse)),
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        });

        final chunks = await LLMService.generateStream(
          config: const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            model: 'zai-org/GLM-5.3',
            baseUrl: 'https://api.example.com/v1',
            apiKey: 'sk-test',
            useStreaming: true,
          ),
          messages: [ChatMessage.user('Analyze repository')],
          tools: const [],
        ).toList();

        expect(httpRequestCount, equals(1));
        final doneChunk = chunks.lastWhere((c) => c.isDone);
        final resp = doneChunk.finalResponse!;
        expect(resp.text, isEmpty);
        expect(resp.toolCalls, isEmpty);
        expect(resp.finishReason, equals('length'));
        expect(resp.hadReasoning, isTrue);
        expect(resp.usage?.completionTokens, equals(8192));
      },
    );

    test(
      'McpAgentEngine logs truncation warning, retries once with transient nudge, and recovers on text reply',
      () async {
        int calls = 0;
        final capturedMessages = <List<ChatMessage>>[];

        LLMService.embeddedHandler = ({
          required config,
          required messages,
          required tools,
          systemPrompt,
        }) async {
          calls++;
          capturedMessages.add(List<ChatMessage>.from(messages));
          if (calls == 1) {
            return const LLMResponse(
              text: '',
              finishReason: 'length',
              hadReasoning: true,
            );
          }
          return const LLMResponse(
            text: 'Concise final answer after truncation.',
            finishReason: 'stop',
            hadReasoning: true,
          );
        };

        final engine = McpAgentEngine(llmRetryBaseDelay: Duration.zero);
        engine.setAgents([
          Agent(
            key: 'len_recover_agent',
            name: 'Length Recover Agent',
            llmConfig: const LlmConfig(
              provider: LlmProvider.embedded,
              model: 'mock-reasoner',
              apiKey: '',
              useStreaming: false,
            ),
            prompts: [const SubPromptStep(text: 'Summarize architecture')],
          ),
        ]);

        final events = await engine.runAsync('len_recover_agent').toList();

        expect(calls, equals(2));
        expect(
          capturedMessages[1].last.content,
          contains('output token limit'),
        );
        expect(
          events.whereType<AgentLogEvent>().any(
            (e) =>
                e.message.contains('Response truncated (finish_reason=length)') &&
                e.message.contains('during internal reasoning'),
          ),
          isTrue,
        );
        final finalEvent = events.whereType<AgentFinalResultEvent>().single;
        expect(
          finalEvent.response,
          equals('Concise final answer after truncation.'),
        );
      },
    );

    test(
      'McpAgentEngine surfaces helpful truncation warning instead of generic empty message when retry also truncates',
      () async {
        int calls = 0;

        LLMService.embeddedHandler = ({
          required config,
          required messages,
          required tools,
          systemPrompt,
        }) async {
          calls++;
          return const LLMResponse(
            text: '',
            finishReason: 'max_tokens',
            hadReasoning: true,
          );
        };

        final engine = McpAgentEngine(llmRetryBaseDelay: Duration.zero);
        engine.setAgents([
          Agent(
            key: 'len_persist_agent',
            name: 'Length Persist Agent',
            llmConfig: const LlmConfig(
              provider: LlmProvider.embedded,
              model: 'mock-reasoner',
              apiKey: '',
              useStreaming: false,
            ),
            prompts: [const SubPromptStep(text: 'Summarize architecture')],
          ),
        ]);

        final events = await engine.runAsync('len_persist_agent').toList();

        // Initial attempt + 1 auto-retry = 2 calls max
        expect(calls, equals(2));
        final finalEvent = events.whereType<AgentFinalResultEvent>().single;
        expect(
          finalEvent.response,
          contains('Response truncated (finish_reason=max_tokens)'),
        );
        expect(finalEvent.response, contains('during internal reasoning'));
        expect(
          finalEvent.response,
          isNot(equals('The model returned an empty response.')),
        );
        expect(
          finalEvent.response,
          isNot(equals('Completed tool executions.')),
        );
      },
    );
  });

  group('Todo #29: Hypura prefill progress streaming', () {
    test(
      'forwards [Hypura] reasoning_content lines immediately as statusMessage without polluting textDelta or hadReasoning',
      () async {
        final ssePayload = '${[
          'data: ${jsonEncode({
                'id': 'chatcmpl-hyp-1',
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
              })}',
          'data: ${jsonEncode({
                'id': 'chatcmpl-hyp-2',
                'object': 'chat.completion.chunk',
                'created': 1766143000,
                'model': 'qwen4-35b-a3b-q4_k_m',
                'choices': [
                  {
                    'index': 0,
                    'delta': {
                      'reasoning_content':
                          '[Hypura] Restored 34686 cached prefix tokens — prefilling 1208 new tokens...\n',
                    },
                    'finish_reason': null,
                  },
                ],
              })}',
          'data: ${jsonEncode({
                'id': 'chatcmpl-hyp-3',
                'object': 'chat.completion.chunk',
                'created': 1766143001,
                'model': 'qwen4-35b-a3b-q4_k_m',
                'choices': [
                  {
                    'index': 0,
                    'delta': {'content': 'Hello!'},
                    'finish_reason': null,
                  },
                ],
              })}',
          'data: ${jsonEncode({
                'id': 'chatcmpl-hyp-4',
                'object': 'chat.completion.chunk',
                'created': 1766143002,
                'model': 'qwen4-35b-a3b-q4_k_m',
                'choices': [
                  {
                    'index': 0,
                    'delta': <String, dynamic>{},
                    'finish_reason': 'stop',
                  },
                ],
              })}',
          'data: [DONE]',
        ].join('\n\n')}\n\n';

        LLMService.httpClientFactory = () => _FakeStreamHttpClient((_) async {
              return http.StreamedResponse(
                Stream.value(utf8.encode(ssePayload)),
                200,
                headers: {'content-type': 'text/event-stream'},
              );
            });

        const config = LlmConfig(
          provider: LlmProvider.openaiCompatible,
          baseUrl: 'http://127.0.0.1:8080/v1',
          model: 'qwen4-35b-a3b-q4_k_m',
          apiKey: '',
          useStreaming: true,
        );

        final chunks = await LLMService.generateStream(
          config: config,
          messages: [
            ChatMessage(
              id: 'u1',
              role: ChatRole.user,
              content: 'Hi',
              timestamp: DateTime.now(),
            ),
          ],
          tools: const [],
        ).toList();

        final statusChunks = chunks
            .where((c) => c.statusMessage != null && c.statusMessage!.isNotEmpty)
            .toList();
        expect(statusChunks, hasLength(2));
        expect(
          statusChunks[0].statusMessage,
          equals('Prefill: 10240/40863 tokens (25%, 59.8 tok/s, ETA ~8m 32s)'),
        );
        expect(statusChunks[0].textDelta, isEmpty);
        expect(
          statusChunks[1].statusMessage,
          equals(
            'Restored 34686 cached prefix tokens — prefilling 1208 new tokens...',
          ),
        );
        expect(statusChunks[1].textDelta, isEmpty);

        final done = chunks.lastWhere((c) => c.isDone);
        expect(done.finalResponse?.text, equals('Hello!'));
        expect(done.finalResponse?.hadReasoning, isFalse);
      },
    );

    test(
      'keeps throttled Model reasoning status and sets hadReasoning for normal reasoning_content',
      () async {
        final ssePayload = '${[
          'data: ${jsonEncode({
                'id': 'chatcmpl-rsn-1',
                'object': 'chat.completion.chunk',
                'created': 1766143000,
                'model': 'reasoner',
                'choices': [
                  {
                    'index': 0,
                    'delta': {'reasoning_content': 'Thinking deeply...'},
                    'finish_reason': null,
                  },
                ],
              })}',
          'data: ${jsonEncode({
                'id': 'chatcmpl-rsn-2',
                'object': 'chat.completion.chunk',
                'created': 1766143001,
                'model': 'reasoner',
                'choices': [
                  {
                    'index': 0,
                    'delta': {'content': 'Answer.'},
                    'finish_reason': 'stop',
                  },
                ],
              })}',
          'data: [DONE]',
        ].join('\n\n')}\n\n';

        LLMService.httpClientFactory = () => _FakeStreamHttpClient((_) async {
              return http.StreamedResponse(
                Stream.value(utf8.encode(ssePayload)),
                200,
                headers: {'content-type': 'text/event-stream'},
              );
            });

        const config = LlmConfig(
          provider: LlmProvider.openaiCompatible,
          baseUrl: 'http://127.0.0.1:8081/v1',
          model: 'reasoner',
          apiKey: '',
          useStreaming: true,
        );

        final chunks = await LLMService.generateStream(
          config: config,
          messages: [
            ChatMessage(
              id: 'u1',
              role: ChatRole.user,
              content: 'Think',
              timestamp: DateTime.now(),
            ),
          ],
          tools: const [],
        ).toList();

        expect(
          chunks.any((c) => c.statusMessage == 'Model reasoning...'),
          isTrue,
        );
        final done = chunks.lastWhere((c) => c.isDone);
        expect(done.finalResponse?.text, equals('Answer.'));
        expect(done.finalResponse?.hadReasoning, isTrue);
      },
    );
  });

  group('Todo #31: Deterministic Disk KV prefix & SSE keep-alive', () {
    test(
      'buildOpenAiTools produces byte-identical JSON regardless of tool or schema key insertion order',
      () {
        final toolsA = [
          const MCPTool(
            name: 'zebra_tool',
            description: 'Runs Z',
            inputSchema: {
              'type': 'object',
              'required': ['b', 'a'],
              'properties': {
                'z_prop': {'description': 'Z', 'type': 'string'},
                'a_prop': {'type': 'integer', 'description': 'A'},
              },
            },
          ),
          const MCPTool(
            name: 'alpha_tool',
            description: 'Runs A',
            inputSchema: {
              'properties': {
                'second': {'type': 'boolean'},
                'first': {'type': 'string'},
              },
            },
          ),
        ];
        final toolsB = [
          const MCPTool(
            name: 'alpha_tool',
            description: 'Runs A',
            inputSchema: {
              'properties': {
                'first': {'type': 'string'},
                'second': {'type': 'boolean'},
              },
            },
          ),
          const MCPTool(
            name: 'zebra_tool',
            description: 'Runs Z',
            inputSchema: {
              'properties': {
                'a_prop': {'description': 'A', 'type': 'integer'},
                'z_prop': {'type': 'string', 'description': 'Z'},
              },
              'required': ['b', 'a'],
              'type': 'object',
            },
          ),
        ];

        final jsonA = jsonEncode(
          LLMService.buildOpenAiTools(toolsA).map((t) => t.toJson()).toList(),
        );
        final jsonB = jsonEncode(
          LLMService.buildOpenAiTools(toolsB).map((t) => t.toJson()).toList(),
        );

        expect(jsonA, equals(jsonB));
        expect(
          jsonA.indexOf('alpha_tool'),
          lessThan(jsonA.indexOf('zebra_tool')),
        );
      },
    );

    test(
      'attachDynamicContextToUserTurn keeps leading system prompt static and prefixes the last user turn',
      () {
        final messages = [
          ChatMessage.system('Static system prompt'),
          ChatMessage.user('First question'),
          ChatMessage.assistant('First answer'),
          ChatMessage.user('Second question'),
        ];

        final updated = LLMService.attachDynamicContextToUserTurn(
          messages,
          'Current Date: 2026-12-20\nTimezone: Europe/Vienna',
        );

        expect(updated.first.role, equals(ChatRole.system));
        expect(updated.first.content, equals('Static system prompt'));
        expect(updated[1].content, equals('First question'));
        expect(
          updated.last.content,
          contains('[Runtime Context]\nCurrent Date: 2026-12-20'),
        );
        expect(updated.last.content, endsWith('Second question'));
      },
    );

    test(
      'SSE comment keep-alive pings and [Hypura] progress chunks prevent inactivity timeout across long prefill',
      () async {
        LLMService.clearCache();
        final sseCtrl = StreamController<List<int>>();

        LLMService.httpClientFactory = () => _FakeStreamHttpClient((_) async {
              return http.StreamedResponse(
                sseCtrl.stream,
                200,
                headers: {'content-type': 'text/event-stream'},
              );
            });

        const config = LlmConfig(
          provider: LlmProvider.openaiCompatible,
          baseUrl: 'http://127.0.0.1:8089/v1',
          model: 'qwen4-35b-a3b-q4_k_m',
          apiKey: '',
          useStreaming: true,
          timeoutSeconds: 1,
        );

        final streamFuture = LLMService.generateStream(
          config: config,
          messages: [ChatMessage.user('Prefill test')],
          tools: const [],
        ).toList();

        // Emit keep-alive comments & [Hypura] status lines totaling >1.0s
        await Future<void>.delayed(const Duration(milliseconds: 350));
        sseCtrl.add(utf8.encode(': keep-alive\n\n'));
        await Future<void>.delayed(const Duration(milliseconds: 350));
        sseCtrl.add(
          utf8.encode(
            'data: ${jsonEncode({
              'id': 'chatcmpl-ka-1',
              'object': 'chat.completion.chunk',
              'created': 1766143000,
              'model': 'qwen4-35b-a3b-q4_k_m',
              'choices': [
                {
                  'index': 0,
                  'delta': {
                    'reasoning_content': '[Hypura] Prefill: 4096/8192 tokens (50%)',
                  },
                  'finish_reason': null,
                },
              ],
            })}\n\n',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 450));
        sseCtrl.add(
          utf8.encode(
            'data: ${jsonEncode({
              'id': 'chatcmpl-ka-2',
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
        await sseCtrl.close();

        final chunks = await streamFuture;
        expect(
          chunks.any((c) => c.statusMessage == 'Prefill: 4096/8192 tokens (50%)'),
          isTrue,
        );
        final done = chunks.lastWhere((c) => c.isDone);
        expect(done.finalResponse?.text, equals('Done.'));
        expect(done.finalResponse?.hadReasoning, isFalse);
      },
    );
  });
}
