import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_a2ui_mcp/flutter_a2ui_mcp.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('A2uiMcpPlayground default parameters test', () {
    const playground = A2uiMcpPlayground();
    expect(playground.showAppBar, isTrue);
    expect(playground.showStatusBadges, isTrue);
    expect(playground.showNewChatAction, isTrue);
    expect(playground.showSettingsAction, isTrue);
    expect(playground.showSkillsControls, isTrue);
    expect(playground.showAssistantStatistics, isTrue);
    expect(playground.showMemoryArchive, isTrue);
    expect(playground.showToolsCatalog, isTrue);
    expect(playground.showWorkflowActions, isTrue);
    expect(playground.showAgentInspector, isTrue);
  });

  test('A2uiMcpPlayground custom visibility flags test', () {
    const playground = A2uiMcpPlayground(
      showAppBar: false,
      showStatusBadges: false,
      showNewChatAction: false,
      showSettingsAction: false,
      showSkillsControls: false,
      showAssistantStatistics: false,
      showMemoryArchive: false,
      showToolsCatalog: false,
      showWorkflowActions: false,
      showAgentInspector: false,
    );
    expect(playground.showAppBar, isFalse);
    expect(playground.showStatusBadges, isFalse);
    expect(playground.showNewChatAction, isFalse);
    expect(playground.showSettingsAction, isFalse);
    expect(playground.showSkillsControls, isFalse);
    expect(playground.showAssistantStatistics, isFalse);
    expect(playground.showMemoryArchive, isFalse);
    expect(playground.showToolsCatalog, isFalse);
    expect(playground.showWorkflowActions, isFalse);
    expect(playground.showAgentInspector, isFalse);
  });

  testWidgets(
    'A2uiMcpPlayground renders without AppBar when showAppBar is false',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: A2uiMcpPlayground(showAppBar: false)),
      );
      expect(find.byType(AppBar), findsNothing);
    },
  );

  test(
    'McpA2uiChatController dynamically reflects PlaygroundController activeLlmConfig',
    () {
      final playgroundCtrl = PlaygroundController(
        initialLlmConfig: const LlmConfig(
          provider: LlmProvider.none,
          model: '',
          apiKey: '',
        ),
      );
      final a2uiCtrl = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.none,
          model: '',
          apiKey: '',
        ),
        playgroundController: playgroundCtrl,
      );

      expect(a2uiCtrl.llmConfig.provider, equals(LlmProvider.none));

      // Update playground controller active config via customLlmConfig
      playgroundCtrl.customLlmConfig = const LlmConfig(
        provider: LlmProvider.openaiCompatible,
        model: 'qwen-coder',
        apiKey: 'test-key',
        baseUrl: 'https://api.deepinfra.com/v1/openai',
      );

      // McpA2uiChatController should immediately reflect the active config!
      expect(a2uiCtrl.llmConfig.provider, equals(LlmProvider.openaiCompatible));
      expect(a2uiCtrl.llmConfig.model, equals('qwen-coder'));

      // Also test direct setter
      a2uiCtrl.llmConfig = const LlmConfig(
        provider: LlmProvider.gemini,
        model: 'gemini-2.5-flash',
        apiKey: 'gemini-key',
      );
      playgroundCtrl.customLlmConfig = null;
      expect(a2uiCtrl.llmConfig.provider, equals(LlmProvider.gemini));
      expect(a2uiCtrl.llmConfig.model, equals('gemini-2.5-flash'));

      a2uiCtrl.dispose();
      playgroundCtrl.dispose();
    },
  );

  test('buildA2uiCatalog constructs a valid catalog with base components', () {
    final catalog = buildA2uiCatalog();
    expect(catalog.components, isNotEmpty);
    expect(catalog.components.containsKey('Text'), isTrue);
  });

  test(
    'extractJsonObjects extracts single and multiple balanced JSON objects',
    () {
      const text1 =
          '```json\n{"component": "WeatherForm", "title": "Forecast"}\n```';
      final res1 = McpA2uiChatController.extractJsonObjects(text1);
      expect(res1.length, equals(1));
      expect(res1[0]['component'], equals('WeatherForm'));

      const text2 = '''
Some intro text here.
```json
{"component": "AccommodationGrid", "title": "Stays", "items": [{"name": "Hotel A"}]}
{"component": "TravelItineraryCard", "title": "Schedule", "days": [{"title": "Day 1"}]}
```
''';
      final res2 = McpA2uiChatController.extractJsonObjects(text2);
      expect(res2.length, equals(2));
      expect(res2[0]['component'], equals('AccommodationGrid'));
      expect(res2[1]['component'], equals('TravelItineraryCard'));
    },
  );

  test(
    'McpA2uiChatController processes direct shorthand component with version 1.0 normalization',
    () {
      final a2uiCtrl = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.none,
          model: '',
          apiKey: '',
        ),
      );

      // Initial state: no surfaces
      expect(a2uiCtrl.activeSurfaceIds, isEmpty);

      // Direct component payload without version (or with 'v1.0')
      const payload = '''
```json
{
  "component": "ChatMessage",
  "text": "Hello world from direct shorthand"
}
```
''';
      // Use controller's payload processing
      final objects = McpA2uiChatController.extractJsonObjects(payload);
      expect(objects.length, equals(1));

      a2uiCtrl.dispose();
    },
  );

  test(
    'McpA2uiChatController creates surface and entry for WeatherForm component',
    () {
      final a2uiCtrl = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.none,
          model: '',
          apiKey: '',
        ),
        customComponents: [
          ComponentImplementation(
            name: 'WeatherForm',
            schema: S.object(properties: {'title': S.string()}),
            builder: (ctx, node, props, buildChild) => const SizedBox(),
          ),
        ],
      );
      // Let's test how payloads are parsed
      a2uiCtrl.processor.processMessages([
        {
          'version': '1.0',
          'createSurface': {
            'surfaceId': 'test_surface_1',
            'catalogId': a2uiCtrl.catalog.id,
          },
        },
        {
          'version': '1.0',
          'updateComponents': {
            'surfaceId': 'test_surface_1',
            'components': [
              {
                'id': 'root',
                'component': 'WeatherForm',
                'title': 'Select City and Forecast Duration',
              },
            ],
          },
        },
      ]);

      expect(a2uiCtrl.activeSurfaceIds, contains('test_surface_1'));
      a2uiCtrl.dispose();
    },
  );

  test(
    'McpA2uiChatController parses direct component in code block and creates surface',
    () {
      final a2uiCtrl = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.none,
          model: '',
          apiKey: '',
        ),
        customComponents: [
          ComponentImplementation(
            name: 'WeatherForm',
            schema: S.object(properties: {'title': S.string()}),
            builder: (ctx, node, props, buildChild) => const SizedBox(),
          ),
        ],
      );

      const payload =
          '```json { "component": "WeatherForm", "title": "Select City and Forecast Duration" }```';
      final objects = McpA2uiChatController.extractJsonObjects(payload);
      expect(objects.length, equals(1));
      expect(objects[0]['component'], equals('WeatherForm'));

      // Now let's test if processMessages works for this component
      expect(() {
        a2uiCtrl.processor.processMessages([
          {
            'version': '1.0',
            'createSurface': {
              'surfaceId': 'surface_test_direct',
              'catalogId': a2uiCtrl.catalog.id,
            },
          },
          {
            'version': '1.0',
            'updateComponents': {
              'surfaceId': 'surface_test_direct',
              'components': [
                {
                  'id': 'root',
                  'component': 'WeatherForm',
                  'title': 'Select City and Forecast Duration',
                },
              ],
            },
          },
        ]);
      }, returnsNormally);

      expect(a2uiCtrl.activeSurfaceIds, contains('surface_test_direct'));
      a2uiCtrl.dispose();
    },
  );

  test(
    'a2ui_core 0.8.0 v1.0 @-prefixed envelope attributes (@accessibility, @catalogId) process cleanly',
    () {
      final a2uiCtrl = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.none,
          model: '',
          apiKey: '',
        ),
      );

      expect(() {
        a2uiCtrl.processor.processMessages([
          {
            'version': '1.0',
            'createSurface': {
              'surfaceId': 'surface_v1_at_envelope',
              'catalogId': a2uiCtrl.catalog.id,
            },
          },
          {
            'version': '1.0',
            'updateComponents': {
              'surfaceId': 'surface_v1_at_envelope',
              'components': [
                {
                  'id': 'root',
                  'component': 'Text',
                  '@catalogId': a2uiCtrl.catalog.id,
                  '@accessibility': {'label': 'Greeting'},
                  'text': 'Hello A2UI 0.8',
                },
              ],
            },
          },
        ]);
      }, returnsNormally);

      expect(a2uiCtrl.activeSurfaceIds, contains('surface_v1_at_envelope'));
      a2uiCtrl.dispose();
    },
  );

  test(
    'buildEffectiveSystemPrompt includes JSON schemas for custom components when useExpressFormat is false',
    () {
      final a2uiCtrl = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.none,
          model: '',
          apiKey: '',
        ),
        useExpressFormat: false,
        customComponents: [
          ComponentImplementation(
            name: 'AgentSwarmTimeline',
            schema: S.object(
              properties: {
                'title': S.string(),
                'agents': S.list(
                  items: S.object(
                    properties: {
                      'id': S.string(),
                      'role': S.string(),
                      'status': S.string(),
                      'current_task': S.string(),
                    },
                    required: ['id', 'role', 'status', 'current_task'],
                  ),
                ),
              },
              required: ['title', 'agents'],
            ),
            builder: (ctx, node, props, buildChild) => const SizedBox(),
          ),
        ],
      );

      final prompt = a2uiCtrl.buildEffectiveSystemPrompt();
      expect(prompt, contains('AgentSwarmTimeline'));
      expect(prompt, contains('current_task'));
      expect(prompt, contains('"required":["title","agents"]'));
      a2uiCtrl.dispose();
    },
  );

  test(
    'A2UI 1.0 Express prompt generation, compilation, and text sanitization work by default',
    () {
      final a2uiCtrl = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.none,
          model: '',
          apiKey: '',
        ),
        customComponents: [
          ComponentImplementation(
            name: 'WeatherCard',
            schema: S.object(
              properties: {
                'city': S.string(),
                'temp': S.number(),
              },
              required: ['city', 'temp'],
            ),
            builder: (ctx, node, props, buildChild) => const SizedBox(),
          ),
        ],
      );

      // 1. Default prompt uses A2UI Express format
      final prompt = a2uiCtrl.buildEffectiveSystemPrompt();
      expect(prompt, contains('A2UI 1.0 Express'));
      expect(prompt, contains('<a2ui>'));
      expect(prompt, contains('WeatherCard'));

      // 2. Compiling an <a2ui> Express block creates a live rendered surface
      const expressOutput = '''
Here is the forecast for Vienna:
<a2ui>
surface("weather_vienna")
root = WeatherCard(city="Vienna", temp=18)
</a2ui>
''';
      a2uiCtrl.processModelOutput(expressOutput);
      expect(a2uiCtrl.activeSurfaceIds, contains('weather_vienna'));

      // 3. Assistant text sanitization strips both closed and streaming <a2ui> blocks
      expect(
        McpA2uiChatController.sanitizeAssistantText(expressOutput),
        equals('Here is the forecast for Vienna:'),
      );
      expect(
        McpA2uiChatController.sanitizeAssistantText(
          'Building UI...\n<a2ui>\nsurface("s1")\nroot = Text(text="hi',
        ),
        equals('Building UI...'),
      );

      a2uiCtrl.dispose();
    },
  );

  testWidgets(
    'A2uiMaterialSurfaceHost provides flutter/material Theme, Material, and MaterialLocalizations in dark mode',
    (tester) async {
      final catalog = buildA2uiCatalog();
      final processor = MessageProcessor<ComponentImplementation>(
        catalogs: [catalog],
      );

      processor.processMessages([
        {
          'version': '1.0',
          'createSurface': {
            'surfaceId': 'dark_surface',
            'catalogId': catalog.id,
          },
        },
        {
          'version': '1.0',
          'updateComponents': {
            'surfaceId': 'dark_surface',
            'components': [
              {
                'id': 'root',
                'component': 'Column',
                'children': ['card1', 'tabs1', 'btn1', 'slider1'],
              },
              {
                'id': 'card1',
                'component': 'Card',
                'child': 'card_text',
              },
              {
                'id': 'card_text',
                'component': 'Text',
                'text': 'Inside Basic Card',
              },
              {
                'id': 'tabs1',
                'component': 'Tabs',
                'tabs': [
                  {'title': 'Overview', 'child': 'tab1_text'},
                  {'title': 'Logs', 'child': 'tab2_text'},
                ],
              },
              {
                'id': 'tab1_text',
                'component': 'Text',
                'text': 'Overview Body',
              },
              {
                'id': 'tab2_text',
                'component': 'Text',
                'text': 'Logs Body',
              },
              {
                'id': 'btn1',
                'component': 'Button',
                'child': 'btn_text',
                'action': {
                  'event': {'name': 'approve_action'},
                },
              },
              {
                'id': 'btn_text',
                'component': 'Text',
                'text': 'Approve',
              },
              {
                'id': 'slider1',
                'component': 'Slider',
                'label': 'Progress',
                'min': 0,
                'max': 100,
                'value': 40,
              },
            ],
          },
        },
      ]);

      final surface = processor.model.getSurface('dark_surface')!;

      await tester.pumpWidget(
        MaterialApp(
          themeMode: ThemeMode.dark,
          darkTheme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => A2uiMaterialSurfaceHost(
                materialUiTheme: Theme.of(ctx),
                child: A2uiSurface(surface: surface),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Inside Basic Card'), findsOneWidget);
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Logs'), findsOneWidget);
      expect(find.text('Approve'), findsOneWidget);

      final cardCtx = tester.element(find.text('Inside Basic Card'));
      expect(fm.Theme.of(cardCtx).brightness, equals(Brightness.dark));
    },
  );

  test(
    'McpA2uiChatController stops duplicate tool-call loops and forces final no-tools A2UI turn',
    () async {
      final tool = _CountingSwarmTool();
      int llmTurn = 0;
      List<MCPTool>? turn3Tools;

      final controller = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.openai,
          model: 'zai-org/GLM-5.3-Flash',
          apiKey: 'test-key',
        ),
        tools: [tool],
        llmStreamGenerator: ({
          required LlmConfig config,
          required List<ChatMessage> messages,
          List<MCPTool>? tools,
          String? systemPrompt,
        }) async* {
          llmTurn++;
          if (llmTurn == 1) {
            const preamble =
                'Telemetry locked — pulling active swarm snapshot before rendering the dashboard.';
            yield const LLMStreamChunk(
              textDelta: preamble,
              isDone: true,
              finalResponse: LLMResponse(
                text: preamble,
                toolCalls: [
                  LLMToolCall(
                    id: 'call_1',
                    name: 'query_swarm_status',
                    arguments: {},
                  ),
                ],
              ),
            );
          } else if (llmTurn == 2) {
            const repeated =
                'Telemetry locked — pulling active swarm snapshot before rendering the dashboard.';
            yield const LLMStreamChunk(
              textDelta: repeated,
              isDone: true,
              finalResponse: LLMResponse(
                text: repeated,
                toolCalls: [
                  LLMToolCall(
                    id: 'call_2',
                    name: 'query_swarm_status',
                    arguments: {},
                  ),
                ],
              ),
            );
          } else {
            turn3Tools = tools;
            const finalOut = '''
Swarm telemetry ready.
<a2ui>
surface("swarm_s1")
root = Text(text="All systems nominal")
</a2ui>
''';
            yield const LLMStreamChunk(
              textDelta: finalOut,
              isDone: true,
              finalResponse: LLMResponse(text: finalOut),
            );
          }
        },
      );

      final doneCompleter = Completer<void>();
      controller.sendMessage('Display swarm status');
      if (!controller.isGenerating) {
        doneCompleter.complete();
      } else {
        controller.addListener(() {
          if (!controller.isGenerating && !doneCompleter.isCompleted) {
            doneCompleter.complete();
          }
        });
      }
      await doneCompleter.future.timeout(const Duration(seconds: 5));

      expect(tool.execCount, equals(1));
      expect(llmTurn, equals(3));
      expect(turn3Tools, isNotNull);
      expect(turn3Tools, isEmpty);
      expect(controller.activeSurfaceIds, contains('swarm_s1'));

      final assistantEntries = controller.entries
          .where((e) => e.kind == A2uiChatEntryKind.assistant)
          .toList();
      // Only 1 preamble + 1 final summary (the duplicate turn-2 preamble was removed)
      expect(assistantEntries.length, equals(2));

      controller.dispose();
    },
  );

  test(
    'McpA2uiChatController mirrors live streamingStatus (Hypura prefill) to PlaygroundController and clears on text/done',
    () async {
      final streamCtrl = StreamController<LLMStreamChunk>();
      final playgroundCtrl = PlaygroundController(
        initialLlmConfig: const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'qwen4-35b-a3b',
          apiKey: 'local',
          baseUrl: 'http://localhost:8080/v1',
        ),
      );
      final observedA2uiStatuses = <String?>[];
      final observedPlaygroundStatuses = <String?>[];

      final controller = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'qwen4-35b-a3b',
          apiKey: 'local',
          baseUrl: 'http://localhost:8080/v1',
        ),
        playgroundController: playgroundCtrl,
        llmStreamGenerator: ({
          required LlmConfig config,
          required List<ChatMessage> messages,
          List<MCPTool>? tools,
          String? systemPrompt,
        }) =>
            streamCtrl.stream,
      );

      controller.addListener(() {
        observedA2uiStatuses.add(controller.streamingStatus);
      });
      playgroundCtrl.addListener(() {
        observedPlaygroundStatuses.add(playgroundCtrl.streamingStatus);
      });

      final doneCompleter = Completer<void>();
      controller.addListener(() {
        if (!controller.isGenerating && !doneCompleter.isCompleted) {
          doneCompleter.complete();
        }
      });

      controller.sendMessage('Find family-friendly stays in Barcelona');
      const prefillMsg = 'Prefill: 3072/7707 tokens (40%, 72.1 tok/s)';
      streamCtrl.add(
        const LLMStreamChunk(textDelta: '', statusMessage: prefillMsg),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.streamingStatus, equals(prefillMsg));
      expect(playgroundCtrl.streamingStatus, equals(prefillMsg));

      streamCtrl.add(const LLMStreamChunk(textDelta: 'Here are stays.'));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(controller.streamingStatus, isNull);
      expect(playgroundCtrl.streamingStatus, isNull);

      streamCtrl.add(
        const LLMStreamChunk(
          textDelta: '',
          isDone: true,
          finalResponse: LLMResponse(text: 'Here are stays.'),
        ),
      );
      await streamCtrl.close();
      await doneCompleter.future.timeout(const Duration(seconds: 5));

      expect(observedA2uiStatuses, contains(prefillMsg));
      expect(observedPlaygroundStatuses, contains(prefillMsg));
      expect(controller.streamingStatus, isNull);
      expect(playgroundCtrl.streamingStatus, isNull);

      controller.dispose();
      playgroundCtrl.dispose();
    },
  );

  test(
    'McpA2uiChatController removes empty sanitized assistant entry when textual tool_call triggers tool execution',
    () async {
      final tool = _CountingSwarmTool();
      int turn = 0;

      final controller = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.claudeCode,
          model: 'sonnet',
          apiKey: '',
        ),
        tools: [tool],
        llmStreamGenerator: ({
          required LlmConfig config,
          required List<ChatMessage> messages,
          List<MCPTool>? tools,
          String? systemPrompt,
        }) async* {
          turn++;
          if (turn == 1) {
            const rawCall =
                '<tool_call>{"name": "query_swarm_status", "arguments": {}}</tool_call>';
            yield const LLMStreamChunk(
              textDelta: rawCall,
              isDone: true,
              finalResponse: LLMResponse(
                text: '',
                toolCalls: [
                  LLMToolCall(
                    id: 'call_tc_1',
                    name: 'query_swarm_status',
                    arguments: {},
                  ),
                ],
              ),
            );
          } else {
            yield const LLMStreamChunk(
              textDelta: 'Done checking swarm.',
              isDone: true,
              finalResponse: LLMResponse(text: 'Done checking swarm.'),
            );
          }
        },
      );

      final doneCompleter = Completer<void>();
      controller.sendMessage('Check swarm');
      if (!controller.isGenerating) {
        doneCompleter.complete();
      } else {
        controller.addListener(() {
          if (!controller.isGenerating && !doneCompleter.isCompleted) {
            doneCompleter.complete();
          }
        });
      }
      await doneCompleter.future.timeout(const Duration(seconds: 5));

      expect(tool.execCount, equals(1));
      expect(turn, equals(2));
      final assistantTexts = controller.entries
          .where((e) => e.kind == A2uiChatEntryKind.assistant)
          .map((e) => e.text)
          .toList();
      expect(assistantTexts, equals(['Done checking swarm.']));
      expect(
        assistantTexts.any((t) => t.contains('<tool_call>')),
        isFalse,
      );

      controller.dispose();
    },
  );

  test(
    'McpA2uiChatController remaps colliding Express surface("main") IDs across follow-up turns so WeatherChart renders',
    () {
      final playgroundCtrl = PlaygroundController(
        initialLlmConfig: const LlmConfig(
          provider: LlmProvider.claudeCode,
          model: 'sonnet',
          apiKey: '',
        ),
      );
      final controller = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.claudeCode,
          model: 'sonnet',
          apiKey: '',
        ),
        playgroundController: playgroundCtrl,
        useExpressFormat: true,
        customComponents: [
          ComponentImplementation(
            name: 'WeatherForm',
            schema: S.object(
              properties: {'title': S.string()},
            ),
            builder: (ctx, node, props, buildChild) => const SizedBox(),
          ),
          ComponentImplementation(
            name: 'WeatherChart',
            schema: S.object(
              properties: {
                'title': S.string(),
                'times': S.list(items: S.string()),
                'channels': S.list(
                  items: S.object(
                    properties: {
                      'label': S.string(),
                      'values': S.list(items: S.number()),
                    },
                  ),
                ),
              },
            ),
            builder: (ctx, node, props, buildChild) => const SizedBox(),
          ),
        ],
      );

      controller.processModelOutput(
        '<a2ui>\nsurface("main")\nroot = WeatherForm(title="Select City")\n</a2ui>',
      );
      expect(controller.activeSurfaceIds.toList(), equals(['main']));

      controller.processModelOutput(
        'Graz, Austria — 24h outlook.\n'
        '<a2ui>\n'
        'surface("main")\n'
        'root = WeatherChart(title="Graz", times=["2026-12-19T21:00"], channels=[{"label": "temperature_2m", "values": [3.2]}])\n'
        '</a2ui>',
      );

      final ids = controller.activeSurfaceIds.toList();
      expect(ids.length, equals(2));
      expect(ids, contains('main'));
      expect(ids.any((id) => id.startsWith('main_')), isTrue);

      final surfaceEntries = controller.entries
          .where((e) => e.kind == A2uiChatEntryKind.surface)
          .toList();
      expect(surfaceEntries.length, equals(2));

      final errorLogs = playgroundCtrl.messages
          .where((m) => m.content.contains('[A2UI Process Error]'))
          .toList();
      expect(errorLogs, isEmpty);

      controller.dispose();
      playgroundCtrl.dispose();
    },
  );

  test(
    'McpA2uiChatController recovers Gemma 4 Express drift (missing <a2ui>, same-line \$/ bindings, colon keyword args)',
    () {
      final playgroundCtrl = PlaygroundController(
        initialLlmConfig: const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          baseUrl: 'http://127.0.0.1:8089/v1',
          model: 'gemma4-26b',
          apiKey: 'local',
        ),
      );
      final controller = McpA2uiChatController(
        llmConfig: const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          baseUrl: 'http://127.0.0.1:8089/v1',
          model: 'gemma4-26b',
          apiKey: 'local',
        ),
        playgroundController: playgroundCtrl,
        useExpressFormat: true,
        customComponents: [
          ComponentImplementation(
            name: 'WeatherChart',
            schema: S.object(
              properties: {
                'title': S.string(),
                'times': S.list(items: S.string()),
                'channels': S.list(
                  items: S.object(
                    properties: {
                      'label': S.string(),
                      'values': S.list(items: S.number()),
                    },
                  ),
                ),
              },
            ),
            builder: (ctx, node, props, buildChild) => const SizedBox(),
          ),
        ],
      );

      const rawGemmaOutput = r'''
$/times = ["2026-12-20T14:00", "2026-12-21T00:00", "2026-12-22T00:00", "2026-12-23T00:00", "2026-12-24T00:00", "2026-12-25T00:00", "2026-12-26T00:00", "2026-12-27T00:00"]

$/temp_values = [13.8, 9.4, 5.6, 3.7, 4.7, 5.9, 8.2, 10.9] $/precip_values = [0.0, 0.0, 0.0, 0.3, 1.0, 2.3, 0.5, 0.0]

root = Column([ Text("7-Day Weather Forecast for Vienna", variant="body"), Divider(axis="horizontal"), WeatherChart( title="Temperature and Precipitation in Vienna", times: $/times, channels: [ {label: "Temperature (°C)", values: $/temp_values}, {label: "Precipitation (mm)", values: $/precip_values} ] ) ]) </a2ui>
''';

      controller.processModelOutput(rawGemmaOutput);

      expect(controller.activeSurfaceIds, isNotEmpty);
      expect(
        controller.entries.where((e) => e.kind == A2uiChatEntryKind.surface),
        isNotEmpty,
      );
      final surface = controller.surfaceFor(controller.activeSurfaceIds.first);
      expect(surface, isNotNull);
      final weatherChart = surface!.componentsModel.entries
          .map((e) => e.value)
          .firstWhere((c) => c.type == 'WeatherChart');
      expect((weatherChart.properties['times'] as List).length, 8);
      final channels = weatherChart.properties['channels'] as List;
      expect(channels.length, 2);
      expect(((channels[0] as Map)['values'] as List), isA<List>());
      expect(((channels[0] as Map)['values'] as List).length, 8);
      expect(((channels[1] as Map)['values'] as List).length, 8);
      final errorLogs = playgroundCtrl.messages
          .where(
            (m) =>
                m.content.contains('[A2UI Express Compile Error]') ||
                m.content.contains('[A2UI Process Error]'),
          )
          .toList();
      expect(errorLogs, isEmpty);
      expect(McpA2uiChatController.sanitizeAssistantText(rawGemmaOutput), isEmpty);

      controller.dispose();
      playgroundCtrl.dispose();
    },
  );
}

class _CountingSwarmTool extends McpLocalTool {
  int execCount = 0;

  @override
  String get name => 'query_swarm_status';

  @override
  String get description => 'Returns swarm telemetry.';

  @override
  Map<String, dynamic> get inputSchema => const {
        'type': 'object',
        'properties': <String, dynamic>{},
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    execCount++;
    return MCPToolResult.text('{"active_agents":3}');
  }
}
