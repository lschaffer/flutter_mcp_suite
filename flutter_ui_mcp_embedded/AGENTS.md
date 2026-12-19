# AGENTS.md — `flutter_ui_mcp_embedded`

Opt-in on-device GGUF inference engine for the Flutter MCP Suite powered by `llamadart: ^0.32.0` (`llama.cpp` desktop FFI + Flutter Web WASM/WebGPU).

- **Package**: `flutter_ui_mcp_embedded: ^1.5.39`
- **Import**: `import 'package:flutter_ui_mcp_embedded/flutter_ui_mcp_embedded.dart';`
- **Live Demo**: https://tealkit.dev/examples/flutter_mcp_suite/flutter_ui_mcp_embedded
- **Skill**: [skills/flutter-ui-mcp-embedded/SKILL.md](skills/flutter-ui-mcp-embedded/SKILL.md)
- **Claude Guide**: [CLAUDE.md](CLAUDE.md)

## Key APIs

- `FlutterUiMcpEmbedded.register()` — call once in `main()` before `runApp(...)` to register `EmbeddedLlmAdapter.instance` in `EmbeddedLlmRegistry` and hook `LLMService.embeddedHandler` / `LLMService.embeddedStreamHandler`.
- `FlutterUiMcpEmbedded.unregister()` — detaches the driver.
- `EmbeddedLlmAdapter.instance` — `llamadart` runtime adapter.

## Web Setup (WASM / WebGPU)

```powershell
dart run llamadart:web_setup
```

Serve with COOP/COEP headers for multi-threaded WASM when supported; falls back to JS-backed WASM when WebGPU is unavailable.

## Constraints

- Keep `llamadart` isolated strictly inside `flutter_ui_mcp_embedded` (never import it in `dart_mcp_core` or `flutter_ui_mcp_core`).
- Keep `dart_mcp_core: ^1.5.30` and `flutter_ui_mcp_core: ^1.5.36` aligned.

## Verify

```powershell
flutter analyze --no-pub
```
