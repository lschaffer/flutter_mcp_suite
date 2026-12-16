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

  group('LlmConfig reasoningEffort serialization', () {
    test('defaults to null and supports copyWith / clearReasoningEffort', () {
      const base = LlmConfig(
        provider: LlmProvider.openai,
        model: 'o3-mini',
        apiKey: 'sk-test',
      );
      expect(base.reasoningEffort, isNull);
      expect(base.thinking, isFalse);

      final withHigh = base.copyWith(reasoningEffort: 'high');
      expect(withHigh.reasoningEffort, 'high');

      final cleared = withHigh.copyWith(clearReasoningEffort: true);
      expect(cleared.reasoningEffort, isNull);
    });

    test('roundtrips camelCase and snake_case JSON and trims empty values', () {
      const config = LlmConfig(
        provider: LlmProvider.openaiCompatible,
        model: 'gpt-5',
        apiKey: 'sk-test',
        baseUrl: 'https://api.example.com/v1',
        thinking: true,
        reasoningEffort: 'max',
      );

      final json = config.toJson();
      expect(json['reasoningEffort'], 'max');
      expect(json['reasoning_effort'], 'max');
      expect(json['thinking'], isTrue);

      final restored = LlmConfig.fromJson(json);
      expect(restored.reasoningEffort, 'max');
      expect(restored.thinking, isTrue);

      final fromSnake = LlmConfig.fromJson({
        'provider': 'ollama',
        'model': 'qwen3',
        'reasoning_effort': 'xhigh',
      });
      expect(fromSnake.reasoningEffort, 'xhigh');

      final fromBlank = LlmConfig.fromJson({
        'provider': 'openai',
        'model': 'gpt-4o',
        'reasoningEffort': '   ',
      });
      expect(fromBlank.reasoningEffort, isNull);
    });
  });

  group('LLMService reasoningEffort wire payloads', () {
    test('sends standard reasoning_effort on OpenAI-compatible requests', () async {
      Map<String, dynamic>? capturedBody;
      LLMService.httpClientFactory = () => MockClient((request) async {
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'id': 'chatcmpl-re-1',
            'object': 'chat.completion',
            'created': 1700000000,
            'model': 'o3-mini',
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

      await LLMService.generate(
        config: const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'o3-mini',
          apiKey: 'sk-test',
          baseUrl: 'https://api.example.com/v1',
          reasoningEffort: 'max',
        ),
        messages: [
          ChatMessage(
            id: 'u1',
            role: ChatRole.user,
            content: 'Solve this',
            timestamp: DateTime(2026, 1, 1),
          ),
        ],
        tools: const [],
      );

      expect(capturedBody, isNotNull);
      expect(capturedBody!['reasoning_effort'], 'max');
    });

    test('injects custom non-standard reasoning_effort strings cleanly', () async {
      Map<String, dynamic>? capturedBody;
      LLMService.httpClientFactory = () => MockClient((request) async {
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'id': 'chatcmpl-re-2',
            'object': 'chat.completion',
            'created': 1700000000,
            'model': 'custom-reasoner',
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

      await LLMService.generate(
        config: const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'custom-reasoner',
          apiKey: 'sk-test',
          baseUrl: 'https://api.example.com/v1',
          reasoningEffort: 'ultra_deep',
        ),
        messages: [
          ChatMessage(
            id: 'u2',
            role: ChatRole.user,
            content: 'Think deeply',
            timestamp: DateTime(2026, 1, 1),
          ),
        ],
        tools: const [],
      );

      expect(capturedBody, isNotNull);
      expect(capturedBody!['reasoning_effort'], 'ultra_deep');
    });

    test('omits reasoning_effort when unset (null)', () async {
      Map<String, dynamic>? capturedBody;
      LLMService.httpClientFactory = () => MockClient((request) async {
        capturedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'id': 'chatcmpl-re-3',
            'object': 'chat.completion',
            'created': 1700000000,
            'model': 'gpt-4o-mini',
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

      await LLMService.generate(
        config: const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'gpt-4o-mini',
          apiKey: 'sk-test',
          baseUrl: 'https://api.example.com/v1',
        ),
        messages: [
          ChatMessage(
            id: 'u3',
            role: ChatRole.user,
            content: 'Hi',
            timestamp: DateTime(2026, 1, 1),
          ),
        ],
        tools: const [],
      );

      expect(capturedBody, isNotNull);
      expect(capturedBody!.containsKey('reasoning_effort'), isFalse);
      expect(capturedBody!.containsKey('chat_template_kwargs'), isFalse);
    });

    test(
      'injects chat_template_kwargs.enable_thinking=false only on openaiCompatible when reasoningEffort is none',
      () async {
        final capturedBodies = <Map<String, dynamic>>[];
        LLMService.httpClientFactory = () => MockClient((request) async {
          capturedBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
            jsonEncode({
              'id': 'chatcmpl-think-off',
              'object': 'chat.completion',
              'created': 1700000001,
              'model': 'zai-org/GLM-5.3',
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

        final userMsg = ChatMessage(
          id: 'u_think',
          role: ChatRole.user,
          content: 'Hi',
          timestamp: DateTime(2026, 1, 1),
        );

        // 1. openaiCompatible + reasoningEffort: 'none' -> injects enable_thinking: false
        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            model: 'zai-org/GLM-5.3',
            apiKey: 'sk-test',
            baseUrl: 'https://api.example.com/v1',
            reasoningEffort: 'none',
          ),
          messages: [userMsg],
          tools: const [],
        );

        // 2. openaiCompatible + reasoningEffort: 'high' -> does NOT inject chat_template_kwargs
        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            model: 'zai-org/GLM-5.3',
            apiKey: 'sk-test',
            baseUrl: 'https://api.example.com/v1',
            reasoningEffort: 'high',
          ),
          messages: [userMsg],
          tools: const [],
        );

        // 3. official openai + reasoningEffort: 'none' -> does NOT inject chat_template_kwargs
        await LLMService.generate(
          config: const LlmConfig(
            provider: LlmProvider.openai,
            model: 'gpt-5',
            apiKey: 'sk-test',
            reasoningEffort: 'none',
          ),
          messages: [userMsg],
          tools: const [],
        );

        expect(capturedBodies, hasLength(3));
        expect(
          capturedBodies[0]['chat_template_kwargs'],
          equals({'enable_thinking': false}),
        );
        expect(capturedBodies[0]['reasoning_effort'], equals('none'));
        expect(capturedBodies[1].containsKey('chat_template_kwargs'), isFalse);
        expect(capturedBodies[1]['reasoning_effort'], equals('high'));
        expect(capturedBodies[2].containsKey('chat_template_kwargs'), isFalse);
        expect(capturedBodies[2]['reasoning_effort'], equals('none'));
      },
    );
  });
}
