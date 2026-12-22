## 1.5.43

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.34`) and `flutter_ui_mcp_core` (`^1.5.40`) with Prompt Queue & mid-turn steering (Todo #34) and Claude Code intermediate step cards & background task auto-continue (Todo #35).

## 1.5.42

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.33`) and `flutter_ui_mcp_core` (`^1.5.39`) with interactive Claude Code `AskUserQuestion` handling.

## 1.5.41

* **Upgrade `llamadart` to `^0.35.0` & Synchronized Suite Upgrade**:
  * Upgraded `llamadart` dependency constraint to `^0.35.0` (and updated `examples/dart/embedded_example` to `llamadart: ^0.35.0`).
  * Upgraded `dart_mcp_core` (`^1.5.32`) and `flutter_ui_mcp_core` (`^1.5.38`) with Windows Claude Code CLI space-safe `.cmd` spawning, directory/quote-safe path resolution, and the missing-CLI install confirmation prompt.

## 1.5.40

* **Synchronized Suite Upgrade & Agent Discovery Docs**:
  * Upgraded `dart_mcp_core` (`^1.5.31`) and `flutter_ui_mcp_core` (`^1.5.37`) with deterministic tool/schema ordering for Disk KV prefix caching, volatile dynamic context on user turns, and SSE keep-alive / cold prefill timeout resilience.
  * Bundled `AGENTS.md`, `CLAUDE.md`, and `skills/flutter-ui-mcp-embedded/SKILL.md`.

## 1.5.39

* **Synchronized Suite & Runtime Upgrade**:
  * Upgraded `llamadart` (`^0.32.0`), `dart_mcp_core` (`^1.5.30`), and `flutter_ui_mcp_core` (`^1.5.36`) with live Hypura prefill progress streaming and desktop-only Local Claude Code CLI provider support.

## 1.5.38

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.29`) and `flutter_ui_mcp_core` (`^1.5.35`) removing the legacy `hasDuplicateSignature` short-circuit in tool loops and deduplicating extracted `DocumentPart` chips with accurate size display in `ChatBubble`.

## 1.5.37

* **Upgrade `llamadart` to `^0.31.0` & WebGPU Bridge Refresh**:
  * Upgraded `llamadart` dependency constraint to `^0.31.0` (`llamadart-native v1.1.1-6`, WebGPU bridge `v0.1.104` with ~13% smaller Wasm cores & single-file JS-backed fallback when WebGPU is unavailable).
  * Refreshed `example/web/index.html` and `example/web/webgpu_bridge/` to `v0.1.104` via `dart run llamadart:web_setup`, and bumped `examples/dart/embedded_example` to `llamadart: ^0.31.0`.
* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.28`) and `flutter_ui_mcp_core` (`^1.5.34`).

## 1.5.36

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.27`) and `flutter_ui_mcp_core` (`^1.5.33`) with `LLMResponse.finishReason` / `hadReasoning` tracking, stream `finish_reason: "length"` fallback elimination, `McpAgentEngine` truncated-reasoning warning & retry recovery, and OpenAI-compatible `enable_thinking: false` control.

## 1.5.35

* **Synchronized Suite Upgrade**:
  * Upgraded `dart_mcp_core` (`^1.5.26`) and `flutter_ui_mcp_core` (`^1.5.32`) with Anthropic `tool_use`/`tool_result` sanitization, bracketed `[tool call] <name>({...})` textual tool-call parsing & early stream termination, and neutral prose transcript formatting in context compression/recall.

## 1.5.34

* **Full WebAssembly (`wasm-ready`) Support & `pub.dev` Metadata (`pubspec.yaml`)**:
  * Aligned `dart_mcp_core` (`^1.5.25`) and `flutter_ui_mcp_core` (`^1.5.31`) removing `universal_io` for 160/160 `pub.dev` points and `wasm-ready` compatibility.
  * Added `issue_tracker`, `topics`, and native `screenshots` metadata in `pubspec.yaml`.

## 1.5.33

* **WebAssembly / WebGPU Example Support & `hf://` URL Loading (`embedded_llm_adapter.dart`, `example/`)**:
  * Enabled `hf://` model URI loading alongside `http://` and `https://` in `EmbeddedLlmAdapter.initialize` when `LlamaBackend.supportsUrlLoading` is available.
  * Added Flutter Web target + `llamadart` `v0.1.103` WebGPU/WASM bridge setup and quick-select Hugging Face GGUF presets (`SmolLM2 135M`, `Qwen2.5 0.5B`) in `example/`, verified end-to-end in Chrome WebAssembly.
  * Added live WebAssembly demo link (`https://tealkit.dev/examples/flutter_mcp_suite/flutter_ui_mcp_embedded`) to `README.md`.
* **Synchronized Suite Upgrade**:
  * Aligned `flutter_ui_mcp_core` (`^1.5.30`).

## 1.5.32

* **Upgrade `llamadart` to `^0.28.0` & Synchronized Suite Upgrade**:
  * Upgraded `llamadart` dependency from `^0.27.1` to `^0.28.0` (native `llama.cpp v1.1.1-4`, LiteRT-LM `v0.20.2`, WebGPU bridge `v0.1.103`; verified full compatibility with `EmbeddedLlmAdapter` and `examples/dart/embedded_example`).
  * Aligned `dart_mcp_core` (`^1.5.24`) and `flutter_ui_mcp_core` (`^1.5.29`).

## 1.5.31

* **Synchronized Suite Upgrade**:
  * Aligned `dart_mcp_core` (`^1.5.23`) and `flutter_ui_mcp_core` (`^1.5.28`).

## 1.5.30

* **Upgrade `llamadart` to `^0.27.1` & Synchronized Suite Upgrade**:
  * Upgraded `llamadart` dependency from `^0.25.0` to `^0.27.1` (verified compatibility with `EmbeddedLlmAdapter`).
  * Aligned `dart_mcp_core` (`^1.5.22`) and `flutter_ui_mcp_core` (`^1.5.27`).

## 1.5.29

* **Synchronized Suite Upgrade**:
  * Aligned `flutter_ui_mcp_core` dependency to `^1.5.26` (`SteppedThinkingSpinner` / `SteppedTypingIndicator` ~3.3 FPS indicators replacing 60 FPS thinking spinners).

## 1.5.28

* **Synchronized Suite Upgrade**:
  * Aligned `dart_mcp_core` dependency to `^1.5.21` (bounded `RetrieveMemoryTool`, single-turn `ContextCompressor` fix, oversized tool output trimming, and `EpisodicMemoryStore` retention limit) and `flutter_ui_mcp_core` dependency to `^1.5.25` (`RepaintBoundary` isolation, streaming notification throttling, and memoized `AgentInspector`).

## 1.5.27

* **Upgrade `llamadart` to `^0.25.0` & Synchronized Suite Upgrade**:
  * Upgraded `llamadart` dependency from `^0.23.0` to `^0.25.0`.
  * Aligned `dart_mcp_core` (`^1.5.20`) and `flutter_ui_mcp_core` (`^1.5.24`).

## 1.5.26

* **Synchronized Suite Upgrade**:
  * Aligned `dart_mcp_core` dependency to `^1.5.19` (`LlmConfig.reasoningEffort`) and `flutter_ui_mcp_core` dependency to `^1.5.23` (Reasoning Effort UI configuration).

## 1.5.25

* **Upgrade `llamadart` to `^0.23.0` & Synchronized Suite Upgrade**:
  * Upgraded `llamadart` dependency from `^0.21.0` to `^0.23.0`.
  * Aligned `dart_mcp_core` dependency to `^1.5.18` and `flutter_ui_mcp_core` dependency to `^1.5.22`.

## 1.5.24

* **Synchronized Suite Upgrade**:
  * Aligned `dart_mcp_core` dependency to `^1.5.17` and `flutter_ui_mcp_core` dependency to `^1.5.21` (resilient HTTP/stream retry, truncated stream guard, 180s default timeout, and Request Timeout UI setting).

## 1.5.23

* **Synchronized Suite Upgrade**:
  * Aligned `flutter_ui_mcp_core` dependency to `^1.5.20` (fixes Android/iOS `"Share"` SnackBar action via `XFile.fromData`).

## 1.5.22

* **Synchronized Suite Upgrade (Web / WASM Support)**:
  * Aligned `flutter_ui_mcp_core` dependency to `^1.5.19` (fixes Flutter Web/WASM `dart2wasm` startup and document export crashes).

## 1.5.21

* **Synchronized Suite Upgrade**:
  * Aligned `flutter_ui_mcp_core` dependency to `^1.5.18` (Android/iOS `FilePicker.saveFile` / `ACTION_CREATE_DOCUMENT` export sheet allowing direct saves to `Downloads/`, `Documents/`, and Google Drive).

## 1.5.20

* **Upgraded `llamadart` Runtime (`^0.21.0`)**:
  * Bumped `llamadart` dependency to `^0.21.0` adopting native LiteRT-LM `v0.20.0` (C API 1.1.0), `@litert-lm/core@0.20.0`, WebGPU bridge `v0.1.94`, `stable-diffusion` `v0.4.0-1`, `GenerationParams.ignoreEos`, cancellable streamed Web GGUF loads, and bundled MTP on LiteRT-LM WebGPU.

## 1.5.19

* **Upgraded `llamadart` Runtime (`^0.20.7`) & Suite Synchronization**:
  * Bumped `llamadart` dependency to `^0.20.7`.
  * Aligned dependencies with `dart_mcp_core: ^1.5.16` and `flutter_ui_mcp_core: ^1.5.17`.

## 1.5.18

* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.15` (adds `GenerateImageTool` with static `embeddedImageHandler` hook) and `flutter_ui_mcp_core: ^1.5.16`.

## 1.5.17

* **Upgraded `llamadart` Runtime (`^0.20.4`)**:
  * Bumped `llamadart` dependency to `^0.20.4` adopting `llamadart-native@v1.0.0-4`, `LiteRT-LM v0.19.1-6`, and WebGPU bridge assets `v0.1.87` (fixes Qwen3-0.6B LiteRT-LM split emoji decoding, Qwen3-Coder thinking budget tool-call interruption, and LiteRT-LM Qwen3.5 request drift/echoes).

## 1.5.16

* **Upgraded `llamadart` Runtime (`^0.20.3`)**:
  * Bumped `llamadart` dependency to `^0.20.3` adopting `llamadart-native@v1.0.0-3` (Windows VC++ runtime and GPU memory fit fixes, Android Vulkan fallback settings, Gemma 4 tool-call parsing & prose preservation fixes, and Qwen3-ASR windowed streaming improvements).
* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.14` and `flutter_ui_mcp_core: ^1.5.15`.

## 1.5.15

* **LiteRT-LM (`.litertlm`) Loading & Logging Fixes**:
  * Fixed `EmbeddedLlmAdapter` passing llama.cpp-specific `splitMode` and partial `gpuLayers` to `LiteRtLmBackend` when loading `.litertlm` models; `.litertlm` models now omit `splitMode` and map `gpuLayers` to all-or-CPU (`0` or `ModelParams.maxGpuLayers`).
  * Changed default `LlamaLogging` level from `debug` to `warn` to suppress excessive native LiteRT/llama.cpp debug log spam.

## 1.5.14

* **Upgraded `llamadart` Runtime (`^0.20.1`)**:
  * Bumped `llamadart` dependency to `^0.20.1` (`llamadart-native@v1.0.0-2` / upstream `llama.cpp v1.0.0`, `LiteRT-LM v0.19.1-5`, Windows CUDA `gpuMemoryFit` VRAM accounting, and model cache concurrency fix).
  * Supports automatic routing of both `.gguf` (`llama.cpp`) and `.litertlm` (`LiteRT-LM`) bundles via `LlamaBackend()`.
* **Synchronized Suite Upgrades**:
  * Aligned `flutter_ui_mcp_core` dependency to `^1.5.14` (multi-format `.gguf` and `.litertlm` HuggingFace discovery and local file picker support).

## 1.5.13

* **Upgraded llamadart Runtime (0.20.0 & llama.cpp v1.0.0)**:
  * Bumped `llamadart` dependency to `^0.20.0` adopting `llamadart-native@v1.0.0-1` (upstream llama.cpp `v1.0.0`), WebGPU bridge assets `v0.1.86`, and GPU memory fitting.
* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.13` and `flutter_ui_mcp_core: ^1.5.13`.

## 1.5.12

* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.12` and `flutter_ui_mcp_core: ^1.5.12`.

## 1.5.11

* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.11` and `flutter_ui_mcp_core: ^1.5.11`.

## 1.5.10

* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.10` and `flutter_ui_mcp_core: ^1.5.10`.

## 1.5.9

* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.9` and `flutter_ui_mcp_core: ^1.5.9`.

## 1.5.8

* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.8` and `flutter_ui_mcp_core: ^1.5.8`.

## 1.5.7

* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.7` and `flutter_ui_mcp_core: ^1.5.7`.

## 1.5.6

* **Synchronized Suite Upgrades**:
  * Aligned dependencies with `dart_mcp_core: ^1.5.6` and `flutter_ui_mcp_core: ^1.5.6`.

## 1.5.5

- **Dependency Upgrades**:
  - Upgraded `llamadart` to `^0.17.5`.
  - Synchronized dependencies with `dart_mcp_core: ^1.5.5` and `flutter_ui_mcp_core: ^1.5.5`.

## 1.5.0

- Synchronized dependencies with `dart_mcp_core: ^1.5.0` and `flutter_ui_mcp_core: ^1.5.0`.
- Inherited safe post-frame build phase notifications and multi-LLM configuration profile support.

## 1.4.1

- Upgraded `llamadart` dependency to `^0.16.2`.
- Added standalone showcase application in `example/`.
- Completed 100% public API dartdoc coverage.
- Decoupled from core clipboard/UI dependencies via dedicated `embedded_llm.dart` entrypoint for full Web & WASM compatibility.

## 1.4.0

- Initial release of `flutter_ui_mcp_embedded`.
- Extracted `EmbeddedLlmAdapter` from `flutter_ui_mcp_core` into this dedicated companion package.
- Implements `EmbeddedLlmDriver` for on-device `.gguf` inference using `llamadart` (`llama.cpp` & WebGPU).
- Added `FlutterUiMcpEmbedded.register()` for simple single-line driver registration.
