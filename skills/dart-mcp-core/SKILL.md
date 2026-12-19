---
name: dart-mcp-core
description: Guide for AI coding agents integrating or modifying dart_mcp_core (^1.5.30) — the pure-Dart, zero-Flutter, WASM-ready core for LLM adapters (OpenAI, Anthropic, Gemini, Ollama, OpenAI-compatible/Hypura, local Claude Code CLI, embedded delegates), MCP HTTP/SSE/stdio clients, McpAgentEngine, ToolPermissionPolicy, OAuthService, and EvalRunner.
version: 1.5.30
author: lschaffer
tags:
  - dart
  - mcp
  - llm
  - ai-agent
  - wasm-ready
  - claude-code
---

# `dart_mcp_core` Skill (`^1.5.30`)

Use this skill whenever working with headless Dart AI agents, CLI tools, backend orchestration, LLM SDK adapters, MCP transports, OAuth/OIDC, or the local Claude Code CLI engine (no Flutter dependency).

## Installation & Import

```yaml
dependencies:
  dart_mcp_core: ^1.5.30
```

```dart
import 'package:dart_mcp_core/dart_mcp_core.dart';
```

## Core Architecture & Key APIs

- **Models (`src/models/`)**:
  - `LlmProvider`: `openai`, `openaiCompatible`, `mistral`, `claude`, `claudeCode`, `gemini`, `ollama`, `embedded`, `none`.
  - `LlmConfig`: provider, `model`, `apiKey`, `baseUrl`, `reasoningEffort`, `thinking`, `timeoutSeconds`, `authMethod`, `oauthProviderId`, `oauthConfig`, `claudeCliPath`, `claudePermissionMode`, `claudeAdditionalDirs`, `shareTealKitMcp`.
  - `ChatMessage`, `MessageAttachment`, `ImagePart`, `DocumentPart`, `AudioPart`, `SkillManifest`.
- **LLM Service (`src/llm/llm_service.dart`, `llm_response.dart`)**:
  - `LLMService.generate(...)` / `LLMService.generateStream(...)` / `LLMService.fetchModels(config)`.
  - `LLMResponse`: `text`, `toolCalls`, `usage`, `finishReason`, `hadReasoning`.
  - `LLMStreamChunk`: `textDelta`, `statusMessage` (forwards Hypura `[Hypura]` `delta.reasoning_content` immediately without setting `hadReasoning = true`), `isDone`, `finalResponse`.
  - Pluggable hooks:
    - `LLMService.embeddedHandler` / `LLMService.embeddedStreamHandler` (for `llamadart` without importing it here).
    - `LLMService.claudeCodeHandler` / `LLMService.claudeCodeStreamHandler`.
    - `LLMService.addClaudeCodeEventListener` / `removeClaudeCodeEventListener` / `dispatchClaudeCodeEvent`.
    - `LLMService.httpClientFactory` (e.g. Web CORS proxy).
    - `LLMService.oauthService` (automatic Bearer token refresh).
  - `LLMService.extractTextualToolCalls(text, tools)` parses `<tool_call>`, `<tools>`, Gemma4, OmniCoder XML, fenced JSON, and `[tool call] name({...})`.
- **Agent Engine & Loop Safety (`src/agents/`, `src/tools/`)**:
  - `McpAgentEngine`, `AgentPlan`, `AgentHook`, `DelegateTaskTool`, `ContextCompressor`, `WorkflowMemoryStore`.
  - `ToolLoopGuard` blocks repeated infinite loops (4x consecutive repeats) without breaking normal re-reads or test re-runs.
- **MCP Clients & Tools (`src/mcp/`)**:
  - `MultiMCPManager` (HTTP/SSE + desktop-only stdio subprocesses).
  - `McpLocalTool`, `MCPTool`, `MCPToolResult`, `ProgressiveTools`.
  - `ToolPermissionPolicy`, `PermissionMode` (`ask`, `acceptEdits`, `fullAuto`, `custom`), `ToolRiskLevel` (`read`, `write`, `delete`, `execute`, `network`).
- **Local Claude Code CLI (`src/claude_code/`)**:
  - Pure-Dart protocol: `ClaudeModelOption` (`.formattedLabel`), `ClaudeRateLimitInfo` (`fiveHour` & `sevenDay`), `ClaudePermissionRules`, `parseClaudeLocalSettingsPermissions`, `mergeClaudeLocalSettingsPermissions`, `buildClaudeMcpConfigObject`, `translateClaudeStreamObject` (supports both `tokenSource` and modern `email`/`subscriptionType`/`apiProvider`).
  - Conditional `ClaudeCodeService`:
    - Desktop IO (`claude_code_service_io.dart`): auto-detects binary (preferring native Windows `claude.exe` over `claude.cmd`), `--version`, `--safe-mode` `initialize` handshake, stateful NDJSON session, and isolated stateless `runCompletionStream` (`--safe-mode --tools "" --strict-mcp-config --no-session-persistence --permission-prompts none --disable-slash-commands --system-prompt-file <tmp>` with `Directory.systemTemp` cwd).
    - Web/WASM stub (`claude_code_service_stub.dart`).
- **OAuth 2.0 / OIDC (`src/auth/`)**:
  - `AuthMethod`, `OAuthProviderConfig`, `OAuthService` (RFC 8628 device-code polling + token refresh), `FileTokenStore` / `InMemoryTokenStore`, conditional desktop PKCE `AuthorizationCodeFlow`.
- **Evaluation (`src/eval/`)**: `EvalTask`, `EvalGrader`, `EvalRunner`, `TrajectoryRecorder`.

## Quick Example

```dart
import 'package:dart_mcp_core/dart_mcp_core.dart';

Future<void> main() async {
  const config = LlmConfig(
    provider: LlmProvider.openai,
    model: 'gpt-5.2',
    apiKey: 'YOUR_API_KEY',
  );
  await for (final chunk in LLMService.generateStream(
    config: config,
    messages: [ChatMessage.user('Summarize Model Context Protocol in 2 sentences.')],
    tools: const [],
  )) {
    if (chunk.statusMessage != null) {
      print('[status] ${chunk.statusMessage}');
    }
    if (chunk.textDelta.isNotEmpty) {
      print(chunk.textDelta);
    }
  }
}
```

## Critical Constraints

- **Pure Dart & WASM-safe**: Zero Flutter imports, zero `universal_io`. All `dart:io` usage stays inside `*_io.dart` / `local_mcp_client.dart` / `coding_tools.dart` behind `if (dart.library.io)`.
- **Anthropic SDK union mapping**: Never use `block.map(...)`; use `if (block is anthropic.TextBlock)`.
- **Gemini system prompt**: Pass via `gemini.Content.system(...)`; default URL `https://generativelanguage.googleapis.com/v1beta`.
- **Never import `llamadart`** in `dart_mcp_core`; use `LLMService.embeddedHandler` / `embeddedStreamHandler`.
- **OpenAI-compatible CORS**: `_OpenAiCompatiblePatchClient` strips `X-Request-ID` to avoid browser CORS preflight failures.

## Verification

```powershell
Set-Location dart_mcp_core
dart analyze
dart test
```
