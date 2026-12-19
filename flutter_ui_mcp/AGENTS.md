# AGENTS.md — `flutter_ui_mcp`

Drop-in conversational AI Agent & Model Context Protocol (MCP) Playground widget for Flutter.

- **Package**: `flutter_ui_mcp: ^1.5.36` (re-exports `dart_mcp_core` & `flutter_ui_mcp_core`)
- **Import**: `import 'package:flutter_ui_mcp/flutter_ui_mcp.dart';`
- **Live Demo**: https://tealkit.dev/flutter_mcp_suite/flutter_ui_mcp
- **Skill**: [skills/flutter-ui-mcp/SKILL.md](skills/flutter-ui-mcp/SKILL.md)
- **Claude Guide**: [CLAUDE.md](CLAUDE.md)

## Key APIs

- `McpPlayground` (typedef alias `FlutterUiMcp`) — full drop-in playground with `topBarBuilder`, `settingsDialogBuilder`, `customLocalTools`, `initialLlmConfig`, `initialServers`, `initialLocalMcpServers`, `progressiveMcpDiscovery`, `showAgentInspector`.
- `McpChatView` — standalone embedded chat view for custom host layouts.
- Re-exports `McpLocalTool`, `LlmConfig`, `LlmProvider`, `PlaygroundController`, `material_ui`, and `materialUiLocalizationsDelegates`.

## Constraints

- **Strict `material_ui` rule**: Do not import `package:flutter/material.dart` alongside `flutter_ui_mcp`.
- **Vanilla Flutter state only**: No Riverpod, Bloc, MobX, or Provider.
- **Desktop-only subprocesses**: stdio MCP servers and `LlmProvider.claudeCode` require Windows, macOS, or Linux.
- **Embedded GGUF models**: Add opt-in `flutter_ui_mcp_embedded: ^1.5.39` and call `FlutterUiMcpEmbedded.register()` in `main()`.

## Verify

```powershell
flutter analyze --no-pub
```
