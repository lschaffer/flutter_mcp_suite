# AGENTS.md — `flutter_a2ui_mcp`

Dynamic Agent-to-User Interface (A2UI 1.0 Express & JSON) generative UI widget for Flutter with MCP tool execution. Replaces deprecated `flutter_genui_mcp` / `genui`.

- **Package**: `flutter_a2ui_mcp: ^1.2.20` (`a2ui_flutter: ^0.6.0`, `a2ui_core: ^0.10.0`, `a2ui_agent: ^0.6.0`, `json_schema_builder: ^0.1.7`, `material_ui: ^1.14.0`, `dart_mcp_core: ^1.5.30`, `flutter_ui_mcp_core: ^1.5.36`)
- **Import**: `import 'package:flutter_a2ui_mcp/flutter_a2ui_mcp.dart';`
- **Live Demo**: https://tealkit.dev/flutter_mcp_suite/flutter_a2ui_mcp
- **Skill**: [skills/flutter-a2ui-mcp/SKILL.md](skills/flutter-a2ui-mcp/SKILL.md)
- **Claude Guide**: [CLAUDE.md](CLAUDE.md)

## Key APIs

- `A2uiMcpPlayground` (`FlutterA2uiMcp`), `A2uiChatView` (`McpA2uiChatView`), `McpA2uiChatController`.
- Custom components: `ComponentImplementation` via `customComponents:` (recommended for `a2ui_core 0.10` / Express 1.0) or `A2uiCatalogItemDefinition` + `A2uiCatalogRegistry`.
- `buildA2uiCatalog(...)`, `A2uiMaterialSurfaceHost`, `McpLocalTool`.

## Runtime Guarantees (`1.2.20`)

- **A2UI 1.0 Express by default** (`useExpressFormat: true`) with JSON fallback.
- **Auto-remaps colliding `surface("main")` IDs** across follow-up turns (`main_<ts>_<rand>`) and rewrites matching `updateComponents` / `updateDataModel` / `deleteSurface` messages.
- **Sanitizes v1.0 `createSurface.components`**, logs `[A2UI Process Error]` to `PlaygroundController`, strips `<tool_call>` XML, and removes empty tool-call assistant bubbles.
- **Live `streamingStatus`**: mirrors Hypura prefill & reasoning progress to `PlaygroundController.updateStreamingStatus` and renders beside low-GPU `SteppedThinkingSpinner`.
- **Desktop Claude Code CLI**: works out of the box with `LlmProvider.claudeCode`.

## Constraints

- **Strict `material_ui` rule**: Do not import `package:flutter/material.dart` alongside `flutter_a2ui_mcp` (alias `as fm` only if strictly needed).
- **Vanilla Flutter state only**: No Riverpod, Bloc, MobX, or Provider.

## Verify

```powershell
flutter analyze --no-pub
flutter test --no-pub
```
