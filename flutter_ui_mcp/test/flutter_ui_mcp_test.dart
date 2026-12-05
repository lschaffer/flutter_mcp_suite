import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_ui_mcp/flutter_ui_mcp.dart';

void main() {
  test('LlmConfig default values test', () {
    const config = LlmConfig(
      provider: LlmProvider.none,
      model: '',
      apiKey: '',
    );
    expect(config.temperature, equals(0.2));
    expect(config.thinking, isFalse);
    expect(config.isConfigured, isFalse);
  });

  test('McpServerConfig json serialization test', () {
    const config = McpServerConfig(
      id: 'test-id',
      name: 'Test Server',
      url: 'https://test.mcp.io',
      isOnline: true,
      description: 'A test server description',
    );

    final json = config.toJson();
    expect(json['id'], equals('test-id'));
    expect(json['name'], equals('Test Server'));
    expect(json['url'], equals('https://test.mcp.io'));
    expect(json['isOnline'], isTrue);
    expect(json['description'], equals('A test server description'));

    final deserialized = McpServerConfig.fromJson(json);
    expect(deserialized.id, equals('test-id'));
    expect(deserialized.name, equals('Test Server'));
    expect(deserialized.url, equals('https://test.mcp.io'));
    expect(deserialized.isOnline, isTrue);
    expect(deserialized.description, equals('A test server description'));
  });

  test('McpPlayground default visibility parameters test', () {
    const playground = McpPlayground();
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

  test('McpPlayground custom visibility parameters test', () {
    const playground = McpPlayground(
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

  testWidgets('McpPlayground renders without AppBar when showAppBar is false',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(
        home: McpPlayground(
          showAppBar: false,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();

    expect(find.byType(AppBar), findsNothing);
  });

  testWidgets('McpPlayground renders custom widget via topBarBuilder',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: McpPlayground(
          topBarBuilder: (context, controller, actions) {
            return AppBar(
              key: const Key('custom-topbar'),
              title: const Text('Custom Tealkit Bar'),
            );
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();

    expect(find.byKey(const Key('custom-topbar')), findsOneWidget);
    expect(find.text('Custom Tealkit Bar'), findsOneWidget);
  });

  testWidgets('McpChatView renders message stream and input bar in isolation',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = PlaygroundController();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: McpChatView(controller: controller),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();

    expect(find.byType(McpChatView), findsOneWidget);
    expect(find.byType(McpChatInputBar), findsOneWidget);
    expect(find.text('Ready to assist'), findsOneWidget);
  });

  testWidgets('McpPlayground uses ListView.builder and wraps AgentInspector in RepaintBoundary',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = PlaygroundController();
    controller.loadMessages([
      for (int i = 0; i < 120; i++)
        ChatMessage(
          id: 'msg_$i',
          content: 'Long conversation message #$i',
          role: i.isEven ? ChatRole.user : ChatRole.assistant,
          timestamp: DateTime.now(),
        ),
    ]);

    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    controller.isInspectorVisible = true;

    await tester.pumpWidget(
      MaterialApp(
        home: McpPlayground(
          controller: controller,
          disableConfigDialog: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();

    // Ensure conversation container and AgentInspector are isolated with RepaintBoundary
    final listViewFinder = find.byType(ListView).first;
    final listView = tester.widget<ListView>(listViewFinder);
    expect(listView.childrenDelegate, isA<SliverChildBuilderDelegate>());
    expect(
      find.ancestor(
        of: listViewFinder,
        matching: find.byType(RepaintBoundary),
      ),
      findsWidgets,
    );

    // Off-screen messages beyond the viewport should not all be eagerly built
    final builtBubbles = tester.widgetList(find.byType(ChatBubble)).length;
    expect(builtBubbles, greaterThan(0));
    expect(builtBubbles, lessThan(40));

    // AgentInspector sidebar is visible and isolated in a RepaintBoundary
    expect(find.byType(AgentInspector), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byType(AgentInspector),
        matching: find.byType(RepaintBoundary),
      ),
      findsWidgets,
    );
  });

  testWidgets('McpPlayground uses SteppedThinkingSpinner instead of CircularProgressIndicator when generating',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = _GeneratingPlaygroundController();

    await tester.pumpWidget(
      MaterialApp(
        home: McpPlayground(
          controller: controller,
          disableConfigDialog: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();

    expect(
      find.text('Agent is thinking and processing tool calls...'),
      findsOneWidget,
    );
    expect(find.byType(SteppedThinkingSpinner), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pump(const Duration(milliseconds: 300));
    controller.dispose();
  });
}

class _GeneratingPlaygroundController extends PlaygroundController {
  @override
  bool get isGenerating => true;
}
