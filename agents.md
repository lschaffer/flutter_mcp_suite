# AGENTS.md

Operational context, package discovery map, and engineering constraints for AI coding agents working in or consuming the **`flutter_mcp_suite`** monorepo.

## Package Map (`pub.dev`)

| Package | Version | Role | Key Entrypoints |
| :--- | :--- | :--- | :--- |
| **`dart_mcp_core`** | `^1.5.30` | Pure-Dart headless core (zero Flutter deps, 100% WASM-ready) | `LLMService`, `LlmProvider`, `LlmConfig`, `McpAgentEngine`, `MultiMCPManager`, `McpLocalTool`, `ToolPermissionPolicy`, `ToolLoopGuard`, `OAuthService`, `ClaudeCodeService`, `EvalRunner`, `ContextCompressor`, `WorkflowMemoryStore` |
| **`flutter_ui_mcp_core`** | `^1.5.36` | Shared Flutter UI widgets, controllers, dialogs, and services (`material_ui: ^1.14.0`) | `PlaygroundController`, `McpChatInputBar`, `McpChatView`, `ChatBubble`, `AgentInspector`, `LlmConfigForm`, `LlmProfilesTab`, `ClaudeCodeConfigPanel`, `SettingsDrawer`, `PendingToolApprovalCard`, `SsoLoginDialog`, `SteppedThinkingSpinner`, `SteppedTypingIndicator`, `EmbeddedLlmRegistry`, `DocumentExportService`, `EvalBenchmarkDialog` |
| **`flutter_ui_mcp`** | `^1.5.36` | Drop-in conversational AI & MCP agent playground widget | `McpPlayground` (`FlutterUiMcp`), `McpChatView`, `topBarBuilder`, `settingsDialogBuilder` |
| **`flutter_ui_mcp_embedded`** | `^1.5.39` | Opt-in on-device GGUF engine via `llamadart: ^0.32.0` (desktop FFI + Web WASM/WebGPU) | `FlutterUiMcpEmbedded.register()`, `EmbeddedLlmAdapter.instance`, `EmbeddedLlmRegistry` |
| **`flutter_a2ui_mcp`** | `^1.2.20` | Dynamic generative UI widget implementing A2UI 1.0 Express & JSON (`a2ui_flutter: ^0.6.0`, `a2ui_core: ^0.10.0`, `a2ui_agent: ^0.6.0`) | `A2uiMcpPlayground` (`FlutterA2uiMcp`), `McpA2uiChatController`, `A2uiChatView`, `A2uiCatalogItemDefinition`, `A2uiCatalogRegistry`, `ComponentImplementation`, `buildA2uiCatalog`, `A2uiMaterialSurfaceHost` |

> Legacy `flutter_genui_mcp` / `genui` is deprecated and removed. Always use **`flutter_a2ui_mcp`**.

## Live Web Demos

- **UI MCP Playground**: https://tealkit.dev/flutter_mcp_suite/flutter_ui_mcp
- **A2UI MCP Playground**: https://tealkit.dev/flutter_mcp_suite/flutter_a2ui_mcp
- **Embedded GGUF (WebGPU/WASM)**: https://tealkit.dev/examples/flutter_mcp_suite/flutter_ui_mcp_embedded

## Agent Skills & Documentation Discovery

- **Monorepo skills (open `SKILL.md` format)**:
  - `skills/flutter-mcp-suite/SKILL.md` (umbrella package router)
  - `skills/dart-mcp-core/SKILL.md`
  - `skills/flutter-ui-mcp-core/SKILL.md`
  - `skills/flutter-ui-mcp/SKILL.md`
  - `skills/flutter-ui-mcp-embedded/SKILL.md`
  - `skills/flutter-a2ui-mcp/SKILL.md`
- **Claude Code auto-discovered mirror**: `.claude/skills/<name>/SKILL.md`
- **Per-package self-contained guides (included in `pub.dev` tarballs)**:
  - `<pkg>/AGENTS.md`
  - `<pkg>/CLAUDE.md`
  - `<pkg>/skills/<pkg-kebab>/SKILL.md`
- **LLM index**: `llms.txt` and `llms-full.txt`

## Build & Verification Commands

Run commands **sequentially** on Windows (do not run concurrent `dart`/`flutter` processes in the same workspace).

### `dart_mcp_core`
```powershell
dart analyze
dart test
```

### `flutter_ui_mcp_core`, `flutter_ui_mcp`, `flutter_ui_mcp_embedded`, `flutter_a2ui_mcp`
```powershell
flutter analyze --no-pub
flutter test --no-pub
```

*(Note: `flutter_ui_mcp_embedded` does not have a unit test suite at package root; run `flutter analyze --no-pub`.)*

## Key Engineering Constraints

### 1. State Management
- Use strictly **vanilla Flutter state management** (`ChangeNotifier`, `ValueNotifier`, `StatefulWidget`, `AnimatedBuilder`).
- **Do not introduce** Riverpod, Bloc, MobX, Provider, or similar frameworks.

### 2. Strict `material_ui` Import Policy
- `flutter_ui_mcp_core`, `flutter_ui_mcp`, and `flutter_a2ui_mcp` re-export `package:material_ui/material_ui.dart` (`hide GlobalMaterialLocalizations`) plus `materialUiLocalizationsDelegates`.
- **Never** import `package:flutter/material.dart` alongside those packages in the same file without hiding/aliasing (`as fm`) to avoid ambiguous symbol clashes (`MaterialApp`, `ThemeData`, `Card`, `Icons`, `Scaffold`).

### 3. Cross-Platform & WASM-Ready (`160/160`)
- Never import `universal_io`.
- Isolate `dart:io` behind conditional exports (`if (dart.library.io) ..._io.dart`) or platform helpers (`platform_file`, `platform_directory`, `platform_io`).
- Keep `dart_mcp_core/lib/src/llm/llm_service.dart`, `dart_mcp_core/lib/src/claude_code/claude_code_protocol.dart`, and `dart_mcp_core/lib/src/claude_code/claude_code_service_stub.dart` completely free of `dart:io`.
- Subprocess APIs (stdio MCP, local `claude` CLI) are desktop-only (Windows, macOS, Linux).
- Flutter Web requests to external MCP servers and LLM gateways must respect browser CORS policies (e.g., no `X-Request-ID` header on OpenAI-compatible gateways).

### 4. Low-GPU Animated Indicators
- Avoid 60 FPS `CircularProgressIndicator` inside long-running chat waits, benchmarks, or streaming bars on desktop/ANGLE D3D11.
- Use `SteppedThinkingSpinner` and `SteppedTypingIndicator` (~3.3 FPS `Timer.periodic` indicators from `flutter_ui_mcp_core`).

### 5. Minimal Dependencies
- Keep dependency additions to an absolute minimum so downstream consumers stay lightweight.

### 6. LLM & SDK Integration Patterns
- **Direct SDKs in `dart_mcp_core`**: `openai_dart: ^14.0.0`, `anthropic_sdk_dart: ^11.0.0`, `googleai_dart: ^14.0.0`, `ollama_dart: ^5.0.0`.
- **Anthropic Union Mapping**: Do not use `block.map(...)` (breaks on new union variants). Use `if (block is anthropic.TextBlock) { ... }`.
- **Gemini API**: Pass system instructions via `gemini.Content.system(...)`; default endpoint `https://generativelanguage.googleapis.com/v1beta`.
- **Ollama Null Safety**: Tool call fields returned from Ollama messages may be null; check safely.
- **Embedded Models**: Never import `llamadart` inside `dart_mcp_core` or `flutter_ui_mcp_core`. Register via `FlutterUiMcpEmbedded.register()` which wires `EmbeddedLlmRegistry`, `LLMService.embeddedHandler`, and `LLMService.embeddedStreamHandler`.
- **Local Claude Code CLI (`LlmProvider.claudeCode`)**: Desktop-only NDJSON engine (`ClaudeCodeService`). Stateful sessions use `PlaygroundController` + `ClaudeCodeConfigPanel`; stateless completions (`LLMService.generate` / `generateStream`, `McpAgentEngine`, `flutter_a2ui_mcp`) use `ClaudeCodeService.runCompletionStream` with `--safe-mode`, `--tools ""`, `--system-prompt-file`, and temp working directory.
- **Live Hypura Prefill Progress**: `[Hypura]`-prefixed `delta.reasoning_content` chunks emit immediately on `LLMStreamChunk.statusMessage` without setting `hadReasoning = true`.
