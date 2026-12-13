import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SubAgentExecution Model Tests', () {
    test('initializes with running status and tracks progress', () {
      final sub = SubAgentExecution(
        id: 'sub-1',
        task: 'Scrape documentation',
        depth: 1,
        startedAt: DateTime.now(),
      );

      expect(sub.id, 'sub-1');
      expect(sub.task, 'Scrape documentation');
      expect(sub.depth, 1);
      expect(sub.isRunning, isTrue);
      expect(sub.isCompleted, isFalse);

      sub.addProgress('Fetched page 1');
      expect(sub.progressUpdates, contains('Fetched page 1'));

      sub.complete('Synthesized 5 pages');
      expect(sub.isRunning, isFalse);
      expect(sub.isCompleted, isTrue);
      expect(sub.result, 'Synthesized 5 pages');
      expect(sub.completedAt, isNotNull);
    });

    test('toJson and fromJson roundtrip correctly', () {
      final sub = SubAgentExecution(
        id: 'sub-2',
        task: 'Unit testing',
        depth: 2,
        startedAt: DateTime.now(),
      );
      sub.addProgress('Running test suite');
      sub.complete('All tests passed');

      final json = sub.toJson();
      final restored = SubAgentExecution.fromJson(json);

      expect(restored.id, sub.id);
      expect(restored.task, sub.task);
      expect(restored.depth, sub.depth);
      expect(restored.result, sub.result);
      expect(restored.progressUpdates, sub.progressUpdates);
    });
  });

  group('EvalController Tests', () {
    test('initializes with default tasks and allows add/remove', () {
      final ctrl = EvalController();
      expect(ctrl.tasks.length, greaterThanOrEqualTo(3));

      ctrl.addTask(
        const EvalTask(
          id: 'custom-task',
          name: 'Custom Evaluation',
          prompt: 'Echo TEST_PASS',
          expectedOutput: 'TEST_PASS',
        ),
      );
      expect(ctrl.tasks.any((t) => t.id == 'custom-task'), isTrue);

      ctrl.removeTask('custom-task');
      expect(ctrl.tasks.any((t) => t.id == 'custom-task'), isFalse);

      ctrl.clearTasks();
      expect(ctrl.tasks, isEmpty);

      ctrl.resetTasksToDefault();
      expect(ctrl.tasks.length, greaterThanOrEqualTo(3));
    });
  });

  group('PlaygroundController Phase 2 State Extensions', () {
    late PlaygroundController controller;

    setUp(() {
      controller = PlaygroundController(
        initialLlmConfig: const LlmConfig(
          provider: LlmProvider.openai,
          apiKey: 'mock-key',
          model: 'gpt-4o',
        ),
      );
    });

    test('Episodic memory store and memory archive reactive getters', () {
      expect(controller.enableEpisodicMemory, isTrue);
      expect(controller.memoryArchive, isEmpty);

      controller.episodicMemoryStore.addEntry(
        EpisodicMemoryEntry(
          archiveId: 'mem_1',
          startTurnIndex: 1,
          endTurnIndex: 3,
          timestamp: DateTime.now(),
          rawMessages: [
            ChatMessage.user('What is the weather in Berlin?'),
            ChatMessage.assistant('It is 22 degrees.'),
          ],
          summary: 'User asked about weather in Berlin; assistant replied 22C.',
        ),
      );

      expect(controller.memoryArchive.length, 1);
      expect(controller.memoryArchive.first.archiveId, 'mem_1');

      controller.clearMemoryArchive();
      expect(controller.memoryArchive, isEmpty);
    });

    test('Dynamic skills registration and toggle', () {
      expect(controller.dynamicSkills, isEmpty);
      expect(controller.activeSkillNames, isEmpty);

      final skill = const SkillDefinition(
        name: 'sqlite_expert',
        description: 'Enables querying SQLite databases',
        systemPrompt: 'You are an SQLite expert.',
      );

      controller.registerDynamicSkill(skill);
      expect(controller.dynamicSkills.length, 1);
      expect(controller.dynamicSkills.first.name, 'sqlite_expert');

      controller.toggleDynamicSkill('sqlite_expert');
      expect(controller.activeSkillNames, contains('sqlite_expert'));

      controller.toggleDynamicSkill('sqlite_expert');
      expect(controller.activeSkillNames, isNot(contains('sqlite_expert')));

      controller.activateSkills(['sqlite_expert']);
      expect(controller.activeSkillNames, contains('sqlite_expert'));

      controller.deactivateSkills(['sqlite_expert']);
      expect(controller.activeSkillNames, isEmpty);
    });

    test('Pending multimodal parts staging and clearing', () {
      expect(controller.pendingParts, isEmpty);

      final docPart = DocumentPart(
        bytes: Uint8List.fromList([1, 2, 3]),
        fileName: 'data.csv',
        mimeType: 'text/csv',
      );

      controller.addPendingPart(docPart);
      expect(controller.pendingParts.length, 1);
      expect(controller.pendingParts.first, isA<DocumentPart>());

      controller.removePendingPart(0);
      expect(controller.pendingParts, isEmpty);

      controller.addPendingPart(docPart);
      controller.clearPendingParts();
      expect(controller.pendingParts, isEmpty);
    });

    test('Agent Inspector visibility state and toggle', () {
      expect(controller.isInspectorVisible, isTrue);
      controller.toggleInspector();
      expect(controller.isInspectorVisible, isFalse);
      controller.isInspectorVisible = true;
      expect(controller.isInspectorVisible, isTrue);
    });
  });

  group('Widget Tests for Phase 2 UI Dialogs & Components', () {
    testWidgets('DynamicSkillDock renders active and inactive skill chips',
        (tester) async {
      final controller = PlaygroundController(
        initialLlmConfig: const LlmConfig(
          provider: LlmProvider.openai,
          apiKey: 'mock-key',
          model: 'gpt-4o',
        ),
      );

      controller.registerDynamicSkill(
        const SkillDefinition(
          name: 'git_reviewer',
          description: 'Reviews git diffs',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DynamicSkillDock(controller: controller),
          ),
        ),
      );

      expect(find.text('git_reviewer'), findsOneWidget);

      await tester.tap(find.text('git_reviewer'));
      await tester.pump();

      expect(controller.activeSkillNames, contains('git_reviewer'));
    });

    testWidgets('MemoryArchiveDialog renders empty state and search',
        (tester) async {
      final controller = PlaygroundController(
        initialLlmConfig: const LlmConfig(
          provider: LlmProvider.openai,
          apiKey: 'mock-key',
          model: 'gpt-4o',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              height: 700,
              child: MemoryArchiveDialog(controller: controller),
            ),
          ),
        ),
      );

      expect(find.text('Episodic Memory Archive'), findsOneWidget);
      expect(find.textContaining('Search archived turns'), findsOneWidget);
      expect(find.textContaining('No memories archived yet'), findsOneWidget);
    });

    test('ClipboardPayload image and document media properties', () {
      final imgPayload = ClipboardPayload(
        type: ClipboardContentType.image,
        name: 'screenshot.png',
        mimeType: 'image/png',
        bytes: Uint8List.fromList([1, 2, 3]),
      );
      expect(imgPayload.isMedia, isTrue);

      final docPayload = ClipboardPayload(
        type: ClipboardContentType.document,
        name: 'spec.md',
        mimeType: 'text/markdown',
        text: '# Title',
      );
      expect(docPayload.isMedia, isTrue);

      final textPayload = const ClipboardPayload(
        type: ClipboardContentType.text,
        name: 'text',
        mimeType: 'text/plain',
        text: 'hello',
      );
      expect(textPayload.isMedia, isFalse);
    });
  });

  group('ModelPricingService Tests', () {
    test('isLocalOrFree accurately detects free/local models and endpoints', () {
      expect(
        ModelPricingService.isLocalOrFree(
          const LlmConfig(
            provider: LlmProvider.ollama,
            model: 'llama3:8b',
            apiKey: '',
          ),
        ),
        isTrue,
      );

      expect(
        ModelPricingService.isLocalOrFree(
          const LlmConfig(
            provider: LlmProvider.embedded,
            model: 'model.gguf',
            apiKey: '',
          ),
        ),
        isTrue,
      );

      expect(
        ModelPricingService.isLocalOrFree(
          const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            model: 'qwen',
            baseUrl: 'http://localhost:11434/v1',
            apiKey: '',
          ),
        ),
        isTrue,
      );

      expect(
        ModelPricingService.isLocalOrFree(
          const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            model: 'deepseek-v3',
            baseUrl: 'http://127.0.0.1:8000/v1',
            apiKey: '',
          ),
        ),
        isTrue,
      );

      expect(
        ModelPricingService.isLocalOrFree(
          const LlmConfig(
            provider: LlmProvider.openaiCompatible,
            model: 'deepseek-ai/DeepSeek-V3',
            baseUrl: 'https://api.deepinfra.com/v1/openai',
            apiKey: 'key',
          ),
        ),
        isFalse,
      );
    });

    test('fetchPrice returns free \$0 for local or ollama endpoints', () async {
      final price = await ModelPricingService.fetchPrice(
        const LlmConfig(
          provider: LlmProvider.ollama,
          model: 'qwen2.5:7b',
          baseUrl: 'http://localhost:11434',
          apiKey: '',
        ),
      );

      expect(price.isFree, isTrue);
      expect(price.hasPricing, isTrue);
      expect(price.inputPer1MUsd, 0.0);
      expect(price.outputPer1MUsd, 0.0);
      expect(price.rateDescription, contains('Local'));
    });

    test('fetchPrice returns unknown for empty or unreachable configuration without hardcoded values', () async {
      final price = await ModelPricingService.fetchPrice(
        const LlmConfig(
          provider: LlmProvider.openaiCompatible,
          model: 'non-existent-synthetic-model-99999',
          baseUrl: 'http://invalid-fake-host-999.xyz',
          apiKey: '',
        ),
      );

      expect(price.hasPricing, isFalse);
      expect(price.rateDescription, 'Price: Unknown');
    });

    test('ModelPriceInfo formattedContextWindow and toEur conversions', () {
      const info1M = ModelPriceInfo(
        inputPer1MUsd: 1.0,
        outputPer1MUsd: 2.0,
        contextWindow: 1000000,
        rateDescription: 'test',
      );
      expect(info1M.formattedContextWindow, '1M');

      const info128k = ModelPriceInfo(
        inputPer1MUsd: 1.0,
        outputPer1MUsd: 2.0,
        contextWindow: 128000,
        rateDescription: 'test',
      );
      expect(info128k.formattedContextWindow, '128k');

      const infoNone = ModelPriceInfo(
        inputPer1MUsd: 1.0,
        outputPer1MUsd: 2.0,
        contextWindow: null,
        rateDescription: 'test',
      );
      expect(infoNone.formattedContextWindow, isNull);

      expect(ModelPricingService.toEur(1.0), closeTo(0.92, 0.001));
    });

    testWidgets('LlmConfigForm renders model pricing and context banner for local model', (tester) async {
      final modelCtrl = TextEditingController(text: 'llama3:8b');
      final apiKeyCtrl = TextEditingController();
      final baseUrlCtrl = TextEditingController(text: 'http://localhost:11434');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LlmConfigForm(
                provider: LlmProvider.ollama,
                onProviderChanged: (_) {},
                modelCtrl: modelCtrl,
                apiKeyCtrl: apiKeyCtrl,
                baseUrlCtrl: baseUrlCtrl,
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(LlmConfigForm), findsOneWidget);
      expect(find.textContaining('Free / Local Model'), findsOneWidget);
      expect(find.textContaining('131k'), findsOneWidget);
    });

    testWidgets('LlmConfigForm excludes LlmProvider.embedded when driver is not registered', (tester) async {
      // Ensure driver is unregistered
      EmbeddedLlmRegistry.unregister();
      expect(EmbeddedLlmRegistry.isAvailable, isFalse);

      final modelCtrl = TextEditingController();
      final apiKeyCtrl = TextEditingController();
      final baseUrlCtrl = TextEditingController();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LlmConfigForm(
                provider: LlmProvider.none,
                onProviderChanged: (_) {},
                modelCtrl: modelCtrl,
                apiKeyCtrl: apiKeyCtrl,
                baseUrlCtrl: baseUrlCtrl,
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Open the Dropdown
      await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>));
      await tester.pumpAndSettle();

      // Verify Embedded provider is NOT shown in dropdown items
      expect(find.text(LlmProvider.embedded.displayName), findsNothing);
      expect(find.text(LlmProvider.gemini.displayName), findsWidgets);
    });

    test('PlaygroundController sanitizes embedded provider to none when driver is not registered', () {
      EmbeddedLlmRegistry.unregister();
      expect(EmbeddedLlmRegistry.isAvailable, isFalse);

      final controller = PlaygroundController(
        initialLlmConfig: const LlmConfig(
          provider: LlmProvider.embedded,
          model: 'qwen2.5.gguf',
          apiKey: '',
        ),
      );

      expect(controller.llmConfig.provider, equals(LlmProvider.none));
    });
  });

  group('SystemPromptTemplate Tests', () {
    test('default templates contain expected entries', () {
      expect(kDefaultSystemPromptTemplates.length, equals(3));
      expect(kDefaultSystemPromptTemplates.any((t) => t.label == 'Coding Expert'), isTrue);
      expect(kDefaultSystemPromptTemplates.any((t) => t.label == 'Vision Analyst'), isTrue);
      expect(kDefaultSystemPromptTemplates.any((t) => t.label == 'Data & Tools Agent'), isTrue);
    });

    testWidgets('SettingsPanel renders custom templates and updates systemPrompt on tap', (tester) async {
      final controller = PlaygroundController();
      const customTemplates = [
        SystemPromptTemplate(
          label: 'Customer Support',
          prompt: 'You are a friendly customer support representative.',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPanel(
              controller: controller,
              initialTabIndex: 0,
              systemPromptTemplates: customTemplates,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Quick Persona Templates:'), findsOneWidget);
      expect(find.text('Customer Support'), findsOneWidget);
      expect(find.text('Coding Expert'), findsNothing);

      // Tap on the chip
      await tester.tap(find.text('Customer Support'));
      await tester.pumpAndSettle();

      expect(controller.systemPrompt, 'You are a friendly customer support representative.');
    });

    testWidgets('SettingsPanel hides templates when showSystemPromptTemplates is false', (tester) async {
      final controller = PlaygroundController();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPanel(
              controller: controller,
              initialTabIndex: 0,
              showSystemPromptTemplates: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Quick Persona Templates:'), findsNothing);
      expect(find.text('Coding Expert'), findsNothing);
    });

    testWidgets('LlmProfilesTab renders multi-profiles, strategy panel, and hides embedded when unavailable', (tester) async {
      final initialConfigs = [
        const LlmConfig(
          id: 'llm_mistral_1',
          name: 'Mistral Primary',
          provider: LlmProvider.mistral,
          model: 'mistral-medium-latest',
          apiKey: 'key1',
        ),
        const LlmConfig(
          id: 'llm_mistral_2',
          name: 'Mistral Codestral',
          provider: LlmProvider.mistral,
          model: 'codestral-latest',
          apiKey: 'key2',
        ),
      ];

      final controller = PlaygroundController(
        initialLlmConfigs: initialConfigs,
      );

      expect(controller.llmConfigs.length, equals(2));
      expect(controller.selectedLlmId, equals('llm_mistral_1'));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LlmProfilesTab(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Heading and Add LLM button
      expect(find.text('Configured LLMs'), findsOneWidget);
      expect(find.text('Add LLM'), findsOneWidget);

      // Both profile cards rendered
      expect(find.text('Mistral Primary'), findsOneWidget);
      expect(find.text('Mistral Codestral'), findsOneWidget);
      expect(find.text('Active / Primary'), findsOneWidget);

      // Embedded tab should NOT be present when EmbeddedLlmRegistry is not available
      expect(find.text('Embedded'), findsNothing);

      // Global Tool Rules & Strategy card
      expect(find.text('Global Tool Rules & Strategy'), findsOneWidget);

      // Tap to expand strategy
      await tester.tap(find.text('Global Tool Rules & Strategy'));
      await tester.pumpAndSettle();

      expect(find.text('Inject Tool Calling Rules'), findsOneWidget);
      expect(find.text('Tool Delivery Strategy'), findsWidgets);

      // Collapse strategy to bring cards into viewport
      await tester.tap(find.text('Global Tool Rules & Strategy'));
      await tester.pumpAndSettle();

      // Tap Set Active on second profile
      await tester.tap(find.text('Set Active'));
      await tester.pumpAndSettle();

      expect(controller.selectedLlmId, equals('llm_mistral_2'));
    });

    testWidgets(
      'tapping Add LLM defaults to OpenAI Compatible with empty URL and model and no error toast',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        EmbeddedLlmRegistry.unregister();

        final controller = PlaygroundController(
          storageDelegate: _TestStorageDelegate(),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LlmProfilesTab(controller: controller),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add LLM'));
        await tester.pumpAndSettle();

        final dropdown = tester.widget<DropdownButtonFormField<LlmProvider>>(
          find.byType(DropdownButtonFormField<LlmProvider>),
        );
        expect(dropdown.initialValue, equals(LlmProvider.openaiCompatible));

        final textFields = tester.widgetList<TextField>(
          find.byType(TextField),
        );
        final baseUrlField = textFields.firstWhere(
          (f) => f.decoration?.labelText == 'Base Endpoint URL (optional)',
        );
        expect(baseUrlField.controller?.text, isEmpty);

        expect(find.text('Select or search model...'), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
      },
    );
  });

  group('WorkflowSaveDialog & Progressive Tool Selection Tests', () {
    testWidgets('WorkflowSaveDialog saves only last prompt turn and displays omitted turns hint', (tester) async {
      final controller = PlaygroundController();

      final now = DateTime.now();
      // Add conversation history with 3 turns
      final messages = [
        ChatMessage(
          id: 'msg-1',
          role: ChatRole.user,
          content: 'Old Turn 1: Analyze codebase',
          type: MessageType.text,
          timestamp: now,
        ),
        ChatMessage(
          id: 'msg-2',
          role: ChatRole.assistant,
          content: 'Analysis complete.',
          type: MessageType.text,
          timestamp: now,
        ),
        ChatMessage(
          id: 'msg-3',
          role: ChatRole.user,
          content: 'Old Turn 2: Run linter',
          type: MessageType.text,
          timestamp: now,
        ),
        ChatMessage(
          id: 'msg-4',
          role: ChatRole.assistant,
          content: 'Linting clean.',
          type: MessageType.text,
          timestamp: now,
        ),
        ChatMessage(
          id: 'msg-5',
          role: ChatRole.user,
          content: 'Latest Step 1: Run unit tests\n++#++\nLatest Step 2: Deploy staging',
          type: MessageType.text,
          timestamp: now,
        ),
        ChatMessage(
          id: 'msg-6',
          role: ChatRole.assistant,
          content: 'Tests passed.',
          type: MessageType.text,
          timestamp: now,
        ),
      ];
      for (final m in messages) {
        controller.addMessage(m);
      }

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkflowSaveDialog(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Check hint about omitted earlier turns
      expect(
        find.text('Saving the most recent prompt turn (2 earlier turn(s) omitted from workflow).'),
        findsOneWidget,
      );

      // Check subprompt badge and steps
      expect(find.text('2 subprompts'), findsOneWidget);
      expect(find.text('Subprompt 1:'), findsOneWidget);
      expect(find.text('Latest Step 1: Run unit tests'), findsOneWidget);
      expect(find.text('Subprompt 2:'), findsOneWidget);
      expect(find.text('Latest Step 2: Deploy staging'), findsOneWidget);

      // Ensure older turns are not in the prompt preview
      expect(find.text('Old Turn 1: Analyze codebase'), findsNothing);
      expect(find.text('Old Turn 2: Run linter'), findsNothing);
    });

    testWidgets('WorkflowSaveDialog prioritizes unsentInput over chat history', (tester) async {
      final controller = PlaygroundController();

      controller.addMessage(
        ChatMessage(
          id: 'msg-prev',
          role: ChatRole.user,
          content: 'Previous Turn Prompt',
          type: MessageType.text,
          timestamp: DateTime.now(),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkflowSaveDialog(
              controller: controller,
              unsentInput: 'Draft Prompt: Check Kubernetes cluster',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Saving the current uncommitted prompt (1 earlier conversation turn(s) omitted).'),
        findsOneWidget,
      );
      expect(find.text('Draft Prompt: Check Kubernetes cluster'), findsOneWidget);
      expect(find.text('Previous Turn Prompt'), findsNothing);
    });

    test('Progressive discovery sanitizes meta-tools and enables catalog tools', () async {
      final catalogTools = [
        _SampleTool('tool_alpha'),
        _SampleTool('tool_beta'),
      ];

      final storage = _TestStorageDelegate();
      // Simulate stale storage with meta tools
      await storage.saveEnabledTools({'mcp_list_tools', 'mcp_call_tool'});

      final controller = PlaygroundController(
        storageDelegate: storage,
        progressiveMcpDiscovery: true,
        customLocalTools: catalogTools,
      );

      // Await initialization post-load
      await Future.delayed(const Duration(milliseconds: 50));

      // Meta-tools should have been stripped and catalog tools equipped
      expect(controller.enabledToolNames.contains('mcp_list_tools'), isFalse);
      expect(controller.enabledToolNames.contains('mcp_call_tool'), isFalse);
      expect(controller.enabledToolNames.contains('tool_alpha'), isTrue);
      expect(controller.enabledToolNames.contains('tool_beta'), isTrue);
    });

    test('PlaygroundController restores all saved profiles on app restart even when initialLlmConfig is passed', () async {
      final storage = _TestStorageDelegate();
      await storage.saveLlmConfigs([
        const LlmConfig(
          id: 'p1',
          name: 'Primary Gemma',
          provider: LlmProvider.openaiCompatible,
          model: 'google/gemma-4-31B-it',
          apiKey: '',
          baseUrl: 'https://api.deepinfra.com/v1/openai',
        ),
        const LlmConfig(
          id: 'p2',
          name: 'Gemini Flash',
          provider: LlmProvider.gemini,
          model: 'gemini-3.7-flash',
          apiKey: 'test-key',
        ),
      ], selectedId: 'p2');

      // Now create controller simulating app restart (Shift+R) with only initial config
      final controller = PlaygroundController(
        storageDelegate: storage,
        initialLlmConfig: const LlmConfig(
          id: 'p1',
          name: 'Primary Gemma',
          provider: LlmProvider.openaiCompatible,
          model: 'google/gemma-4-31B-it',
          apiKey: '',
        ),
      );

      // Wait for _initAndLoad to complete
      await Future.delayed(const Duration(milliseconds: 50));

      expect(controller.llmConfigs.length, equals(2));
      expect(controller.llmConfigs.any((c) => c.id == 'p1'), isTrue);
      expect(controller.llmConfigs.any((c) => c.id == 'p2'), isTrue);
      expect(controller.selectedLlmId, equals('p2'));
      expect(controller.llmConfig.model, equals('gemini-3.7-flash'));
    });
  });

  group('Chat View Background & Step Controls Tests', () {
    test('PlaygroundController chat background state and setters notify listeners', () {
      final controller = PlaygroundController();
      int notifyCount = 0;
      controller.addListener(() => notifyCount++);

      expect(controller.chatBackgroundDecoration, isNull);
      expect(controller.showEmptyChatState, isTrue);
      expect(controller.emptyChatBuilder, isNull);

      controller.setChatBackgroundDecoration(const BoxDecoration(color: Color(0xFF123456)));
      expect(controller.chatBackgroundDecoration, isNotNull);
      expect(notifyCount, equals(1));

      controller.setShowEmptyChatState(false);
      expect(controller.showEmptyChatState, isFalse);
      expect(notifyCount, equals(2));

      controller.setEmptyChatBuilder((context) => const SizedBox(key: Key('custom-empty')));
      expect(controller.emptyChatBuilder, isNotNull);
      expect(notifyCount, equals(3));
    });

    testWidgets('SubPromptListEditor does not render duplicated + Step button', (tester) async {
      final controller = TextEditingController(text: 'Step 1 text');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SubPromptListEditor(
              controller: controller,
              chatMode: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Should show 'Step 1' header tab
      expect(find.text('Step 1'), findsOneWidget);
      // Should NOT show any '+ Step' or 'Add step' button in the tab row
      expect(find.text('Step'), findsNothing);
      expect(find.byTooltip('Add step'), findsNothing);
      // Should show the single right-aligned + button
      expect(find.byTooltip('Add step after this one'), findsOneWidget);
    });

    testWidgets('McpChatView supports custom background and empty state suppression', (tester) async {
      final controller = PlaygroundController();
      const testDecoration = BoxDecoration(color: Color(0xFF0A0E17));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: McpChatView(
              controller: controller,
              backgroundDecoration: testDecoration,
              showEmptyState: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Empty state text should be suppressed
      expect(find.text('Ready to assist'), findsNothing);
      expect(find.text('Send a message to start the conversation.'), findsNothing);

      // Verify Container with testDecoration exists
      final containerFinder = find.byWidgetPredicate(
        (widget) => widget is Container && widget.decoration == testDecoration,
      );
      expect(containerFinder, findsOneWidget);
    });

    testWidgets('McpChatView renders emptyChatBuilder when provided', (tester) async {
      final controller = PlaygroundController();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: McpChatView(
              controller: controller,
              emptyChatBuilder: (context) => const Center(
                child: Text('Custom wallpaper image background', key: Key('custom-bg-text')),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('custom-bg-text')), findsOneWidget);
      expect(find.text('Ready to assist'), findsNothing);
    });

    testWidgets('PlaygroundController terminalShell forwards shell to TerminalExecTool and renders selector in SettingsPanel', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final terminalTool = TerminalExecTool();
      final controller = PlaygroundController(
        storageDelegate: _TestStorageDelegate(),
        customLocalTools: [terminalTool],
      );

      expect(controller.terminalShell, isNotEmpty);
      expect(terminalTool.shell, controller.terminalShell);

      await controller.updateTerminalShell('cmd');
      expect(controller.terminalShell, 'cmd');
      expect(terminalTool.shell, 'cmd');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsPanel(controller: controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Coding & Terminal Shell'), findsOneWidget);
      expect(find.text('Terminal Shell (terminal_exec)'), findsOneWidget);
    });

    testWidgets('ChatBubble typing indicator and AgentInspector are isolated with RepaintBoundary', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final controller = _GeneratingPlaygroundController(
        storageDelegate: _TestStorageDelegate(),
      );

      final emptyAssistantMsg = ChatMessage(
        id: 'typing_1',
        content: '',
        role: ChatRole.assistant,
        timestamp: DateTime.now(),
      );
      controller.addMessage(emptyAssistantMsg);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Expanded(
                  child: ChatBubble(
                    message: emptyAssistantMsg,
                    controller: controller,
                  ),
                ),
                SizedBox(
                  width: 360,
                  height: 600,
                  child: AgentInspector(controller: controller),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(AgentInspector),
          matching: find.byType(RepaintBoundary),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byType(ChatBubble),
          matching: find.byType(RepaintBoundary),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.byType(ChatBubble),
          matching: find.byType(SteppedTypingIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(SteppedTypingIndicator),
          matching: find.byType(AnimatedBuilder),
        ),
        findsNothing,
      );

      // Pump past a 300ms step tick to ensure timer-driven step advances cleanly
      await tester.pump(const Duration(milliseconds: 300));

      controller.dispose();
    });

    testWidgets('SteppedThinkingSpinner uses RepaintBoundary and low-FPS timer without CircularProgressIndicator', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: SteppedThinkingSpinner(size: 16, strokeWidth: 2),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(SteppedThinkingSpinner), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SteppedThinkingSpinner),
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );

      // Advance stepped arc tick
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SteppedThinkingSpinner), findsOneWidget);
    });

    test('PlaygroundController throttles rapid streaming listener notifications', () async {
      SharedPreferences.setMockInitialValues({});
      final controller = PlaygroundController(
        storageDelegate: _TestStorageDelegate(),
      )..streamNotifyThrottle = const Duration(milliseconds: 80);

      // Let constructor async init settle before counting streaming notifications
      await Future<void>.delayed(const Duration(milliseconds: 80));

      int notifyCount = 0;
      controller.addListener(() => notifyCount++);

      // Simulate 20 rapid streaming tokens within ~10ms
      for (int i = 0; i < 20; i++) {
        controller.debugNotifyStreamingListeners();
      }
      // First fires immediately, subsequent 19 coalesce into 1 scheduled timer
      expect(notifyCount, equals(1));

      await Future<void>.delayed(const Duration(milliseconds: 110));
      expect(notifyCount, equals(2));

      controller.dispose();
    });
  });

  group('LlmConfigForm Base Endpoint URL defaults and resets', () {
    testWidgets(
      'pre-fills editable default URL and hintText for openai, claude, gemini, and mistral',
      (tester) async {
        final expectedDefaults = <LlmProvider, String>{
          LlmProvider.openai: 'https://api.openai.com/v1',
          LlmProvider.claude: 'https://api.anthropic.com',
          LlmProvider.gemini:
              'https://generativelanguage.googleapis.com/v1beta',
          LlmProvider.mistral: 'https://api.mistral.ai/v1',
        };

        for (final entry in expectedDefaults.entries) {
          final modelCtrl = TextEditingController();
          final apiKeyCtrl = TextEditingController();
          final baseUrlCtrl = TextEditingController();

          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: LlmConfigForm(
                    provider: entry.key,
                    onProviderChanged: (_) {},
                    modelCtrl: modelCtrl,
                    apiKeyCtrl: apiKeyCtrl,
                    baseUrlCtrl: baseUrlCtrl,
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(baseUrlCtrl.text, equals(entry.value));
          final urlFieldFinder = find.byWidgetPredicate(
            (w) => w is TextField && w.controller == baseUrlCtrl,
          );
          expect(urlFieldFinder, findsOneWidget);
          final textField = tester.widget<TextField>(urlFieldFinder);
          expect(textField.decoration?.hintText, equals(entry.value));

          await tester.enterText(urlFieldFinder, 'https://custom.proxy.local/v1');
          expect(baseUrlCtrl.text, equals('https://custom.proxy.local/v1'));

          modelCtrl.dispose();
          apiKeyCtrl.dispose();
          baseUrlCtrl.dispose();
        }
      },
    );

    testWidgets(
      'switching providers clears model and resets edited URL to default URL or empty generic hint',
      (tester) async {
        var provider = LlmProvider.openai;
        final modelCtrl = TextEditingController(text: 'mistral-medium-latest');
        final apiKeyCtrl = TextEditingController();
        final baseUrlCtrl = TextEditingController();

        Future<void> selectProvider(LlmProvider target) async {
          await tester.tap(find.byType(DropdownButtonFormField<LlmProvider>));
          await tester.pumpAndSettle();
          await tester.tap(find.text(target.displayName).last);
          await tester.pumpAndSettle();
        }

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                return Scaffold(
                  body: SingleChildScrollView(
                    child: LlmConfigForm(
                      provider: provider,
                      onProviderChanged: (val) {
                        setState(() => provider = val);
                      },
                      modelCtrl: modelCtrl,
                      apiKeyCtrl: apiKeyCtrl,
                      baseUrlCtrl: baseUrlCtrl,
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pump();

        expect(baseUrlCtrl.text, equals('https://api.openai.com/v1'));

        // Edit to a custom URL before switching providers.
        final urlFieldFinder = find.byWidgetPredicate(
          (w) => w is TextField && w.controller == baseUrlCtrl,
        );
        await tester.enterText(urlFieldFinder, 'https://my-custom-gateway/v1');
        expect(baseUrlCtrl.text, equals('https://my-custom-gateway/v1'));

        await selectProvider(LlmProvider.gemini);
        expect(modelCtrl.text, isEmpty);
        expect(
          baseUrlCtrl.text,
          equals('https://generativelanguage.googleapis.com/v1beta'),
        );
        expect(
          tester.widget<TextField>(urlFieldFinder).decoration?.hintText,
          equals('https://generativelanguage.googleapis.com/v1beta'),
        );

        modelCtrl.text = 'gemini-2.5-flash';
        await selectProvider(LlmProvider.claude);
        expect(modelCtrl.text, isEmpty);
        expect(baseUrlCtrl.text, equals('https://api.anthropic.com'));
        expect(
          tester.widget<TextField>(urlFieldFinder).decoration?.hintText,
          equals('https://api.anthropic.com'),
        );

        modelCtrl.text = 'claude-sonnet-4-6';
        await selectProvider(LlmProvider.openaiCompatible);
        expect(modelCtrl.text, isEmpty);
        expect(baseUrlCtrl.text, isEmpty);
        final genericHint =
            tester.widget<TextField>(urlFieldFinder).decoration?.hintText ?? '';
        expect(genericHint, contains('https://api.example.com/v1'));
        expect(genericHint.toLowerCase(), isNot(contains('hetzner')));

        // Edit custom URL and model on openaiCompatible, then switch to Ollama -> both reset.
        modelCtrl.text = 'qwen2.5-7b-instruct';
        await tester.enterText(urlFieldFinder, 'http://127.0.0.1:8080/v1');
        await selectProvider(LlmProvider.ollama);
        expect(modelCtrl.text, isEmpty);
        expect(baseUrlCtrl.text, isEmpty);
        expect(
          tester.widget<TextField>(urlFieldFinder).decoration?.hintText,
          equals(LlmConfigForm.baseUrlHintForProvider(LlmProvider.ollama)),
        );

        modelCtrl.dispose();
        apiKeyCtrl.dispose();
        baseUrlCtrl.dispose();
      },
    );

    testWidgets(
      'preserves pre-existing custom baseUrl on init and allows editing it',
      (tester) async {
        final modelCtrl = TextEditingController(text: 'gpt-4o');
        final apiKeyCtrl = TextEditingController(text: 'sk-test');
        final baseUrlCtrl = TextEditingController(
          text: 'https://gateway.internal.example/openai/v1',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LlmConfigForm(
                  provider: LlmProvider.openai,
                  onProviderChanged: (_) {},
                  modelCtrl: modelCtrl,
                  apiKeyCtrl: apiKeyCtrl,
                  baseUrlCtrl: baseUrlCtrl,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(
          baseUrlCtrl.text,
          equals('https://gateway.internal.example/openai/v1'),
        );

        final urlFieldFinder = find.byWidgetPredicate(
          (w) => w is TextField && w.controller == baseUrlCtrl,
        );
        await tester.enterText(
          urlFieldFinder,
          'https://gateway.internal.example/openai/v2',
        );
        expect(
          baseUrlCtrl.text,
          equals('https://gateway.internal.example/openai/v2'),
        );

        modelCtrl.dispose();
        apiKeyCtrl.dispose();
        baseUrlCtrl.dispose();
      },
    );
  });

  group('EvalBenchmarkDialog live low-GPU progress', () {
    testWidgets(
      'shows SteppedThinkingSpinner and live task progress without CircularProgressIndicator while running',
      (tester) async {
        final completer = Completer<void>();
        LLMService.clearCache();
        LLMService.httpClientFactory = () => _DelayedEvalHttpClient(completer);
        addTearDown(() {
          if (!completer.isCompleted) completer.complete();
          LLMService.httpClientFactory = null;
          LLMService.clearCache();
        });

        final controller = PlaygroundController(
          storageDelegate: _TestStorageDelegate(),
          initialLlmConfig: const LlmConfig(
            provider: LlmProvider.openai,
            model: 'gpt-4o-mini',
            apiKey: 'sk-eval-test',
          ),
        );
        controller.evalController
          ..clearTasks()
          ..addTask(
            const EvalTask(
              id: 't-1',
              name: 'Sanity Check',
              prompt: 'Reply with OK',
              expectedOutput: 'OK',
            ),
          );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: EvalBenchmarkDialog(controller: controller),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(SteppedThinkingSpinner), findsNothing);
        expect(find.text('Run Benchmark'), findsOneWidget);

        await tester.tap(find.text('Run Benchmark'));
        await tester.pump(const Duration(milliseconds: 50));

        // While in flight: low-GPU SteppedThinkingSpinner + progress banner + Running... label; zero 60 FPS spinners.
        expect(find.byType(SteppedThinkingSpinner), findsAtLeastNWidgets(2));
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.textContaining('Evaluating 1 / 1: Sanity Check'), findsOneWidget);
        expect(find.text('Running...'), findsOneWidget);
        expect(find.text('Evaluating Benchmark...'), findsOneWidget);

        completer.complete();
        await tester.pumpAndSettle();

        expect(find.byType(SteppedThinkingSpinner), findsNothing);
        expect(find.text('100.0%'), findsOneWidget);
        expect(find.text('1 / 1'), findsOneWidget);
        expect(find.text('Run Benchmark'), findsOneWidget);

        controller.dispose();
      },
    );

    test(
      'ModelPricingService skips /models host query for official API providers',
      () {
        expect(
          ModelPricingService.shouldQueryHostModelsEndpoint(
            const LlmConfig(
              provider: LlmProvider.claude,
              model: 'claude-opus-4-8',
              apiKey: 'test',
              baseUrl: 'https://api.anthropic.com',
            ),
          ),
          isFalse,
        );
        expect(
          ModelPricingService.shouldQueryHostModelsEndpoint(
            const LlmConfig(
              provider: LlmProvider.gemini,
              model: 'gemini-3.8-flash',
              apiKey: 'test',
              baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
            ),
          ),
          isFalse,
        );
        expect(
          ModelPricingService.shouldQueryHostModelsEndpoint(
            const LlmConfig(
              provider: LlmProvider.openai,
              model: 'gpt-5.2',
              apiKey: 'test',
              baseUrl: 'https://api.openai.com/v1',
            ),
          ),
          isFalse,
        );
        expect(
          ModelPricingService.shouldQueryHostModelsEndpoint(
            const LlmConfig(
              provider: LlmProvider.mistral,
              model: 'mistral-large-latest',
              apiKey: 'test',
              baseUrl: 'https://api.mistral.ai/v1',
            ),
          ),
          isFalse,
        );
        expect(
          ModelPricingService.shouldQueryHostModelsEndpoint(
            const LlmConfig(
              provider: LlmProvider.openaiCompatible,
              model: 'zai-org/GLM-5.3-Flash',
              apiKey: 'test',
              baseUrl: '',
            ),
          ),
          isFalse,
        );
        expect(
          ModelPricingService.shouldQueryHostModelsEndpoint(
            const LlmConfig(
              provider: LlmProvider.openaiCompatible,
              model: 'zai-org/GLM-5.3-Flash',
              apiKey: 'test',
              baseUrl: 'https://api.deepinfra.com/v1/openai',
            ),
          ),
          isTrue,
        );
      },
    );

    group('Binary Document Attachment Extraction Tests', () {
      test(
        'sendMessage invokes attachmentTextExtractor for PDF and injects text for non-multimodal models without duplicating',
        () async {
          final capturedBodies = <String>[];
          LLMService.clearCache();
          LLMService.httpClientFactory =
              () => _CapturingChatHttpClient(capturedBodies);
          addTearDown(() {
            LLMService.httpClientFactory = null;
            LLMService.clearCache();
          });

          SharedPreferences.setMockInitialValues({});
          var extractorCalls = 0;
          final controller = PlaygroundController(
            storageDelegate: _TestStorageDelegate(),
            initialLlmConfig: const LlmConfig(
              provider: LlmProvider.openai,
              apiKey: 'test-key-pdf-1',
              model: 'gpt-4o-mini',
              isMultiModal: false,
            ),
            attachmentTextExtractor: (att) async {
              extractorCalls++;
              if (att.name == 'quarterly_report.pdf') {
                return 'Q4 revenue grew 24% YoY to \$12.4M.';
              }
              return null;
            },
          );
          addTearDown(controller.dispose);

          final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4 fake'));
          await controller.sendMessage(
            'Summarize the attached report',
            attachments: [
              MessageAttachment(
                id: 'att-pdf-1',
                name: 'quarterly_report.pdf',
                path: '/tmp/quarterly_report.pdf',
                mimeType: 'application/pdf',
                bytes: pdfBytes,
                size: pdfBytes.length,
              ),
            ],
          );

          expect(extractorCalls, 1);

          final userMsg = controller.messages.firstWhere(
            (m) => m.role == ChatRole.user,
          );
          final docParts = (userMsg.parts ?? []).whereType<DocumentPart>();
          expect(docParts, hasLength(1));
          expect(docParts.first.fileName, 'quarterly_report.pdf');
          expect(
            docParts.first.textContent,
            'Q4 revenue grew 24% YoY to \$12.4M.',
          );

          expect(capturedBodies, isNotEmpty);
          final sentJson = capturedBodies.last;
          expect(sentJson, contains('[Attached File: quarterly_report.pdf]'));
          expect(sentJson, contains('Q4 revenue grew 24% YoY to \$12.4M.'));
          // Extracted content should not be emitted a second time via DocumentPart
          expect(
            'Q4 revenue grew 24%'.allMatches(sentJson).length,
            equals(1),
          );
        },
      );

      test(
        'sendMessage appends unavailable notice when no attachmentTextExtractor is registered',
        () async {
          final capturedBodies = <String>[];
          LLMService.clearCache();
          LLMService.httpClientFactory =
              () => _CapturingChatHttpClient(capturedBodies);
          addTearDown(() {
            LLMService.httpClientFactory = null;
            LLMService.clearCache();
          });

          SharedPreferences.setMockInitialValues({});
          final controller = PlaygroundController(
            storageDelegate: _TestStorageDelegate(),
            initialLlmConfig: const LlmConfig(
              provider: LlmProvider.openai,
              apiKey: 'test-key-pdf-2',
              model: 'gpt-4o-mini',
              isMultiModal: false,
            ),
          );
          addTearDown(controller.dispose);

          final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.4 binary'));
          await controller.sendMessage(
            'Check this PDF',
            attachments: [
              MessageAttachment(
                id: 'att-pdf-2',
                name: 'manual.pdf',
                path: '/tmp/manual.pdf',
                mimeType: 'application/pdf',
                bytes: pdfBytes,
                size: pdfBytes.length,
              ),
            ],
          );

          expect(capturedBodies, isNotEmpty);
          expect(
            capturedBodies.last,
            contains(
              '[Attached binary file: manual.pdf (application/pdf) — text extraction unavailable]',
            ),
          );
        },
      );

      test(
        'standalone DocumentPart in pendingParts is preserved when isMultiModal is false',
        () async {
          final capturedBodies = <String>[];
          LLMService.clearCache();
          LLMService.httpClientFactory =
              () => _CapturingChatHttpClient(capturedBodies);
          addTearDown(() {
            LLMService.httpClientFactory = null;
            LLMService.clearCache();
          });

          SharedPreferences.setMockInitialValues({});
          final controller = PlaygroundController(
            storageDelegate: _TestStorageDelegate(),
            initialLlmConfig: const LlmConfig(
              provider: LlmProvider.openai,
              apiKey: 'test-key-doc-3',
              model: 'gpt-4o-mini',
              isMultiModal: false,
            ),
          );
          addTearDown(controller.dispose);

          controller.addPendingPart(
            const DocumentPart(
              fileName: 'notes.docx',
              mimeType:
                  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
              textContent: 'Action item: upgrade runtime before release.',
            ),
          );
          await controller.sendMessage('Review the action item');

          expect(capturedBodies, isNotEmpty);
          expect(capturedBodies.last, contains('notes.docx'));
          expect(
            capturedBodies.last,
            contains('Action item: upgrade runtime before release.'),
          );
        },
      );
    });
  });
}

class _DelayedEvalHttpClient extends http.BaseClient {
  final Completer<void> gate;

  _DelayedEvalHttpClient(this.gate);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await gate.future;
    final body = jsonEncode({
      'id': 'chatcmpl-eval',
      'object': 'chat.completion',
      'created': 1700000000,
      'model': 'gpt-4o-mini',
      'choices': [
        {
          'index': 0,
          'message': {'role': 'assistant', 'content': 'OK'},
          'finish_reason': 'stop',
        },
      ],
      'usage': {
        'prompt_tokens': 10,
        'completion_tokens': 2,
        'total_tokens': 12,
      },
    });
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _CapturingChatHttpClient extends http.BaseClient {
  final List<String> capturedBodies;

  _CapturingChatHttpClient(this.capturedBodies);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final reqBytes = await request.finalize().toBytes();
    capturedBodies.add(utf8.decode(reqBytes, allowMalformed: true));
    final body = jsonEncode({
      'id': 'chatcmpl-capture',
      'object': 'chat.completion',
      'created': 1700000000,
      'model': 'gpt-4o-mini',
      'choices': [
        {
          'index': 0,
          'message': {'role': 'assistant', 'content': 'Processed document.'},
          'finish_reason': 'stop',
        },
      ],
      'usage': {
        'prompt_tokens': 10,
        'completion_tokens': 3,
        'total_tokens': 13,
      },
    });
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _GeneratingPlaygroundController extends PlaygroundController {
  _GeneratingPlaygroundController({super.storageDelegate});

  @override
  bool get isGenerating => true;
}

class _TestStorageDelegate extends McpPlaygroundStorageDelegate {
  Set<String> _tools = {};
  List<LlmConfig>? _savedConfigs;
  String? _savedSelectedId;

  @override
  Future<void> saveLlmConfig(LlmConfig config) async {}
  @override
  Future<LlmConfig?> loadLlmConfig() async => null;
  @override
  Future<void> saveLlmConfigs(List<LlmConfig> configs, {String? selectedId}) async {
    _savedConfigs = configs;
    _savedSelectedId = selectedId;
  }
  @override
  Future<({List<LlmConfig> configs, String? selectedId})?> loadLlmConfigs() async {
    if (_savedConfigs == null) return null;
    return (configs: _savedConfigs!, selectedId: _savedSelectedId);
  }
  @override
  Future<void> saveServers(List<McpServerConfig> servers) async {}
  @override
  Future<List<McpServerConfig>> loadServers() async => [];
  @override
  Future<void> saveSetups(List<SavedPlaygroundSetup> setups) async {}
  @override
  Future<List<SavedPlaygroundSetup>> loadSetups() async => [];

  @override
  Future<Set<String>> loadEnabledTools() async => _tools;

  @override
  Future<void> saveEnabledTools(Set<String> tools) async {
    _tools = tools;
  }
}

class _SampleTool extends McpLocalTool {
  @override
  final String name;
  @override
  final String description;
  @override
  final Map<String, dynamic> inputSchema;

  _SampleTool(this.name)
      : description = 'Tool $name',
        inputSchema = const {'type': 'object'};

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async =>
      MCPToolResult(content: [MCPContent(type: 'text', text: name)]);
}

