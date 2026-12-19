# CLAUDE.md — `flutter_a2ui_mcp`

Quick reference for Claude Code working in or integrating `flutter_a2ui_mcp` (`^1.2.20`).

- Full agent guide: [AGENTS.md](AGENTS.md)
- Detailed Agent Skill: [skills/flutter-a2ui-mcp/SKILL.md](skills/flutter-a2ui-mcp/SKILL.md)

## Quick Integration

```dart
import 'package:flutter_a2ui_mcp/flutter_a2ui_mcp.dart';

const app = MaterialApp(
  localizationsDelegates: materialUiLocalizationsDelegates,
  home: Scaffold(
    body: A2uiMcpPlayground(
      initialLlmConfig: LlmConfig(
        provider: LlmProvider.gemini,
        model: 'gemini-3.8-flash',
        apiKey: 'YOUR_API_KEY',
      ),
      showAgentInspector: true,
    ),
  ),
);
```

## Critical Pitfalls

- **Never clash `material_ui` with `package:flutter/material.dart`** (re-exported by `flutter_a2ui_mcp`).
- **Use `ComponentImplementation` for custom components** with `a2ui_core 0.10` / Express 1.0 (`customComponents: [...]`).
- **Surface ID collisions**: `McpA2uiChatController` automatically remaps repeated `surface("main")` IDs across follow-up turns; check `[A2UI Process Error]` / `[A2UI Express Compile Error]` in `AgentInspector` logs if a surface fails to render.
- **Listener timing in tests**: Register `controller.addListener(...)` **after** `controller.sendMessage(...)` because `sendMessage` notifies synchronously when appending the user entry before setting `isGenerating = true`.
- **Replace `flutter_genui_mcp`**: Always use `flutter_a2ui_mcp`.

## Verify

```powershell
flutter analyze --no-pub
flutter test --no-pub
```
