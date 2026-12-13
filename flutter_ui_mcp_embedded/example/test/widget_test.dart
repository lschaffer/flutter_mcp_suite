import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui_mcp_embedded/flutter_ui_mcp_embedded.dart';
import 'package:flutter_ui_mcp_embedded_example/main.dart';

void main() {
  testWidgets('EmbeddedLlmExampleApp renders driver status and presets', (
    WidgetTester tester,
  ) async {
    FlutterUiMcpEmbedded.register();
    await tester.pumpWidget(const EmbeddedLlmExampleApp());
    await tester.pump();

    expect(find.text('Flutter UI MCP Embedded Example'), findsOneWidget);
    expect(find.text('Load GGUF Model'), findsOneWidget);
  });
}
