---
name: flutter-ui-mcp
description: Guide for AI coding agents integrating flutter_ui_mcp (^1.5.36) — the drop-in conversational AI Agent & MCP Playground widget for Flutter with tool calling, dynamic skills, episodic memory, sub-agents, progressive MCP discovery, eval benchmarks, Hypura live prefill progress, and desktop Claude Code CLI support.
version: 1.5.36
author: lschaffer
tags:
  - flutter
  - dart
  - mcp
  - ai-agent
  - chatbot
  - material-ui
---

# `flutter_ui_mcp` Skill (`^1.5.36`)

Use this skill when adding a complete, drop-in AI Agent & MCP Playground widget (`McpPlayground` / `FlutterUiMcp`) or standalone `McpChatView` to a Flutter app.

**Live WebAssembly Demo:** https://tealkit.dev/flutter_mcp_suite/flutter_ui_mcp

## Installation & Import

```yaml
dependencies:
  flutter_ui_mcp: ^1.5.36
```

```dart
import 'package:flutter_ui_mcp/flutter_ui_mcp.dart';
```

> [!IMPORTANT]
> **Strict `material_ui` Policy**: `flutter_ui_mcp` re-exports `dart_mcp_core` and `flutter_ui_mcp_core` (which re-exports `package:material_ui/material_ui.dart` `hide GlobalMaterialLocalizations`). **Never** import `package:flutter/material.dart` in the same file without hiding/aliasing.

## Minimal Drop-In Setup

```dart
import 'package:flutter_ui_mcp/flutter_ui_mcp.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      localizationsDelegates: materialUiLocalizationsDelegates,
      home: Scaffold(
        body: McpPlayground(
          initialLlmConfig: LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-3.8-flash',
            apiKey: 'YOUR_API_KEY',
          ),
          showAgentInspector: true,
        ),
      ),
    );
  }
}
```

*(Note: `FlutterUiMcp` is a typedef alias for `McpPlayground`.)*

## Key Features & Customization

- **`McpPlayground` hooks**: `initialLlmConfig`, `initialServers`, `initialLocalMcpServers`, `customLocalTools`, `storageDelegate`, `topBarBuilder`, `settingsDialogBuilder`, `showAgentInspector`, `progressiveMcpDiscovery`.
- **Standalone embedded chat**: `McpChatView` + `PlaygroundController` (vanilla `ChangeNotifier`).
- **Custom Dart-native tools**: subclass `McpLocalTool` (implement `name`, `description`, `inputSchema`, `execute`) and pass in `customLocalTools`.
- **Dynamic Skills, Memory & Sub-Agents**: ZIP skill import/export, progressive two-tier MCP tool discovery, episodic memory recall, and hierarchical sub-agent delegation.
- **Desktop Local Claude Code CLI**: selecting `LlmProvider.claudeCode` on Windows/macOS/Linux shows `ClaudeCodeConfigPanel` and Claude Pro/Max usage limits in `AgentInspector`.
- **Live Hypura Prefill Progress**: displays `[Hypura]` prefill status live in `ChatBubble` and `AgentInspector`.
- **Optional On-Device GGUF Models**: add `flutter_ui_mcp_embedded: ^1.5.39` and call `FlutterUiMcpEmbedded.register()` in `main()`.

## Critical Constraints

- Vanilla Flutter state only (`ChangeNotifier`, `ValueNotifier`, `StatefulWidget`).
- Keep Web CORS in mind for remote MCP servers and OpenAI-compatible gateways.
- Subprocess MCP servers and `LlmProvider.claudeCode` are desktop-only (Windows, macOS, Linux).

## Verification

```powershell
Set-Location flutter_ui_mcp
flutter analyze --no-pub
```
