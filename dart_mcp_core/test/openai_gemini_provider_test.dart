import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

class _FakeStreamClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request)
      handler;

  _FakeStreamClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      handler(request);
}

void main() {
  tearDown(() {
    LLMService.httpClientFactory = null;
    LLMService.geminiTransientRetryDelay = const Duration(seconds: 1);
    LLMService.clearCache();
  });

  group('OpenAI provider fixes', () {
    test(
      'standard gpt-4o sends max_completion_tokens, temperature, trimmed key, and normalizes baseUrl',
      () async {
        Uri? capturedUrl;
        Map<String, String>? capturedHeaders;
        Map<String, dynamic>? capturedBody;

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedUrl = request.url;
          capturedHeaders = Map<String, String>.from(request.headers);
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 'chatcmpl-1',
              'object': 'chat.completion',
              'created': 1700000000,
              'model': 'gpt-4o',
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
        });

        final response = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.openai,
            model: 'gpt-4o',
            apiKey: '  sk-openai-test  ',
            baseUrl: 'https://api.openai.com',
            temperature: 0.2,
            maxTokens: 2048,
          ),
          messages: [ChatMessage.user('Say OK')],
          tools: const [],
        );

        expect(response.text, equals('OK'));
        expect(capturedUrl?.toString(), equals('https://api.openai.com/v1/chat/completions'));
        expect(
          capturedHeaders?['Authorization'] ?? capturedHeaders?['authorization'],
          equals('Bearer sk-openai-test'),
        );
        expect(capturedBody?['max_completion_tokens'], equals(2048));
        expect(capturedBody?.containsKey('max_tokens'), isFalse);
        expect(capturedBody?['temperature'], equals(0.2));
      },
    );

    test(
      'reasoning models (o3-mini, gpt-5) send max_completion_tokens and omit temperature/top_p',
      () async {
        final capturedBodies = <Map<String, dynamic>>[];

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'id': 'chatcmpl-r1',
              'object': 'chat.completion',
              'created': 1700000000,
              'model': 'o3-mini',
              'choices': [
                {
                  'index': 0,
                  'message': {'role': 'assistant', 'content': 'Done'},
                  'finish_reason': 'stop',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.openai,
            model: 'o3-mini',
            apiKey: 'sk-test',
            temperature: 0.2,
            topP: 0.9,
            maxTokens: 4096,
            reasoningEffort: 'high',
          ),
          messages: [ChatMessage.user('Think')],
          tools: const [],
        );

        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.openai,
            model: 'gpt-5',
            apiKey: 'sk-test',
            temperature: 0.3,
            topP: 0.95,
            maxTokens: 4096,
            reasoningEffort: 'none',
          ),
          messages: [ChatMessage.user('Fast reply')],
          tools: const [],
        );

        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            model: 'qwen2.5-7b-instruct',
            apiKey: 'sk-local',
            baseUrl: 'http://localhost:8000/v1',
            temperature: 0.4,
            maxTokens: 1024,
          ),
          messages: [ChatMessage.user('Local reply')],
          tools: const [],
        );

        final o3Body = capturedBodies[0];
        expect(o3Body['max_completion_tokens'], equals(4096));
        expect(o3Body.containsKey('max_tokens'), isFalse);
        expect(o3Body.containsKey('temperature'), isFalse);
        expect(o3Body.containsKey('top_p'), isFalse);
        expect(o3Body['reasoning_effort'], equals('high'));

        final gpt5NoneBody = capturedBodies[1];
        expect(gpt5NoneBody['max_completion_tokens'], equals(4096));
        expect(gpt5NoneBody['temperature'], equals(0.3));
        expect(gpt5NoneBody['top_p'], equals(0.95));
        expect(gpt5NoneBody['reasoning_effort'], equals('none'));

        final compatBody = capturedBodies[2];
        expect(compatBody['max_tokens'], equals(1024));
        expect(compatBody.containsKey('max_completion_tokens'), isFalse);
        expect(compatBody['temperature'], equals(0.4));
      },
    );

    test(
      'fetchModels normalizes OpenAI baseUrl and sends Bearer token',
      () async {
        Uri? capturedUrl;
        Map<String, String>? capturedHeaders;

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedUrl = request.url;
          capturedHeaders = Map<String, String>.from(request.headers);
          return http.Response(
            jsonEncode({
              'object': 'list',
              'data': [
                {'id': 'gpt-5'},
                {'id': 'gpt-4o-mini'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final models = await LLMService.fetchModels(
          const LlmConfig(
            provider: LlmProvider.openai,
            model: '',
            apiKey: 'sk-openai-models',
            baseUrl: 'https://api.openai.com/',
          ),
        );

        expect(capturedUrl?.toString(), equals('https://api.openai.com/v1/models'));
        expect(capturedHeaders?['Authorization'], equals('Bearer sk-openai-models'));
        expect(models, equals(['gpt-5', 'gpt-4o-mini']));
      },
    );
  });

  group('Gemini provider fixes', () {
    test(
      'generate sends x-goog-api-key header, normalizes baseUrl/model, omits empty tool schema properties, uses user role for tool responses, selects thinkingBudget vs thinkingLevel, and maps usage',
      () async {
        final capturedUrls = <Uri>[];
        final capturedHeaders = <Map<String, String>>[];
        final capturedBodies = <Map<String, dynamic>>[];

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedUrls.add(request.url);
          capturedHeaders.add(Map<String, String>.from(request.headers));
          capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {'text': 'Gemini reply'},
                    ],
                  },
                  'finishReason': 'STOP',
                },
              ],
              'usageMetadata': {
                'promptTokenCount': 15,
                'candidatesTokenCount': 7,
                'thoughtsTokenCount': 3,
                'totalTokenCount': 25,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final zeroParamTool = MCPTool(
          name: 'get_time',
          description: 'Gets current time',
          inputSchema: const {
            'type': 'object',
            'properties': <String, dynamic>{},
          },
        );

        final response25 = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.gemini,
            model: 'models/gemini-2.5-flash',
            apiKey: '  gm-key-123  ',
            baseUrl: 'https://proxy.example.com/v1beta/',
            reasoningEffort: 'medium',
          ),
          messages: [
            ChatMessage.user('What time is it?'),
            ChatMessage(
              id: 'call_1',
              role: ChatRole.assistant,
              type: MessageType.toolCall,
              content: '',
              toolName: 'get_time',
              toolArguments: const {},
              timestamp: DateTime(2026, 1, 1),
            ),
            ChatMessage(
              id: 'res_1',
              role: ChatRole.tool,
              type: MessageType.toolResponse,
              toolName: 'get_time',
              content: '12:00 UTC',
              timestamp: DateTime(2026, 1, 1),
            ),
          ],
          tools: [zeroParamTool],
        );

        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-3-flash-preview',
            apiKey: 'gm-key-123',
            reasoningEffort: 'medium',
          ),
          messages: [ChatMessage.user('Hi Gemini 3')],
          tools: const [],
        );

        expect(response25.text, equals('Gemini reply'));
        expect(response25.usage?.promptTokens, equals(15));
        expect(response25.usage?.completionTokens, equals(10));
        expect(response25.usage?.totalTokens, equals(25));

        expect(
          capturedUrls[0].toString(),
          equals('https://proxy.example.com/v1beta/models/gemini-2.5-flash:generateContent'),
        );
        expect(capturedUrls[0].queryParameters.containsKey('key'), isFalse);
        expect(
          capturedHeaders[0].entries
              .firstWhere((e) => e.key.toLowerCase() == 'x-goog-api-key')
              .value,
          equals('gm-key-123'),
        );

        final body25 = capturedBodies[0];
        final toolsJson = body25['tools'] as List<dynamic>;
        final fnDecl = (toolsJson.first as Map<String, dynamic>)['functionDeclarations']
            as List<dynamic>;
        expect((fnDecl.first as Map<String, dynamic>).containsKey('parameters'), isFalse);

        final contents = body25['contents'] as List<dynamic>;
        expect((contents[0] as Map)['role'], equals('user'));
        expect((contents[1] as Map)['role'], equals('model'));
        expect((contents[2] as Map)['role'], equals('user'));

        final thinking25 =
            ((body25['generationConfig'] as Map<String, dynamic>)['thinkingConfig'])
                as Map<String, dynamic>;
        expect(thinking25['thinkingBudget'], equals(8192));
        expect(thinking25.containsKey('thinkingLevel'), isFalse);

        final body3 = capturedBodies[1];
        final thinking3 =
            ((body3['generationConfig'] as Map<String, dynamic>)['thinkingConfig'])
                as Map<String, dynamic>;
        expect(thinking3['thinkingLevel'], equals('MEDIUM'));
        expect(thinking3.containsKey('thinkingBudget'), isFalse);
      },
    );

    test(
      'generateStream filters thought parts, emits reasoning heartbeat, and captures tool call & usage',
      () async {
        LLMService.httpClientFactory = () => _FakeStreamClient((req) async {
          final sse = [
            'data: ${jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {'text': 'Hidden thinking...', 'thought': true},
                    ],
                  },
                },
              ],
            })}\n\n',
            'data: ${jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {'text': 'Visible '},
                    ],
                  },
                },
              ],
            })}\n\n',
            'data: ${jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {
                        'functionCall': {
                          'name': 'lookup',
                          'args': {'q': 'dart'},
                        },
                      },
                    ],
                  },
                  'finishReason': 'STOP',
                },
              ],
              'usageMetadata': {
                'promptTokenCount': 20,
                'candidatesTokenCount': 6,
                'thoughtsTokenCount': 4,
                'totalTokenCount': 30,
              },
            })}\n\n',
          ].join();

          return http.StreamedResponse(
            Stream<List<int>>.fromIterable([utf8.encode(sse)]),
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        });

        final chunks = await LLMService.generateStream(
          config: const LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-2.5-pro',
            apiKey: 'gm-stream-key',
            thinking: true,
          ),
          messages: [ChatMessage.user('Search dart')],
          tools: const [],
        ).toList();

        expect(
          chunks.any((c) => c.statusMessage == 'Model reasoning...'),
          isTrue,
        );
        final doneChunk = chunks.last;
        expect(doneChunk.isDone, isTrue);
        expect(doneChunk.finalResponse?.text, equals('Visible '));
        expect(doneChunk.finalResponse?.toolCalls.length, equals(1));
        expect(doneChunk.finalResponse?.toolCalls.first.name, equals('lookup'));
        expect(doneChunk.finalResponse?.toolCalls.first.arguments, equals({'q': 'dart'}));
        expect(doneChunk.finalResponse?.usage?.totalTokens, equals(30));
      },
    );

    test(
      'fetchModels normalizes Gemini baseUrl with /v1beta and strips models/ prefix',
      () async {
        Uri? capturedUrl;
        Map<String, String>? capturedHeaders;

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedUrl = request.url;
          capturedHeaders = Map<String, String>.from(request.headers);
          return http.Response(
            jsonEncode({
              'models': [
                {'name': 'models/gemini-2.5-flash'},
                {'name': 'models/gemini-2.5-pro'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final models = await LLMService.fetchModels(
          const LlmConfig(
            provider: LlmProvider.gemini,
            model: '',
            apiKey: 'gm-models-key',
            baseUrl: 'https://generativelanguage.googleapis.com/v1beta/',
          ),
        );

        expect(
          capturedUrl?.toString(),
          equals('https://generativelanguage.googleapis.com/v1beta/models'),
        );
        expect(capturedHeaders?['x-goog-api-key'], equals('gm-models-key'));
        expect(models, equals(['gemini-2.5-flash', 'gemini-2.5-pro']));
      },
    );

    test(
      'preserves thoughtSignature from FunctionCallPart across generate, generateStream, ChatMessage JSON roundtrip, and echoes it back on next turn',
      () async {
        final rawSigBytes = utf8.encode('opaque-sig-token-123');
        final expectedSigB64 = base64Encode(rawSigBytes);
        final capturedBodies = <Map<String, dynamic>>[];

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {
                        'functionCall': {
                          'name': 'get_weather_forecast',
                          'args': {'city': 'Vienna'},
                        },
                        'thoughtSignature': expectedSigB64,
                      },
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

        final turn1Resp = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-3.8-flash',
            apiKey: 'gm-sig-key',
          ),
          messages: [ChatMessage.user('Weather in Vienna?')],
          tools: const [],
        );

        expect(turn1Resp.toolCalls, hasLength(1));
        expect(turn1Resp.toolCalls.first.thoughtSignature, equals(expectedSigB64));

        // Roundtrip through ChatMessage JSON
        final savedToolCallMsg = ChatMessage(
          id: turn1Resp.toolCalls.first.id,
          content: 'Calling tool',
          role: ChatRole.assistant,
          type: MessageType.toolCall,
          toolName: turn1Resp.toolCalls.first.name,
          toolArguments: turn1Resp.toolCalls.first.arguments,
          thoughtSignature: turn1Resp.toolCalls.first.thoughtSignature,
          timestamp: DateTime(2026, 1, 1),
        );
        final restoredMsg = ChatMessage.fromJson(savedToolCallMsg.toJson());
        expect(restoredMsg.thoughtSignature, equals(expectedSigB64));

        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-3.8-flash',
            apiKey: 'gm-sig-key',
          ),
          messages: [
            ChatMessage.user('Weather in Vienna?'),
            restoredMsg,
            ChatMessage(
              id: 'res_sig_1',
              role: ChatRole.tool,
              type: MessageType.toolResponse,
              toolName: 'get_weather_forecast',
              content: '18C Sunny',
              timestamp: DateTime(2026, 1, 1),
            ),
          ],
          tools: const [],
        );

        final turn2Contents = capturedBodies[1]['contents'] as List<dynamic>;
        final modelTurnParts =
            (turn2Contents[1] as Map<String, dynamic>)['parts'] as List<dynamic>;
        final echoedPart = modelTurnParts.first as Map<String, dynamic>;
        expect(echoedPart['thoughtSignature'], equals(expectedSigB64));

        // Also verify streamGenerateContent preserves thoughtSignature
        LLMService.clearCache();
        LLMService.httpClientFactory = () => _FakeStreamClient((req) async {
          final sse =
              'data: ${jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'role': 'model',
                      'parts': [
                        {
                          'functionCall': {
                            'name': 'get_weather_forecast',
                            'args': {'city': 'Graz'},
                          },
                          'thoughtSignature': expectedSigB64,
                        },
                      ],
                    },
                    'finishReason': 'STOP',
                  },
                ],
              })}\n\n';
          return http.StreamedResponse(
            Stream<List<int>>.fromIterable([utf8.encode(sse)]),
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        });

        final streamChunks = await LLMService.generateStream(
          config: const LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-3.8-flash',
            apiKey: 'gm-sig-key',
            useStreaming: true,
          ),
          messages: [ChatMessage.user('Weather in Graz?')],
          tools: const [],
        ).toList();
        expect(
          streamChunks.last.finalResponse?.toolCalls.first.thoughtSignature,
          equals(expectedSigB64),
        );
      },
    );

    test(
      'attaches skip_thought_signature_validator on first legacy/cross-provider tool call and omits on parallel sibling',
      () async {
        Map<String, dynamic>? capturedBody;

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {'text': 'All done'},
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
            provider: LlmProvider.gemini,
            model: 'gemini-3.8-flash',
            apiKey: 'gm-fallback-key',
          ),
          messages: [
            ChatMessage.user('Check two cities'),
            ChatMessage(
              id: 'call_a',
              content: '',
              role: ChatRole.assistant,
              type: MessageType.toolCall,
              toolName: 'tool_a',
              toolArguments: const {'city': 'Vienna'},
              timestamp: DateTime(2026, 1, 1),
            ),
            ChatMessage(
              id: 'call_b',
              content: '',
              role: ChatRole.assistant,
              type: MessageType.toolCall,
              toolName: 'tool_b',
              toolArguments: const {'city': 'Linz'},
              timestamp: DateTime(2026, 1, 1),
            ),
            ChatMessage(
              id: 'res_a',
              role: ChatRole.tool,
              type: MessageType.toolResponse,
              toolName: 'tool_a',
              content: '18C',
              timestamp: DateTime(2026, 1, 1),
            ),
            ChatMessage(
              id: 'res_b',
              role: ChatRole.tool,
              type: MessageType.toolResponse,
              toolName: 'tool_b',
              content: '17C',
              timestamp: DateTime(2026, 1, 1),
            ),
          ],
          tools: const [],
        );

        final contents = capturedBody!['contents'] as List<dynamic>;
        final modelParts =
            (contents[1] as Map<String, dynamic>)['parts'] as List<dynamic>;
        expect(modelParts, hasLength(2));
        final firstPart = modelParts[0] as Map<String, dynamic>;
        final secondPart = modelParts[1] as Map<String, dynamic>;

        expect(
          firstPart['thoughtSignature'],
          equals(base64Encode(utf8.encode('skip_thought_signature_validator'))),
        );
        expect(secondPart.containsKey('thoughtSignature'), isFalse);
      },
    );

    test(
      'respects explicit /v1 baseUrl for Gemini generate and fetchModels',
      () async {
        final capturedUrls = <Uri>[];

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedUrls.add(request.url);
          if (request.url.path.endsWith('/models')) {
            return http.Response(
              jsonEncode({
                'models': [
                  {'name': 'models/gemini-2.5-flash'},
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {'text': 'v1 ok'},
                    ],
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        const cfg = LlmConfig(
          provider: LlmProvider.gemini,
          model: 'gemini-2.5-flash',
          apiKey: 'gm-v1-key',
          baseUrl: 'https://generativelanguage.googleapis.com/v1',
        );

        final models = await LLMService.fetchModels(cfg);
        final resp = await LLMService.generate(
          config: cfg,
          messages: [ChatMessage.user('Ping v1')],
          tools: const [],
        );

        expect(models, equals(['gemini-2.5-flash']));
        expect(resp.text, equals('v1 ok'));
        expect(
          capturedUrls[0].toString(),
          equals('https://generativelanguage.googleapis.com/v1/models'),
        );
        expect(
          capturedUrls[1].toString(),
          equals(
            'https://generativelanguage.googleapis.com/v1/models/gemini-2.5-flash:generateContent',
          ),
        );
      },
    );

    test(
      'retries transient HTTP 503 on Gemini generate and generateStream and succeeds',
      () async {
        LLMService.geminiTransientRetryDelay = Duration.zero;
        var genAttempts = 0;

        LLMService.httpClientFactory = () => MockClient((request) async {
          genAttempts++;
          if (genAttempts < 3) {
            return http.Response(
              jsonEncode({
                'error': {
                  'code': 503,
                  'message': 'This model is currently experiencing high demand.',
                  'status': 'UNAVAILABLE',
                },
              }),
              503,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {'text': 'Recovered after 503'},
                    ],
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final genResp = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-3.8-flash',
            apiKey: 'gm-503-key',
          ),
          messages: [ChatMessage.user('Retry me')],
          tools: const [],
        );

        expect(genAttempts, equals(3));
        expect(genResp.text, equals('Recovered after 503'));

        LLMService.clearCache();
        var streamAttempts = 0;
        LLMService.httpClientFactory = () => _FakeStreamClient((req) async {
          streamAttempts++;
          if (streamAttempts == 1) {
            return http.StreamedResponse(
              Stream.value(
                utf8.encode(
                  jsonEncode({
                    'error': {
                      'code': 503,
                      'message':
                          'This model is currently experiencing high demand.',
                      'status': 'UNAVAILABLE',
                    },
                  }),
                ),
              ),
              503,
              headers: {'content-type': 'application/json'},
            );
          }
          final sse =
              'data: ${jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'role': 'model',
                      'parts': [
                        {'text': 'Stream recovered'},
                      ],
                    },
                    'finishReason': 'STOP',
                  },
                ],
              })}\n\n';
          return http.StreamedResponse(
            Stream.value(utf8.encode(sse)),
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        });

        final chunks = await LLMService.generateStream(
          config: const LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-3.8-flash',
            apiKey: 'gm-503-key',
            useStreaming: true,
          ),
          messages: [ChatMessage.user('Retry stream')],
          tools: const [],
        ).toList();

        expect(streamAttempts, equals(2));
        expect(chunks.last.finalResponse?.text, equals('Stream recovered'));
      },
    );

    test(
      'OpenAI preserves msg.content with image-only ChatMessage.parts and sniffs MIME magic bytes',
      () async {
        final pngBytes = Uint8List.fromList([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
          0x00, 0x00, 0x00, 0x0D,
        ]);
        Map<String, dynamic>? capturedBody;

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 'chatcmpl-mm',
              'object': 'chat.completion',
              'created': 1700000000,
              'model': 'gpt-4o',
              'choices': [
                {
                  'index': 0,
                  'message': {'role': 'assistant', 'content': 'Inspected'},
                  'finish_reason': 'stop',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final resp = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.openai,
            model: 'gpt-4o',
            apiKey: 'sk-test-mm',
          ),
          messages: [
            ChatMessage.user(
              'Check contrast ratios',
              parts: [
                ImagePart.fromBytes(pngBytes, mimeType: 'image/jpeg'),
              ],
            ),
          ],
          tools: const [],
        );

        expect(resp.text, equals('Inspected'));
        final msgs = capturedBody?['messages'] as List?;
        final content = (msgs!.first as Map)['content'] as List;
        expect(content, hasLength(2));
        expect((content[0] as Map)['type'], equals('text'));
        expect((content[0] as Map)['text'], equals('Check contrast ratios'));
        expect((content[1] as Map)['type'], equals('image_url'));
        expect(
          (((content[1] as Map)['image_url'] as Map)['url'] as String),
          startsWith('data:image/png;base64,'),
        );
      },
    );

    test(
      'Gemini forwards ImagePart (base64 & bytes), DocumentPart, and AudioPart from ChatMessage.parts',
      () async {
        final pngBytes = Uint8List.fromList([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
          0x00, 0x00, 0x00, 0x0D,
        ]);
        final jpegBytes = Uint8List.fromList([
          0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46,
          0x49, 0x46, 0x00, 0x01,
        ]);
        final audioBytes = Uint8List.fromList([0x52, 0x49, 0x46, 0x46, 0x00]);
        Map<String, dynamic>? capturedBody;

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'role': 'model',
                    'parts': [
                      {'text': 'All media received'},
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

        final resp = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-3.8-flash',
            apiKey: 'gm-mm-key',
          ),
          messages: [
            ChatMessage.user(
              'Analyze all staged parts',
              parts: [
                ImagePart.fromBase64(
                  base64Encode(pngBytes),
                  mimeType: 'image/jpeg',
                ),
                ImagePart.fromBytes(jpegBytes, mimeType: 'image/png'),
                const DocumentPart(
                  fileName: 'notes.md',
                  mimeType: 'text/markdown',
                  textContent: '# Notes',
                ),
                AudioPart(
                  base64: base64Encode(audioBytes),
                  mimeType: 'audio/wav',
                ),
              ],
              attachments: [
                MessageAttachment(
                  id: 'att1',
                  name: 'dup.png',
                  path: '',
                  bytes: pngBytes,
                  mimeType: 'image/png',
                ),
              ],
            ),
          ],
          tools: const [],
        );

        expect(resp.text, equals('All media received'));
        final contents = capturedBody?['contents'] as List?;
        expect(contents, hasLength(1));
        final parts = (contents!.first as Map)['parts'] as List;
        expect(
          parts.any((p) => (p as Map)['text'] == 'Analyze all staged parts'),
          isTrue,
        );
        expect(
          parts.any(
            (p) => (p as Map)['text']?.toString().contains('[Document: notes.md]') == true,
          ),
          isTrue,
        );
        final inlineDataParts =
            parts.where((p) => (p as Map).containsKey('inlineData')).toList();
        // 2 deduplicated images + 1 audio
        expect(inlineDataParts, hasLength(3));
        expect(
          ((inlineDataParts[0] as Map)['inlineData'] as Map)['mimeType'],
          equals('image/png'),
        );
        expect(
          ((inlineDataParts[1] as Map)['inlineData'] as Map)['mimeType'],
          equals('image/jpeg'),
        );
        expect(
          ((inlineDataParts[2] as Map)['inlineData'] as Map)['mimeType'],
          equals('audio/wav'),
        );
      },
    );
  });
}
