## 1.2.24

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.34`) and `flutter_ui_mcp_core` (`^1.5.40`) with Prompt Queue & mid-turn steering (Todo #34) and Claude Code intermediate step cards & background task auto-continue (Todo #35).

## 1.2.23

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.33`) and `flutter_ui_mcp_core` (`^1.5.39`) with interactive Claude Code `AskUserQuestion` handling.

## 1.2.22

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.32`) and `flutter_ui_mcp_core` (`^1.5.38`) with Windows Claude Code CLI space-safe `.cmd` spawning, directory/quote-safe path resolution, and the missing-CLI install confirmation prompt.

## 1.2.21

- **A2UI 1.0 Express DSL Recovery for Small/Local Models (`a2ui_chat_controller.dart`)**:
  - Recovered Express blocks missing the opening `<a2ui>` tag (only `</a2ui>` emitted) and stripped them cleanly during chat sanitization.
  - Added retry-on-error syntax repair splitting adjacent same-line `$/... =` assignments and rewriting colon keyword arguments (e.g. `times: $/times, channels: [...]` → `times=$/times, channels=[...]`) while preserving `:` inside `{...}` map literals, `[...]` lists, and quoted strings.
  - Added a stage-3 compile-failure fallback that inlines top-level literal `$/... = <literal>` data bindings at read sites (preserving LHS assignments and two-way `value=`/`checked=`/`selection=` bindings) so custom components whose schemas expect static literal arrays/values (such as `WeatherChart`) validate cleanly.
- **Synchronized Suite Upgrade & Agent Discovery Docs**:
  - Upgraded `dart_mcp_core` (`^1.5.31`) and `flutter_ui_mcp_core` (`^1.5.37`) with deterministic tool/schema ordering for Disk KV prefix caching, volatile dynamic context on user turns, and SSE keep-alive / cold prefill timeout resilience.
  - Bundled `AGENTS.md`, `CLAUDE.md`, and `skills/flutter-a2ui-mcp/SKILL.md`.

## 1.2.20

- **Live Streaming Status & Low-GPU Generating Bar (`a2ui_chat_controller.dart`, `flutter_a2ui_mcp.dart`)**:
  - Tracked `McpA2uiChatController.streamingStatus` from `LLMStreamChunk.statusMessage` (mirroring to `PlaygroundController.updateStreamingStatus` / `AgentInspector`), replaced the static generating banner and 60 FPS `CircularProgressIndicator` with `SteppedThinkingSpinner` and live monospace status.
- **A2UI 1.0 Express Surface Remapping & Claude Code Tool-Call Hygiene (`a2ui_chat_controller.dart`)**:
  - Auto-remapped colliding `createSurface` IDs (e.g. repeated `surface("main")` across follow-up turns) to unique IDs so subsequent Express widgets render reliably instead of throwing `A2uiStateError`.
  - Sanitized v1.0 `createSurface.components` via `_sanitizeV1ComponentEnvelope`, logged `[A2UI Process Error]` instead of swallowing errors silently, stripped `<tool_call>` tags in `_sanitizeAssistantText`, and removed empty sanitized assistant bubbles on tool-call turns.
- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.30`), `flutter_ui_mcp_core` (`^1.5.36`), and `material_ui` (`^1.14.0`); expanded `test/flutter_a2ui_mcp_test.dart`.

## 1.2.19

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.29`) and `flutter_ui_mcp_core` (`^1.5.35`) removing the legacy `hasDuplicateSignature` short-circuit in tool loops and deduplicating extracted `DocumentPart` chips with accurate size display in `ChatBubble`.

## 1.2.18

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.28`) and `flutter_ui_mcp_core` (`^1.5.34`) with OAuth/OIDC auth layer support, `ToolRiskLevel.delete`, `PermissionMode.acceptEdits`, and `ToolPermissionPolicy`.

## 1.2.17

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.27`) and `flutter_ui_mcp_core` (`^1.5.33`) with `LLMResponse.finishReason` / `hadReasoning` tracking, stream `finish_reason: "length"` fallback elimination, `McpAgentEngine` truncated-reasoning warning & retry recovery, and OpenAI-compatible `enable_thinking: false` control.

## 1.2.16

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.26`) and `flutter_ui_mcp_core` (`^1.5.32`) with Anthropic `tool_use`/`tool_result` sanitization, bracketed `[tool call] <name>({...})` textual tool-call parsing & early stream termination, and neutral prose transcript formatting in context compression/recall.

## 1.2.15

- **Full WebAssembly (`wasm-ready`) Support & `pub.dev` Metadata (`pubspec.yaml`)**:
  - Aligned `dart_mcp_core` (`^1.5.25`) and `flutter_ui_mcp_core` (`^1.5.31`) removing `universal_io` for 160/160 `pub.dev` points and `wasm-ready` compatibility.
  - Added `issue_tracker`, `topics`, and native `screenshots` metadata in `pubspec.yaml`.

## 1.2.14

- **A2UI Surface Material Bridge & Tool-Loop Guard (`flutter_a2ui_mcp.dart`, `a2ui_chat_controller.dart`)**:
  - Added `A2uiMaterialSurfaceHost` bridging `material_ui` theme, `flutter/material` `Material` surface, and `DefaultMaterialLocalizations` into `A2uiSurface`, fixing dark-mode basic catalog card theming and Web/release `Null check operator used on a null value` crashes on `Tabs`, `Slider`, `TextField`, and `ChoicePicker` components.
  - Guarded custom catalog widget builders against unexpected LLM prop exceptions so invalid component payloads render an inline error notice instead of crashing the surface.
  - Added duplicate tool-call loop guard and repetitive intermediate preamble deduplication in `McpA2uiChatController` so models like `GLM-5.3-Flash` stop re-polling identical tools and immediately render the final A2UI surface.
- **Documentation & Synchronized Suite Upgrade**:
  - Added live WebAssembly demo link (`https://tealkit.dev/flutter_mcp_suite/flutter_a2ui_mcp`) to `README.md`.
  - Upgraded `flutter_ui_mcp_core` (`^1.5.30`).

## 1.2.13

- **Custom LLM Override Provider Reset (`flutter_a2ui_mcp.dart`)**:
  - Reset Base Endpoint URL to `defaultBaseUrlForProvider(val)` and cleared Model Name whenever switching providers in Custom LLM Override.
- **A2UI Examples & WebAssembly Updates**:
  - Updated A2UI showcases to 2026 model presets, removed hardcoded fallback LLM profiles when `.env` is absent so deployed Web builds start clean, and improved `example_a2ui_benchmark_lab` tool-first prompting and 0–100 score normalization.
- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.24`) and `flutter_ui_mcp_core` (`^1.5.29`).

## 1.2.12

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.23`) and `flutter_ui_mcp_core` (`^1.5.28`).

## 1.2.11

- **Synchronized Suite & Dependency Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.22`), `flutter_ui_mcp_core` (`^1.5.27`), `material_ui` (`^1.13.0`), `file_picker` (`^13.6.1`), `flutter_markdown_plus` (`^1.1.0`), and `uuid` (`^4.7.0`).

## 1.2.10

- **Synchronized Suite Upgrade**:
  - Upgraded `flutter_ui_mcp_core` dependency to `^1.5.26` (`SteppedThinkingSpinner` / `SteppedTypingIndicator` ~3.3 FPS indicators replacing 60 FPS thinking spinners).

## 1.2.9

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` dependency to `^1.5.21` (bounded `RetrieveMemoryTool`, single-turn `ContextCompressor` fix, oversized tool output trimming, and `EpisodicMemoryStore` retention limit) and `flutter_ui_mcp_core` dependency to `^1.5.25` (`RepaintBoundary` isolation, streaming notification throttling, and memoized `AgentInspector`).

## 1.2.8

- **Upgrade A2UI Core Ecosystem (`a2ui_core ^0.10.0`, `a2ui_agent ^0.6.0`, `a2ui_flutter ^0.6.0`)**:
  - Upgraded `a2ui_core` (`^0.9.0` → `^0.10.0`), `a2ui_agent` (`^0.5.0` → `^0.6.0`), and `a2ui_flutter` (`^0.5.0` → `^0.6.0`) across `flutter_a2ui_mcp`, its `example/`, and all `examples/a2ui/*` packages.
  - Verified clean compatibility with `ExpressPromptGenerator`, `ExpressParser`, `MessageProcessor`, and all 12 package tests + example gallery analyzer checks.

## 1.2.7

- **Synchronized Suite & Dependency Upgrade**:
  - Upgraded `dart_mcp_core` (`^1.5.20`), `flutter_ui_mcp_core` (`^1.5.24`), and `material_ui` (`^1.12.0`).

## 1.2.6

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` dependency to `^1.5.19` (`LlmConfig.reasoningEffort` across OpenAI, Anthropic, Gemini, and Ollama) and `flutter_ui_mcp_core` dependency to `^1.5.23` (Reasoning Effort preset dropdown + custom input in LLM Advanced Settings).

## 1.2.5

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` dependency to `^1.5.18` (Web CORS `X-Request-ID` stripping & `LLMService.httpClientFactory`) and `flutter_ui_mcp_core` dependency to `^1.5.22`.

## 1.2.4

- **Synchronized Suite Upgrade**:
  - Upgraded `dart_mcp_core` dependency to `^1.5.17` and `flutter_ui_mcp_core` dependency to `^1.5.21` (resilient HTTP/stream retry, truncated stream guard, 180s default timeout, and Request Timeout UI setting).

## 1.2.3

- **Synchronized Suite Upgrade**:
  - Upgraded `flutter_ui_mcp_core` dependency to `^1.5.20` (fixes Android/iOS `"Share"` SnackBar action via `XFile.fromData`).

## 1.2.2

- **Flutter Web / WASM (`dart2wasm`) Compatibility & Suite Upgrade**:
  - Upgraded `flutter_ui_mcp_core` dependency to `^1.5.19` (fixes Web/WASM `ToolPermissionSettings` startup crash and `DocumentExportService` browser download).
  - Guarded `Platform.environment` with `kIsWeb` across `flutter_a2ui_mcp/example` and all A2UI example `env_loader.dart` files so the example gallery boots cleanly under `flutter run -d chrome --wasm`.

## 1.2.1

- **Synchronized Suite Upgrade**:
  - Upgraded `flutter_ui_mcp_core` dependency to `^1.5.18` (Android/iOS `FilePicker.saveFile` / `ACTION_CREATE_DOCUMENT` export sheet allowing direct saves to `Downloads/`, `Documents/`, and Google Drive).

## 1.2.0

- **Built-In A2UI 1.0 Express Support (`useExpressFormat = true` by default)**:
  - Integrated `a2ui_agent`'s `ExpressPromptGenerator` and `ExpressParser` into `McpA2uiChatController` and `A2uiMcpPlayground`, cutting UI token output roughly in half compared to raw JSON while compiling `<a2ui>...</a2ui>` Express blocks into validated A2UI 1.0 JSON envelopes locally.
  - Preserved seamless fallback to `<a2ui-json>`, fenced JSON, and shorthand component JSON for models that emit raw JSON, and updated streaming text sanitization to strip both closed and in-progress `<a2ui>` Express blocks.
- **A2UI 0.5.0 / 0.9.0 Ecosystem Upgrade**:
  - Upgraded `a2ui_flutter` to `^0.5.0`, `a2ui_core` to `^0.9.0`, and `a2ui_agent` to `^0.5.0` (adds `MessageProcessor.addCatalog`, direct `FunctionCall` resolution & `oneOf` boolean coercion in `GenericBinder`, improved JSON Pointer error reporting, and updated `Slider` accessibility semantics).
  - **Breaking:** Raised minimum Dart/Flutter SDK bounds to `sdk: ^3.13.0` and `flutter: ">=3.47.0"` to align with `a2ui_core ^0.9.0` and `a2ui_flutter ^0.5.0`.
  - Updated all A2UI example apps to `a2ui_flutter: ^0.5.0` and `a2ui_core: ^0.9.0`.

## 1.1.3

- **Synchronized Suite & Dependency Floor Alignment**:
  - Upgraded `dart_mcp_core: ^1.5.16`, `flutter_ui_mcp_core: ^1.5.17`, and `file_picker: ^13.4.1`.

## 1.1.2

- **Synchronized Suite Upgrades**:
  - Bumped dependencies to `dart_mcp_core: ^1.5.15` (adds built-in `GenerateImageTool` for inline AI image generation) and `flutter_ui_mcp_core: ^1.5.16`.

## 1.1.1

- **Synchronized Suite Upgrades**:
  - Bumped dependencies to `dart_mcp_core: ^1.5.14` (fixes infinite context compression thrashing loop, `openai_dart ^13.0.0`, `anthropic_sdk_dart ^11.0.0`) and `flutter_ui_mcp_core: ^1.5.15` (pure-Dart cross-platform PDF export, writable mobile default directories, responsive export dialog, and mobile share sheet).

## 1.1.0

- **A2UI Ecosystem Upgrade (`a2ui_core ^0.8.0`, `a2ui_flutter ^0.4.0`, `a2ui_agent ^0.4.0`)**:
  - Upgraded `a2ui_core` from `^0.7.0` to `^0.8.0`, `a2ui_flutter` from `^0.3.0` to `^0.4.0`, and `a2ui_agent` from `^0.3.0` to `^0.4.0`.
  - **v1.0 Envelope Normalization & Hardening (`McpA2uiChatController`)**:
    - Added `_sanitizeV1ComponentEnvelope` to guard against `a2ui_core 0.8.0` strict validation errors when models emit `null` `@catalogId`/`catalogId` or mix `@`-prefixed (`@catalogId`, `@metadata`, `@accessibility`, `@checks`) and legacy bare mixin keys on the same component.
    - Stripped leaked `version` keys when transforming direct component shorthand payloads into `updateComponents`.
    - Ensured `createSurface` and component `@catalogId`/`catalogId` normalize unknown or blank catalog IDs to the active catalog ID.
  - **Custom Component Schema Injection & Error Logging (`McpA2uiChatController`)**:
    - Included full JSON schemas of custom domain components in the generated A2UI system prompt so LLMs emit valid property names and required fields instead of guessing.
    - Subscribed to `MessageProcessor.model.onError` and logged A2UI validation/render errors to the Agent Inspector execution log.
    - Added heuristic component inference for `AgentSwarmTimeline`, `SubagentCard`, and `ApprovalGateWidget`.
  - Updated all A2UI example apps to align with `a2ui_core: ^0.8.0` and `a2ui_flutter: ^0.4.0`.

## 1.0.2

- **Synchronized Suite Upgrades**:
  - Bumped dependencies to `dart_mcp_core: ^1.5.13` and `flutter_ui_mcp_core: ^1.5.13`.

## 1.0.1

- **Synchronized Suite Upgrades**:
  - Bumped dependencies to `dart_mcp_core: ^1.5.12` and `flutter_ui_mcp_core: ^1.5.12`.
  - Added visual showcase demo images and GIF walkthroughs in package README.

## 1.0.0

- **Initial release of `flutter_a2ui_mcp`**:
  - Successor to `flutter_genui_mcp`, migrated to the modern Flutter A2UI standard (`a2ui_flutter: ^0.3.0`, `a2ui_core: ^0.7.0`, `a2ui_agent: ^0.3.0`).
  - **Dynamic A2UI Surface Rendering**: Renders rich interactive surfaces generated by LLMs inline in conversational transcripts.
  - **Pluggable A2UI Catalog**: Easily register custom components via `A2uiCatalogItemDefinition` and custom functions via `FunctionImplementation`.
  - **Seamless MCP Integration**: Built-in support for remote HTTP/SSE MCP servers, local subprocess servers, and Dart-native tools.
  - **Multi-LLM Support**: Supports OpenAI, Anthropic Claude, Google Gemini, Ollama, Mistral AI, OpenAI-compatible APIs, and local embedded GGUF models.
  - **Agent Inspector**: Real-time side panel for inspecting tool executions, active system prompts, tokens, and A2UI JSON payloads.
  - **Backwards Compatibility**: Includes typedefs (`FlutterGenUiMcp`, `GenuiMcpPlayground`) and compatibility aliases for smooth transition from `flutter_genui_mcp`.
  - **Reactivity & Recursion Guards**: Guarded `updateLlmConfig` and `_onStateChange` against redundant re-entrant state notifications.
  - **Protocol Version Normalization**: Enforces strict A2UI wire protocol version `1.0` and `v0.9` compatibility.
  - **Balanced JSON Scanner & Multi-Surface Extraction**: Robust extraction of concatenated JSON component payloads without regex parsing failures.
  - **Heuristic Component Inference**: Auto-infers component names when models omit the top-level `component` field.

