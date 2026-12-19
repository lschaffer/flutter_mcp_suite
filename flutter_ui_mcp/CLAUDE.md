# CLAUDE.md — `flutter_ui_mcp`

Quick reference for Claude Code working in or integrating `flutter_ui_mcp` (`^1.5.36`).

- Full agent guide: [AGENTS.md](AGENTS.md)
- Detailed Agent Skill: [skills/flutter-ui-mcp/SKILL.md](skills/flutter-ui-mcp/SKILL.md)

## Minimal Usage

```dart
import 'package:flutter_ui_mcp/flutter_ui_mcp.dart';

const app = MaterialApp(
  localizationsDelegates: materialUiLocalizationsDelegates,
  home: Scaffold(
    body: McpPlayground(
      initialLlmConfig: LlmConfig(
        provider: LlmProvider.gemini,
        model: 'gemini-3.8-flash',
        apiKey: 'YOUR_API_KEY',
      ),
    ),
  ),
);
```

## Critical Pitfalls

- Do **not** import `package:flutter/material.dart` alongside `package:flutter_ui_mcp/flutter_ui_mcp.dart`.
- On Web, remote MCP servers and OpenAI-compatible gateways must allow browser CORS.
- Subprocess MCP servers and `LlmProvider.claudeCode` are desktop-only.
- To enable offline GGUF models, add `flutter_ui_mcp_embedded: ^1.5.39` and call `FlutterUiMcpEmbedded.register()` before `runApp`.

## Verify

```powershell
flutter analyze --no-pub
```
