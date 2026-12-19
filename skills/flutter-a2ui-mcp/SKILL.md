---
name: flutter-a2ui-mcp
description: Comprehensive guide for AI coding agents integrating flutter_a2ui_mcp (^1.2.20) — Google's A2UI 1.0 Express & JSON generative UI standard combined with MCP tools, material_ui (^1.14.0), live Hypura prefill status, colliding surface ID remapping, and Claude Code CLI compatibility. Replaces deprecated flutter_genui_mcp.
version: 1.2.20
author: lschaffer
tags:
  - flutter
  - dart
  - a2ui
  - mcp
  - generative-ui
  - agentic-ui
  - dynamic-surfaces
---

# `flutter_a2ui_mcp` Skill (`^1.2.20`)

Use this skill when building dynamic generative / agentic UI in Flutter with **`flutter_a2ui_mcp`** (modern successor to the discontinued `flutter_genui_mcp` / `genui` package).

**Live WebAssembly Demo:** https://tealkit.dev/flutter_mcp_suite/flutter_a2ui_mcp

## Installation & Core Stack

```yaml
dependencies:
  flutter_a2ui_mcp: ^1.2.20
  # Transitive / aligned versions in this suite:
  # dart_mcp_core: ^1.5.30
  # flutter_ui_mcp_core: ^1.5.36
  # a2ui_flutter: ^0.6.0
  # a2ui_core: ^0.10.0
  # a2ui_agent: ^0.6.0
  # json_schema_builder: ^0.1.7
  # material_ui: ^1.14.0
```

> [!IMPORTANT]
> **Strict `material_ui` Policy**: `flutter_a2ui_mcp` re-exports `package:material_ui/material_ui.dart` (`hide GlobalMaterialLocalizations`) via `flutter_ui_mcp_core`, along with `a2ui_core`, `a2ui_flutter`, `json_schema_builder` (`Schema`, `S`), and `dart_mcp_core`.
> **Never** import `package:flutter/material.dart` alongside `package:flutter_a2ui_mcp/flutter_a2ui_mcp.dart` in the same file without aliasing (`as fm`) to avoid ambiguous symbol clashes (`MaterialApp`, `ThemeData`, `Card`, `Icons`).

## Quick Setup (`A2uiMcpPlayground`)

```dart
import 'package:flutter_a2ui_mcp/flutter_a2ui_mcp.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      localizationsDelegates: materialUiLocalizationsDelegates,
      home: Scaffold(
        body: A2uiMcpPlayground(
          initialLlmConfig: LlmConfig(
            provider: LlmProvider.gemini,
            model: 'gemini-3.8-flash',
            apiKey: 'YOUR_GEMINI_API_KEY',
          ),
          showAgentInspector: true,
        ),
      ),
    );
  }
}
```

## Custom A2UI Components (Two Supported Patterns)

### Pattern A: `ComponentImplementation` via `customComponents` (Recommended for `a2ui_core 0.10` / Express 1.0)

```dart
final metricComponent = ComponentImplementation(
  name: 'KpiMetricCard',
  schema: S.object(
    properties: {
      'title': S.string(description: 'Metric title'),
      'value': S.string(description: 'Formatted metric value'),
    },
    required: ['title', 'value'],
  ),
  builder: (context, node, props, buildChild) {
    final title = props['title']?.toString() ?? 'Metric';
    final value = props['value']?.toString() ?? '-';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(title), Text(value)],
        ),
      ),
    );
  },
);

A2uiMcpPlayground(customComponents: [metricComponent]);
```

### Pattern B: `A2uiCatalogItemDefinition` + `A2uiCatalogRegistry`

Register a builder with `A2uiCatalogRegistry.register('key', (ctx, node, props, buildChild) => ...)` and pass `A2uiCatalogItemDefinition(type: '...', builder: 'key', schema: S.object(...))` via `a2uiCatalogItems:`.

## Custom Local MCP Tools

```dart
import 'dart:convert';
import 'package:flutter_a2ui_mcp/flutter_a2ui_mcp.dart';

class SystemStatusTool extends McpLocalTool {
  @override
  String get name => 'get_system_status';

  @override
  String get description => 'Retrieves CPU and memory telemetry.';

  @override
  Map<String, dynamic> get inputSchema => {
        'type': 'object',
        'properties': {
          'system': {'type': 'string'},
        },
        'required': ['system'],
      };

  @override
  Future<MCPToolResult> execute(Map<String, dynamic> arguments) async {
    return MCPToolResult.text(jsonEncode({
      'system': arguments['system'],
      'cpuUsage': '24%',
      'status': 'HEALTHY',
    }));
  }
}
```

## Key Runtime Behaviors (`McpA2uiChatController` in `1.2.20`)

- **A2UI 1.0 Express by default** (`useExpressFormat: true`): teaches the model `<a2ui>...</a2ui>` Express DSL via `a2ui_agent`'s `ExpressPromptGenerator`, and also falls back cleanly to fenced JSON / `<a2ui-json>` / direct shorthand `{"component": "..."}`.
- **Automatic Colliding Surface ID Remapping**: if a follow-up turn reuses `surface("main")` in `createSurface`, `McpA2uiChatController` remaps it to a unique ID (`main_<ts>_<rand>`) and rewrites matching `updateComponents` / `updateDataModel` / `deleteSurface` messages so subsequent widgets render instead of failing with `A2uiStateError`.
- **v1.0 Envelope Sanitization & Error Logging**: sanitizes both `updateComponents.components` and `createSurface.components` via `_sanitizeV1ComponentEnvelope`, and logs `[A2UI Process Error]` to `PlaygroundController` instead of silently swallowing errors.
- **Live Streaming Status (Hypura & Reasoning)**: tracks `streamingStatus` from `LLMStreamChunk.statusMessage`, mirrors it to `PlaygroundController.updateStreamingStatus` / `AgentInspector`, and renders it in monospace beside `SteppedThinkingSpinner` (low-GPU ~3.3 FPS).
- **Claude Code CLI & Textual Tool-Call Hygiene**: strips closed/in-progress `<tool_call>` blocks in `_sanitizeAssistantText` and drops empty sanitized assistant bubbles when `requestedToolCalls.isNotEmpty`. Works out of the box with `LlmProvider.claudeCode` on desktop via `ClaudeCodeService.runCompletionStream` (`--safe-mode --tools "" --system-prompt-file`).
- **Dark-Mode Material Hosting**: `A2uiMaterialSurfaceHost` bridges `material_ui` theme/localizations into rendered A2UI surfaces.

## Migration Summary from `flutter_genui_mcp`

| Old API (`flutter_genui_mcp`) | New API (`flutter_a2ui_mcp`) |
| :--- | :--- |
| `package:flutter_genui_mcp/flutter_genui_mcp.dart` | `package:flutter_a2ui_mcp/flutter_a2ui_mcp.dart` |
| `GenuiMcpPlayground` / `FlutterGenUiMcp` | `A2uiMcpPlayground` (`FlutterA2uiMcp`) |
| `McpGenuiChatController` | `McpA2uiChatController` |
| `GenuiCatalogItemDefinition` / `GenuiCatalogRegistry` | `A2uiCatalogItemDefinition` / `A2uiCatalogRegistry` |
| `genui: ^0.10.4` (discontinued) | `a2ui_flutter: ^0.6.0`, `a2ui_core: ^0.10.0`, `a2ui_agent: ^0.6.0` |

## Testing Guidelines

1. Call `TestWidgetsFlutterBinding.ensureInitialized();`
2. Do **not** import `package:flutter/material.dart` (alias `as fm` only if strictly needed for `fm.Theme.of(...)` assertions).
3. In `McpA2uiChatController` listener tests, register `controller.addListener(...)` **after** `controller.sendMessage(...)` (or track `_isGenerating` explicitly) because `sendMessage` notifies synchronously when appending the user entry before setting `isGenerating = true`.
4. Verify:
   ```powershell
   Set-Location flutter_a2ui_mcp
   flutter analyze --no-pub
   flutter test --no-pub
   ```
