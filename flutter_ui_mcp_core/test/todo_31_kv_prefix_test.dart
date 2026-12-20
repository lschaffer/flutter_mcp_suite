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

class _CapturingHttpClient extends http.BaseClient {
  final void Function(Map<String, dynamic> body) onBody;
  _CapturingHttpClient(this.onBody);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is http.Request) {
      onBody(jsonDecode(request.body) as Map<String, dynamic>);
    }
    final respBytes = utf8.encode(
      jsonEncode({
        'id': 'chatcmpl-kv-1',
        'object': 'chat.completion',
        'created': 1766143000,
        'model': 'qwen4-35b-a3b',
        'choices': [
          {
            'index': 0,
            'message': {'role': 'assistant', 'content': 'OK'},
            'finish_reason': 'stop',
          },
        ],
      }),
    );
    return http.StreamedResponse(
      Stream.value(respBytes),
      200,
      contentLength: respBytes.length,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _DummyTool extends McpLocalTool {
  final String _name;
  _DummyTool(this._name);

  @override
  String get name => _name;

  @override
  String get description => 'Dummy tool $_name';

  @override
  Map<String, dynamic> get inputSchema => const {
        'type': 'object',
        'properties': {
          'q': {'type': 'string'},
        },
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async =>
      MCPToolResult.text('ok');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    LLMService.httpClientFactory = null;
    LLMService.clearCache();
  });

  group('Todo #31: Deterministic system+tools prefix in PlaygroundController', () {
    test(
      'keeps system prompt and tools JSON byte-identical when dynamic skills reorder/activate or dynamicTurnContext changes',
      () async {
        SharedPreferences.setMockInitialValues({});
        LLMService.clearCache();
        final capturedBodies = <Map<String, dynamic>>[];

        LLMService.httpClientFactory = () => _CapturingHttpClient(
              capturedBodies.add,
            );

        final controller = PlaygroundController(
          storageDelegate: _InMemoryStorageDelegate(),
          initialLlmConfig: const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            baseUrl: 'http://127.0.0.1:8089/v1',
            model: 'qwen4-35b-a3b',
            apiKey: 'local',
          ),
          customLocalTools: [_DummyTool('zeta_tool'), _DummyTool('alpha_tool')],
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        addTearDown(controller.dispose);
        controller.enableEpisodicMemory = false;
        controller.enableSubAgents = false;
        controller.toggleToolsEnabled(const ['zeta_tool', 'alpha_tool'], true);
        controller.systemPrompt = 'Base static instruction.';
        controller.registerDynamicSkills(const [
          SkillDefinition(
            name: 'z_skill',
            description: 'Z skill desc',
            systemPrompt: 'Z skill instructions',
          ),
          SkillDefinition(
            name: 'a_skill',
            description: 'A skill desc',
            systemPrompt: 'A skill instructions',
          ),
        ]);

        // Turn 1: no dynamic context, no active skill
        await controller.sendMessage('Turn 1');

        // Turn 2: activate a dynamic skill and inject volatile date/time context
        controller.toggleDynamicSkill('z_skill');
        controller.dynamicTurnContext = 'Date: 2026-12-20\nTimezone: UTC';
        await controller.sendMessage('Turn 2');

        expect(capturedBodies.length, equals(2));

        final sys0 = ((capturedBodies[0]['messages'] as List).first as Map)['content'] as String;
        final sys1 = ((capturedBodies[1]['messages'] as List).first as Map)['content'] as String;
        expect(sys0, equals(sys1));
        expect(sys0, isNot(contains('[Active]')));
        expect(sys0, isNot(contains('[Inactive]')));
        expect(sys0, isNot(contains('2026-12-20')));
        expect(sys0.indexOf('a_skill'), lessThan(sys0.indexOf('z_skill')));

        // Tools JSON is byte-identical and sorted deterministically by name
        final toolsJson0 = jsonEncode(capturedBodies[0]['tools']);
        final toolsJson1 = jsonEncode(capturedBodies[1]['tools']);
        expect(toolsJson0, equals(toolsJson1));
        final toolNames = (capturedBodies[0]['tools'] as List)
            .map((t) => ((t as Map)['function'] as Map)['name'])
            .toList();
        expect(
          toolNames,
          equals(['activate_skills', 'alpha_tool', 'deactivate_skills', 'zeta_tool']),
        );

        // Volatile context and active skill instructions ride on the trailing user turn
        final turn2User = (capturedBodies[1]['messages'] as List)
            .lastWhere((m) => (m as Map)['role'] == 'user') as Map;
        final turn2Content = turn2User['content'] as String;
        expect(turn2Content, contains('Date: 2026-12-20'));
        expect(turn2Content, contains('Active Dynamic Skills: z_skill'));
        expect(turn2Content, contains('Z skill instructions'));
      },
    );
  });
}
