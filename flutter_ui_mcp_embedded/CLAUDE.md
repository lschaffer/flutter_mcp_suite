# CLAUDE.md — `flutter_ui_mcp_embedded`

Quick reference for Claude Code working in or integrating `flutter_ui_mcp_embedded` (`^1.5.39`).

- Full agent guide: [AGENTS.md](AGENTS.md)
- Detailed Agent Skill: [skills/flutter-ui-mcp-embedded/SKILL.md](skills/flutter-ui-mcp-embedded/SKILL.md)

## Quick Integration

```dart
import 'package:flutter_ui_mcp/flutter_ui_mcp.dart';
import 'package:flutter_ui_mcp_embedded/flutter_ui_mcp_embedded.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterUiMcpEmbedded.register();
  runApp(const MyApp());
}
```

## Critical Pitfalls

- Do **not** import `llamadart` inside `dart_mcp_core` or `flutter_ui_mcp_core`.
- On Flutter Web, refresh the bridge with `dart run llamadart:web_setup` after `llamadart` upgrades.
- Pure-Dart console apps should use `llamadart` directly and wire `LLMService.embeddedHandler` / `embeddedStreamHandler`.

## Verify

```powershell
flutter analyze --no-pub
```
