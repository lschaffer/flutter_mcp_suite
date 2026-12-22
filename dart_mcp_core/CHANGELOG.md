## 1.5.34

- **Mid-Turn Steering in `McpAgentEngine` & `ClaudeCodeService` (Todo #34)**:
  - Added `AgentSteerInjectedEvent` and `McpAgentEngine.injectUserMessage(agentKey, text, {parts})` to drain steered user messages between tool-loop iterations (and continue looping if steered input arrives on a no-tool reply).
  - Added `ClaudeCodeService.steerPrompt(...)` (and matching Web/WASM stub) for mid-turn `stream-json` stdin injection without resetting `isTurnActive` or emitting duplicate `ClaudeStartEvent`s.
- **Claude Code Background Tasks, `ChatMessage.isIntermediate` & Paragraph Separation (Todo #35)**:
  - Added `ChatMessage.isIntermediate` (default `false`, preserved in `copyWith`, `toJson`, and `fromJson`).
  - Added `ClaudeCodeConfig.autoContinueBackgroundTasks` (default `true`), `ClaudeBackgroundTaskInfo`, `ClaudeBackgroundTaskStartedEvent` / `ProgressEvent` / `DoneEvent`, `parseTaskNotificationXml`, deduplicated `system/task_*` & `<task-notification>` translation, `activeBackgroundTasks`, and 2.5s idle auto-continue timer in `ClaudeCodeService`.
  - Emitted `\n\n` paragraph separators on subsequent `content_block_start` `text` blocks within a single turn so consecutive narrations no longer glue together.
- **Unit Tests & Example Update**: Added `test/prompt_queue_steer_test.dart`, expanded `test/claude_code_protocol_test.dart`, and handled `AgentSteerInjectedEvent` in `examples/dart/cli_example/main.dart`.

## 1.5.33

- **Claude Code `AskUserQuestion` Safety Guard (`claude_code_service_io.dart`)**:
  - Guarded `ClaudeCodeService.respondPermission` so `AskUserQuestion` never receives `updatedPermissions` auto-allow rules even if `always: true` is passed, preventing headless CLI sessions from auto-skipping interactive questions.

## 1.5.32

- **Windows Claude Code CLI Path Resolution & Safe `.cmd` Spawning (`claude_code_service_io.dart`, `claude_code_service_stub.dart`)**:
  - Replaced all `runInShell: useShell` spawns/runs (`probeVersion`, `_probeInitializeHandshake`, `start`, `runCompletionStream`) with `ClaudeCodeService.resolveSpawnCommand(cliPath, args)` and `runInShell: false`: executes `node.exe` + `node_modules/@anthropic-ai/claude-code/cli.js` directly when present, otherwise invokes `ComSpec` (`cmd.exe`) with `/d /c call <cliPath>` so paths and arguments containing spaces no longer split on spaces.
  - Updated `findClaudeCliPath` to strip surrounding quotes on configured paths and `PATH` entries, resolve `claude.exe`/`claude.cmd`/`claude.bat` (and `bin/` / npm native binary) when given a directory (returning `null` instead of treating a directory as executable or falling through to global `PATH`), and check `%NVM_SYMLINK%` and `%ProgramFiles%\nodejs` on Windows.
  - Added static `ClaudeCodeService.findNpmCliPath()` and `ClaudeCodeService.installClaudeCliViaNpm(...)` (with matching Web/WASM stubs) to support desktop install confirmation workflows.
- **Unit Tests**: Expanded `test/claude_code_protocol_test.dart` covering directory/quote-safe resolution, empty directory rejection, direct `node.exe` + `cli.js` dispatch, and spaced Windows `.cmd` path/argument spawning.

## 1.5.31

- **Deterministic Tool & Schema Prefix for Disk KV Caching (`llm_service.dart`, `agents_engine.dart`)**:
  - Added `LLMService.sortToolsDeterministically(tools)` and `LLMService.buildOpenAiTools(...)`, and sorted nested JSON Schema map keys alphabetically inside `LLMService.sanitizeSchemaForLlm` so serialized `tools` JSON remains byte-identical across async MCP server connects (enabling Hypura / `llama.cpp` Disk KV prefix cache hits).
  - Applied deterministic tool sorting across OpenAI/OpenAI-compatible, Anthropic, Gemini, Ollama, and Claude Code completion tool serialization as well as `McpAgentEngine` (sorting always-on and dynamic skills by `name`).
  - Added `LLMService.attachDynamicContextToUserTurn(messages, dynamicContext)` to place volatile date/time/runtime context on the trailing `user` message instead of mutating the leading `system` prompt.
- **SSE Keep-Alive & Cold Prefill Timeout Resilience (`llm_service.dart`, `agents_engine.dart`)**:
  - Translated SSE comment keep-alive pings (`: keep-alive`) in `_OpenAiCompatiblePatchClient._patchSseLine` into benign empty OpenAI delta chunks and emitted zero-delta ticks in `_streamOpenAIWithClient` so inactivity timers reset during long cold prefills without overwriting `[Hypura]` status banners.
  - Updated `McpAgentEngine._withStallTimeout` to retain `firstTokenTimeout` across prefill status and keep-alive ticks until the first content token arrives.
- **Agent Discovery & Unit Tests**: Bundled `AGENTS.md`, `CLAUDE.md`, and `skills/dart-mcp-core/SKILL.md`; expanded `test/stream_resilience_test.dart`.

## 1.5.30

- **Live Hypura Prefill Progress Streaming (`llm_service.dart`)**:
  - Forwarded `[Hypura]`-prefixed `delta.reasoning_content` chunks immediately via `LLMStreamChunk.statusMessage` (prefix stripped, unthrottled) without falsely triggering `hadReasoning` truncation warnings; preserved throttled `'Model reasoning...'` heartbeats for real model reasoning tokens.
- **Local Claude Code CLI Provider & Engine (`models.dart`, `src/claude_code/`, `llm_service.dart`)**:
  - Added desktop-only, WASM-safe `LlmProvider.claudeCode` (`claude_code`) with `LlmConfig` fields (`claudeCliPath`, `claudePermissionMode`, `claudeAdditionalDirs`, `shareTealKitMcp`).
  - Added pure-Dart protocol module (`claude_code_protocol.dart`: `ClaudeModelOption.formattedLabel`, `ClaudeRateLimitInfo`, `ClaudePermissionRules`, `.claude/settings.local.json` merge/parse, `buildClaudeMcpConfigObject`, `translateClaudeStreamObject` including modern `account` login detection) and conditional `dart.library.io` `ClaudeCodeService` (`findClaudeCliPath` preferring native Windows `claude.exe`, `--version` + `--safe-mode` `initialize` handshake, stateful NDJSON session, and isolated stateless `runCompletionStream` with `--safe-mode`, `--tools ""`, `--system-prompt-file`, and temp working directory).
  - Wired `LlmProvider.claudeCode` into `LLMService.generate`, `generateStream`, `fetchModels`, `buildClaudeCodeCompletionInput`, and live `ClaudeCodeEvent` listener fan-out (`addClaudeCodeEventListener` / `removeClaudeCodeEventListener`).
- **Unit Tests**: Added `test/claude_code_protocol_test.dart` and expanded `test/stream_resilience_test.dart`.

## 1.5.29

- **Remove Legacy `hasDuplicateSignature` Short-Circuit (`agents_engine.dart`)**:
  - Removed the legacy single-repeat `executedSignatures` / `hasDuplicateSignature` check in `McpAgentEngine` that forced `forceNoToolCalls = true` and stripped `mcpTools` after a normal second read or test re-run.
  - Preserved `hasDuplicateId` strictly for protocol duplicate tool-call IDs (returning the cached result without stripping tools) and relied on `ToolLoopGuard` (`LoopAction.block` at 4x consecutive repeats) or explicit `maxToolIterations > 0` limits.
- **Unit Tests**: Expanded `test/tool_loop_guard_test.dart` covering re-reads before/after edits, 2 consecutive identical calls, and 4x `ToolLoopGuard` blocking.

## 1.5.28

- **Core OAuth 2.0 / OIDC Authentication Layer (`src/auth/`, `models.dart`, `llm_service.dart`)**:
  - Added `AuthMethod`, `OAuthTokens`, `OAuthProviderConfig` (including `OAuthProviderConfig.genericOidc`), `AuthSession`, WASM-safe `FileTokenStore` / `InMemoryTokenStore`, `OAuthService` (RFC 8628 device-code polling & token refresh), and conditional `dart.library.io` PKCE loopback `AuthorizationCodeFlow`.
  - Extended `LlmConfig` with `oauthConfig` / `resolvedOAuthProviderConfig` and wired `LLMService.oauthService` Bearer token injection & automatic refresh across Anthropic, Gemini, OpenAI / OpenAI-compatible clients, and `fetchModels`.
- **Refined Human-in-the-Loop Policy & `ToolRiskLevel.delete` (`local_tools.dart`, `coding_tools.dart`, `tool_permission_policy.dart`)**:
  - Added `ToolRiskLevel.delete` and updated `FsDeleteTool` (`fs_delete`) along with `*delete*` / `*remove*` / `*unlink*` risk inference while keeping `fs_write_file`, `fs_replace_text`, `fs_patch_file`, `fs_create_dir`, and `fs_move` as `ToolRiskLevel.write`.
  - Added pure-Dart `PermissionMode` (`ask`, `acceptEdits`, `fullAuto`, `custom`) and `ToolPermissionPolicy` (`shouldAutoApprove`, `areTargetPathsWithinRoots`, YAML/JSON serialization with backward compatibility for legacy `permissions.yaml`).
- **Unit Tests**: Added `test/tool_permission_policy_test.dart` and expanded `test/auth_test.dart`.

## 1.5.27

- **Length Truncation & Reasoning Exhaustion Handling (`llm_response.dart`, `llm_service.dart`, `agents_engine.dart`)**:
  - Added normalized `finishReason` (`String?`) and `hadReasoning` (`bool`) metadata fields to `LLMResponse`, populated across OpenAI/OpenAI-compatible, Anthropic, Gemini, and Ollama adapters.
  - Prevented redundant non-streaming fallback calls in `LLMService._streamOpenAIWithClient` when a stream completes cleanly with `finish_reason: "length"` or `"max_tokens"` after emitting reasoning-only deltas, returning usage, `finishReason`, and `hadReasoning` immediately.
  - Updated `McpAgentEngine` to detect truncated empty reasoning turns (`finishReason` `'length'` / `'max_tokens'`), emit an actionable `AgentLogEvent` warning, perform one automatic transient nudge retry per step, and surface a clear truncation warning if the retry is also truncated.
- **OpenAI-Compatible `enable_thinking: false` Control (`llm_service.dart`)**:
  - Injected `chat_template_kwargs: {'enable_thinking': false}` on `LlmProvider.openaiCompatible` requests when `reasoningEffort` is set to `'none'` (partitioned cleanly in client cache keys).
- **Unit Tests**: Expanded `test/stream_resilience_test.dart` and `test/reasoning_effort_test.dart`.

## 1.5.26

- **Anthropic `tool_use` / `tool_result` Turn Sanitization (`llm_service.dart`)**:
  - Tracked `tool_use` IDs strictly from the immediately preceding `assistant` turn in `_buildAnthropicMessages` and converted any orphan `ChatRole.tool` messages to `[Tool result (<name>): ...]` text blocks instead of emitting unmatched `tool_result` blocks that trigger HTTP 400.
  - Added post-pass sanitization to ensure the conversation always begins with a `user` turn, strip/convert any invalid or duplicate `ToolResultInputBlock`, and inject synthetic interrupted `tool_result` blocks when an `assistant` `tool_use` turn lacks a following `tool_result`.
- **Bracketed `[tool call] <name>({...})` Recognition & Imitation Drift Prevention (`llm_service.dart`, `context_compressor.dart`, `retrieve_memory_tool.dart`)**:
  - Added balanced-brace parser in `LLMService.extractTextualToolCalls` for `[tool call] <name>({...})` textual tool calls (handling multiline nested JSON and escaped quotes while validating against registered `tools`).
  - Extended `_hasCompletedToolCallDelimiter` in `_streamOpenAIWithClient` to terminate streaming immediately once a closing `})` completes a `[tool call]` invocation.
  - Updated `ContextCompressor` and `RetrieveMemoryTool` transcript formatting to use neutral prose (`Executed tool <name>`, `Tool output: ...`) so models do not imitate bracketed tool-call syntax after context compression.
- **Unit Tests**: Expanded `test/anthropic_provider_test.dart`, `test/llama_cpp_tool_calling_test.dart`, and `test/context_compressor_test.dart`.

## 1.5.25

- **WASM Compatibility & `pub.dev` Discoverability Metadata (`execution_limits.dart`, `local_mcp_client.dart`, `pubspec.yaml`)**:
  - Removed `universal_io` dependency and isolated native `File` / `Directory` session rotation helpers behind conditional `dart.library.io` imports (`execution_limits_io_stub.dart` / `execution_limits_io.dart`) and direct `dart:io` inside `local_mcp_client.dart` (already conditionally exported) for full WebAssembly (`wasm-ready`) compatibility.
  - Added `issue_tracker`, `topics`, and native `screenshots` metadata in `pubspec.yaml`.

## 1.5.24

- **Non-Blocking Isolate-Backed `FsGrepTool` & `FsFindTool` (`coding_tools.dart`, `coding_tools_stub.dart`)**:
  - Executes workspace traversal, byte reading, UTF-8/Latin-1 decoding, and regex matching in `Isolate.run(...)` via top-level helpers (`_runFsFindInIsolate`, `_runFsGrepInIsolate`) so heavy disk I/O never blocks the Flutter UI isolate.
  - Replaced `dir.list(recursive: true)` with an explicit `List<Directory>` stack using `listSync(recursive: false, followLinks: false)` that prunes ignored directories **before** descending while still allowing searches inside ignored folders when explicitly targeted via `directory:` (e.g. `directory: '.thiescoder'`).
  - Expanded `defaultIgnoreDirs` (`kDefaultCodingIgnoreDirs`, shared across `FsFindTool`, `FsGrepTool`, and `CodingTools`) with `.thiescoder`, `.tealkit`, `.tealkitcoder`, `.svn`, `.hg`, `.vs`, `.settings`, `.pdm`, `.trash`, `.angular`, `.next`, `.nuxt`, `dist`, `out`, `__pycache__`, `.venv`, `venv`, `packages`, `.gradle`, `target`, `pods`, `deriveddata`, `vendor`, etc.; added optional `ignoreDirs` and `extraIgnoreDirs` parameters on `FsFindTool`, `FsGrepTool`, and `CodingTools.createAll`; synced `coding_tools_stub.dart` for Web/WASM compatibility.
  - Expanded `FsGrepTool.defaultBinaryExtensions` (`.docx`, `.xlsx`, `.pptx`, `.lib`, `.pdb`, `.hex`, `.elf`, `.vsix`, `.msix`, `.apk`, `.aab`, `.ipa`, `.dmg`, `.msi`, `.deb`, `.nupkg`, `.duckdb`, etc.) and added pre-read `maxFileSizeBytes` (`2 MB`), per-line `maxLineLength` (`500` chars), `maxOutputChars` (`48 KB`), and safety time budgets (`15 s` / `10 s`).
- **Anthropic, OpenAI & Gemini Provider Fixes (`llm_service.dart`, `llm_response.dart`, `models.dart`, `agents_engine.dart`)**:
  - **Anthropic**: legacy `2023-06-01` API version header, `/v1` base URL normalization, `'anthropic-dangerous-direct-browser-access': 'true'` Web CORS header, upfront sampling omission (`temperature`/`top_p`/`top_k`) for Claude 4.7+/5.x+ models plus 1-shot HTTP 400 retry fallback for unversioned aliases.
  - **OpenAI**: reasoning model detection (`o1`, `o3`, `o4`, `gpt-5`), `max_completion_tokens` usage, sampling omission on reasoning models (except `gpt-5*` with `reasoningEffort: 'none'`), and `/v1` base URL normalization.
  - **Gemini (`googleai_dart ^14.0.0`)**: header auth (`x-goog-api-key`), `/v1` vs `/v1beta` resolution, `models/` prefix stripping, Gemini 2.5 `thinkingBudget` vs Gemini 3+ `thinkingLevel`, zero-parameter tool schema omission, tool response role `'user'`, `usageMetadata` mapping, `FunctionCallPart.thoughtSignature` capture & echo (with `'skip_thought_signature_validator'` fallback), and bounded 3-attempt retry on transient HTTP `503`/`429`.
- **Multimodal `ChatMessage.parts` Forwarding & Magic-Byte MIME Sniffing (`llm_service.dart`, `models.dart`)**:
  - Added `resolvedBytes` getters on `ImagePart` and `AudioPart`.
  - Updated Anthropic (`_buildAnthropicMessages` shared by `_generateAnthropic` and `_streamAnthropic`), Gemini (`_buildGeminiRequest`), and OpenAI (`_buildOpenAiChatMessages`) to forward `ImagePart`, `DocumentPart`, and `AudioPart` from `msg.parts` with magic-byte MIME detection and deduplication against `msg.attachments`, while preserving `msg.content` when `msg.parts` has no `TextPart`.
- **Upgrade `openai_dart` to `^14.0.0` (`llm_service.dart`)**:
  - Upgraded `openai_dart` (`^13.0.0` → `^14.0.0`) after reviewing `MIGRATION.md`, and updated `_streamOpenAIWithClient` to check `choice.finishReasonValue` alongside `choice.finishReason` for non-standard OpenAI-compatible finish tokens.
- **Unit Tests**: Added `test/anthropic_provider_test.dart`, `test/openai_gemini_provider_test.dart`, and `test/coding_tools_fs_test.dart`.

## 1.5.23

- **Early Stream Stop on Complete Textual Tool Call (`_streamOpenAIWithClient`)**:
  - Checks mid-stream inside `_streamOpenAIWithClient` whenever `toolCallAccumulators.isEmpty && tools.isNotEmpty` and the latest delta closes a textual tool-call block (` ``` `, `</tool_call>`, `</tools>`, `<tool_call|>`, or `<|tool_call|>`).
  - As soon as `extractTextualToolCalls` validates at least one registered tool call, immediately sets `sawFinishReason = true` and breaks out of the SSE stream (cancelling the upstream `llama.cpp` HTTP stream instead of waiting minutes for post-call rambling or EOS).
  - Added early stream stop regression tests in `test/llama_cpp_tool_calling_test.dart`.

## 1.5.22

- **Local `llama.cpp` Tool Calling Fixes (Qwen3-Coder, Qwen2.5-Coder, Gemma4 & OmniCoder) & Dependency Upgrades**:
  - **Streaming `delta.toolCalls` accumulation (`llm_service.dart`)**: Only updates `acc['id']` / `acc['name']` when incoming chunks are non-empty, preventing trailing argument chunks with `"id": ""` / `"name": ""` from wiping the tool call name and causing `"The model returned an empty response."`.
  - **Null/empty `type` normalization & buffered SSE transformer**: `_sanitizeChoices` now normalizes missing, `null`, or empty `tool_calls[].type` values to `'function'`, `_generateOpenAIWithClient` accepts empty or `'function'` types, and `_OpenAiCompatiblePatchClient.send()` buffers incomplete SSE lines across raw byte chunks (and flushes on `handleDone`).
  - **Double-encoded arguments & strict textual fallback (`LLMService.extractTextualToolCalls`)**: Added `_decodeToolArguments` (handles stringified JSON inside JSON strings) and `extractTextualToolCalls(text, tools)` supporting Qwen2.5 fenced JSON, `<tool_call>`/`<tools>` JSON & OmniCoder XML (`<function=NAME><parameter=KEY>VALUE</parameter></function>`), Gemma4 `<|tool_call>call:NAME{...}<tool_call|>`, and bare JSON objects—strictly validated against registered `tools` names and stripped from `cleanedText`.
  - Upgraded `http` (`^1.7.0`), `uuid` (`^4.7.0`), and dev dependency `test` (`^1.34.0`).
  - Added unit tests in `test/llama_cpp_tool_calling_test.dart`.

## 1.5.21

- **Bounded `RetrieveMemoryTool`, `ContextCompressor` Single-Turn Fix & `EpisodicMemoryStore` Retention Cap**:
  - **Strict `RetrieveMemoryTool` output limits (`retrieve_memory_tool.dart`)**: Added configurable bounds (`maxTotalChars: 14000`, `maxToolResultChars: 1500`, `maxMessageContentChars: 2000`, `defaultLimit: 2`, `maxLimit: 5`) and recursive `=== ARCHIVE [` detection so recalling archived turns cannot exponentially inflate context into HTTP 413 payloads.
  - **Recursive archive stripping & single-turn split fix (`context_compressor.dart`, `agents_engine.dart`)**:
    - Sanitizes prior `retrieve_memory` outputs with `[Previous retrieve_memory output omitted to prevent recursion]` before archiving or summarizing.
    - Fixed single-turn `splitIndex` backward scan so it stops at the nearest valid `assistant(toolCall)` batch boundary rather than collapsing back to `userIdx + 1` on consecutive tool calls.
    - Truncates oversized `ChatRole.tool` results (preserving head + tail) when `recentMessages` or non-splittable tool turns still exceed `tokenThreshold`.
    - Guarded `AgentContextCompressedEvent` emission in `McpAgentEngine` so events are emitted only when compression reduced tokens (`compressedTurnCount > 0 && compressedTokens < originalTokens`).
  - **Episodic Memory retention limit (`EpisodicMemoryStore`)**: Added configurable `maxArchives` (default `10`) and optional `onEntryEvicted` callback to automatically prune oldest archive entries on `addEntry` and `loadEntries`.
  - Added regression tests in `test/context_compressor_test.dart`.

## 1.5.20

- **Pure-Dart `fs_grep` Tool, Configurable `TerminalExecTool` Shell, Stream Stall Timeout & Strict Jinja Sanitizer**:
  - Added pure-Dart `FsGrepTool` (`fs_grep`, registered in `CodingTools.createAll`) supporting literal substring/regex search, `filePattern` globs, `caseSensitive`, `contextLines` (0–5), `maxResults`, binary detection, and build/VCS directory exclusions.
  - Made `TerminalExecTool` and `CodingTools.createAll({workingDirectory, shell})` configurable with platform defaults (`powershell` on Windows, `zsh` on macOS, `bash` on Linux), presets (`powershell`, `pwsh`, `cmd`, `git-bash`, `bash`, `zsh`, `sh`), custom executable paths, and updated descriptions/environment notices referencing `fs_grep`.
  - Added `McpAgentEngine.streamInterChunkTimeout` (`defaultStreamInterChunkTimeout = Duration(seconds: 45)`) to separate first-token timeout from mid-stream inter-chunk stall timeout while ignoring empty keep-alive chunks.
  - Upgraded `_OpenAiCompatiblePatchClient` / `LLMService.sanitizeOpenAiCompatibleMessages` to enforce strict `user ↔ assistant` role alternation (`llama.cpp` / Mistral / Qwen Jinja compliance) by merging consecutive `user` or plain `assistant` messages and converting orphan `tool` results into `user` notices.
  - Upgraded `googleai_dart` dependency constraint to `^14.0.0`.
  - Added unit tests in `test/coding_tools_test.dart`, `test/stream_resilience_test.dart`, and `test/llm_system_messages_test.dart`.

## 1.5.19

- **Configurable Reasoning Effort (`LlmConfig.reasoningEffort`) Across Providers**:
  - Added `LlmConfig.reasoningEffort` (nullable `String?`, supporting both `reasoningEffort` and `reasoning_effort` JSON keys plus `copyWith(..., clearReasoningEffort: true)`) and `LlmConfig.standardReasoningEfforts` (`none`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max`), while preserving `LlmConfig.thinking` (`bool`).
  - Wired `reasoningEffort` and `thinking` into all provider adapters in `LLMService`:
    - **OpenAI / OpenAI-Compatible / Mistral**: maps standard values to `openai.ReasoningEffort` and injects custom model-specific `reasoning_effort` strings directly via `_OpenAiCompatiblePatchClient`.
    - **Anthropic Claude**: maps to `outputConfig: OutputConfig(effort: EffortLevel.*)` alongside `ThinkingConfig.adaptive()` / `ThinkingConfig.disabled()`.
    - **Google Gemini**: maps to `ThinkingConfig(thinkingLevel: ...)` (and `thinkingBudget: 0` for `'none'`).
    - **Ollama**: maps to `think: ThinkValue.level(...)` / `ThinkValue.enabled(...)` / `ThinkValue.string(...)` for custom model-defined levels.
  - Added unit tests in `test/reasoning_effort_test.dart`.

## 1.5.18

- **Web CORS `X-Request-ID` Header Stripping & Pluggable HTTP Client Hook (`LLMService`)**:
  - Stripped `x-request-id` (case-insensitively) in `_OpenAiCompatiblePatchClient.send()` on all outgoing OpenAI / OpenAI-compatible / Mistral requests to prevent Flutter Web CORS preflight blocks on strict gateways that do not list `x-request-id` in `Access-Control-Allow-Headers`.
  - Added `static http.Client Function()? httpClientFactory;` on `LLMService` so Flutter Web apps can plug in a custom same-origin proxy transport.
  - Added unit tests in `test/cors_header_stripping_test.dart`.

## 1.5.17

- **Resilient HTTP / Stream Inactivity Retry, Truncated Stream Guard & Heartbeats (`McpAgentEngine`, `LLMService`)**:
  - Lowered default `LlmConfig.timeoutSeconds` from `600` (10 min) to `180` (3 min), remaining configurable via `timeoutSeconds`.
  - Bounded non-streaming HTTP body reads (`streamed.stream.toBytes().timeout(timeout)`) and clamped `connectTimeout` to `min(config.timeout, 60s)` in OpenAI / OpenAI-compatible / Mistral adapters.
  - Added automatic retry with exponential backoff (`McpAgentEngine.maxLlmRetries = 2`, `llmRetryBaseDelay = Duration(seconds: 2)`) for transient LLM transport failures, HTTP 502/503/504/429 errors, inactivity timeouts, and prematurely truncated streams, clearing `LLMService.clearCache()` (and closing cached HTTP clients) before each retry and emitting `AgentLogEvent('LLM request stalled/failed — retrying (attempt X/Y)...')`.
  - Added `IncompleteStreamException` and tracked `finishReason` / `isDone` completion markers in `LLMService._streamOpenAIWithClient` and `McpAgentEngine` so mid-stream SSE drops no longer silently terminate the loop with a truncated 1–3 word fragment.
  - Added optional `LLMStreamChunk.statusMessage` and throttled heartbeat emissions (`'Model reasoning...'` / `'Preparing tool call...'` every 5s) forwarded as `AgentLogEvent` during reasoning and tool-call argument buffering.
  - Added unit tests in `test/stream_resilience_test.dart`.

## 1.5.16

- **Image Generator Configuration (`ImageGenConfig`) & Dependency Alignment**:
  - Added `ImageGenConfig` with presets (`Auto`, DeepInfra `black-forest-labs/FLUX-1-schnell`, Google Gemini `gemini-2.5-flash-image` / Nano Banana, OpenAI `gpt-image-1`, and Custom Model/Endpoint with optional dedicated API key).
  - Fixed `McpCallToolTool` forwarding active `LlmConfig` to `GenerateImageTool` in progressive discovery mode.
  - Bumped dev dependency floors: `test: ^1.33.0`, `lints: ^6.1.0`.

## 1.5.15

- **Built-In AI Image Generation Tool (`GenerateImageTool`)**:
  - Added `GenerateImageTool` (`generate_image`), a Dart-native `McpLocalTool` that generates images from text prompts and returns them as `MCPToolResult.image` for inline rendering in chat UIs.
  - Supports **OpenAI / OpenAI-compatible** (`openai_dart` `images.generate`, default `gpt-image-1` with `dall-e-*` fallback), **Google Gemini** (`googleai_dart` `generateContent` with `ResponseModality.image`, default `gemini-2.5-flash-image`), and pluggable **Embedded / Custom** handlers via `customHandler` or static `GenerateImageTool.embeddedImageHandler` (e.g. `llamadart` Stable Diffusion).
  - Updated `McpAgentEngine` to automatically pass the active `agent.llmConfig` as a fallback to `GenerateImageTool` instances when no explicit config or provider callback is supplied.
  - Added unit tests in `test/generate_image_tool_test.dart`.

## 1.5.14

- **Fix Infinite Context Compression Thrashing Loop (`ContextCompressor`)**:
  - Fixed the split condition when `messages[0..lastUserIdx-1]` contains only prior `ChatRole.system` summary message(s) so `compress()` falls through to in-flight single-turn tool compression instead of repeatedly re-summarizing `messages[0]` alone.
  - Added no-op and anti-inflation guards: skips LLM summarization when fewer than 2 non-system messages exist in `oldMessages`, and aborts replacing `messages` (without polluting `EpisodicMemoryStore`) if `compressedTokens >= originalTokens`.
  - Added unit test verifying single-turn tool compression after an initial summary does not thrash or inflate context.
- **Dependency Upgrades**:
  - Upgraded `openai_dart` to `^13.0.0` and `anthropic_sdk_dart` to `^11.0.0`.

## 1.5.13

- **Single System Message Normalization for OpenAI-Compatible & Ollama Adapters (`LLMService`)**:
  - Merged `systemPrompt` and any leading `ChatRole.system` messages (such as `[Prior Conversation Summary]` created by `ContextCompressor`) into a single `ChatMessage.system` message at index 0.
  - Converted any mid-conversation system messages to user context notices (`[System Notice]: ...`), guaranteeing `openAiMsgs` and `ollamaMsgs` never contain a `system` role at index > 0.
  - Fixes HTTP 500 crashes on local engines (llama.cpp server, vLLM, HuggingFace) with Jinja templates that enforce `{% if not loop.first %}System message must be at the beginning{% endif %}` (e.g. Qwen 2.5 / Qwen 3.8 / Llama 3).
  - Also propagated `effectiveSystemPrompt` (incorporating conversation summary system messages) into Anthropic `system` and Gemini `systemInstruction`.

## 1.5.12

- **Dynamic Streaming & Fallback Timeouts (`LLMService` & `McpAgentEngine`)**:
  - Replaced hardcoded timeouts (`40s` SSE chunk timeout and `45s` non-streaming fallback) in `LLMService._streamOpenAIWithClient` with dynamic `config.timeout`.
  - Replaced hardcoded `75s` streaming timeout in `McpAgentEngine` with dynamic `agent.llmConfig.timeout`.
  - Replaced hardcoded `45s` summarization timeout in `ContextCompressor` with `llmConfig.timeout`.
  - Prevents premature aborts during long prompt prefill on local llama.cpp / vLLM / SLM engines and when operating with large context windows.

## 1.5.11

- **Multi-Turn Tool Call & Response Alignment Across Providers**:
  - Enforced strict tool call ID preservation and matching for OpenAI-compatible providers (`assistant.tool_calls[i].id == tool.tool_call_id`).
  - Added fallback matching for Anthropic (`toolUseId` aligned with `toolUse.id`), Gemini (model function call name alignment in multi-turn history), and Ollama (synthetic assistant `tool_calls` when history contains tool responses).
- **Context Window Auto-Compression (`ContextCompressor`)**:
  - Fixed threshold condition to accurately trigger compression when message length exceeds `preserveRecentCount`.

## 1.5.10

- **OpenAI Compatible Content Sanitization for Python/vLLM/DeepInfra Chat Templates**:
  - Ensured `openai.ChatMessage.assistant` serializes `content: ''` (empty string) rather than `null` when emitting messages with `tool_calls` or synthetic function calls, preventing `BadRequestException: can only concatenate str (not "NoneType") to str` in Jinja chat templates.
  - Sanitized tool message content with fallback for empty results.
- **Context Window Auto-Compression Guardrails (`ContextCompressor`)**:
  - Increased minimum threshold check (`preserveRecentCount + 4`) and require at least 4 older turns before triggering in-flight compression, avoiding repeated 1-turn archiving loops.

## 1.5.9

- **Cached MCP Tools Exposure & Auto-Connection in `MultiMCPManager`**:
  - `MultiMCPManager.availableTools`: Exposes registered client tools when available (including cached tools), avoiding dropping tools prior to initial handshake.
  - `MultiMCPManager.callTool`: Automatically connects lazy-initialized clients on demand when calling an MCP tool that is registered with cached tools.
- **Progressive Tool Discovery Server Matching (`McpListToolsTool`)**:
  - `McpListToolsTool.execute`: Searches both client `name` and friendly display `label` when filtering tools by server name.

## 1.5.8

- **Configurable HTTP Request Timeout (10 Minutes Default)**:
  - Added `timeoutSeconds` (default: 600 seconds / 10 minutes) and `Duration get timeout` to `LlmConfig`.
  - Injected `config.timeout` into `OpenAIConfig`, `OllamaConfig`, `AnthropicConfig`, and `GoogleAIConfig`.
  - Added `.timeout(timeout)` in `_OpenAiCompatiblePatchClient` to prevent 2-minute timeouts when interacting with local models (Hypura, vLLM, LM Studio) during non-streaming tool execution turns.
- **AI SDK Major Upgrades**:
  - Upgraded `openai_dart` to `^12.0.0` (aligned with sealed `ChatMessage` / `AssistantMessage` model hierarchy).
  - Upgraded `ollama_dart` to `^5.0.0` (Ollama 0.40.14 alignment with multimodal embedding types and speech/audio).
  - Upgraded `anthropic_sdk_dart` to `^10.0.0` (file document source and cancellation support).
  - Upgraded `googleai_dart` to `^13.1.0`.

## 1.5.7

- **Synchronized Suite Upgrades**:
  - Aligned package version with Flutter MCP Suite ecosystem (`1.5.7`).

## 1.5.6

- **Asynchronous & Resilient Filesystem Scanning (`FsFindTool`, `FsListDirTool`)**:
  - Migrated from blocking synchronous directory traversal (`dir.listSync`) to non-blocking async streams (`dir.list`) with error handling.
  - Gracefully ignores inaccessible or permission-restricted subdirectories (e.g., Windows system folders) without throwing unhandled `PathAccessException`.
  - Eliminates main-isolate thread freezes during deep filesystem searches.
- **Dynamic Working Directory Reconfiguration (`BaseCodingTool`)**:
  - Made `workingDirectory` reconfigurable on active tool instances to allow instantaneous workspace root switching without reconstructing tools.

## 1.5.5

- **Dependency Upgrades**:
  - Upgraded `anthropic_sdk_dart` to `^9.0.1`.
- **WASM & Web Platform Compatibility**:
  - Migrated `execution_limits.dart` (`SessionRotator`) from direct `dart:io` import to `universal_io`, restoring full WASM and Web runtime compatibility across the package suite.

## 1.5.3

* **Suite Alignment & Tool Risk Category Harmonization**:
  * Fully aligned with Flutter MCP Suite v1.5.3 human-in-the-loop tool permissions.
  * Ensured `ToolRiskLevel` (`read`, `write`, `execute`, `network`) metadata propagates across `McpLocalTool`, `CodingTools`, `ProgressiveTools`, and agent workflows.

## 1.5.1

- **Tool Parameter Schema Sanitization (`LLMService.sanitizeSchemaForLlm`)**:
  - Recursively resolves and inlines `$ref` pointers from `$defs` / `definitions`.
  - Strips unsupported JSON schema properties (`$schema`, `default` on Gemini) to eliminate HTTP 400 schema validation errors on strict LLM providers such as Gemini 3.7 Flash and strict OpenAI-compatible endpoints.

## 1.5.0

- **Multi-LLM Profiles & Configuration Schema (`LlmConfig`)**:
  - Added profile identification attributes: `id`, `name`, `displayName`, and `profileId`.
  - Added `clone({String? newId, String? newName})` for profile duplication and migration.
  - Added execution and turn limits: `maxToolCalls`, `maxTurns`, and `turnLimit`.
  - Changed default `maxToolIterations` / `maxToolCalls` from 400 to **30** for safe guardrails against runaway tool loops.
  - Added resilient JSON parsing supporting snake_case (`max_tool_calls`, `max_turns`, `turn_limit`, `api_key`, `base_url`).
- **Infinite Tool Loop Protection (`ToolLoopGuard`, `LoopEvaluation`, `LoopAction`)**:
  - Canonicalized argument hashing to detect repetitive tool calls.
  - Injects loop warnings upon 3 consecutive identical calls or alternating patterns (A-B-A-B-A-B).
  - Automatically blocks tool execution at 4+ identical calls, preventing runaway token consumption.
- **Execution Limits & Session Auto-Rotation (`McpExecutionLimits`, `SessionRotator`)**:
  - Added `McpExecutionLimits` for turn thresholds (`maxTurns`, `turnLimit`, `maxToolCalls`).
  - Added `SessionRotator` for automatic rotation of session log files when turn thresholds or file size limits are exceeded.
- **Bulk Serialization for `EpisodicMemoryStore`**:
  - Added `loadEntries(List<EpisodicMemoryEntry> entries, {bool replace = false})` and `loadFromJsonList(List<dynamic> jsonList)`.
  - Added bulk `toJson()` and `toJsonList()` for persisting conversation archives.
  - Added `EpisodicMemoryStore.fromJson(Map<String, dynamic> json)` factory constructor.
- **Dynamic Model Override in Sub-Agent Delegation (`DelegateTaskTool`)**:
  - Added optional `model` / `modelOverride` support to automatically apply model overrides to child agent's `llmConfig`.
- **Shared Workflow Blackboard Memory (`WorkflowMemoryStore`, `StoreMemoryTool`, `RecallMemoryTool`)**:
  - In-memory key-value scratchpad for passing structured state across multi-agent workflows and sub-agents.
  - Automatically injected tools (`store_memory`, `recall_memory`) when `workflowMemoryStore` is provided to `Agent` or `McpAgentEngine`.

## 1.4.0

- **Suite-Wide Architecture Synchronization**:
  - Aligned package versioning with companion engine extraction (`flutter_ui_mcp_embedded`).
  - Strengthened pluggable `LLMService.embeddedHandler` and `LLMService.embeddedStreamHandler` interface stability.
- **Shared Workflow Blackboard / Scratchpad Memory (`WorkflowMemoryStore`, `StoreMemoryTool`, `RecallMemoryTool`)**:
  - In-memory key-value scratchpad store for passing structured state across multi-agent workflows and sub-agents.
  - Automatically injected tools (`store_memory`, `recall_memory`) when a `workflowMemoryStore` is provided to `Agent` or `McpAgentEngine`.
  - Sub-agent clones and targets inherit the parent's workflow memory store automatically.
  - Emits `AgentWorkflowMemoryEvent` on storage and retrieval operations.
- **Dynamic Model Override in Sub-Agent Delegation (`DelegateTaskTool`)**:
  - Added optional `model` / `modelOverride` parameter to `delegate_task` tool schema.
  - Automatically applies model override to child agent's `llmConfig` (`copyWith(model: model)`) for specialized sub-tasks without requiring pre-registered agent configurations.
- **Bulk Serialization for `EpisodicMemoryStore`**:
  - Added `loadEntries(List<EpisodicMemoryEntry> entries, {bool replace = false})` and `loadFromJsonList(List<dynamic> jsonList)`.
  - Added bulk `toJson()` and `toJsonList()` for persisting conversation archives to DuckDB or disk.
  - Added `EpisodicMemoryStore.fromJson(Map<String, dynamic> json)` factory constructor.

## 1.3.0

- **Typed Multimodal Parts (`ChatContentPart`)**:
  - Introduced `ChatContentPart` hierarchy (`TextPart`, `ImagePart`, `DocumentPart`, `AudioPart`) for rich multimodal message representations.
  - Native base64/URL/bytes image payload forwarding across OpenAI (`ContentPart.imageUrl`), Anthropic Claude (`InputContentBlock.image`), Google Gemini (`Part.inlineData`), and Ollama (`images`).
  - Added ergonomic factories: `ChatMessage.user()`, `ChatMessage.assistant()`, and `ChatMessage.system()`.
- **Episodic Memory Store & Recall (`EpisodicMemoryStore`, `RetrieveMemoryTool`)**:
  - Prevents permanent information loss during context window auto-compression by stashing raw turn history in an indexed episodic archive before summarization.
  - Injects `retrieve_memory` tool so the model can inspect exact past code snippets, hashes, and tool outputs on demand.
  - Emits `AgentMemoryRetrievedEvent` when the model recalls archived turns.
- **Sub-Agent Delegation (`DelegateTaskTool`)**:
  - Native task delegation enabling primary agents to delegate focused sub-tasks to specialized sub-agents or clean agent clones (`assignee: 'clone'`).
  - Multi-level recursion guards (`isSubAgent`, `delegationDepth`) preventing infinite delegation loops.
  - Real-time delegation event lifecycle: `AgentSubAgentStartedEvent`, `AgentSubAgentProgressEvent`, and `AgentSubAgentCompletedEvent`.
- **Dynamic Runtime Skill Activation (`SkillDefinition`, `ActivateSkillsTool`, `DeactivateSkillsTool`)**:
  - Allows grouping system prompts and tools into modular `SkillDefinition` units.
  - Non-active skills only publish concise one-line descriptions in the system prompt, keeping token footprints minimal.
  - Injects `activate_skills` and `deactivate_skills` tools for the model to toggle toolsets on-the-fly. Emits `AgentSkillsChangedEvent`.
- **Agent Evaluation Harness (`EvalTask`, `EvalGrader`, `EvalRunner`, `TrajectoryRecorder`)**:
  - Added end-to-end evaluation framework for agent accuracy, regression testing, and model benchmarking.
  - Included standard evaluators: `ExactMatchGrader`, `RegexGrader`, and `ToolCallGrader`.
  - Added `TrajectoryRecorder` to serialize full multi-turn conversation trajectories to and from JSON.

## 1.2.0

- **Agent Lifecycle Hooks (`AgentHook`)**:
  - Added lifecycle interceptors: `beforeToolCall`, `afterToolCall`, `beforeModelCall`, and `afterModelCall`.
  - Added `ToolCallDecision` (`proceed`, `deny`, `modify`) for security guardrails, parameter sanitization, and enterprise compliance.
- **Structured Agent Planning (`PlanState`, `PlanStep`, `WriteTodosTool`)**:
  - Native multi-step agent planning and tracking.
  - `AgentPlanEvent` stream emitted through `McpAgentEngine.agentEvents` for reactive UI progress visualization.
  - Optional `enablePlanning` flag on `Agent` automatically injecting the `write_todos` planning tool.
- **Enhanced `MCPToolResult`**:
  - Added `requestStop` flag to gracefully terminate execution loops upon task completion.
  - Added `metadata` map for rich telemetry, timestamps, and custom tool payloads.
  - Added ergonomic factories: `MCPToolResult.text`, `MCPToolResult.error`, `MCPToolResult.stop`, and `MCPToolResult.image`.
- **Context Window Auto-Compression (`ContextCompressor`)**:
  - Pure Dart token estimation and auto-compression utility designed for SLMs and long-running sessions.
  - Automatically summarizes earlier conversation turns via the LLM when approaching context limits while preserving recent turns and system instructions.
  - Emits `AgentContextCompressedEvent` with token reduction metrics (`originalTokens`, `compressedTokens`, `compressedTurnCount`).
  - Pluggable via `McpAgentEngine(contextCompressor: ...)` or `Agent(contextCompressor: ...)`.
- **Progressive MCP Tool Discovery**:
  - Added `McpListToolsTool` and `McpCallToolTool` to support workspaces with hundreds of MCP tools without blowing LLM context windows.

## 1.1.6

- **OpenAI-Compatible & Mistral HTTP Response Patching**:
  - Introduced `_OpenAiCompatiblePatchClient` to patch HTTP responses and SSE streams (`text/event-stream`) for OpenAI-compatible endpoints (such as OpenRouter, vLLM, local LLMs) and Mistral.
  - Sanitizes `usage.prompt_tokens_details` and `usage.completion_tokens_details` by stripping `null` and non-integer values, preventing `FormatException` / `ParseException` in `openai_dart`'s `requireJsonInt` (such as on `cache_write_tokens`).
  - Automatically injects missing `type: "function"` into tool calls.
  - Coerces empty list `content: []` to `null` in streaming delta and completion messages.

## 1.1.5

- **Robust Multi-Encoding File Support (`fs_read_file`, `fs_replace_text`)**:
  - Implemented automatic encoding fallback (UTF-8 -> Latin-1 / ISO-8859-1 / Windows-1252 -> UTF-8 with `allowMalformed: true`) in `BaseCodingTool`, `FsReadFileTool`, and `FsReplaceTextTool`.
  - Fixes crash (`FileSystemException: Failed to decode data using encoding 'utf-8'`) when reading or editing legacy embedded C/C++ source code, header files, or non-UTF-8 workspace documents.

## 1.1.4

- **Web & WASM Platform Abstraction for Coding Tools**:
  - Added conditional export for coding tools with `coding_tools_stub.dart`, allowing `dart_mcp_core` to compile seamlessly in Web and WASM environments where `dart:io` is unavailable.
- **Multimodal Image & Attachment Support**:
  - Added multimodal image attachment handling across LLM providers:
    - OpenAI: `ContentPart.imageUrl` with base64 data URI format.
    - Anthropic: `InputContentBlock.image` base64 blocks with media type detection (`image/png`, `image/webp`, `image/gif`, `image/jpeg`).
    - Google Gemini: `Part.bytes` for image attachments.
- **Model Reasoning & Commentary Preservation**:
  - In `McpAgentEngine`, preserved model reasoning and commentary text in conversation history alongside tool calls to prevent repeating thought loops on reasoning models (e.g., DeepSeek).
- **Tool Iteration Limit Increase**:
  - Increased default `maxToolIterations` from 100 to 400 in `McpAgentEngine` and `LlmConfig`.
- **Dependency Upgrades**:
  - Upgraded `openai_dart` to `^11.0.1`.

## 1.1.3

- **Upgraded AI SDK Dependencies**:
  - Upgraded `googleai_dart` to `^13.0.0` (Dart SDK `>=3.12.0`).
  - Upgraded `openai_dart` to `^10.0.0` (GPT Image 2.5 support, extensible `ImageSize` value class).
  - Upgraded `anthropic_sdk_dart` to `^9.0.0` (Dart SDK `>=3.12.0`).
  - Upgraded `ollama_dart` to `^4.0.0` (extended thinking union support).

## 1.1.2

- **Conversation Session Resumption & Trajectory Preservation**:
  - Added `initialMessages` property to `Agent` definition and JSON serialization (`toJson` / `fromJson`), allowing multi-turn REPL and CLI agents to save, restore, and continue session transcripts seamlessly.
  - Enhanced `AgentFinalResultEvent` to carry the full `List<ChatMessage> messages` trajectory generated across all tool calls and responses during execution.
- **Configurable Tool Iteration Limit (`maxToolIterations`)**:
  - Added configurable `maxToolIterations` (default: 100, up from 10) to `LlmConfig`, `Agent`, and `McpAgentEngine`.
  - Added graceful final response synthesis when the tool iteration limit is reached instead of halting execution abruptly.
  - Added automatic recovery prompting if an LLM finishes tool calling with an empty text response.
- **Token Usage Reporting & Metric Events**:
  - Added `AgentUsageEvent` stream event to `McpAgentEngine` providing `promptTokens`, `completionTokens`, and `totalTokens` emitted after each LLM call.
  - Added `LLMUsage` model attached to `LLMResponse` capturing usage returned by LLM providers or calculated via fallback token estimation.
- **Enhanced Coding Tools**:
  - Included full 10-tool autonomous engineering tool suite in `CodingTools.createAll()`: `fs_find`, `fs_list_dir`, `fs_read_file`, `fs_write_file`, `fs_replace_text`, `fs_create_dir`, `fs_move`, `fs_delete`, `terminal_exec`, and `fetch_web`.
  - Improved `FsReadFileTool` with intelligent pagination and safe 800-line chunk truncation, providing clear range hints for large files.
- **Bug Fixes**:
  - Cleaned up nullable type assertions in OpenAI provider usage mapping.

## 1.1.0

- **New Native Coding Tools & Engine Helpers**:
  - Added `FsFindTool` (`fs_find`) for discovering files and directories across workspaces with `.gitignore` awareness.
  - Added `FsReadFileTool` (`fs_read_file`) for line-numbered and paginated file inspection.
  - Added `FsWriteFileTool` (`fs_write_file`) for creating and overwriting files with automatic directory resolution.
  - Added `FsReplaceTextTool` (`fs_replace_text`) for surgical, unique search-and-replace edits.
  - Added `TerminalExecTool` (`terminal_exec`) for cross-platform workspace command execution (e.g. `dotnet build`, `dart test`, `git status`).
  - Added `CodingTools.createAll()` factory helper to bundle coding tools for CLI, Desktop, and Server environments.

## 1.0.2

- Updated package documentation and branding references to `flutter_mcp_suite`.

## 1.0.1

- Expanded LLM SDK dependency version constraints to support `anthropic_sdk_dart` 9.x, `googleai_dart` 13.x, `openai_dart` 9.x, and `ollama_dart` 3.x.

## 1.0.0

- **Initial stable production release** under the `flutter_mcp_suite` ecosystem.
- Rebranded and modernized from `mcp_playground_dart`.
- Production-ready Model Context Protocol (MCP) client transports (HTTP/SSE & stdio subprocesses).
- LLM service adapters for OpenAI, Anthropic, Gemini, and Ollama.
- Agent execution loop and tool orchestration engine.

## 0.3.2

- Upgraded AI SDK dependencies:
  - `anthropic_sdk_dart` to `^8.0.0`
  - `googleai_dart` to `^12.0.1`
  - `openai_dart` to `^8.1.0`
  - `ollama_dart` to `^2.6.1`
  - `yaml` to `^3.1.4`
  - `test` to `^1.32.0`
- **New Pure Dart Examples & Skills**:
  - **Git Staged Diff Reviewer & PR Generator** (`examples/dart/git_review_skill`): Automated git inspection workflow that reads staged diffs, runs static analysis, and produces structured pull request markdown reviews (`PR_REVIEW.md`).
  - **API Endpoint Health & Schema Prober** (`examples/dart/api_tester_skill`): REST health-checking agent benchmarking endpoint latency, validating JSON schema payloads, and generating diagnostic audit reports (`API_DIAGNOSTICS.md`).
  - **SQLite Database Analyst & Executive Reporter** (`examples/dart/sqlite_analyst_skill`): Autonomous database exploration agent that introspects relational schemas, executes aggregation queries, and exports business intelligence summaries (`DATABASE_REPORT.md`).

## 0.3.1

- Fixed `repository` URL in `pubspec.yaml` to point to GitHub `main` branch.

## 0.3.0

- **Windows Stdio MCP Server Execution**: Switched Windows NPX server launching to direct `node.exe` execution with `npx-cli.js`, eliminating `cmd.exe` stdin pipe stalls during MCP `initialize` handshakes.
- **Mistral Streaming**: Fixed `_MistralPatchClient` buffering live SSE event streams, enabling real-time chunk streaming.
- Added `LocalMcpRuntime.findNpxCli` and `_resolveWindowsExe` helpers for robust tool detection on Windows.
- Unified 0.3.0 release across the MCP Playground ecosystem.

## 0.2.2

- Added `SkillImporter.collectNeededTools()` — collects all tool names referenced by a skill manifest (declared tools + per-step enabledToolNames).
- Added `SkillImporter.buildUnresolvableToolsWarning()` — builds a human-readable warning listing missing tools with capability/install/registry details.
- `McpAgentEngine.registerAgentFromManifest()` now tracks resolved capability tools and emits an `AgentLogEvent` warning when unresolvable tools are detected.

## 0.2.1

- Added `McpAgentEngine.registerAgentFromManifest()` — builds and registers an `Agent` directly from a parsed `SkillManifest`, handling tool-declaration → `McpServerConfig` mapping and prompt-step conversion. Accepts optional `dartTools`, `workingDir`, and `serverOverrides`.
- Updated `SkillExporter.toSkillMd()` compatibility tag from `mcp_playground` to `"Universal"` to match agentskills.io TealKit standard.
- Added `dartTools` parameter to `registerAgentFromManifest()` for Dart-native local tool injection (weather, charts, SSH).

## 0.2.0

- **BREAKING**: SKILL.md export/import format changed to agentskills.io TealKit-compatible standard (`compatibility:`, `metadata:`, `workflow:`, `agents:`). Legacy custom format (`system_prompt:`, `prompts:`, `tools:`) is deprecated.
- Added `SkillManifest`, `SkillPromptStep`, `SkillToolDeclaration` models with 3-tier portability (`capability`, `local`, `external`).
- Added `SkillExporter` — converts `SavedPlaygroundSetup`/conversation → SKILL.md YAML frontmatter.
- Added `SkillImporter` — parses SKILL.md (both TealKit and legacy formats) → `SavedPlaygroundSetup` with multi-prompt step conversion.
- Added `SkillStorageAdapter` abstract interface with `StoredSkillInfo` for pluggable skill ZIP persistence.
- Added `yaml` dependency for robust YAML parsing.

## 0.1.4

- Upgraded dependencies: `anthropic_sdk_dart` to `^6.0.0`, `googleai_dart` to `^9.0.0`, `ollama_dart` to `^2.4.0`, `http` to `^1.6.0`.

## 0.1.3

- Refactored streaming support for Small Language Models (SLMs) and embedded models.
- Added dynamic static delegates `embeddedHandler` and `embeddedStreamHandler` to plug on-device inference engines without hard code dependencies.
- Added a new headless CLI example `embedded_example` demonstrating on-device Hugging Face GGUF model downloading, offline inference, local weather tool execution, and token-by-token terminal stream outputs.

## 0.1.2

- Expose `agentEvents` stream in `McpAgentEngine` and return a reactive event stream from `runAsync` for asynchronous streaming execution.
- Add support for loading `LlmConfig` hyperparameters (`temperature`, `maxTokens`, `topP`, `topK`, `repeatPenalty`) inside provider clients.
- Isolate local stdio client dependencies from web/wasm builds via default stub conditional imports.
- Protocol and logging compliance updates.

## 0.1.1

- Fixed WASM and Web compilation by integrating `universal_io` for subprocess/file wrappers.
- Added pure Dart `McpChangeNotifier` to core clients to remove Flutter dependencies.
- Added comprehensive self-contained package example for pub.dev.

## 0.1.0

- Initial release of the pure-Dart core package.
- Built-in multi-LLM SDK adapters (OpenAI, Claude, Gemini, Ollama, Mistral).
- HTTP/SSE stateful Model Context Protocol (MCP) clients with authentication and health-monitoring reconnection.
- Desktop stdio process execution client for Node.js and Python MCP servers.
- Core `McpAgentEngine` supporting sub-prompt orchestration pipelines, iterative tool loops, and loop-protection.
