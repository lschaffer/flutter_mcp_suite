# AGENTS.md — `flutter_ui_mcp_core`

Shared Flutter UI widgets, dialogs, drawers, controllers, and services for the `flutter_mcp_suite` ecosystem.

- **Package**: `flutter_ui_mcp_core: ^1.5.36` (depends on `dart_mcp_core: ^1.5.30`, `material_ui: ^1.14.0`)
- **Import**: `import 'package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart';`
- **Skill**: [skills/flutter-ui-mcp-core/SKILL.md](skills/flutter-ui-mcp-core/SKILL.md)
- **Claude Guide**: [CLAUDE.md](CLAUDE.md)

## Key APIs

- **Controller**: `PlaygroundController` (`ChangeNotifier`, `streamingStatus`, `updateStreamingStatus`, `claudeModels`, `claudeRateLimit`, `probeClaudeCode`, `formatClaudeModelLabel`, `allowedProjectRoots`, `permissions`, `attachmentTextExtractor`).
- **Widgets**: `McpChatView`, `McpChatInputBar`, `ChatBubble`, `AgentInspector` (standard + Claude Pro/Max usage limits), `LlmConfigForm`, `LlmProfilesTab`, `ClaudeCodeConfigPanel`, `SettingsDrawer`, `PendingToolApprovalCard`, `SsoLoginDialog`, `EvalBenchmarkDialog`, `SteppedThinkingSpinner`, `SteppedTypingIndicator`.
- **Services**: `EmbeddedLlmRegistry` (no `llamadart` import), `DocumentExportService`, `ModelPricingService`, `AppTokenStore`, `FlutterAuthRegistry`, `ToolPermissionSettings`.

## Constraints

- **Vanilla Flutter state only**: No Riverpod, Bloc, MobX, or Provider.
- **Strict `material_ui` rule**: Do not import `package:flutter/material.dart` alongside `flutter_ui_mcp_core` (re-exports `material_ui` `hide GlobalMaterialLocalizations`).
- **WASM-safe IO**: No `universal_io`, no unconditional `dart:io` (use `platform_file`, `platform_directory`, `platform_io`).
- **Low-GPU indicators**: Use `SteppedThinkingSpinner` / `SteppedTypingIndicator` over `CircularProgressIndicator` during waits.

## Verify

```powershell
flutter analyze --no-pub
flutter test --no-pub
```
