import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';

void main() {
  tearDown(() {
    LLMService.httpClientFactory = null;
    LLMService.clearCache();
  });

  group('OpenAI-compatible patch client CORS header stripping', () {
    test(
      'strips X-Request-ID and x-request-id on chat/completions POST requests',
      () async {
        Map<String, String>? capturedHeaders;
        final mockInner = MockClient((request) async {
          capturedHeaders = Map<String, String>.from(request.headers);
          return http.Response(
            jsonEncode({
              'id': 'chatcmpl-1',
              'object': 'chat.completion',
              'created': 1700000000,
              'model': 'test-model',
              'choices': [
                {
                  'index': 0,
                  'message': {'role': 'assistant', 'content': 'ok'},
                  'finish_reason': 'stop',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final client = LLMService.wrapOpenAiCompatibleHttpClient(mockInner);
        final req = http.Request(
          'POST',
          Uri.parse('https://inference.example.com/v1/chat/completions'),
        )
          ..headers['Authorization'] = 'Bearer sk-test'
          ..headers['Content-Type'] = 'application/json'
          ..headers['X-Request-ID'] = 'req-upper-123'
          ..headers['x-request-id'] = 'req-lower-456'
          ..body = jsonEncode({
            'model': 'test-model',
            'messages': [
              {'role': 'user', 'content': 'hi'},
            ],
          });

        final response = await client.send(req);
        expect(response.statusCode, 200);
        expect(capturedHeaders, isNotNull);
        expect(
          capturedHeaders!.keys.map((k) => k.toLowerCase()),
          isNot(contains('x-request-id')),
        );
        expect(capturedHeaders!['Authorization'], 'Bearer sk-test');
      },
    );

    test(
      'strips X-Request-ID on non-chat requests such as GET /v1/models',
      () async {
        Map<String, String>? capturedHeaders;
        final mockInner = MockClient((request) async {
          capturedHeaders = Map<String, String>.from(request.headers);
          return http.Response(
            jsonEncode({'object': 'list', 'data': []}),
            200,
            headers: {'content-type': 'application/json'},
          );
        });

        final client = LLMService.wrapOpenAiCompatibleHttpClient(mockInner);
        final req = http.Request(
          'GET',
          Uri.parse('https://inference.example.com/v1/models'),
        )
          ..headers['Authorization'] = 'Bearer sk-test'
          ..headers['X-Request-ID'] = 'req-models-789';

        final response = await client.send(req);
        expect(response.statusCode, 200);
        expect(capturedHeaders, isNotNull);
        expect(
          capturedHeaders!.keys.map((k) => k.toLowerCase()),
          isNot(contains('x-request-id')),
        );
        expect(capturedHeaders!['Authorization'], 'Bearer sk-test');
      },
    );

    test(
      'LLMService.httpClientFactory supplies custom http.Client to OpenAI adapter',
      () async {
        bool factoryCalled = false;
        Map<String, String>? capturedHeaders;

        LLMService.httpClientFactory = () {
          factoryCalled = true;
          return MockClient((request) async {
            capturedHeaders = Map<String, String>.from(request.headers);
            return http.Response(
              jsonEncode({
                'id': 'chatcmpl-factory',
                'object': 'chat.completion',
                'created': 1700000000,
                'model': 'gpt-4o-mini',
                'choices': [
                  {
                    'index': 0,
                    'message': {'role': 'assistant', 'content': 'from proxy'},
                    'finish_reason': 'stop',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          });
        };

        final result = await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            model: 'gpt-4o-mini',
            apiKey: 'sk-test',
            baseUrl: 'https://inference.example.com/v1',
          ),
          messages: [
            ChatMessage(
              id: 'm1',
              role: ChatRole.user,
              content: 'hello',
              timestamp: DateTime.now(),
            ),
          ],
          tools: const [],
        );

        expect(factoryCalled, isTrue);
        expect(result.text, 'from proxy');
        expect(capturedHeaders, isNotNull);
        expect(
          capturedHeaders!.keys.map((k) => k.toLowerCase()),
          isNot(contains('x-request-id')),
        );
      },
    );
  });
}
