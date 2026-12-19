---
name: flutter-ui-mcp-core
description: Guide for AI coding agents integrating or modifying flutter_ui_mcp_core (^1.5.36) — shared Flutter UI widgets, PlaygroundController (vanilla ChangeNotifier), material_ui re-export, ClaudeCodeConfigPanel, AgentInspector, PendingToolApprovalCard, SsoLoginDialog, SteppedThinkingSpinner, DocumentExportService, and EmbeddedLlmRegistry.
version: 1.5.36
author: lschaffer
tags:
  - flutter
  - dart
  - mcp
  - material-ui
  - chat-ui
  - claude-code
  - wasm-ready
---

# `flutter_ui_mcp_core` Skill (`^1.5.36`)

Use this skill when building custom Flutter AI agent UIs, extending shared dialogs/drawers/inspectors, or working directly on `PlaygroundController` and `flutter_ui_mcp_core`.

## Installation & Import

```yaml
dependencies:
  flutter_ui_mcp_core: ^1.5.36
  dart_mcp_core: ^1.5.30
```

```dart
import 'package:flutter_ui_mcp_core/flutter_ui_mcp_core.dart';
```

> [!IMPORTANT]
> **Strict `material_ui` Policy**: `flutter_ui_mcp_core` re-exports `package:material_ui/material_ui.dart` (`hide GlobalMaterialLocalizations`) plus `materialUiLocalizationsDelegates`. **Do not** import `package:flutter/material.dart` in the same file (or alias it `as fm` if strictly required) to avoid ambiguous symbol clashes (`MaterialApp`, `ThemeData`, `Card`, `Icons`, `Scaffold`).

## Key APIs & Widgets

- **State Controller**:
  - `PlaygroundController` (vanilla `ChangeNotifier`): manages messages, LLM profiles, MCP servers, tool loops, HITL approvals (`allowedProjectRoots`, `permissions`), `streamingStatus` / `updateStreamingStatus(String?)`, `attachmentTextExtractor` (PDF/DOCX hook), and local Claude Code CLI state (`isClaudeCodeActive`, `claudeModels`, `claudeRateLimit`, `probeClaudeCode`, `formatClaudeModelLabel`, `compactClaudeContext`, `loadClaudePermissionRules`, `saveClaudePermissionRules`).
  - Also subscribes to `LLMService.addClaudeCodeEventListener` so external controllers (`McpA2uiChatController`, etc.) update `AgentInspector` live.
- **Chat & Inspector**:
  - `McpChatView`, `McpChatInputBar`, `ChatBubble` (renders `streamingStatus` beside `SteppedTypingIndicator`, deduplicates extracted `DocumentPart` chips and shows true UTF-8 byte sizes).
  - `AgentInspector` (standard token/pricing/log view; automatically switches to **`Claude Usage Limits (Pro / Max)`** 5h/7d windows + `N tok` / `N tools` pills in `LlmProvider.claudeCode` mode).
- **Settings & Auth**:
  - `SettingsDrawer`, `LlmProfilesTab` (uses `formatClaudeModelLabel` for Claude Code cards), `LlmConfigForm` (desktop-only `LlmProvider.claudeCode`, resets URL/model on provider switch, hides API key/base URL/sampling in Claude Code mode, hides SSO toggle unless explicit `oauthConfig` is provided).
  - `ClaudeCodeConfigPanel`: auto-probes CLI on mount, shows resolved model versions (`Default (recommended) (claude-opus-5-5)`), model-aware `--effort`, `--permission-mode`, `--add-dir`, `--mcp-config`, `/compact`, `CLAUDE.md`, and `.claude/settings.local.json` rule editor.
  - `SsoLoginDialog` (desktop PKCE / mobile-web device-code fallback using `SteppedThinkingSpinner`), `AppTokenStore`, `FlutterAuthRegistry`.
- **HITL, Skills, Eval & Export**:
  - `PendingToolApprovalCard` (`DELETE` badge + `"Accept Edits in Workspace"` button for write tools).
  - `SkillsManagerDialog`, `SkillWizardDialog`, `DynamicSkillDock`, `MemoryArchiveDialog`, `EvalBenchmarkDialog` (low-GPU `SteppedThinkingSpinner`), `DocumentExportService` (PDF/DOCX).
- **Embedded LLM Abstraction (zero `llamadart` import)**:
  - `EmbeddedLlmRegistry`, `EmbeddedLlmDriver`, `EmbeddedModelManager`, `EmbeddedModelPickerWidget`, `AddGgufDialog`, `HfDiscoverDialog`.
- **Low-GPU Indicators**:
  - `SteppedThinkingSpinner` & `SteppedTypingIndicator` (~3.3 FPS `Timer.periodic` replacements for 60 FPS spinners on desktop/ANGLE D3D11).

## Critical Constraints

- **Vanilla Flutter state only**: No Riverpod, Bloc, MobX, or Provider.
- **WASM-safe IO**: Never import `universal_io` or unconditional `dart:io`. Use `src/utils/platform_file/`, `platform_directory/`, and `platform_io/`.
- **Widget tests with `ClaudeCodeConfigPanel`**: Always inject a fake `ClaudeCodeService` overriding `probeCli(...)` and `events`, otherwise the `initState` auto-probe spawns a real `claude` process under FakeAsync and times out.

## Verification

```powershell
Set-Location flutter_ui_mcp_core
flutter analyze --no-pub
flutter test --no-pub
```
