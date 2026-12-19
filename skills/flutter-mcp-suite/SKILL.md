---
name: flutter-mcp-suite
description: Umbrella package router and engineering guide for the flutter_mcp_suite Dart/Flutter monorepo (dart_mcp_core, flutter_ui_mcp_core, flutter_ui_mcp, flutter_ui_mcp_embedded, flutter_a2ui_mcp). Helps AI coding agents pick the right package, follow strict material_ui and WASM-safety rules, and wire MCP tools, LLM providers (incl. local Claude Code CLI & Hypura), embedded GGUF models, and A2UI 1.0 generative UI.
version: 2.0.0
author: lschaffer
tags:
  - flutter
  - dart
  - mcp
  - a2ui
  - llm
  - agents
  - claude-code
  - embedded-llm
---

# Flutter MCP Suite Skill (Package Router)

Use this skill whenever building or modifying Dart/Flutter apps that integrate with **`flutter_mcp_suite`** (`pub.dev/publishers/tealkit.dev/packages`). It routes you to the exact package and specialized skill for your task.

## Choose the Right Package

| Goal | Package | Version | Specialized Skill |
| :--- | :--- | :--- | :--- |
| Headless Dart agent loop, CLI, LLM adapters, MCP HTTP/SSE/stdio, OAuth, evals, or local Claude Code CLI driver (no Flutter) | **`dart_mcp_core`** | `^1.5.30` | `dart-mcp-core` |
| Build custom chat/settings/inspector UIs using shared controllers & widgets | **`flutter_ui_mcp_core`** | `^1.5.36` | `flutter-ui-mcp-core` |
| Drop-in AI agent chat playground with tools, dynamic skills, memory, sub-agents | **`flutter_ui_mcp`** | `^1.5.36` | `flutter-ui-mcp` |
| Offline on-device GGUF inference (`llamadart` desktop FFI + Web WASM/WebGPU) | **`flutter_ui_mcp_embedded`** | `^1.5.39` | `flutter-ui-mcp-embedded` |
| Dynamic generative UI (A2UI 1.0 Express & JSON) with MCP tools | **`flutter_a2ui_mcp`** | `^1.2.20` | `flutter-a2ui-mcp` |

> **Deprecated:** `flutter_genui_mcp` / `genui` has been removed. Always use **`flutter_a2ui_mcp`**.

## Mandatory Rules Across All Packages

1. **Vanilla Flutter State Only**: Use `ChangeNotifier`, `ValueNotifier`, `StatefulWidget`, and `AnimatedBuilder`. Never introduce Riverpod, Bloc, MobX, or Provider.
2. **Strict `material_ui` Re-export Policy**: `flutter_ui_mcp_core`, `flutter_ui_mcp`, and `flutter_a2ui_mcp` re-export `package:material_ui/material_ui.dart` (`hide GlobalMaterialLocalizations`) and `materialUiLocalizationsDelegates`. **Never** import `package:flutter/material.dart` alongside them without hiding/aliasing (`as fm`).
3. **100% WASM-Ready (`160/160`)**: Never import `universal_io`. Isolate `dart:io` behind conditional `if (dart.library.io)` exports. Subprocesses (stdio MCP, local `claude` CLI) are desktop-only.
4. **Low-GPU Indicators**: Use `SteppedThinkingSpinner` / `SteppedTypingIndicator` (~3.3 FPS) instead of 60 FPS `CircularProgressIndicator` during streaming waits and benchmarks.
5. **Minimal Dependencies**: Do not add heavy transitive dependencies.
6. **Sequential Verification on Windows**: Run `dart analyze` / `dart test` / `flutter analyze --no-pub` / `flutter test --no-pub` sequentially (never in parallel).

## Key Capabilities & Recent Additions

- **LLM Providers (`LlmProvider`)**: `openai` (`openai_dart ^14.0.0`), `openaiCompatible`, `mistral`, `claude` (`anthropic_sdk_dart ^11.0.0`), `claudeCode` (desktop local `claude` CLI NDJSON engine), `gemini` (`googleai_dart ^14.0.0`), `ollama` (`ollama_dart ^5.0.0`), `embedded` (via `flutter_ui_mcp_embedded`).
- **Live Hypura Prefill Progress**: `[Hypura]`-prefixed `delta.reasoning_content` SSE chunks stream immediately via `LLMStreamChunk.statusMessage` without setting `hadReasoning = true`, surfacing in `ChatBubble`, `AgentInspector`, and `A2uiMcpPlayground`.
- **OAuth 2.0 / OIDC**: `OAuthService` device-code + PKCE loopback (`AuthMethod`, `FileTokenStore`, `SsoLoginDialog`).
- **Human-in-the-Loop Policy**: `ToolPermissionPolicy`, `PermissionMode` (`ask`, `acceptEdits`, `fullAuto`, `custom`), `ToolRiskLevel.delete`, `PendingToolApprovalCard`.
- **Local Claude Code CLI**: `ClaudeCodeService` (desktop stateful NDJSON + isolated stateless `runCompletionStream` with `--safe-mode --tools "" --system-prompt-file`), `ClaudeCodeConfigPanel` (auto-probed resolved model versions + `.claude/settings.local.json` rules), and `AgentInspector` Pro/Max 5h & 7d usage limits.
- **A2UI 1.0 Express**: `McpA2uiChatController` compiles `<a2ui>...</a2ui>` Express DSL and JSON blocks, auto-remaps colliding `surface("main")` IDs across follow-up turns, and strips `<tool_call>` XML during streaming.

## Live Demos

- `flutter_ui_mcp`: https://tealkit.dev/flutter_mcp_suite/flutter_ui_mcp
- `flutter_a2ui_mcp`: https://tealkit.dev/flutter_mcp_suite/flutter_a2ui_mcp
- `flutter_ui_mcp_embedded`: https://tealkit.dev/examples/flutter_mcp_suite/flutter_ui_mcp_embedded

## Verification Workflow

```powershell
# Pure Dart core
Set-Location dart_mcp_core; dart analyze; dart test

# Shared UI core
Set-Location flutter_ui_mcp_core; flutter analyze --no-pub; flutter test --no-pub

# Classic UI widget
Set-Location flutter_ui_mcp; flutter analyze --no-pub

# Embedded GGUF engine
Set-Location flutter_ui_mcp_embedded; flutter analyze --no-pub

# Generative A2UI widget
Set-Location flutter_a2ui_mcp; flutter analyze --no-pub; flutter test --no-pub
```
