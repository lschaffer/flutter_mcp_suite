## 1.5.40

* **Prompt Queue & Active Composer While Generating (`flutter_ui_mcp_widget.dart`)**:
  * Added `PromptQueuePanel` above the composer in `_buildInputBar`, kept input, attach, and paste active while generating with `'Add a follow-up to the queue...'` hint, plain-`Enter` submit, and dual **Add to queue** + **Stop** buttons.
* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.34`) and `flutter_ui_mcp_core` (`^1.5.40`) with mid-turn steering, compact 3-line `Step note` intermediate cards, and Claude Code background task tracking / idle auto-continue.

## 1.5.39

* **Interactive `AskUserQuestion` Pass-Through (`flutter_ui_mcp_widget.dart`)**:
  * Wired `onAskUserQuestionSubmitted: _controller.respondToAskUserQuestion` to `PendingToolApprovalCard`.
* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.33`) and `flutter_ui_mcp_core` (`^1.5.39`) with interactive Claude Code `AskUserQuestion` handling.

## 1.5.38

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.32`) and `flutter_ui_mcp_core` (`^1.5.38`) with Windows Claude Code CLI space-safe `.cmd` spawning, directory/quote-safe path resolution, and the missing-CLI install confirmation prompt.

## 1.5.37

* **Synchronized Suite Upgrade & Agent Discovery Docs**:
  * Upgraded `dart_mcp_core` (`^1.5.31`) and `flutter_ui_mcp_core` (`^1.5.37`) with deterministic tool/schema ordering for Disk KV prefix caching, volatile dynamic context on user turns, and SSE keep-alive / cold prefill timeout resilience.
  * Bundled `AGENTS.md`, `CLAUDE.md`, and `skills/flutter-ui-mcp/SKILL.md`.

## 1.5.36

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.30`), `flutter_ui_mcp_core` (`^1.5.36`), and `material_ui` (`^1.14.0`) with live Hypura prefill progress streaming and desktop-only Local Claude Code CLI provider support.

## 1.5.35

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.29`) and `flutter_ui_mcp_core` (`^1.5.35`) removing the legacy `hasDuplicateSignature` short-circuit in tool loops and deduplicating extracted `DocumentPart` chips with accurate size display in `ChatBubble`.

## 1.5.34

* **Human-in-the-Loop Workspace Edits Pass-Through (`flutter_ui_mcp_widget.dart`)**:
  * Forwarded `showAcceptEditsInWorkspace` based on `allowedProjectRoots` to `PendingToolApprovalCard`.
* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.28`) and `flutter_ui_mcp_core` (`^1.5.34`).

## 1.5.33

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.27`) and `flutter_ui_mcp_core` (`^1.5.33`) with `LLMResponse.finishReason` / `hadReasoning` tracking, stream `finish_reason: "length"` fallback elimination, `McpAgentEngine` truncated-reasoning warning & retry recovery, and OpenAI-compatible `enable_thinking: false` control.

## 1.5.32

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.26`) and `flutter_ui_mcp_core` (`^1.5.32`) with Anthropic `tool_use`/`tool_result` sanitization, bracketed `[tool call] <name>({...})` textual tool-call parsing & early stream termination, and neutral prose transcript formatting in context compression/recall.

## 1.5.31

* **Full WebAssembly (`wasm-ready`) Support & `pub.dev` Metadata (`pubspec.yaml`)**:
  * Aligned `dart_mcp_core` (`^1.5.25`) and `flutter_ui_mcp_core` (`^1.5.31`) removing `universal_io` for 160/160 `pub.dev` points and `wasm-ready` compatibility.
  * Added `issue_tracker`, `topics`, and native `screenshots` metadata in `pubspec.yaml`.

## 1.5.30

* **Attachment Extractor Pass-Through & Documentation (`flutter_ui_mcp_widget.dart`, `README.md`)**:
  * Added optional `attachmentTextExtractor` parameter on `McpPlayground` forwarding to `PlaygroundController.attachmentTextExtractor` for binary `.pdf` / `.docx` extraction.
  * Added live WebAssembly demo link (`https://tealkit.dev/flutter_mcp_suite/flutter_ui_mcp`) to `README.md` and updated the companion A2UI reference link.
* **Synchronized Suite Upgrade**:
  * Upgraded `flutter_ui_mcp_core` (`^1.5.30`).

## 1.5.29

* **Pending Multimodal Preview & WebAssembly Showcase Fixes (`flutter_ui_mcp_widget.dart`, `example/`)**:
  * Updated `_buildPendingPartCard` to render `ImagePart.resolvedBytes` thumbnails instead of a generic `Part 1` puzzle icon for base64-backed images.
  * Guarded `dart:io` / `Platform.environment` with `kIsWeb` across Flutter example `env_loader.dart` helpers and `example_device_diagnostics`, removed hardcoded fallback LLM profiles when `.env` is absent, fixed `coi-serviceworker.js` error handling, fixed `example_multimodal_vision` package asset loading + valid fallback PNG, and updated example defaults to 2026 models.
* **Synchronized Suite & Dependency Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.24`), `flutter_ui_mcp_core` (`^1.5.29`), and `openai_dart` (`^14.0.0`).

## 1.5.28

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.23`) and `flutter_ui_mcp_core` (`^1.5.28`) for early SSE stream stop when local models emit complete textual tool calls mid-stream.

## 1.5.27

* **Synchronized Suite & Dependency Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.22`) and `flutter_ui_mcp_core` (`^1.5.27`) for local `llama.cpp` tool-calling reliability (Qwen3, Qwen2.5, Gemma4, OmniCoder) and LLM Advanced Settings output-token tooltip.
  * Upgraded dependencies: `material_ui` (`^1.13.0`), `file_picker` (`^13.6.1`), `flutter_markdown_plus` (`^1.1.0`), `flutter_widget_from_html_core` (`^0.18.0`), `http` (`^1.7.0`), and `uuid` (`^4.7.0`).

## 1.5.26

* **Low-FPS Thinking Spinner for Windows iGPU Reduction**:
  * Replaced the 60 FPS `CircularProgressIndicator` in `McpPlayground`'s active generation status bar (`flutter_ui_mcp_widget.dart`) with `SteppedThinkingSpinner` (~3.3 FPS `Timer.periodic` inside `RepaintBoundary`) from `flutter_ui_mcp_core`.
  * Upgraded `flutter_ui_mcp_core` dependency to `^1.5.26` (also replaces 60 FPS `_TypingIndicator` in `ChatBubble`).
  * Added widget test coverage in `test/flutter_ui_mcp_test.dart`.

## 1.5.25

* **Lazy Conversation Rendering, `RepaintBoundary` GPU Isolation & Suite Upgrade**:
  * Switched the main chat conversation list in `McpPlayground` (`flutter_ui_mcp_widget.dart`) from an eager `ListView(children: ...)` to lazy `ListView.builder` so long coding sessions only build visible message bubbles.
  * Wrapped all active spinners (`CircularProgressIndicator` in status bar, loading view, tool discovery dialog, and prompt generator), the conversation pane container, and the `AgentInspector` sidebar in `RepaintBoundary` widgets to eliminate unnecessary full-window GPU repaints.
  * Upgraded `dart_mcp_core` to `^1.5.21` and `flutter_ui_mcp_core` to `^1.5.25` (bounded episodic memory recall/retention, streaming `notifyListeners()` throttling, and memoized `AgentInspector`).
  * Added widget test coverage in `test/flutter_ui_mcp_test.dart`.

## 1.5.24

* **Synchronized Suite & Dependency Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.20`), `flutter_ui_mcp_core` (`^1.5.24`), `googleai_dart` (`^14.0.0`), and `material_ui` (`^1.12.0`).
  * Brings `fs_grep`, configurable `terminal_exec` shell + UI selector, mid-stream stall timeout retry, strict Jinja role-alternation sanitization, and native GFM table rendering (with automatic landscape layout) in Word & PDF exports.

## 1.5.23

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` to `^1.5.19` (`LlmConfig.reasoningEffort` across OpenAI, Anthropic, Gemini, and Ollama) and `flutter_ui_mcp_core` to `^1.5.23` (Reasoning Effort preset dropdown + custom input in LLM Advanced Settings).

## 1.5.22

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` to `^1.5.18` (Web CORS `X-Request-ID` stripping & `LLMService.httpClientFactory`) and `flutter_ui_mcp_core` to `^1.5.22`.

## 1.5.21

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` to `^1.5.17` (resilient HTTP/stream retry, truncated SSE stream guard, reasoning/tool-call heartbeats, 180s default timeout) and `flutter_ui_mcp_core` to `^1.5.21` (Request Timeout field in LLM Advanced Settings).

## 1.5.20

* **Synchronized Suite Upgrade**:
  * Upgraded `flutter_ui_mcp_core` to `^1.5.20` (fixes Android/iOS `"Share"` SnackBar action via `XFile.fromData` for both device storage and Google Drive exports).

## 1.5.19

* **Synchronized Suite Upgrade (Web / WASM Support)**:
  * Upgraded `flutter_ui_mcp_core` to `^1.5.19` (fixes Flutter Web/WASM `dart2wasm` startup and document export crashes).

## 1.5.18

* **Synchronized Suite Upgrade**:
  * Upgraded `flutter_ui_mcp_core` to `^1.5.18` (Android/iOS `FilePicker.saveFile` / `ACTION_CREATE_DOCUMENT` export sheet allowing direct saves to `Downloads/`, `Documents/`, and Google Drive).

## 1.5.17

* **Synchronized Suite & Dependency Floor Alignment**:
  * Upgraded `dart_mcp_core: ^1.5.16`, `flutter_ui_mcp_core: ^1.5.17` (adds Image Generator Settings dialog & DeepInfra/Gemini/OpenAI/Custom image model selector), `file_picker: ^13.4.1`, `url_launcher: ^6.3.3`, and `shared_preferences: ^2.5.6`.

## 1.5.16

* **Built-In AI Image Generation (`GenerateImageTool`) & Suite Synchronization**:
  * Upgraded dependencies to `dart_mcp_core: ^1.5.15` and `flutter_ui_mcp_core: ^1.5.16`.
  * Registered `GenerateImageTool` (`generate_image`) in the flagship `flutter_ui_mcp` example playground so users can prompt `"Generate an image of ..."` and receive inline PNG output in chat.

## 1.5.15

* **Synchronized Suite & SDK Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.14` (fixes infinite context compression thrashing loop) and `flutter_ui_mcp_core: ^1.5.15` (pure-Dart cross-platform PDF export, writable mobile default directories, responsive export dialog, and mobile share sheet).
  * Upgraded `openai_dart` to `^13.0.0`, `anthropic_sdk_dart` to `^11.0.0`, and `archive` to `^4.7.1`.

## 1.5.14

* **Synchronized Suite Upgrades**:
  * Bumped `flutter_ui_mcp_core` dependency to `^1.5.14` (multi-format `.gguf` and `.litertlm` embedded model discovery, URL import, file picker, and runtime badges).

## 1.5.13

* **Synchronized Suite Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.13` and `flutter_ui_mcp_core: ^1.5.13`.
  * Inherited Jinja template single system message normalization to prevent HTTP 500 errors on local models with context compression.

## 1.5.12

* **Synchronized Suite Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.12` and `flutter_ui_mcp_core: ^1.5.12`.
  * Inherited dynamic streaming, prefill, and fallback timeouts to prevent premature 40s/45s/75s aborts on slow local models.

## 1.5.11

* **Synchronized Suite Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.11` and `flutter_ui_mcp_core: ^1.5.11`.
  * Inherited multi-turn tool call ID alignment and verification across OpenAI-compatible providers, Anthropic, Gemini, and Ollama.
  * Inherited ContextCompressor threshold fix for compact conversational histories.

## 1.5.10

* **Synchronized Suite Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.10` and `flutter_ui_mcp_core: ^1.5.10`.
  * Inherited OpenAI-compatible chat template empty content fix (`BadRequestException: can only concatenate str`) and context window auto-compression improvements.

## 1.5.9

* **Synchronized Suite Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.9` and `flutter_ui_mcp_core: ^1.5.9`.
  * Inherited automatic MCP server tool caching, auto-selection, and cleanup in `PlaygroundController` to eliminate "0 Tools" states.
  * Inherited lazy on-demand MCP client auto-connections and name/label tool discovery matching.

## 1.5.8

* **Synchronized Suite Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.8`, `flutter_ui_mcp_core: ^1.5.8`, `openai_dart: ^12.0.0`, `ollama_dart: ^5.0.0`, `anthropic_sdk_dart: ^10.0.0`, and `googleai_dart: ^13.1.0`.
  * Inherited 10-minute HTTP request timeouts for resilient local model execution (Hypura, vLLM, LM Studio).

## 1.5.7

* **Synchronized Suite Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.7` and `flutter_ui_mcp_core: ^1.5.7`.
  * Inherited clickable markdown hyperlinks with GFM autolinking, sanitized option chips (eliminating false positives from code arrays), and `loadMessages` session restoration.

## 1.5.6

* **Synchronized Suite Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.6` and `flutter_ui_mcp_core: ^1.5.6`.
  * Inherited instantaneous stop cancellation and non-blocking directory traversal fixes.

## 1.5.5

* **Synchronized Suite Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.5`, `flutter_ui_mcp_core: ^1.5.5`, and `anthropic_sdk_dart: ^9.0.1`.
  * Inherited full WASM/Web runtime compatibility improvements and FilePicker deprecation fixes.

## 1.5.3

* **Human-in-the-Loop Tool Approval Card Rendering**:
  * Integrated `PendingToolApprovalCard` directly into `McpPlayground` / `FlutterUiMcpWidget` conversation view when a tool execution is paused for human confirmation.
* **New Showcase Example: HITL Permissions & Document Export**:
  * Added full interactive showcase (`hitl_permissions_export_example.dart`) demonstrating:
    * Read, network, write, and execute local tools with distinct risk levels.
    * Live permission settings sheet to toggle auto-approval per risk level.
    * Real-time mode switching between `/plan` and `/code` with Plan Mode Guard blocking source code modifications.
    * Direct document export to PDF, Word (.docx), and Markdown (.md).
    * One-tap prompt injection buttons for testing HITL workflows.
  * Registered in the main gallery menu (`FlutterMcpDemo.hitlPermissionsExport`) and as a quick-launch action in the app bar.
* **External Input Controller & Active Skill Binding**:
  * Added `inputController` parameter to `McpPlayground` for binding an external `TextEditingController`.
  * Added `activeSkill` parameter to `McpPlayground` for reactive skill dock synchronization.
* **Synchronized Core Upgrades**:
  * Bumped dependencies to `dart_mcp_core: ^1.5.3` and `flutter_ui_mcp_core: ^1.5.3`.

## 1.5.2

* **Chat View Background Customization**:
  * Added chatBackgroundDecoration, showEmptyChatState, and emptyChatBuilder properties to McpPlayground / FlutterUiMcpWidget and McpChatView.
  * Enables displaying custom wallpaper image backgrounds in the chat message area, including clean image-only empty states without placeholder text.
* **Synchronized Core Upgrades**:
  * Re-exported McpChatView from lutter_ui_mcp_core.
  * Bumped dependency to lutter_ui_mcp_core: ^1.5.2.

## 1.5.1

* **Desktop Dialog Ergonomics**:
  * Enlarged settings, skills, and configuration dialogs to 95% screen width and 95% height on desktop for expansive multi-tab viewability.
* **Redesigned LLM Model Selector**:
  * Model selector in the settings drawer is now permanently a searchable dropdown menu with an inline quick-refresh button (`Icons.refresh_rounded`).
  * Auto-fetches remote models on initialization when an endpoint URL is set.
  * Displays loading spinner and automatically initiates model discovery when opening search picker with an empty model catalog.
  * Removed obsolete "Detect Foundry" button.
* **Multi-Profile State Restoration on App Restart**:
  * Fixed multi-profile persistence: all saved LLM profiles are preserved and reloaded on app restart or hot restart (`Shift+R`).
* **Tool Schema Sanitization for Gemini**:
  * Inherited tool parameter schema sanitization from `dart_mcp_core ^1.5.1`, dereferencing `$ref` pointers to eliminate HTTP 400 schema validation errors with Gemini 3.7 Flash and strict OpenAI-compatible models.
* **Synchronized Core Upgrades**:
  * Upgraded dependencies to `dart_mcp_core: ^1.5.1` and `flutter_ui_mcp_core: ^1.5.1`.

## 1.5.0

* **Unified Showcase Gallery & Responsive Feature Selector**:
  * Unified all standalone example showcases (Progressive Discovery, Sub-Agents Orchestration, Dynamic Skills, Episodic Memory, Multimodal Vision, Agent Eval, Embedded SLM, Diagnostics, Audio Notes, GitHub Triage) into the main example app with an interactive feature switcher.
  * Desktop mode: expanded dropdown menu width (`menuWidth: 420`) preventing clipped or truncated labels.
  * Mobile mode (`< 700px`): Fullscreen draggable modal bottom sheet (`_showFeaturePicker()`) with complete cards, badge chips, and prompt previews without clipping.
  * Integrated "Example Prompts" dialog with copyable prompt chips for instant workflow testing.
* **Safe State Management & Persistent Callback Guards**:
  * Guarded `_onStateChange()` in `McpPlayground` with post-frame scheduling when notified during persistent build callbacks, eliminating `setState() called during build` assertions.
* **Multi-LLM Profiles & Execution Limits**:
  * Integrated multi-profile LLM management (`LlmProfilesTab`) supporting profile cloning, switching, and custom execution limits.
* **Synchronized Core Upgrades**:
  * Upgraded dependencies to `dart_mcp_core: ^1.5.0` and `flutter_ui_mcp_core: ^1.5.0`.
  * Inherited infinite tool loop protection (`ToolLoopGuard`), turn quotas (`McpExecutionLimits`), and shared blackboard memory (`WorkflowMemoryStore`).

## 1.4.2

* **Input Bar & Mobile UX Improvements**:
  * Stacked the clipboard paste button directly below the attachment (paperclip) icon in the chat input bar leading area for cleaner spacing and zero touch target overlaps.
* **Synchronized Core Upgrades**:
  * Upgraded dependency to `flutter_ui_mcp_core: ^1.4.2`.
  * Inherited responsive full-screen mobile dialogs for Settings, Skills, Workflows, Evals, Memory Archive, and MCP Server tools.

## 1.4.1

* **Customization & Extension Hooks**:
  * Added `inputTopWidgetBuilder` parameter to `McpPlayground` allowing host applications to inject custom widgets (e.g. mode selectors, context banners, prompt chips) directly above the chat input composer.
  * Added `showDrawer` parameter to `McpPlayground` (defaults to `true`) allowing host applications to disable the built-in navigation drawer while preserving the AppBar.
* **Synchronized Core Upgrades & Web/WASM Compatibility**:
  * Upgraded dependency to `flutter_ui_mcp_core: ^1.4.1`.
  * Inherited pure Web & WASM-compatible clipboard architecture.

## 1.4.0

* **⚠️ BREAKING CHANGES & MIGRATION (Embedded LLM Decoupling)**:
  * **Removed `llamadart` from `flutter_ui_mcp`**: The base UI package no longer bundles native C++, FFI, WebGPU, or WASM runtimes by default. Cloud/server LLM users (OpenAI, Anthropic, Gemini, Ollama, LM Studio) now enjoy a lightweight footprint with zero C++ compilation overhead.
  * **Migration for On-Device GGUF users**:
    1. Add the companion package to your `pubspec.yaml`:
       ```yaml
       dependencies:
         flutter_ui_mcp: ^1.4.0
         flutter_ui_mcp_embedded: ^1.4.0
       ```
    2. Register the driver in `main()` before `runApp()`:
       ```dart
       void main() {
         WidgetsFlutterBinding.ensureInitialized();
         FlutterUiMcpEmbedded.register();
         runApp(const MyApp());
       }
       ```
    3. **Provider Auto-Hiding**: If `FlutterUiMcpEmbedded.register()` is not invoked, `Embedded / Local GGUF` is automatically suppressed from the provider selection menu, preventing unsupported selections.
* **Custom TopBar & AppBar Builder (`topBarBuilder`)**:
  * Added `topBarBuilder` (`McpTopBarBuilder`) allowing complete replacement of the default `AppBar` with custom menus, navigation widgets, and branding while providing full access to `McpTopBarActions`.
* **Custom Settings Dialog Builder (`settingsDialogBuilder`)**:
  * Added `settingsDialogBuilder` to allow embedding host applications to customize or completely redesign the settings modal.
* **Configurable System Prompt Templates (`systemPromptTemplates`, `showSystemPromptTemplates`)**:
  * Added `systemPromptTemplates` and `showSystemPromptTemplates` parameters to `McpPlayground` and `showMcpSettingsDialog()`, allowing host applications to supply custom persona quick-fill templates or hide persona chips entirely.
* **Standalone Headless Chat View (`McpChatView`)**:
  * Added `McpChatView` for applications needing only chat message history and input composer without compulsory scaffolds, AppBars, drawers, or two-pane inspector views.
* **Stop / Cancel Generation Triggers**:
  * Interactive Stop button on the input bar replaces the static spinner when generating.
  * Added inline `[Stop]` action in the status bar while the agent is thinking or processing tool calls.
* **Responsive Agent Inspector & Fullscreen Dialog on Mobile**:
  * On desktop screens (`>= 900` px), the inspector button in the top action bar is hidden when the inspector side-panel is already visible.
  * In mobile view (`< 900` px), the inspector dialog opens cleanly in fullscreen mode without redundant duplicate headers.
* **External Controller Local Tool Registration**:
  * `McpPlayground` now automatically registers any `customLocalTools` and `systemPromptTemplates` passed to it even if an external `PlaygroundController` is provided.

## 1.3.0

* **Simplified UI & Direct-to-Chat Architecture**:
  * Default direct-to-chat flow with streamlined welcome empty state and interactive model & tool badges.
  * Consolidated "Agent & Tools" configuration tab inside the settings dialog.
* **App Embedding Support & Visibility Controls**:
  * Added top bar and UI component visibility parameters to `FlutterUiMcp` / `McpPlayground`:
    * `showAppBar`: Toggle entire AppBar and drawer for embedding into parent apps.
    * `showStatusBadges`: Toggle model and active tools status badges.
    * `showNewChatAction`: Toggle New Chat action.
    * `showSettingsAction`: Toggle Settings button.
    * `showSkillsControls`: Toggle Skills Manager actions.
    * `showAssistantStatistics`: Toggle Assistant Evals and Benchmark actions.
    * `showMemoryArchive`: Toggle Episodic Memory Archive action.
    * `showToolsCatalog`: Toggle Tools Catalog viewer action.
    * `showWorkflowActions`: Toggle workflow save/load actions.
* **Episodic Memory Archive & Navigation**:
  * Added Memory Archive action button in desktop and mobile app bars with live counter badges.
  * Allows users to browse, search, and inspect compressed episodic memories and full interaction histories.
* **Autonomous Sub-Agent Delegation UI**:
  * Real-time visibility into nested sub-agent executions triggered by the agent via `DelegateTaskTool`.
  * Renders specialized sub-agent execution cards with task summary, nesting level, and live execution status.
* **Dynamic Skill Dock**:
  * Integrated `DynamicSkillDock` immediately above the chat input composer for one-tap toggling of dynamic skills.
  * Synchronized with dynamic skill activation tools (`ActivateSkillsTool`/`DeactivateSkillsTool`).
* **Multimodal Attachments Staging & Rendering**:
  * Enhanced attachment picker to stage typed `ChatContentPart`s (`ImagePart`, `DocumentPart`, `AudioPart`) into `pendingParts`.
  * Support for lightbox full-resolution image view, document badges, and audio preview.
* **Evaluation Benchmark Runner**:
  * Added Benchmark action button in app bars opening `EvalBenchmarkDialog`.
  * Enables benchmarking LLM and MCP agent performance directly in-app against assertion suites with latency and pass-rate telemetry.
* **Agent Inspector Visibility Toggle**:
  * Added direct toggle button in the top action bar to expand or collapse the side-by-side Agent Inspector panel on desktop and tablet views (`showAgentInspector`).
* **Dynamic Model Pricing & Context Limits**:
  * Integrated `ModelPricingService` into `LlmConfigForm`: live prices, context sizes, and multimodal capability icons directly inside the model dropdown suggestions.
  * Real-time pricing banner beneath the model name input displaying live token rates, USD ($) and EUR (€) conversions, and context window limits.
* **Autonomous Multi-Turn Sub-Agent Execution**:
  * Child sub-agents delegated via `DelegateTaskTool` now execute a full autonomous tool loop (up to 5 iterations) against local/MCP tools, streaming real-time progress events before returning final synthesized audit reports.
* **Direct Chat Status & Attachment Resilience**:
  * Context-aware status indicator displaying "Generating response..." during Direct Chat mode when tools are disabled.
  * Resilient multi-encoding UTF-8 decoding for text attachments protecting against malformed character crashes.
* **Dependencies**:
  * Upgraded dependencies to `dart_mcp_core: ^1.3.0` and `flutter_ui_mcp_core: '>=1.3.0 <2.0.0'`.

## 1.2.0

* **Embedded On-Device LLM & Mobile UX**:
  * Standardized local on-device execution on `.gguf` models via `llamadart` (`llama.cpp`) for reliable, crash-safe cross-platform performance.
  * Fullscreen settings modal presentation on mobile devices for improved readability and configuration ergonomics.
  * Streamlined embedded model settings within the unified LLM config panel.
  * Upgraded dependencies to `dart_mcp_core: ^1.2.0` and `flutter_ui_mcp_core: '>=1.2.0 <2.0.0'`.
  * Synchronized version 1.2.0 across the Flutter MCP Suite ecosystem.
* **Automatic Multimodal Image Downscaling**:
  * Integrated `ImageOptimizer.shrinkToOptimalSize` directly into `_pickAttachments` to automatically downscale uploaded photos (e.g. 200MP mobile camera shots) to optimal 768px bounds for on-device SLMs and multimodal APIs without memory bloat.
* **Mobile Viewport & UX Enhancements**:
  * Horizontal tabbed subprompt editor (`SubPromptListEditor`) with integrated delete icons in tab headers.
  * Edge-to-edge full-width chat input cards and tighter margins for mobile device form factors.

## 1.1.7

* **Dependencies**:
  * Upgraded dependencies to `dart_mcp_core: ^1.1.6` and `flutter_ui_mcp_core: '>=1.1.7 <2.0.0'`.
  * Synchronized version 1.1.7 across the Flutter MCP Suite ecosystem.

## 1.1.6

* **Platform Support & WASM Compatibility**:
  * Migrated from `flutter_widget_from_html` to `flutter_widget_from_html_core`, restoring full WASM runtime compatibility and clean platform support across Android, iOS, Windows, macOS, Linux, and Web.
* **Dependencies**:
  * Upgraded dependency to `flutter_ui_mcp_core: ^1.1.6`.
  * Synchronized version 1.1.6 across the Flutter MCP Suite ecosystem.

## 1.1.5

* Synchronized release across the Flutter MCP Suite ecosystem.
* Added support for embedded model discovery and dynamic tool registration.

## 1.1.4

- Upgraded dependencies:
  - `openai_dart: ^11.0.1`
  - `material_ui: ^1.6.0`
- Upgraded dependencies: `dart_mcp_core: ^1.1.4` and `flutter_ui_mcp_core: ^1.1.4`.
- Synchronized release across the Flutter MCP Suite ecosystem.

## 1.1.3

- Upgraded AI SDK dependencies:
  - `googleai_dart: ^13.0.0`
  - `openai_dart: ^10.0.0`
  - `anthropic_sdk_dart: ^9.0.0`
  - `ollama_dart: ^4.0.0`
- Upgraded `dartssh2` to `^4.1.0` in examples and shared tools.
- Upgraded dependencies: `dart_mcp_core: ^1.1.3` and `flutter_ui_mcp_core: ^1.1.3`.
- Synchronized release across the Flutter MCP Suite ecosystem.

## 1.1.2

- Upgraded dependencies: `dart_mcp_core: ^1.1.2` and `flutter_ui_mcp_core: ^1.1.2`.
- Synchronized release across the Flutter MCP Suite ecosystem.

## 1.1.1

- Upgraded dependencies: `dart_mcp_core: ^1.1.1` and `flutter_ui_mcp_core: ^1.1.1`.
- Synchronized release across the Flutter MCP Suite ecosystem.

## 1.1.0

- Modernized UI text across chat widgets and drawer items ("Chat", "AI Agent Studio", streamlined hints).
- Added comprehensive Model Size & Embedded Compatibility Matrix in documentation.
- Upgraded dependencies: `dart_mcp_core: ^1.1.0` and `flutter_ui_mcp_core: ^1.1.0`.

## 1.0.2

- Updated package documentation and README with correct naming and GitHub links.
- Depends on `dart_mcp_core: ^1.0.2` and `flutter_ui_mcp_core: ^1.0.2`.

## 1.0.1

- Upgraded dependencies: `material_ui` to `^1.4.0`, `file_picker` to `^13.1.0`, `archive` to `^4.3.0`, `llamadart` to `^0.8.24`.
- Expanded version constraints for `anthropic_sdk_dart`, `googleai_dart`, `openai_dart`, and `ollama_dart`.
- Depends on `dart_mcp_core: ^1.0.1` and `flutter_ui_mcp_core: ^1.0.1`.

## 1.0.0

- **Initial stable production release** under the `flutter_mcp_suite` ecosystem.
- Rebranded and modernized from `mcp_playground_flutter`.
- Drop-in conversational AI and Model Context Protocol (MCP) widget for Flutter.
- Added `FlutterUiMcp` as preferred class name, with backward-compatible `typedef FlutterUiMcp = McpPlayground;`.
- Depends on `dart_mcp_core: ^1.0.0` and `flutter_ui_mcp_core: ^1.0.0`.

## 0.4.0

- **BREAKING CHANGE - Decoupled Material UI**:
  - Migrated from legacy `package:flutter/material.dart` to standalone `package:material_ui/material_ui.dart` using the official Flutter migration tool (`dart fix --apply --code=migrate_design_widgets`).
  - Added dependency on `material_ui: ^1.3.0`.
  - Upgraded `mcp_playground_ui` to `^0.4.0`.
  - Re-exports `material_ui` through `mcp_playground_ui` for streamlined imports.
- Upgraded `file_picker` to `^13.0.0`.

## 0.3.4

- Replaced `PlatformFile.lengthSync()` with `bytes.length` in attachment handling, resolving `UNDEFINED_METHOD` failures during dependency lower-bound analysis.
- Upgraded `mcp_playground_ui` to `^0.3.4`.

## 0.3.3

- Enabled WebAssembly (WASM) runtime support:
  - Removed direct `dart:io` imports and replaced platform checks with `defaultTargetPlatform`.
  - Upgraded `mcp_playground_ui` to `^0.3.3` with conditional exports and platform-agnostic helpers for Web/WASM.
  - Removed `universal_io` and unnecessary `path_provider` dependencies.

## 0.3.2

- Upgraded AI SDK dependencies and shared components:
  - `mcp_playground_dart` to `^0.3.2`
  - `mcp_playground_ui` to `^0.3.2`
  - `anthropic_sdk_dart` to `^8.0.0`
  - `googleai_dart` to `^12.0.1`
  - `openai_dart` to `^8.1.0`
  - `ollama_dart` to `^2.6.1`
  - `llamadart` to `^0.8.23`
  - `archive` to `^4.2.0`
  - `flutter_widget_from_html` to `^0.17.4`
- **New Interactive Flutter Examples**:
  - **Device & Network Diagnostics Copilot** (`examples/flutter/example_device_diagnostics`): Hardware telemetry monitor with custom chat bubbles rendering battery, memory, CPU load, and network latency ping cards.
  - **Meeting Notes & Action Items Assistant** (`examples/flutter/example_audio_notes`): Meeting transcript triage tool rendering interactive action item checklist cards with priority chips, assignees, and markdown export.
  - **GitHub Issue Triage & PR Review Copilot** (`examples/flutter/example_github_triage`): Repository maintenance agent that fetches GitHub issues, auto-suggests categorization labels, and drafts inline PR code reviews.

## 0.3.1

- Added `repository` URL in `pubspec.yaml` pointing to GitHub `main` branch.
- Broadened `file_picker` dependency constraint to `'>=11.0.3 <13.0.0'` to support `file_picker` 12.0.0+.

## 0.3.0

- **Architecture modularization**: Extracted reusable Flutter UI components, dialogs, drawers, and state controllers into the [`mcp_playground_ui`](../flutter_ui_mcp_core) shared package.
- **Standalone GenUI separation**: Moved GenUI generative UI surfaces, catalog builders, and controllers into the dedicated [`genui_mcp_playground`](../flutter_genui_mcp) package.
- **Agent Inspector Toggle**: Added `showAgentInspector` parameter (defaults to `true`) and top AppBar toggle button to control Agent Inspector side pane visibility.
- **Direct Windows `node.exe` execution**: Reliable local MCP server process discovery on Windows.
- **Live streaming & UI polish**: Improved live streaming reliability, copy buttons with snackbar feedback on all messages, and upgraded `mcp_playground_dart` to `^0.3.0` and `mcp_playground_ui` to `^0.3.0`.
- **Clean re-exports**: Seamlessly re-exports `mcp_playground_ui` and `mcp_playground_dart` for backward compatibility.

## 0.2.2

- **Skill tool resolution**: When importing a skill, tools that already exist in the playground (local tools or MCP server capabilities) are now automatically detected and enabled. Case-insensitive matching and server-label capability mapping correctly resolve tools like `"filesystem"` to installed MCP servers.
- **Two-tier tool status dialog**: After import, a dialog shows which tools were auto-enabled (green checkmark) and which are still missing (orange warning). Missing tools message says "select/enable" instead of "install/register".
- **Dart-side warnings**: `McpAgentEngine.registerAgentFromManifest()` now emits `AgentLogEvent` warnings for unresolvable capability tools.
- Added localized strings: `ok`, `skillToolStatusTitle`, `skillToolsAutoEnabled`, `skillToolsMissing` (English + German).
- Updated `mcp_playground_dart` dependency to `^0.2.2`.

## 0.2.1

- **Skill LLM fallback**: When importing a skill whose `llm_settings` provider/model is not configured (missing API key), the playground now shows an orange snackbar and falls back to the default LLM instead of looping on "Please configure LLM settings".
- **Import deduplication**: `SkillLoadDialog` now uses a shared `_manifestToSetup()` helper for both `_loadSkill()` and `_importFromFile()`, with a doc reference to `McpAgentEngine.registerAgentFromManifest()` for direct execution.
- Added `skillLlmNotConfigured` localization string (English + German).
- Updated `mcp_playground_dart` dependency to `^0.2.1`.

## 0.2.0

- **Breaking**: Replaced JSON export/import with agentskills.io-compatible SKILL.md ZIP skill system. Old `SavedPlaygroundSetup` JSON format is fully removed.
- **Save as Skill**: New save dialog captures multi-turn conversation history, flattens subprompts, includes unsent input, and saves as agentskills.io-compatible SKILL.md ZIP.
- **Load Skill**: New load dialog browses stored skills via `SkillStorageAdapter` with name/description/delete support, plus "Import from File" button for `.zip`/`.md` files.
- **SkillStorageAdapter**: Abstract adapter interface with two default implementations — `FileSystemSkillStorageAdapter` (desktop/mobile) using `skills-defs.json`, and `WebSkillStorageAdapter` (web) using localStorage. Users can inject custom adapters.
- **Toolbar cleanup**: Removed obsolete save/load setup buttons. "Save Skill" (floppy icon) and "Load Skill" now always visible in both setup and playground screens.
- **HTML preview**: Added "JavaScript not active" warning and "Open in Browser" button to HTML document preview dialog (saves to temp file, opens via `url_launcher`).
- **Config priority**: `.env` initial LLM config now takes priority over stale SharedPreferences data.
- **Dependencies**: Added `archive` for ZIP creation/extraction. Upgraded `mcp_playground_dart` to `^0.2.0`.

## 0.1.6

* Upgraded `mcp_playground_dart` core dependency to `0.1.4`.
* Upgraded dependencies: `anthropic_sdk_dart` to `^6.0.0`, `googleai_dart` to `^9.0.0`, `ollama_dart` to `^2.4.0`, `llamadart` to `^0.8.14`, `http` to `^1.6.0`, `shared_preferences` to `^2.5.5`, `flutter_markdown_plus` to `^1.0.12`, `flutter_widget_from_html` to `^0.17.2`, `url_launcher` to `^6.3.2`, `path_provider` to `^2.1.6`.

## 0.1.5

* Upgraded `mcp_playground_dart` core dependency to `0.1.3`.
* Added streaming support refactoring for Small Language Models (SLMs) and on-device models.
* Linked `EmbeddedLlmAdapter` dynamically using static delegate handlers on `LLMService` to resolve FFI bindings on desktop platforms.
* Fixed README.md image links to use the correct GitHub raw URLs, resolving broken media rendering issues on pub.dev.

## 0.1.4

* Upgraded README.md video to embedded test GIF

## 0.1.3

* Upgraded README.md video to a GIF

## 0.1.2

* Upgraded `mcp_playground_dart` core dependency to `0.1.2`.
* Added automatic download card rendering for tool output returning base64 binary files (e.g., Excel, PDF) embedded in nested JSON objects.
* Added tool invocation arguments inside the Inspector log messages stream.
* Performance and protocol compliance improvements.

## 0.1.1

* Bumped version to 0.1.1 for monorepo separation release alignment.
* Fixed WASM compatibility by replacing direct `dart:io` imports with `universal_io`.

## 0.1.0

* Restructured the monorepo, splitting package contents into a pure-Dart core package (`mcp_playground_dart`) and a Flutter widget library package (`mcp_playground_flutter`) residing side-by-side to enable clean publication to pub.dev.
* Added export/import functionality for playground saved configurations as JSON files. Export saves all setups to a `.json` file via `FilePicker`; import reads a JSON file back, filtering unavailable tools and warning the user via a dialog. Duplicate setups (same name) are skipped on import with a notification.
* Added new localizations for "Export JSON" / "Import JSON" in English and German.
* Enabled web/WASM support for `llamadart` by removing all `kIsWeb` blocking guards from `EmbeddedLlmAdapter`. `LlamaBackend()` now auto-selects the platform-appropriate backend.
* Added `Cross-Origin-Opener-Policy` and `Cross-Origin-Embedder-Policy` meta tags to example web `index.html` for SharedArrayBuffer support.
* Removed the top-level "Stop after tool call" checkbox from the playground setup screen (now handled per sub-prompt step).

## 0.0.12

* Added explicit platform declaration in `pubspec.yaml` to ensure Android, iOS, Windows, macOS, Linux, and Web platform support tags are properly recognized on pub.dev.

## 0.0.11

* Fixed compile errors in `llm_service.dart` related to `anthropic.InputContentBlock.text` missing positional arguments, resolving the 0/20 platform support issue on pub.dev.

## 0.0.10

* Added user-cancellable prompt execution with a stop button in the chat input bar. When generation is active, the send button is replaced by a red stop-circle button; cancelling skips all remaining sub-prompts and tool iterations.
* Fixed embedded model adapter unhandled-exception noise by replacing the `Completer`-based load synchronisation with a plain `Future<void>?` pattern.
* Added context-size fallback retry logic for embedded models: when `llama_init_from_model` fails, the adapter retries with progressively smaller context sizes (full → half → 1024).
* Improved error messaging in the embedded model picker to suggest alternative quantizations when context creation fails.
* Fixed a Flutter framework assertion in the Agent Inspector panel where `ListTile` widgets inside a `DecoratedBox` with a background color lacked a `Material` ancestor.
* Fixed `CreateChartPngTool` to accept string numeric values (e.g. `"42"`) from LLM tool-call arguments, preventing `type 'String' is not a subtype of type 'num'` crashes with embedded models.

## 0.0.9

* Added embedded model support (discovery from HuggingFace, local GGUF loading, and on-device execution).
* Performed codebase audit and refactoring to optimize services, adapters, and caching.
* Added an embedded example app showcasing offline on-device model configuration.


## 0.0.8

* Added lenient HTML document parsing and a collapsed "HTML Document Preview" magnifier view modal to robot messages.
* Fixed on-demand tool discovery in the tools catalog dialog by triggering local process connections on dialog load and gracefully shutting down inactive servers upon close.
* Implemented comprehensive translations and localizations support for HTML previews, dialog messages, and tab names in English and German.
* Upgraded Kotlin compiler version in the example app to `2.2.20` to support modern Gradle compilation.
* Filtered base64 image strings from monospace text preview bubbles and LLM request payloads to optimize context tokens.
* Added auto-detection of JSON-embedded spreadsheets and binary files, stripping base64 payloads to show interactive file download cards instead.

## 0.0.7

* Replaced the standard chat message `TextField` input bar in the active chat view with `SubPromptListEditor`, providing the identical multi-prompt entry field, step navigation, and active tools selectors in active chat view.
* Filtered step-specific tool checklist selectors and dropdowns in `SubPromptListEditor` to show tools belonging exclusively to active/enabled toolsets.
* Fixed auto-enabling behavior for default/initial local MCP servers installed in background post-frame calls on the very first start, fully guaranteeing zero preselected tools on startup when no configurations are loaded.

## 0.0.6

* Corrected tool state auto-selection on initial app startup: now, if no configuration setup exists, no tools are selected by default.
* Removed the massive 1200+ line hardcoded JSON registry list from `mcp_server_registry_tab.dart` so it always fetches registry definitions dynamically from the GitHub repository registry.
* Resolved local MCP subprocess connection timeouts and hangs on Windows by invoking process creation with shell integration (`runInShell: Platform.isWindows`).
* Increased JSON-RPC call timeout to 60 seconds to allow slow local node packages to initialize successfully.
* Added a trailing expand details icon to log tiles in the `AgentInspector` panel, and refactored log list entries to present properly formatted previews of system prompts, user questions, tool calls, and execution results.

## 0.0.5

* Implemented multi-prompt step chaining supporting sequential sub-prompt execution, output piping using `${tool_result}` / `${task_result}` placeholders, per-step active tools filtering, and per-step "stop after tool call" execution flags.
* Added `SubPromptListEditor` widget to edit multi-prompts on the initial setup screen, featuring desktop side-by-side and mobile stack layouts.
* Refactored active tools selection in playground chat to display only tools belonging to the selected toolset (group) via a dropdown selector, sorting tools alphabetically.
* Provided mobile fullscreen tool selection dialogs using `Dialog.fullscreen`.
* Added persistent tool selection and server initialization tracking to save active configuration across restarts.
* Updated chat input bar tools selector icon dynamically (all, some, none active tools status states).
* Added active tool schemas (names, descriptions, input schemas) into the system prompt to guide LLMs and improve tool calling correctness.
* Introduced a togglable widget event logging parameter (`enableLogging`) printing formatted user messages, system prompts, tool calls, and results.
* Wrapped long tool call names in the chat execution bubble headers by removing truncation behavior.

## 0.0.4

* Improved tool selection dialogs on both the setup screen and chat view by adding per-toolset and global "All / None" toggling controls.
* Prevented toolset groups from disappearing from the chat selection dialog when all their tools are deselected.
* Fixed an issue where external HTTP MCP servers would disappear from the available toolsets list after executing a turn by retaining configured clients regardless of transient connection status.
* Added base64 image and file parsing in chat bubbles to properly render inline image/file attachments (such as PNG charts or spreadsheets) and supported safe, error-free file downloading on Android using scoped storage bytes saving.
* Replaced the hardcoded GitHub MCP server list with an online-fetched list loaded from the remote registry, caching the registry for 24 hours.
* Commited the missing agent walkthrough document back to version control.

## 0.0.3

* Restructured folder layout to relocate all internal widgets and client submodules under the private `lib/src/` directory.
* Added comprehensive dartdoc comments to all exported public API classes, properties, and methods to secure full documentation score points on pub.dev.
* Refined package description metadata in `pubspec.yaml` to note support for local Node.js and Python subprocesses.

## 0.0.2

* Upgraded `openai_dart` to `^7.0.0`, `anthropic_sdk_dart` to `^5.0.0`, and `ollama_dart` to `^2.3.0` and rebuilt all client adapters to match the new SDK specifications.
* Hid the Load, Save, and Clear configuration buttons in the active play/chat view to restrict them only to the initialization screen.
* Upgraded `file_picker` dependency to `^11.0.2` (migrated to static API).
* Upgraded `flutter_lints` dependency to `^6.0.0` and cleaned linter syntax.
* Fixed broken visual preview image links in example documentation to use relative paths for pub.dev CDN compatibility.
* Split chart generation examples into distinct "Interactive (fl_chart)" and "PNG Image (canvas)" select tool checkboxes.

## 0.0.1

* Initial release of `mcp_playground_flutter`.
* Interactive AI Agent Playground widget with setup and conversation views.
* Multi-LLM support: OpenAI, Anthropic Claude, Google Gemini, Ollama, Mistral AI, and OpenAI-compatible endpoints.
* HTTP MCP Server registry with PulseMCP and Smithery catalog browsing.
* Dart-native local tool system with built-in weather, SSH/SFTP, and chart-generation tools.
* Agentic tool-calling loop with duplicate detection, iteration limits, and safety guards.
* Save/load playground configurations (LLM settings, tool selections, server lists, system prompts).
* Agent Inspector for debugging agent state and conversation history.
* Custom persistence via `McpPlaygroundStorageDelegate`.
* Cross-platform: Android, iOS, Web, macOS, Windows, Linux.
