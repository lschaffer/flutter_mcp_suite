import 'dart:async';
import 'dart:convert';

import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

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
    LLMService.clearCache();
  });

  final sampleTools = <MCPTool>[
    const MCPTool(
      name: 'fs_read_file',
      description: 'Read a file from disk.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
          'limit': {'type': 'integer'},
          'verbose': {'type': 'boolean'},
        },
        'required': ['path'],
      },
    ),
    const MCPTool(
      name: 'fs_list_dir',
      description: 'List directory contents.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'path': {'type': 'string'},
        },
      },
    ),
  ];

  group('Todo #16: Local llama.cpp Tool Calling Fixes', () {
    test(
      'preserves id and name when streaming delta chunks send empty id/name after chunk 1',
      () async {
        LLMService.httpClientFactory = () => _FakeStreamHttpClient((req) async {
              final sseFrames = <String>[
                'data: ${jsonEncode({
                  'id': 'chatcmpl-qwen3',
                  'object': 'chat.completion.chunk',
                  'created': 1700000000,
                  'model': 'qwen3-coder',
                  'choices': [
                    {
                      'index': 0,
                      'delta': {
                        'role': 'assistant',
                        'tool_calls': [
                          {
                            'index': 0,
                            'id': 'call_qwen3_1',
                            'type': 'function',
                            'function': {
                              'name': 'fs_read_file',
                              'arguments': '{"path":',
                            },
                          },
                        ],
                      },
                      'finish_reason': null,
                    },
                  ],
                })}\n\n',
                // Subsequent llama.cpp delta includes empty id & empty name!
                'data: ${jsonEncode({
                  'id': 'chatcmpl-qwen3',
                  'object': 'chat.completion.chunk',
                  'created': 1700000000,
                  'model': 'qwen3-coder',
                  'choices': [
                    {
                      'index': 0,
                      'delta': {
                        'tool_calls': [
                          {
                            'index': 0,
                            'id': '',
                            'type': '',
                            'function': {
                              'name': '',
                              'arguments': '"lib/main.dart"}',
                            },
                          },
                        ],
                      },
                      'finish_reason': 'tool_calls',
                    },
                  ],
                })}\n\n',
                'data: [DONE]\n\n',
              ].join();

              return http.StreamedResponse(
                Stream.value(utf8.encode(sseFrames)),
                200,
                headers: {'content-type': 'text/event-stream'},
              );
            });

        const config = LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'qwen3-coder',
          baseUrl: 'http://localhost:8080/v1',
          apiKey: '',
          useStreaming: true,
        );

        final chunks = await LLMService.generateStream(
          config: config,
          messages: [ChatMessage.user('Read lib/main.dart')],
          tools: sampleTools,
        ).toList();

        final finalResp = chunks.lastWhere((c) => c.isDone).finalResponse!;
        expect(finalResp.toolCalls, hasLength(1));
        expect(finalResp.toolCalls.first.id, equals('call_qwen3_1'));
        expect(finalResp.toolCalls.first.name, equals('fs_read_file'));
        expect(
          finalResp.toolCalls.first.arguments,
          equals({'path': 'lib/main.dart'}),
        );
      },
    );

    test(
      'buffers split SSE chunks across TCP boundaries and sanitizes null/empty tool_call type',
      () async {
        final fullSse = [
          'data: ${jsonEncode({
            'id': 'chatcmpl-split',
            'object': 'chat.completion.chunk',
            'created': 1700000001,
            'model': 'gemma-4-12b',
            'choices': [
              {
                'index': 0,
                'delta': {
                  'role': 'assistant',
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'call_split_1',
                      'type': null,
                      'function': {
                        'name': 'fs_read_file',
                        // Double-encoded arguments string
                        'arguments': jsonEncode('{"path":"pubspec.yaml"}'),
                      },
                    },
                  ],
                },
                'finish_reason': 'tool_calls',
              },
            ],
          })}\n\n',
          'data: [DONE]\n\n',
        ].join();

        // Split right in the middle of the JSON SSE line!
        final splitPoint = fullSse.indexOf('"function"');
        final part1 = utf8.encode(fullSse.substring(0, splitPoint));
        final part2 = utf8.encode(fullSse.substring(splitPoint));

        LLMService.httpClientFactory = () => _FakeStreamHttpClient((req) async {
              return http.StreamedResponse(
                Stream.fromIterable([part1, part2]),
                200,
                headers: {'content-type': 'text/event-stream'},
              );
            });

        const config = LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'gemma-4-12b',
          baseUrl: 'http://localhost:8081/v1',
          apiKey: '',
          useStreaming: true,
        );

        final chunks = await LLMService.generateStream(
          config: config,
          messages: [ChatMessage.user('Read pubspec.yaml')],
          tools: sampleTools,
        ).toList();

        final finalResp = chunks.lastWhere((c) => c.isDone).finalResponse!;
        expect(finalResp.toolCalls, hasLength(1));
        expect(finalResp.toolCalls.first.id, equals('call_split_1'));
        expect(finalResp.toolCalls.first.name, equals('fs_read_file'));
        expect(
          finalResp.toolCalls.first.arguments,
          equals({'path': 'pubspec.yaml'}),
        );
      },
    );

    test(
      'non-streaming OpenAI-compatible normalizes null/empty tc.type and double-encoded arguments',
      () async {
        LLMService.httpClientFactory = () => _FakeStreamHttpClient((req) async {
              final body = jsonEncode({
                'id': 'chatcmpl-nonstream',
                'object': 'chat.completion',
                'created': 1700000002,
                'model': 'local-coder',
                'choices': [
                  {
                    'index': 0,
                    'message': {
                      'role': 'assistant',
                      'content': null,
                      'tool_calls': [
                        {
                          'id': 'call_ns_1',
                          'type': '',
                          'function': {
                            'name': 'fs_read_file',
                            'arguments': jsonEncode('{"path":"README.md","limit":25}'),
                          },
                        },
                      ],
                    },
                    'finish_reason': 'tool_calls',
                  },
                ],
              });
              return http.StreamedResponse(
                Stream.value(utf8.encode(body)),
                200,
                headers: {'content-type': 'application/json'},
              );
            });

        const config = LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'local-coder',
          baseUrl: 'http://localhost:8082/v1',
          apiKey: '',
          useStreaming: false,
        );

        final resp = await LLMService.generate(
          config: config,
          messages: [ChatMessage.user('Read README.md')],
          tools: sampleTools,
        );

        expect(resp.toolCalls, hasLength(1));
        expect(resp.toolCalls.first.name, equals('fs_read_file'));
        expect(
          resp.toolCalls.first.arguments,
          equals({'path': 'README.md', 'limit': 25}),
        );
      },
    );

    test('extractTextualToolCalls parses Qwen2.5 fenced JSON', () {
      const content = '''
Let me inspect that file first.
```json
{"name": "fs_read_file", "arguments": {"path": "lib/app.dart", "limit": 100}}
```
''';
      final res = LLMService.extractTextualToolCalls(content, sampleTools);
      expect(res.toolCalls, hasLength(1));
      expect(res.toolCalls.first.name, equals('fs_read_file'));
      expect(
        res.toolCalls.first.arguments,
        equals({'path': 'lib/app.dart', 'limit': 100}),
      );
      expect(res.cleanedText, equals('Let me inspect that file first.'));
    });

    test('extractTextualToolCalls parses <tool_call> JSON wrapper', () {
      const content =
          '<tool_call>\n{"name": "fs_list_dir", "arguments": {"path": "lib"}}\n</tool_call>';
      final res = LLMService.extractTextualToolCalls(content, sampleTools);
      expect(res.toolCalls, hasLength(1));
      expect(res.toolCalls.first.name, equals('fs_list_dir'));
      expect(res.toolCalls.first.arguments, equals({'path': 'lib'}));
      expect(res.cleanedText, isEmpty);
    });

    test(
      'extractTextualToolCalls parses OmniCoder XML <function=...><parameter=...> with typed coercion',
      () {
        const content = '''
<tool_call>
<function=fs_read_file>
<parameter=path>
src/server.dart
</parameter>
<parameter=limit>
50
</parameter>
<parameter=verbose>
true
</parameter>
</function>
</tool_call>''';
        final res = LLMService.extractTextualToolCalls(content, sampleTools);
        expect(res.toolCalls, hasLength(1));
        expect(res.toolCalls.first.name, equals('fs_read_file'));
        expect(
          res.toolCalls.first.arguments,
          equals({'path': 'src/server.dart', 'limit': 50, 'verbose': true}),
        );
        expect(res.cleanedText, isEmpty);
      },
    );

    test('extractTextualToolCalls parses Gemma4 <|tool_call>call:... blocks', () {
      const gemmaKvContent =
          'Checking file...\n<|tool_call>call:fs_read_file{limit:40,path:<|"|>lib/main.dart<|"|>}<tool_call|>';
      final kvRes = LLMService.extractTextualToolCalls(gemmaKvContent, sampleTools);
      expect(kvRes.toolCalls, hasLength(1));
      expect(kvRes.toolCalls.first.name, equals('fs_read_file'));
      expect(
        kvRes.toolCalls.first.arguments,
        equals({'limit': 40, 'path': 'lib/main.dart'}),
      );
      expect(kvRes.cleanedText, equals('Checking file...'));

      const gemmaJsonContent =
          '<|tool_call>call:fs_list_dir{"path":"test"}<tool_call|>';
      final jsonRes =
          LLMService.extractTextualToolCalls(gemmaJsonContent, sampleTools);
      expect(jsonRes.toolCalls, hasLength(1));
      expect(jsonRes.toolCalls.first.name, equals('fs_list_dir'));
      expect(jsonRes.toolCalls.first.arguments, equals({'path': 'test'}));
    });

    test(
      'extractTextualToolCalls rejects unknown tool names and preserves prose JSON blocks',
      () {
        const content = '''
Here is an example config object:
```json
{"name": "not_a_registered_tool", "arguments": {"foo": "bar"}}
```
And a bare example: {"name": "another_fake_tool", "arguments": {"x": 1}}.
''';
        final res = LLMService.extractTextualToolCalls(content, sampleTools);
        expect(res.toolCalls, isEmpty);
        expect(res.cleanedText, equals(content));
      },
    );
  });

  group('Todo #17: Early Stream Stop on Complete Textual Tool Call', () {
    const fsFindTool = MCPTool(
      name: 'fs_find',
      description: 'Find files by glob pattern.',
      inputSchema: {
        'type': 'object',
        'properties': {
          'pattern': {'type': 'string'},
        },
        'required': ['pattern'],
      },
    );

    String sseDeltaChunk(String content) =>
        'data: ${jsonEncode({
          'id': 'chatcmpl-early-stop',
          'object': 'chat.completion.chunk',
          'created': 1700000010,
          'model': 'qwen2.5-coder-14b',
          'choices': [
            {
              'index': 0,
              'delta': {'content': content},
              'finish_reason': null,
            },
          ],
        })}\n\n';

    test(
      'terminates SSE stream immediately after closing ``` of fenced JSON fs_find call without waiting for trailing rambling or EOF',
      () async {
        bool streamCancelled = false;
        bool trailingRambleRequested = false;
        late StreamController<List<int>> controller;

        LLMService.httpClientFactory = () => _FakeStreamHttpClient((req) async {
              controller = StreamController<List<int>>(
                onCancel: () {
                  streamCancelled = true;
                },
              );

              // Schedule SSE chunks 1..3 (NO [DONE], NO finish_reason!)
              scheduleMicrotask(() {
                controller.add(
                  utf8.encode(sseDeltaChunk('Let me locate the Dart files.\n```json\n')),
                );
                controller.add(
                  utf8.encode(sseDeltaChunk('{"name":"fs_find","arguments":{"pattern":"*.dart"}}\n')),
                );
                controller.add(
                  utf8.encode(sseDeltaChunk('```')),
                );
                // Simulate Qwen2.5-Coder continuing to ramble 15ms later if stream wasn't stopped
                Future<void>.delayed(const Duration(milliseconds: 15), () {
                  if (!controller.isClosed && !streamCancelled) {
                    trailingRambleRequested = true;
                    controller.add(
                      utf8.encode(sseDeltaChunk('\n### Step 2: Inspecting...\n')),
                    );
                  }
                });
              });

              return http.StreamedResponse(
                controller.stream,
                200,
                headers: {'content-type': 'text/event-stream'},
              );
            });

        const config = LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'qwen2.5-coder-14b',
          baseUrl: 'http://localhost:8083/v1',
          apiKey: '',
          useStreaming: true,
          timeoutSeconds: 10,
        );

        final chunks = await LLMService.generateStream(
          config: config,
          messages: [ChatMessage.user('Find all dart files')],
          tools: [...sampleTools, fsFindTool],
        ).toList().timeout(const Duration(seconds: 3));

        expect(streamCancelled, isTrue);
        expect(trailingRambleRequested, isFalse);

        final finalResp = chunks.lastWhere((c) => c.isDone).finalResponse!;
        expect(finalResp.toolCalls, hasLength(1));
        expect(finalResp.toolCalls.first.name, equals('fs_find'));
        expect(finalResp.toolCalls.first.arguments, equals({'pattern': '*.dart'}));
        expect(finalResp.text, equals('Let me locate the Dart files.'));
      },
    );

    test(
      'handles split closing delimiter </tool_call + > and does not abort on non-tool JSON fence',
      () async {
        bool streamCancelledOnProseFence = false;
        late StreamController<List<int>> controller;

        LLMService.httpClientFactory = () => _FakeStreamHttpClient((req) async {
              controller = StreamController<List<int>>(
                onCancel: () {
                  streamCancelledOnProseFence = true;
                },
              );

              scheduleMicrotask(() {
                // First emit an unrelated JSON fence (must NOT trigger early stop)
                controller.add(
                  utf8.encode(sseDeltaChunk('Example:\n```json\n{"example":true}\n```\n')),
                );
                // Now emit a <tool_call> with split closing </tool_call + > across 2 chunks
                controller.add(
                  utf8.encode(sseDeltaChunk('<tool_call>{"name":"fs_find","arguments":{"pattern":"lib/**"}}\n</tool_call')),
                );
                controller.add(
                  utf8.encode(sseDeltaChunk('>')),
                );
              });

              return http.StreamedResponse(
                controller.stream,
                200,
                headers: {'content-type': 'text/event-stream'},
              );
            });

        const config = LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'omnicoder',
          baseUrl: 'http://localhost:8084/v1',
          apiKey: '',
          useStreaming: true,
          timeoutSeconds: 10,
        );

        final chunks = await LLMService.generateStream(
          config: config,
          messages: [ChatMessage.user('Find files under lib')],
          tools: [...sampleTools, fsFindTool],
        ).toList().timeout(const Duration(seconds: 3));

        expect(streamCancelledOnProseFence, isTrue);
        final finalResp = chunks.lastWhere((c) => c.isDone).finalResponse!;
        expect(finalResp.toolCalls, hasLength(1));
        expect(finalResp.toolCalls.first.name, equals('fs_find'));
        expect(finalResp.toolCalls.first.arguments, equals({'pattern': 'lib/**'}));
        expect(finalResp.text, contains('{"example":true}'));
      },
    );
  });
}
