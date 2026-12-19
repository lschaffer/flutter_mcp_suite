---
name: flutter-ui-mcp-embedded
description: Guide for AI coding agents integrating flutter_ui_mcp_embedded (^1.5.39) — the opt-in on-device GGUF inference engine for Flutter MCP Suite powered by llamadart (^0.32.0) supporting desktop FFI (llama.cpp) and Flutter Web (WASM / WebGPU).
version: 1.5.39
author: lschaffer
tags:
  - flutter
  - dart
  - llamadart
  - gguf
  - on-device-ai
  - webgpu
  - wasm
---

# `flutter_ui_mcp_embedded` Skill (`^1.5.39`)

Use this skill when adding offline, on-device GGUF model execution (`llamadart`) to `flutter_ui_mcp`, `flutter_ui_mcp_core`, or `flutter_a2ui_mcp` on desktop (Windows/macOS/Linux) or Flutter Web (WASM/WebGPU).

**Live Web Demo (WASM/WebGPU):** https://tealkit.dev/examples/flutter_mcp_suite/flutter_ui_mcp_embedded

## Installation & Import

```yaml
dependencies:
  flutter_ui_mcp_embedded: ^1.5.39
  flutter_ui_mcp: ^1.5.36 # or flutter_ui_mcp_core / flutter_a2ui_mcp
```

```dart
import 'package:flutter_ui_mcp_embedded/flutter_ui_mcp_embedded.dart';
```

## Quick Setup

Call `FlutterUiMcpEmbedded.register()` **once** in `main()` before `runApp(...)`:

```dart
import 'package:flutter_ui_mcp/flutter_ui_mcp.dart';
import 'package:flutter_ui_mcp_embedded/flutter_ui_mcp_embedded.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterUiMcpEmbedded.register();
  runApp(const MyApp());
}
```

This binds `EmbeddedLlmAdapter.instance` (`llamadart: ^0.32.0`) into `EmbeddedLlmRegistry` and hooks `LLMService.embeddedHandler` / `LLMService.embeddedStreamHandler` automatically whenever `LlmProvider.embedded` is selected.

## Flutter Web (WASM / WebGPU) Setup

For Flutter Web targets, refresh the `llamadart` WebGPU bridge assets in your app's `web/` directory:

```powershell
dart run llamadart:web_setup
```

- Serve Web builds with COOP/COEP headers (`Cross-Origin-Opener-Policy: same-origin`, `Cross-Origin-Embedder-Policy: require-corp`) when multi-threaded WASM is desired.
- When WebGPU is unavailable, `llamadart` falls back to its single-file JS-backed WASM backend.

## Architecture Constraints

- **Opt-in isolation**: Never import `llamadart` inside `dart_mcp_core` or `flutter_ui_mcp_core`. Only `flutter_ui_mcp_embedded` depends on `llamadart`.
- Keep `dart_mcp_core` (`^1.5.30`) and `flutter_ui_mcp_core` (`^1.5.36`) versions aligned.
- Pure-Dart console apps (no Flutter) should depend on `llamadart` directly and assign `LLMService.embeddedHandler` / `LLMService.embeddedStreamHandler` (see `examples/dart/embedded_example/`).

## Verification

```powershell
Set-Location flutter_ui_mcp_embedded
flutter analyze --no-pub
```
