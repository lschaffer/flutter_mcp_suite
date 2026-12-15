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
    LLMService.clearCache();
  });

  group('Anthropic Claude provider fixes', () {
    test(
      'generate sends legacy anthropic-version 2023-06-01, x-api-key, normalizes /v1 baseUrl, and allows temperature',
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
              'id': 'msg_01abc',
              'type': 'message',
              'role': 'assistant',
              'model': 'claude-sonnet-4-6',
              'content': [
                {'type': 'text', 'text': 'OK'},
              ],
              'stop_reason': 'end_turn',
              'usage': {'input_tokens': 10, 'output_tokens': 2},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final response = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-sonnet-4-6',
            apiKey: 'sk-ant-test-key',
            baseUrl: 'https://api.anthropic.com/v1',
            temperature: 0.2,
            maxTokens: 8192,
          ),
          messages: [
            ChatMessage.user('Respond with OK'),
          ],
          tools: const [],
        );

        expect(response.text, equals('OK'));
        expect(capturedUrl?.path, equals('/v1/messages'));
        expect(
          capturedHeaders?.entries
              .firstWhere((e) => e.key.toLowerCase() == 'anthropic-version')
              .value,
          equals('2023-06-01'),
        );
        expect(
          capturedHeaders?.entries
              .firstWhere((e) => e.key.toLowerCase() == 'x-api-key')
              .value,
          equals('sk-ant-test-key'),
        );
        expect(
          capturedHeaders?.entries
              .firstWhere(
                (e) =>
                    e.key.toLowerCase() ==
                    'anthropic-dangerous-direct-browser-access',
              )
              .value,
          equals('true'),
        );
        expect(capturedBody?['temperature'], equals(0.2));
        expect(capturedBody?['max_tokens'], equals(8192));
        expect(capturedBody?.containsKey('top_p'), isFalse);
      },
    );

    test(
      'generate omits temperature, top_p, and top_k when thinking is enabled',
      () async {
        Map<String, dynamic>? capturedBody;

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 'msg_02think',
              'type': 'message',
              'role': 'assistant',
              'model': 'claude-sonnet-4-6',
              'content': [
                {'type': 'thinking', 'thinking': 'Step 1...'},
                {'type': 'text', 'text': 'Done'},
              ],
              'stop_reason': 'end_turn',
              'usage': {'input_tokens': 12, 'output_tokens': 5},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final response = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-sonnet-4-6',
            apiKey: 'sk-ant-test-key',
            temperature: 0.2,
            topP: 0.9,
            topK: 40,
            thinking: true,
            reasoningEffort: 'medium',
          ),
          messages: [ChatMessage.user('Solve carefully')],
          tools: const [],
        );

        expect(response.text, equals('Done'));
        expect(capturedBody?.containsKey('temperature'), isFalse);
        expect(capturedBody?.containsKey('top_p'), isFalse);
        expect(capturedBody?.containsKey('top_k'), isFalse);
        expect(capturedBody?['thinking'], equals({'type': 'adaptive'}));
        expect(capturedBody?['output_config'], equals({'effort': 'medium'}));
      },
    );

    test(
      'generate with topP omits temperature so Claude 4.x never receives both',
      () async {
        Map<String, dynamic>? capturedBody;

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 'msg_03topp',
              'type': 'message',
              'role': 'assistant',
              'model': 'claude-sonnet-4-6',
              'content': [
                {'type': 'text', 'text': 'Hello'},
              ],
              'stop_reason': 'end_turn',
              'usage': {'input_tokens': 5, 'output_tokens': 1},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-sonnet-4-6',
            apiKey: 'sk-ant-test-key',
            temperature: 0.3,
            topP: 0.9,
          ),
          messages: [ChatMessage.user('Hi')],
          tools: const [],
        );

        expect(capturedBody?['top_p'], equals(0.9));
        expect(capturedBody?.containsKey('temperature'), isFalse);
      },
    );

    test(
      'generateStream handles ThinkingDelta heartbeat, TextDelta, and ToolUseBlock',
      () async {
        LLMService.httpClientFactory = () => _FakeStreamClient((req) async {
          final sse = [
            'event: message_start\ndata: ${jsonEncode({
              'type': 'message_start',
              'message': {
                'id': 'msg_stream_1',
                'type': 'message',
                'role': 'assistant',
                'model': 'claude-sonnet-4-6',
                'content': [],
                'stop_reason': null,
                'usage': {'input_tokens': 10, 'output_tokens': 0},
              },
            })}\n\n',
            'event: content_block_start\ndata: ${jsonEncode({
              'type': 'content_block_start',
              'index': 0,
              'content_block': {'type': 'thinking', 'thinking': ''},
            })}\n\n',
            'event: content_block_delta\ndata: ${jsonEncode({
              'type': 'content_block_delta',
              'index': 0,
              'delta': {'type': 'thinking_delta', 'thinking': 'Let me think...'},
            })}\n\n',
            'event: content_block_stop\ndata: ${jsonEncode({
              'type': 'content_block_stop',
              'index': 0,
            })}\n\n',
            'event: content_block_start\ndata: ${jsonEncode({
              'type': 'content_block_start',
              'index': 1,
              'content_block': {'type': 'text', 'text': ''},
            })}\n\n',
            'event: content_block_delta\ndata: ${jsonEncode({
              'type': 'content_block_delta',
              'index': 1,
              'delta': {'type': 'text_delta', 'text': 'Checking file.'},
            })}\n\n',
            'event: content_block_stop\ndata: ${jsonEncode({
              'type': 'content_block_stop',
              'index': 1,
            })}\n\n',
            'event: content_block_start\ndata: ${jsonEncode({
              'type': 'content_block_start',
              'index': 2,
              'content_block': {
                'type': 'tool_use',
                'id': 'toolu_01',
                'name': 'fs_read_file',
                'input': <String, dynamic>{},
              },
            })}\n\n',
            'event: content_block_delta\ndata: ${jsonEncode({
              'type': 'content_block_delta',
              'index': 2,
              'delta': {
                'type': 'input_json_delta',
                'partial_json': '{"path":"README.md"}',
              },
            })}\n\n',
            'event: content_block_stop\ndata: ${jsonEncode({
              'type': 'content_block_stop',
              'index': 2,
            })}\n\n',
            'event: message_delta\ndata: ${jsonEncode({
              'type': 'message_delta',
              'delta': {'stop_reason': 'tool_use'},
              'usage': {'output_tokens': 25},
            })}\n\n',
            'event: message_stop\ndata: ${jsonEncode({'type': 'message_stop'})}\n\n',
          ].join();

          return http.StreamedResponse(
            Stream.value(utf8.encode(sse)),
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        });

        final chunks = await LLMService.generateStream(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-sonnet-4-6',
            apiKey: 'sk-ant-test-key',
            baseUrl: 'https://api.anthropic.com/v1',
            thinking: true,
            useStreaming: true,
          ),
          messages: [ChatMessage.user('Read README.md')],
          tools: const [
            MCPTool(
              name: 'fs_read_file',
              description: 'Read a file',
              inputSchema: {
                'type': 'object',
                'properties': {'path': {'type': 'string'}},
              },
            ),
          ],
        ).toList();

        expect(
          chunks.any((c) => c.statusMessage == 'Model reasoning...'),
          isTrue,
        );
        final finalResp = chunks.lastWhere((c) => c.isDone).finalResponse!;
        expect(finalResp.text, equals('Checking file.'));
        expect(finalResp.toolCalls, hasLength(1));
        expect(finalResp.toolCalls.first.id, equals('toolu_01'));
        expect(finalResp.toolCalls.first.name, equals('fs_read_file'));
        expect(
          finalResp.toolCalls.first.arguments,
          equals({'path': 'README.md'}),
        );
      },
    );

    test(
      'fetchModels for Claude sends x-api-key + anthropic-version and normalizes /v1 baseUrl',
      () async {
        Uri? capturedUrl;
        Map<String, String>? capturedHeaders;

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedUrl = request.url;
          capturedHeaders = Map<String, String>.from(request.headers);
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'claude-sonnet-4-6', 'type': 'model'},
                {'id': 'claude-opus-4-6', 'type': 'model'},
                {'id': 'claude-haiku-4-5', 'type': 'model'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final models = await LLMService.fetchModels(
          const LlmConfig(
            provider: LlmProvider.claude,
            model: '',
            apiKey: 'sk-ant-models-key',
            baseUrl: 'https://api.anthropic.com/v1',
          ),
        );

        expect(
          capturedUrl.toString(),
          equals('https://api.anthropic.com/v1/models?limit=100'),
        );
        expect(capturedHeaders?['x-api-key'], equals('sk-ant-models-key'));
        expect(capturedHeaders?['anthropic-version'], equals('2023-06-01'));
        expect(
          capturedHeaders?['anthropic-dangerous-direct-browser-access'],
          equals('true'),
        );
        expect(capturedHeaders?.containsKey('Authorization'), isFalse);
        expect(
          models,
          equals([
            'claude-sonnet-4-6',
            'claude-opus-4-6',
            'claude-haiku-4-5',
          ]),
        );
      },
    );

    test(
      'omits temperature, top_p, and top_k upfront for Claude 4.7+ and 5.x models while keeping temperature on 4.0-4.6',
      () async {
        final capturedBodies = <Map<String, dynamic>>[];

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'id': 'msg_ver',
              'type': 'message',
              'role': 'assistant',
              'model': 'claude-haiku-5-5',
              'content': [
                {'type': 'text', 'text': 'OK'},
              ],
              'stop_reason': 'end_turn',
              'usage': {'input_tokens': 5, 'output_tokens': 1},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        for (final model in [
          'claude-haiku-5-5',
          'claude-opus-4-7',
          'claude-sonnet-4-20250514',
        ]) {
          await LLMService.generate(
            config: LlmConfig(
              provider: LlmProvider.claude,
              model: model,
              apiKey: 'sk-ant-test',
              temperature: 0.2,
              topK: 40,
            ),
            messages: [ChatMessage.user('Hi')],
            tools: const [],
          );
        }

        // claude-haiku-5-5 -> sampling omitted upfront
        expect(capturedBodies[0].containsKey('temperature'), isFalse);
        expect(capturedBodies[0].containsKey('top_p'), isFalse);
        expect(capturedBodies[0].containsKey('top_k'), isFalse);

        // claude-opus-4-7 -> sampling omitted upfront
        expect(capturedBodies[1].containsKey('temperature'), isFalse);
        expect(capturedBodies[1].containsKey('top_p'), isFalse);
        expect(capturedBodies[1].containsKey('top_k'), isFalse);

        // claude-sonnet-4-20250514 -> sampling still sent
        expect(capturedBodies[2]['temperature'], equals(0.2));
        expect(capturedBodies[2]['top_k'], equals(40));
      },
    );

    test(
      'retries once without sampling parameters if an unversioned Claude model returns 400 deprecated error on generate and generateStream',
      () async {
        final generateBodies = <Map<String, dynamic>>[];
        var genAttempt = 0;

        LLMService.httpClientFactory = () => MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          generateBodies.add(body);
          genAttempt++;
          if (genAttempt == 1) {
            return http.Response(
              jsonEncode({
                'type': 'error',
                'error': {
                  'type': 'invalid_request_error',
                  'message': '`temperature` is deprecated for this model.',
                },
              }),
              400,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({
              'id': 'msg_retry_ok',
              'type': 'message',
              'role': 'assistant',
              'model': 'claude-latest',
              'content': [
                {'type': 'text', 'text': 'Recovered'},
              ],
              'stop_reason': 'end_turn',
              'usage': {'input_tokens': 5, 'output_tokens': 2},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final genResp = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-latest',
            apiKey: 'sk-ant-retry',
            temperature: 0.2,
          ),
          messages: [ChatMessage.user('Test')],
          tools: const [],
        );

        expect(genResp.text, equals('Recovered'));
        expect(generateBodies, hasLength(2));
        expect(generateBodies[0]['temperature'], equals(0.2));
        expect(generateBodies[1].containsKey('temperature'), isFalse);

        LLMService.clearCache();
        final streamBodies = <Map<String, dynamic>>[];
        var streamAttempt = 0;

        LLMService.httpClientFactory = () => _FakeStreamClient((req) async {
          final bytes = await req.finalize().expand((e) => e).toList();
          final body = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
          streamBodies.add(body);
          streamAttempt++;
          if (streamAttempt == 1) {
            return http.StreamedResponse(
              Stream.value(
                utf8.encode(
                  jsonEncode({
                    'type': 'error',
                    'error': {
                      'type': 'invalid_request_error',
                      'message': '`temperature` is deprecated for this model.',
                    },
                  }),
                ),
              ),
              400,
              headers: {'content-type': 'application/json'},
            );
          }
          final sse = [
            'event: message_start\ndata: ${jsonEncode({
              'type': 'message_start',
              'message': {
                'id': 'msg_stream_retry',
                'type': 'message',
                'role': 'assistant',
                'model': 'claude-latest',
                'content': [],
                'stop_reason': null,
                'usage': {'input_tokens': 5, 'output_tokens': 0},
              },
            })}\n\n',
            'event: content_block_delta\ndata: ${jsonEncode({
              'type': 'content_block_delta',
              'index': 0,
              'delta': {'type': 'text_delta', 'text': 'Stream OK'},
            })}\n\n',
            'event: message_stop\ndata: ${jsonEncode({'type': 'message_stop'})}\n\n',
          ].join();
          return http.StreamedResponse(
            Stream.value(utf8.encode(sse)),
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        });

        final chunks = await LLMService.generateStream(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-latest',
            apiKey: 'sk-ant-retry',
            temperature: 0.2,
            useStreaming: true,
          ),
          messages: [ChatMessage.user('Stream test')],
          tools: const [],
        ).toList();

        expect(chunks.last.finalResponse?.text, equals('Stream OK'));
        expect(streamBodies, hasLength(2));
        expect(streamBodies[0]['temperature'], equals(0.2));
        expect(streamBodies[1].containsKey('temperature'), isFalse);
      },
    );

    test(
      'generate and stream forward ImagePart (bytes & base64) and DocumentPart with magic-byte MIME sniffing and dedup',
      () async {
        // PNG header bytes mislabeled as image/jpeg -> should sniff as image/png
        final pngBytes = Uint8List.fromList([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
          0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        ]);
        // JPEG header bytes
        final jpegBytes = Uint8List.fromList([
          0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46,
          0x49, 0x46, 0x00, 0x01,
        ]);
        final jpegB64 = base64Encode(jpegBytes);

        Map<String, dynamic>? capturedGenerateBody;
        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedGenerateBody =
              jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 'msg_mm_1',
              'type': 'message',
              'role': 'assistant',
              'model': 'claude-haiku-4-5',
              'content': [
                {'type': 'text', 'text': 'Saw both images'},
              ],
              'stop_reason': 'end_turn',
              'usage': {'input_tokens': 10, 'output_tokens': 4},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final userMessage = ChatMessage.user(
          'Analyze screenshot',
          parts: [
            ImagePart.fromBytes(pngBytes, mimeType: 'image/jpeg'),
            ImagePart.fromBase64(jpegB64, mimeType: 'image/png'),
            const DocumentPart(
              fileName: 'spec.md',
              mimeType: 'text/markdown',
              textContent: '# UI Spec',
            ),
          ],
          attachments: [
            MessageAttachment(
              id: 'att_dup',
              name: 'dup.png',
              path: '',
              bytes: pngBytes,
              mimeType: 'image/jpeg',
            ),
          ],
        );

        final genResp = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-haiku-4-5',
            apiKey: 'sk-ant-mm',
          ),
          messages: [userMessage],
          tools: const [],
        );

        expect(genResp.text, equals('Saw both images'));
        final msgs = capturedGenerateBody?['messages'] as List?;
        expect(msgs, hasLength(1));
        final content = (msgs!.first as Map)['content'] as List;
        final textBlocks =
            content.where((b) => (b as Map)['type'] == 'text').toList();
        final imageBlocks =
            content.where((b) => (b as Map)['type'] == 'image').toList();
        expect(
          textBlocks.any((b) => (b as Map)['text'] == 'Analyze screenshot'),
          isTrue,
        );
        expect(
          textBlocks.any(
            (b) => (b as Map)['text'].toString().contains('[Document: spec.md]'),
          ),
          isTrue,
        );
        // pngBytes duplicate across parts + attachments must be deduplicated
        expect(imageBlocks, hasLength(2));
        expect(
          ((imageBlocks[0] as Map)['source'] as Map)['media_type'],
          equals('image/png'),
        );
        expect(
          ((imageBlocks[1] as Map)['source'] as Map)['media_type'],
          equals('image/jpeg'),
        );

        LLMService.clearCache();
        Map<String, dynamic>? capturedStreamBody;
        LLMService.httpClientFactory = () => _FakeStreamClient((req) async {
          final bytes = await req.finalize().expand((e) => e).toList();
          capturedStreamBody =
              jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
          final sse = [
            'event: message_start\ndata: ${jsonEncode({
              'type': 'message_start',
              'message': {
                'id': 'msg_mm_stream',
                'type': 'message',
                'role': 'assistant',
                'model': 'claude-haiku-4-5',
                'content': [],
                'stop_reason': null,
                'usage': {'input_tokens': 10, 'output_tokens': 0},
              },
            })}\n\n',
            'event: content_block_delta\ndata: ${jsonEncode({
              'type': 'content_block_delta',
              'index': 0,
              'delta': {'type': 'text_delta', 'text': 'Stream OK'},
            })}\n\n',
            'event: message_stop\ndata: ${jsonEncode({'type': 'message_stop'})}\n\n',
          ].join();
          return http.StreamedResponse(
            Stream.value(utf8.encode(sse)),
            200,
            headers: {'content-type': 'text/event-stream'},
          );
        });

        final chunks = await LLMService.generateStream(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-haiku-4-5',
            apiKey: 'sk-ant-mm',
            useStreaming: true,
          ),
          messages: [userMessage],
          tools: const [],
        ).toList();

        expect(chunks.last.finalResponse?.text, equals('Stream OK'));
        final streamMsgs = capturedStreamBody?['messages'] as List?;
        final streamContent = (streamMsgs!.first as Map)['content'] as List;
        final streamImages =
            streamContent.where((b) => (b as Map)['type'] == 'image').toList();
        expect(streamImages, hasLength(2));
      },
    );

    test(
      'converts orphan ChatRole.tool messages and leading assistant messages cleanly without invalid tool_result blocks',
      () async {
        final capturedBodies = <Map<String, dynamic>>[];

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'id': 'msg_orphan',
              'type': 'message',
              'role': 'assistant',
              'model': 'claude-haiku-5-5',
              'content': [
                {'type': 'text', 'text': 'Handled safely'},
              ],
              'stop_reason': 'end_turn',
              'usage': {'input_tokens': 10, 'output_tokens': 3},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-haiku-5-5',
            apiKey: 'sk-ant-test',
          ),
          messages: [
            ChatMessage.user('Initial prompt'),
            ChatMessage(
              id: 'orphan_1',
              content: 'orphan file output',
              role: ChatRole.tool,
              type: MessageType.toolResponse,
              toolName: 'fs_read_file',
              timestamp: DateTime.now(),
            ),
            ChatMessage.user('Continue'),
          ],
          tools: const [],
        );

        final msgs1 = capturedBodies[0]['messages'] as List;
        expect(msgs1, hasLength(1));
        expect((msgs1[0] as Map)['role'], equals('user'));
        final content1 = (msgs1[0] as Map)['content'] as List;
        expect(
          content1.any((b) => (b as Map)['type'] == 'tool_result'),
          isFalse,
        );
        expect(
          content1.any(
            (b) =>
                (b as Map)['type'] == 'text' &&
                (b['text'] as String).contains(
                  '[Tool result (fs_read_file): orphan file output]',
                ),
          ),
          isTrue,
        );

        // Trimmed history starting with assistant(toolCall) + tool + user
        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-haiku-5-5',
            apiKey: 'sk-ant-test',
          ),
          messages: [
            ChatMessage(
              id: 'lead_call_1',
              content: '',
              role: ChatRole.assistant,
              type: MessageType.toolCall,
              toolName: 'fs_list_dir',
              toolArguments: const {'path': '.'},
              timestamp: DateTime.now(),
            ),
            ChatMessage(
              id: 'lead_call_1',
              content: 'main.dart',
              role: ChatRole.tool,
              type: MessageType.toolResponse,
              toolName: 'fs_list_dir',
              timestamp: DateTime.now(),
            ),
            ChatMessage.user('Summarize main.dart'),
          ],
          tools: const [],
        );

        final msgs2 = capturedBodies[1]['messages'] as List;
        expect((msgs2.first as Map)['role'], equals('user'));
        final firstContent = (msgs2.first as Map)['content'] as List;
        expect(
          firstContent.any((b) => (b as Map)['type'] == 'tool_result'),
          isFalse,
        );
        expect(
          firstContent.any(
            (b) =>
                (b as Map)['type'] == 'text' &&
                (b['text'] as String).contains('main.dart'),
          ),
          isTrue,
        );
      },
    );

    test(
      'injects synthetic tool_result for interrupted assistant tool_use followed by user message while preserving valid pairs',
      () async {
        final capturedBodies = <Map<String, dynamic>>[];

        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'id': 'msg_pair',
              'type': 'message',
              'role': 'assistant',
              'model': 'claude-haiku-5-5',
              'content': [
                {'type': 'text', 'text': 'OK'},
              ],
              'stop_reason': 'end_turn',
              'usage': {'input_tokens': 10, 'output_tokens': 2},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        // 1. Interrupted assistant(toolCall) followed directly by user prompt
        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-haiku-5-5',
            apiKey: 'sk-ant-test',
          ),
          messages: [
            ChatMessage.user('Inspect file'),
            ChatMessage(
              id: 'toolu_abort_1',
              content: '',
              role: ChatRole.assistant,
              type: MessageType.toolCall,
              toolName: 'fs_read_file',
              toolArguments: const {'path': 'a.dart'},
              timestamp: DateTime.now(),
            ),
            ChatMessage.user('Never mind, do something else'),
          ],
          tools: const [],
        );

        final interruptedMsgs = capturedBodies[0]['messages'] as List;
        expect(interruptedMsgs, hasLength(3));
        expect((interruptedMsgs[1] as Map)['role'], equals('assistant'));
        expect((interruptedMsgs[2] as Map)['role'], equals('user'));
        final userFollowUpBlocks =
            (interruptedMsgs[2] as Map)['content'] as List;
        final syntheticResult = userFollowUpBlocks.first as Map;
        expect(syntheticResult['type'], equals('tool_result'));
        expect(syntheticResult['tool_use_id'], equals('toolu_abort_1'));
        expect(
          syntheticResult.toString(),
          contains('Tool call interrupted before completion.'),
        );
        expect((userFollowUpBlocks[1] as Map)['type'], equals('text'));
        expect(
          (userFollowUpBlocks[1] as Map)['text'],
          equals('Never mind, do something else'),
        );

        // 2. Normal user -> assistant(toolCall) -> tool -> assistant -> user turn
        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.claude,
            model: 'claude-haiku-5-5',
            apiKey: 'sk-ant-test',
          ),
          messages: [
            ChatMessage.user('Read README.md'),
            ChatMessage(
              id: 'toolu_ok_1',
              content: '',
              role: ChatRole.assistant,
              type: MessageType.toolCall,
              toolName: 'fs_read_file',
              toolArguments: const {'path': 'README.md'},
              timestamp: DateTime.now(),
            ),
            ChatMessage(
              id: 'toolu_ok_1',
              content: '# Hello World',
              role: ChatRole.tool,
              type: MessageType.toolResponse,
              toolName: 'fs_read_file',
              timestamp: DateTime.now(),
            ),
            ChatMessage.assistant('I read README.md.'),
            ChatMessage.user('Great, summarize it.'),
          ],
          tools: const [],
        );

        final validMsgs = capturedBodies[1]['messages'] as List;
        expect(validMsgs, hasLength(5));
        expect((validMsgs[0] as Map)['role'], equals('user'));
        expect((validMsgs[1] as Map)['role'], equals('assistant'));
        expect(
          ((validMsgs[1] as Map)['content'] as List).first['type'],
          equals('tool_use'),
        );
        expect(
          ((validMsgs[1] as Map)['content'] as List).first['id'],
          equals('toolu_ok_1'),
        );
        expect((validMsgs[2] as Map)['role'], equals('user'));
        final validResultBlock =
            ((validMsgs[2] as Map)['content'] as List).first as Map;
        expect(validResultBlock['type'], equals('tool_result'));
        expect(validResultBlock['tool_use_id'], equals('toolu_ok_1'));
        expect((validMsgs[3] as Map)['role'], equals('assistant'));
        expect((validMsgs[4] as Map)['role'], equals('user'));
      },
    );
  });
}
