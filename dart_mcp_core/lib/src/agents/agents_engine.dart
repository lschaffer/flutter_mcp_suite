import 'dart:async';
import 'dart:convert';
import 'package:uuid/uuid.dart';
import '../models/models.dart';
import '../models/skill_manifest.dart';
import '../llm/llm_service.dart';
import '../llm/llm_response.dart';
import '../mcp/local_tools.dart';
import '../mcp/mcp_client.dart';
import '../mcp/mcp_client_def.dart';
import '../mcp/progressive_tools.dart';
import '../mcp/local_mcp_client_stub.dart'
    if (dart.library.io) '../mcp/local_mcp_client.dart';
import '../skills/skill_importer.dart';
import 'agent_hook.dart';
import 'agent_plan.dart';
import 'delegate_task_tool.dart';
import '../context/context_compressor.dart';
import '../context/retrieve_memory_tool.dart';
import '../memory/workflow_memory_store.dart';
import '../skills/skill_definition.dart';
import '../skills/dynamic_skill_tools.dart';
import '../tools/generate_image_tool.dart';
import '../tools/tool_loop_guard.dart';

// ═══════════════════════════════════════════════════════════════
// Agent Status
// ═══════════════════════════════════════════════════════════════

enum AgentStatus { running, finished, error }

// ═══════════════════════════════════════════════════════════════
// Agent Events (Stream-based)
// ═══════════════════════════════════════════════════════════════

/// Base class for all agent execution events.
sealed class AgentEvent {}

/// Log/chronology message event.
class AgentLogEvent extends AgentEvent {
  final String message;
  AgentLogEvent(this.message);
}

/// Event emitted when a mid-turn steered user message is injected into a running agent loop.
class AgentSteerInjectedEvent extends AgentEvent {
  final String message;
  AgentSteerInjectedEvent(this.message);
}

/// Tool call result event.
class AgentToolResultEvent extends AgentEvent {
  final String toolName;
  final Map<String, dynamic> parameters;
  final String result;
  AgentToolResultEvent({
    required this.toolName,
    required this.parameters,
    required this.result,
  });
}

/// Assistant LLM response event.
class AgentAssistantResultEvent extends AgentEvent {
  /// The user prompt or tool call result that prompted this response.
  final String prompt;

  /// The response from the LLM.
  final String response;

  /// Creates a new [AgentAssistantResultEvent].
  AgentAssistantResultEvent({required this.prompt, required this.response});
}

/// Error event.
class AgentErrorEvent extends AgentEvent {
  final Object error;

  /// Creates a new [AgentErrorEvent] wrapping [error].
  AgentErrorEvent(this.error);
}

/// Final result event — emitted once at the end of agent execution.
class AgentFinalResultEvent extends AgentEvent {
  final String response;
  final List<ChatMessage> messages;

  /// Returns the full turn trajectory of messages.
  List<ChatMessage> get trajectory => messages;

  AgentFinalResultEvent(this.response, {this.messages = const []});
}

/// Token-by-token text delta from the LLM — emitted during streaming.
class AgentTextChunkEvent extends AgentEvent {
  final String chunk;
  AgentTextChunkEvent(this.chunk);
}

/// Token usage and cost metric event emitted after each LLM call.
class AgentUsageEvent extends AgentEvent {
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;

  AgentUsageEvent({
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
  });
}

/// Task checklist / plan update event.
class AgentPlanEvent extends AgentEvent {
  final PlanState plan;
  AgentPlanEvent(this.plan);
}

/// Context auto-compression event emitted when older conversation turns are summarized.
class AgentContextCompressedEvent extends AgentEvent {
  final int originalTokens;
  final int compressedTokens;
  final String summary;
  final int compressedTurnCount;

  AgentContextCompressedEvent({
    required this.originalTokens,
    required this.compressedTokens,
    required this.summary,
    required this.compressedTurnCount,
  });
}

/// Event emitted when the agent recalls past conversation turns from episodic memory.
class AgentMemoryRetrievedEvent extends AgentEvent {
  final String archiveId;
  final int recalledTurnCount;
  final String? query;

  AgentMemoryRetrievedEvent({
    required this.archiveId,
    required this.recalledTurnCount,
    this.query,
  });
}

/// Event emitted when an agent delegates a task to a sub-agent.
class AgentSubAgentStartedEvent extends AgentEvent {
  final String parentAgentKey;
  final String subAgentKey;
  final String task;

  AgentSubAgentStartedEvent({
    required this.parentAgentKey,
    required this.subAgentKey,
    required this.task,
  });
}

/// Event emitted when a sub-agent produces an intermediate event.
class AgentSubAgentProgressEvent extends AgentEvent {
  final String parentAgentKey;
  final String subAgentKey;
  final AgentEvent innerEvent;

  AgentSubAgentProgressEvent({
    required this.parentAgentKey,
    required this.subAgentKey,
    required this.innerEvent,
  });
}

/// Event emitted when a sub-agent completes its delegated task.
class AgentSubAgentCompletedEvent extends AgentEvent {
  final String parentAgentKey;
  final String subAgentKey;
  final String result;

  AgentSubAgentCompletedEvent({
    required this.parentAgentKey,
    required this.subAgentKey,
    required this.result,
  });
}

/// Event emitted when active skills are changed dynamically at runtime.
class AgentSkillsChangedEvent extends AgentEvent {
  final List<String> activeSkills;
  final List<String> deactivatedSkills;

  AgentSkillsChangedEvent({
    required this.activeSkills,
    required this.deactivatedSkills,
  });
}

/// Event emitted when an agent interacts with shared workflow blackboard / scratchpad memory.
class AgentWorkflowMemoryEvent extends AgentEvent {
  final String operation; // 'store' or 'recall'
  final String key;
  final dynamic value;

  AgentWorkflowMemoryEvent({
    required this.operation,
    required this.key,
    this.value,
  });
}

// ═══════════════════════════════════════════════════════════════
// Agent Definition
// ═══════════════════════════════════════════════════════════════

/// An agent definition containing its configurations, prompts, and tools.
class Agent {
  /// Short unique key used to reference this agent.
  final String key;

  /// Human-readable name.
  final String name;

  /// LLM configuration.
  final LlmConfig llmConfig;

  /// System prompt (optional).
  final String? systemPrompt;

  /// Sub-prompt steps. Each step can restrict tools and control
  /// whether execution stops after a tool call.
  final List<SubPromptStep> prompts;

  /// Dart-native local tools (all platforms).
  final List<McpLocalTool> dartTools;

  /// Remote MCP server configurations (HTTP/HTTPS/SSE, all platforms).
  final List<McpServerConfig> remoteServers;

  /// Local MCP server configurations (python/nodejs, desktop only).
  final List<McpServerConfig> localServers;

  /// Optional pre-existing conversation history for multi-turn sessions.
  final List<ChatMessage> initialMessages;

  /// Optional override for maximum tool iterations per step (defaults to LLMConfig.maxToolIterations or 100).
  final int? maxToolIterations;

  /// Optional lifecycle interceptor hooks for this agent.
  final List<AgentHook> hooks;

  /// Whether to automatically inject the structured planning tool ([WriteTodosTool]).
  final bool enablePlanning;

  /// Whether to use progressive MCP tool discovery instead of loading all server schemas upfront.
  final bool progressiveMcpDiscovery;

  /// Optional context window auto-compressor for long sessions or SLMs.
  final ContextCompressor? contextCompressor;

  /// Optional shared workflow blackboard / key-value scratchpad memory.
  final WorkflowMemoryStore? workflowMemoryStore;

  /// Whether this agent is executing as a child sub-agent. Suppresses nested delegation.
  final bool isSubAgent;

  /// Current nesting depth of sub-agent delegation.
  final int delegationDepth;

  /// Whether sub-agent task delegation ([DelegateTaskTool]) is enabled.
  final bool enableDelegation;

  /// Optional list of other registered agent keys that can be delegated to.
  final List<String> subAgentKeys;

  /// Modular dynamic skills that can be activated/deactivated on demand.
  final List<SkillDefinition> skills;

  /// Creates a new [Agent] instance with the specified configurations and tools.
  const Agent({
    required this.key,
    required this.name,
    required this.llmConfig,
    this.systemPrompt,
    this.prompts = const [],
    this.dartTools = const [],
    this.remoteServers = const [],
    this.localServers = const [],
    this.initialMessages = const [],
    this.maxToolIterations,
    this.hooks = const [],
    this.enablePlanning = false,
    this.progressiveMcpDiscovery = false,
    this.contextCompressor,
    this.workflowMemoryStore,
    this.isSubAgent = false,
    this.delegationDepth = 0,
    this.enableDelegation = false,
    this.subAgentKeys = const [],
    this.skills = const [],
  });

  /// Serialize to JSON for external storage.
  Map<String, dynamic> toJson() => {
    'key': key,
    'name': name,
    'llmConfig': llmConfig.toJson(),
    'systemPrompt': systemPrompt,
    'prompts': prompts.map((p) => p.toJson()).toList(),
    'remoteServers': remoteServers.map((s) => s.toJson()).toList(),
    'localServers': localServers.map((s) => s.toJson()).toList(),
    'initialMessages': initialMessages.map((m) => m.toJson()).toList(),
    if (maxToolIterations != null) 'maxToolIterations': maxToolIterations,
    if (enablePlanning) 'enablePlanning': true,
    if (progressiveMcpDiscovery) 'progressiveMcpDiscovery': true,
    if (isSubAgent) 'isSubAgent': true,
    if (delegationDepth > 0) 'delegationDepth': delegationDepth,
    if (enableDelegation) 'enableDelegation': true,
    if (subAgentKeys.isNotEmpty) 'subAgentKeys': subAgentKeys,
    if (skills.isNotEmpty) 'skills': skills.map((s) => s.toJson()).toList(),
  };

  /// Returns a copy of this [Agent] with updated fields.
  Agent copyWith({
    String? key,
    String? name,
    LlmConfig? llmConfig,
    String? systemPrompt,
    List<SubPromptStep>? prompts,
    List<McpLocalTool>? dartTools,
    List<McpServerConfig>? remoteServers,
    List<McpServerConfig>? localServers,
    List<ChatMessage>? initialMessages,
    int? maxToolIterations,
    List<AgentHook>? hooks,
    bool? enablePlanning,
    bool? progressiveMcpDiscovery,
    ContextCompressor? contextCompressor,
    WorkflowMemoryStore? workflowMemoryStore,
    bool? isSubAgent,
    int? delegationDepth,
    bool? enableDelegation,
    List<String>? subAgentKeys,
    List<SkillDefinition>? skills,
  }) {
    return Agent(
      key: key ?? this.key,
      name: name ?? this.name,
      llmConfig: llmConfig ?? this.llmConfig,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      prompts: prompts ?? this.prompts,
      dartTools: dartTools ?? this.dartTools,
      remoteServers: remoteServers ?? this.remoteServers,
      localServers: localServers ?? this.localServers,
      initialMessages: initialMessages ?? this.initialMessages,
      maxToolIterations: maxToolIterations ?? this.maxToolIterations,
      hooks: hooks ?? this.hooks,
      enablePlanning: enablePlanning ?? this.enablePlanning,
      progressiveMcpDiscovery:
          progressiveMcpDiscovery ?? this.progressiveMcpDiscovery,
      contextCompressor: contextCompressor ?? this.contextCompressor,
      workflowMemoryStore: workflowMemoryStore ?? this.workflowMemoryStore,
      isSubAgent: isSubAgent ?? this.isSubAgent,
      delegationDepth: delegationDepth ?? this.delegationDepth,
      enableDelegation: enableDelegation ?? this.enableDelegation,
      subAgentKeys: subAgentKeys ?? this.subAgentKeys,
      skills: skills ?? this.skills,
    );
  }

  /// Deserialize from JSON.
  factory Agent.fromJson(
    Map<String, dynamic> json, {
    List<McpLocalTool> dartTools = const [],
    List<AgentHook> hooks = const [],
    ContextCompressor? contextCompressor,
    WorkflowMemoryStore? workflowMemoryStore,
    List<SkillDefinition> skills = const [],
  }) {
    return Agent(
      key: json['key'] as String,
      name: json['name'] as String? ?? '',
      llmConfig: LlmConfig.fromJson(
        json['llmConfig'] as Map<String, dynamic>? ?? {},
      ),
      systemPrompt: json['systemPrompt'] as String?,
      prompts:
          (json['prompts'] as List?)
              ?.map((e) => SubPromptStep.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      dartTools: dartTools,
      hooks: hooks,
      enablePlanning: json['enablePlanning'] as bool? ?? false,
      progressiveMcpDiscovery: json['progressiveMcpDiscovery'] as bool? ?? false,
      initialMessages:
          (json['initialMessages'] as List?)
              ?.map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
              .toList() ??
          const [],
      maxToolIterations: json['maxToolIterations'] as int?,
      remoteServers:
          (json['remoteServers'] as List?)
              ?.map((e) => McpServerConfig.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      localServers:
          (json['localServers'] as List?)
              ?.map((e) => McpServerConfig.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      contextCompressor: contextCompressor,
      workflowMemoryStore: workflowMemoryStore,
      isSubAgent: json['isSubAgent'] as bool? ?? false,
      delegationDepth: json['delegationDepth'] as int? ?? 0,
      enableDelegation: json['enableDelegation'] as bool? ?? false,
      subAgentKeys: (json['subAgentKeys'] as List?)?.cast<String>() ?? const [],
      skills: skills,
    );
  }
}

// ═══════════════════════════════════════════════════════════════
// Callback Typedefs
// ═══════════════════════════════════════════════════════════════

typedef LogCallback = void Function(String message);
typedef ToolResultCallback =
    void Function(
      String toolName,
      Map<String, dynamic> parameters,
      String result,
    );
typedef AssistantResultCallback = void Function(String prompt, String response);
typedef ErrorCallback = void Function(Object error);
typedef FinalResultCallback = void Function(String response);

/// Callback invoked before executing a tool to request user approval.
/// Returns true if approved, false if rejected.
typedef ToolApprovalCallback = Future<bool> Function({
  required String toolName,
  required Map<String, dynamic> parameters,
  required ToolRiskLevel riskLevel,
});

// ═══════════════════════════════════════════════════════════════
// Main Agent Engine
// ═══════════════════════════════════════════════════════════════

class McpAgentEngine {
  final Map<String, Agent> _agents = {};
  final Map<String, AgentStatus> _statuses = {};
  final Map<String, MultiMCPManager> _mcpManagers = {};
  final Uuid _uuid = const Uuid();

  // Per-agent cancel tokens
  final Map<String, bool> _cancelTokens = {};

  // Per-agent mid-turn steering buffer
  final Map<String, List<ChatMessage>> _pendingSteerMessages = {};

  /// Queues a user steering message to be injected into an actively running
  /// agent loop before the next LLM iteration.
  ///
  /// Returns `true` if [agentKey] is currently running and the message was
  /// queued for injection; `false` otherwise.
  bool injectUserMessage(
    String agentKey,
    String text, {
    List<ChatContentPart>? parts,
  }) {
    if (_statuses[agentKey] != AgentStatus.running) return false;
    if (text.trim().isEmpty && (parts == null || parts.isEmpty)) return false;
    final msg = ChatMessage(
      id: _uuid.v4(),
      content: text,
      role: ChatRole.user,
      timestamp: DateTime.now(),
      parts: parts,
    );
    _pendingSteerMessages.putIfAbsent(agentKey, () => <ChatMessage>[]).add(msg);
    return true;
  }

  /// Maximum tool loop iterations per sub-prompt step.
  static const int defaultMaxToolIterations = 400;
  final int maxToolIterations;

  /// Default number of automatic retries for transient LLM transport errors,
  /// inactivity timeouts, or prematurely truncated streams (total attempts = 1 + maxLlmRetries).
  static const int defaultMaxLlmRetries = 2;

  /// Default base backoff delay before retrying a stalled or failed LLM call.
  static const Duration defaultLlmRetryBaseDelay = Duration(seconds: 2);

  /// Default inter-chunk stall timeout once streaming has begun producing tokens
  /// (tighter than the initial first-token timeout so mid-stream freezes fail fast).
  static const Duration defaultStreamInterChunkTimeout = Duration(seconds: 45);

  /// Maximum retries per LLM turn on transient errors / timeouts / incomplete streams.
  final int maxLlmRetries;

  /// Base exponential backoff delay between LLM retries.
  final Duration llmRetryBaseDelay;

  /// Optional override for the mid-stream inter-chunk stall timeout.
  /// When `null`, defaults to `min(llmConfig.timeout, 45s)`.
  final Duration? streamInterChunkTimeout;

  /// Event stream controller for reactive consumers.
  final StreamController<AgentEvent> _eventController =
      StreamController<AgentEvent>.broadcast();

  /// Broadcast stream of all agent events.
  Stream<AgentEvent> get agentEvents => _eventController.stream;

  final bool enableLogging;

  /// Global lifecycle interceptor hooks registered on this engine instance.
  final List<AgentHook> hooks;

  /// Optional context window auto-compressor.
  final ContextCompressor? contextCompressor;

  /// Optional shared workflow blackboard / key-value scratchpad memory.
  final WorkflowMemoryStore? workflowMemoryStore;

  McpAgentEngine({
    this.maxToolIterations = defaultMaxToolIterations,
    this.maxLlmRetries = defaultMaxLlmRetries,
    this.llmRetryBaseDelay = defaultLlmRetryBaseDelay,
    this.streamInterChunkTimeout,
    this.enableLogging = false,
    this.hooks = const [],
    this.contextCompressor,
    this.workflowMemoryStore,
  });

  Stream<LLMStreamChunk> _withStallTimeout(
    Stream<LLMStreamChunk> source, {
    required Duration firstTokenTimeout,
    required Duration interChunkTimeout,
  }) {
    late StreamController<LLMStreamChunk> controller;
    StreamSubscription<LLMStreamChunk>? sub;
    Timer? timer;

    void resetTimer(Duration duration, {required bool isInterChunk}) {
      timer?.cancel();
      timer = Timer(duration, () {
        final msg = isInterChunk
            ? 'Agent stream stalled mid-generation for ${duration.inSeconds}s without new tokens.'
            : 'Agent stream timed out after ${duration.inSeconds}s of inactivity.';
        _log(msg);
        if (!controller.isClosed) {
          controller.addError(TimeoutException(msg, duration));
          controller.close();
        }
        sub?.cancel();
      });
    }

    controller = StreamController<LLMStreamChunk>(
      onListen: () {
        bool sawContentToken = false;
        resetTimer(firstTokenTimeout, isInterChunk: false);
        sub = source.listen(
          (chunk) {
            if (chunk.textDelta.isNotEmpty) {
              sawContentToken = true;
              resetTimer(interChunkTimeout, isInterChunk: true);
            } else if (!sawContentToken) {
              // Keep the generous firstTokenTimeout active across prefill
              // status updates and SSE keep-alive ticks so long cold prefills
              // finish persisting Disk KV snapshots without premature aborts.
              resetTimer(firstTokenTimeout, isInterChunk: false);
            } else if ((chunk.statusMessage != null &&
                    chunk.statusMessage!.isNotEmpty) ||
                chunk.isDone ||
                chunk.textDelta.isEmpty) {
              resetTimer(interChunkTimeout, isInterChunk: true);
            }
            if (!controller.isClosed) {
              controller.add(chunk);
            }
          },
          onError: (Object err, StackTrace st) {
            timer?.cancel();
            if (!controller.isClosed) {
              controller.addError(err, st);
            }
          },
          onDone: () {
            timer?.cancel();
            if (!controller.isClosed) {
              controller.close();
            }
          },
        );
      },
      onPause: () => sub?.pause(),
      onResume: () => sub?.resume(),
      onCancel: () {
        timer?.cancel();
        return sub?.cancel();
      },
    );

    return controller.stream;
  }

  static bool _isRetryableLlmError(Object error) {
    if (error is TimeoutException || error is IncompleteStreamException) {
      return true;
    }
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('handshakeexception') ||
        msg.contains('clientexception') ||
        msg.contains('connection closed') ||
        msg.contains('connection reset') ||
        msg.contains('broken pipe') ||
        msg.contains('timed out') ||
        msg.contains('timeout') ||
        msg.contains('http 502') ||
        msg.contains('http 503') ||
        msg.contains('http 504') ||
        msg.contains('502 bad gateway') ||
        msg.contains('503 service unavailable') ||
        msg.contains('504 gateway timeout') ||
        msg.contains('status code 502') ||
        msg.contains('status code 503') ||
        msg.contains('status code 504') ||
        msg.contains('statuscode: 502') ||
        msg.contains('statuscode: 503') ||
        msg.contains('statuscode: 504') ||
        msg.contains('status code 429') ||
        msg.contains('statuscode: 429') ||
        msg.contains('rate limit') ||
        msg.contains('overloaded');
  }
  void _log(String message) {
    if (enableLogging) {
      print('[McpAgentEngine] $message');
    }
  }

  // ── Agent Management ──────────────────────────────────────────

  /// Register agents. Existing agents with the same key are replaced.
  void setAgents(List<Agent> agents) {
    for (final agent in agents) {
      _agents[agent.key] = agent;
    }
    _log(
      'Registered ${agents.length} agent(s): ${agents.map((a) => a.key).join(', ')}',
    );
  }

  /// Builds and registers an [Agent] from a parsed [SkillManifest].
  ///
  /// Tool declarations with `tier: local` are converted to [McpServerConfig]
  /// instances using [workingDir] as the allowed filesystem path.
  /// Tool declarations with `tier: external` use [registryUrl].
  /// Capability-tier tools are resolved via [serverOverrides] or [dartTools].
  ///
  /// Call [run] or [runAsync] with [SkillManifest.name] as the agent key
  /// after registration.
  void registerAgentFromManifest(
    SkillManifest manifest, {
    required LlmConfig llmConfig,
    String? workingDir,
    Map<String, McpServerConfig>? serverOverrides,
    List<McpLocalTool> dartTools = const [],
  }) {
    final localServers = <McpServerConfig>[];
    final remoteServers = <McpServerConfig>[];
    final resolvedTools = <String>{};

    for (final tool in manifest.tools) {
      // Skip if an explicit override exists for this tool name
      if (serverOverrides != null && serverOverrides.containsKey(tool.name)) {
        final override = serverOverrides[tool.name]!;
        if (override.isLocal) {
          localServers.add(override);
        } else {
          remoteServers.add(override);
        }
        resolvedTools.add(tool.name);
        continue;
      }

      switch (tool.tier) {
        case 'local':
          final install = _parseInstallCmd(tool.installCmd ?? '');
          localServers.add(
            McpServerConfig(
              id: tool.name,
              name: tool.description ?? tool.name,
              url: workingDir ?? '',
              isLocal: true,
              localType: tool.runtime ?? 'nodejs',
              localInstallMethod: install.method,
              localPackage: install.package,
              enabled: true,
            ),
          );
          resolvedTools.add(tool.name);
        case 'external':
          remoteServers.add(
            McpServerConfig(
              id: tool.name,
              name: tool.description ?? tool.name,
              url: tool.registryUrl ?? '',
              enabled: true,
            ),
          );
          resolvedTools.add(tool.name);
        case 'capability':
          // Check if provided via dartTools
          final dartToolNames = dartTools.map((t) => t.name).toSet();
          if (dartToolNames.contains(tool.name)) {
            resolvedTools.add(tool.name);
          }
          // Capability-tier tools are expected to be provided by the host
          // via `dartTools` or `serverOverrides`. Unresolved ones are
          // logged as a warning below.
          break;
      }
    }

    // Collect and warn about unresolvable capability tools
    final unresolvedCapabilities = <String>[];
    for (final tool in manifest.tools) {
      if (!resolvedTools.contains(tool.name)) {
        unresolvedCapabilities.add(tool.name);
      }
    }

    // Also check prompt steps for tools not in resolvedTools or dartTools
    final allAvailable = {
      ...resolvedTools,
      ...dartTools.map((t) => t.name),
      if (serverOverrides != null) ...serverOverrides.keys,
    };
    final importer = SkillImporter();
    final warning = importer.buildUnresolvableToolsWarning(
      manifest,
      allAvailable,
    );
    if (warning != null) {
      _eventController.add(AgentLogEvent('WARNING: $warning'));
    }

    final agent = Agent(
      key: manifest.name,
      name: manifest.name,
      llmConfig: llmConfig,
      systemPrompt: manifest.systemPrompt,
      prompts: manifest.promptSteps
          .map(
            (s) => SubPromptStep(
              text: s.text,
              enabledToolNames: s.enabledToolNames,
              stopAfterToolCall: s.stopAfterToolCall,
            ),
          )
          .toList(),
      dartTools: dartTools,
      localServers: localServers,
      remoteServers: remoteServers,
    );

    setAgents([agent]);
  }

  /// Parses an install command like "npx @modelcontextprotocol/server-filesystem"
  /// into [method] and [package] parts.
  static ({String method, String package}) _parseInstallCmd(String installCmd) {
    final parts = installCmd.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      final method = parts[0];
      final package = parts.sublist(1).join(' ');
      return (method: method, package: package);
    }
    return (method: installCmd, package: '');
  }

  /// Retrieve all currently registered agents.
  List<Agent> getAgents() => List.unmodifiable(_agents.values);

  /// Retrieve a registered agent by key, or null if not found.
  Agent? getAgent(String key) => _agents[key];

  /// Get status of a specific agent.
  AgentStatus? statusOf(String agentKey) => _statuses[agentKey];

  /// Cancel a running agent execution.
  void cancel(String agentKey) {
    _cancelTokens[agentKey] = true;
    _pendingSteerMessages.remove(agentKey);
    _log('Cancellation requested for agent: $agentKey');
  }

  /// Dispose all resources.
  Future<void> dispose() async {
    for (final manager in _mcpManagers.values) {
      await manager.disconnectAll();
      manager.dispose();
    }
    _mcpManagers.clear();
    _agents.clear();
    _statuses.clear();
    _cancelTokens.clear();
    await _eventController.close();
  }

  // ── Execution ─────────────────────────────────────────────────

  /// Execute an agent and await its completion.
  /// Returns the final response text.
  /// Use [runAsync] to receive a real-time [Stream] of [AgentEvent]s.
  Future<String> run(
    String agentKey, {
    LogCallback? onLog,
    ToolResultCallback? onToolResult,
    AssistantResultCallback? onAssistantResult,
    ErrorCallback? onError,
    FinalResultCallback? onFinalResult,
    MultiMCPManager? mcpManager,
    ToolApprovalCallback? onToolApproval,
  }) async {
    return await _executeAgent(
      agentKey,
      onLog: onLog,
      onToolResult: onToolResult,
      onAssistantResult: onAssistantResult,
      onError: onError,
      onFinalResult: onFinalResult,
      externalMcpManager: mcpManager,
      onToolApproval: onToolApproval,
    );
  }

  /// Execute an agent asynchronously. Returns a [Stream] of [AgentEvent]s immediately.
  /// Callbacks are also supported.
  Stream<AgentEvent> runAsync(
    String agentKey, {
    LogCallback? onLog,
    ToolResultCallback? onToolResult,
    AssistantResultCallback? onAssistantResult,
    ErrorCallback? onError,
    FinalResultCallback? onFinalResult,
    MultiMCPManager? mcpManager,
    ToolApprovalCallback? onToolApproval,
  }) {
    final runController = StreamController<AgentEvent>.broadcast();
    unawaited(
      _executeAgent(
            agentKey,
            onLog: onLog,
            onToolResult: onToolResult,
            onAssistantResult: onAssistantResult,
            onError: onError,
            onFinalResult: onFinalResult,
            externalMcpManager: mcpManager,
            runController: runController,
            onToolApproval: onToolApproval,
          )
          .then((_) {
            runController.close();
          })
          .catchError((err) {
            runController.addError(err);
            runController.close();
          }),
    );
    return runController.stream;
  }

  // ── Internal Execution ────────────────────────────────────────

  Future<String> _executeAgent(
    String agentKey, {
    LogCallback? onLog,
    ToolResultCallback? onToolResult,
    AssistantResultCallback? onAssistantResult,
    ErrorCallback? onError,
    FinalResultCallback? onFinalResult,
    MultiMCPManager? externalMcpManager,
    StreamController<AgentEvent>? runController,
    ToolApprovalCallback? onToolApproval,
  }) async {
    void emit(AgentEvent event) {
      _eventController.add(event);
      runController?.add(event);
    }

    final agent = _agents[agentKey];
    if (agent == null) {
      final err = 'Agent with key "$agentKey" not found.';
      emit(AgentErrorEvent(err));
      onError?.call(err);
      _statuses[agentKey] = AgentStatus.error;
      throw ArgumentError(err);
    }

    _statuses[agentKey] = AgentStatus.running;
    _cancelTokens[agentKey] = false;
    String lastResponse = '';

    try {
      // ── Set up MCP manager ──────────────────────────────
      final mcpManager = externalMcpManager ?? MultiMCPManager();
      if (externalMcpManager == null) {
        _mcpManagers[agentKey] = mcpManager;
      }

      if (externalMcpManager == null) {
        // Connect remote servers
        for (final server in agent.remoteServers) {
          if (!server.enabled) continue;
          final client = MCPClient(
            server.url,
            mcpEndpoint: server.mcpEndpoint,
            bearerToken: server.apiKey,
            apiPassword: server.apiPassword,
            logCallback: (msg, {bool isError = false}) {
              final logMsg = isError
                  ? '[MCP:${server.name}] ERROR: $msg'
                  : '[MCP:${server.name}] $msg';
              _log(logMsg);
            },
          );
          final clientDef = MCPClientDef(
            name: server.id,
            client: client,
            displayName: server.name,
          );
          mcpManager.registerClient(clientDef);
          try {
            await client.connect();
            _log('Connected to remote MCP server: ${server.name}');
          } catch (e) {
            _log('Failed to connect to remote MCP server ${server.name}: $e');
            emit(
              AgentLogEvent(
                'Warning: Could not connect to MCP server "${server.name}": $e',
              ),
            );
            onLog?.call(
              'Warning: Could not connect to MCP server "${server.name}": $e',
            );
          }
        }

        // Connect local servers (desktop only via conditional import)
        for (final server in agent.localServers) {
          if (!server.enabled) continue;
          try {
            final client = LocalMCPClient(
              server,
              logCallback: (msg, {bool isError = false}) {
                final logMsg = isError
                    ? '[LocalMCP:${server.name}] ERROR: $msg'
                    : '[LocalMCP:${server.name}] $msg';
                _log(logMsg);
              },
            );
            final clientDef = MCPClientDef(
              name: server.id,
              client: client,
              displayName: server.name,
            );
            mcpManager.registerClient(clientDef);
            await client.connect();
            _log('Connected to local MCP server: ${server.name}');
          } catch (e) {
            _log('Failed to connect to local MCP server ${server.name}: $e');
            emit(
              AgentLogEvent(
                'Warning: Could not connect to local MCP server "${server.name}": $e',
              ),
            );
            onLog?.call(
              'Warning: Could not connect to local MCP server "${server.name}": $e',
            );
          }
        }
      }

      // ── Build full tool list ────────────────────────────
      final localTools = List<McpLocalTool>.from(agent.dartTools);

      if (agent.enablePlanning) {
        final planTool = WriteTodosTool(
          onPlanUpdated: (plan) {
            emit(AgentPlanEvent(plan));
          },
        );
        localTools.add(planTool);
      }

      // 1. Episodic Memory Tool Injection
      final compressor = agent.contextCompressor ?? contextCompressor;
      if (compressor != null && compressor.memoryStore != null) {
        final memTool = RetrieveMemoryTool(
          memoryStore: compressor.memoryStore!,
          onMemoryRetrieved: (archiveId, count, query) {
            emit(AgentMemoryRetrievedEvent(
              archiveId: archiveId,
              recalledTurnCount: count,
              query: query,
            ));
          },
        );
        localTools.add(memTool);
      }

      // 2. Shared Workflow Memory Tool Injection (Blackboard / Scratchpad)
      final workflowStore = agent.workflowMemoryStore ?? workflowMemoryStore;
      if (workflowStore != null) {
        localTools.add(
          StoreMemoryTool(
            store: workflowStore,
            onStored: (key, value) {
              emit(AgentWorkflowMemoryEvent(
                operation: 'store',
                key: key,
                value: value,
              ));
            },
          ),
        );
        localTools.add(
          RecallMemoryTool(
            store: workflowStore,
            onRecalled: (key, value) {
              emit(AgentWorkflowMemoryEvent(
                operation: 'recall',
                key: key,
                value: value,
              ));
            },
          ),
        );
      }

      // 3. Sub-Agent Delegation Tool Injection
      if (agent.enableDelegation && !agent.isSubAgent && agent.delegationDepth < 2) {
        final delegateTool = DelegateTaskTool(
          availableAssignees: ['clone', ...agent.subAgentKeys],
          runner: ({
            required String assignee,
            required String task,
            List<String>? enabledTools,
            String? model,
          }) async {
            emit(AgentSubAgentStartedEvent(
              parentAgentKey: agentKey,
              subAgentKey: assignee,
              task: task,
            ));
            final Agent childAgent;
            final childWorkflowStore = agent.workflowMemoryStore ?? workflowMemoryStore;
            if (assignee == 'clone') {
              final effectiveLlmConfig = (model != null && model.isNotEmpty)
                  ? agent.llmConfig.copyWith(model: model)
                  : agent.llmConfig;
              childAgent = agent.copyWith(
                key: '${agent.key}_sub_${_uuid.v4().substring(0, 6)}',
                name: '${agent.name} (Sub-Agent)',
                llmConfig: effectiveLlmConfig,
                initialMessages: [],
                prompts: [
                  SubPromptStep(text: task, enabledToolNames: enabledTools),
                ],
                isSubAgent: true,
                delegationDepth: agent.delegationDepth + 1,
                workflowMemoryStore: childWorkflowStore,
              );
            } else {
              final target = _agents[assignee];
              if (target == null) {
                throw ArgumentError('Sub-agent with key "$assignee" not found.');
              }
              final targetLlmConfig = (model != null && model.isNotEmpty)
                  ? target.llmConfig.copyWith(model: model)
                  : target.llmConfig;
              childAgent = target.copyWith(
                key: '${target.key}_sub_${_uuid.v4().substring(0, 6)}',
                llmConfig: targetLlmConfig,
                initialMessages: [],
                prompts: [
                  SubPromptStep(text: task, enabledToolNames: enabledTools),
                ],
                isSubAgent: true,
                delegationDepth: agent.delegationDepth + 1,
                workflowMemoryStore: target.workflowMemoryStore ?? childWorkflowStore,
              );
            }

            _agents[childAgent.key] = childAgent;
            String childResult = '';
            try {
              final childStream = runAsync(childAgent.key);
              await for (final childEvent in childStream) {
                emit(AgentSubAgentProgressEvent(
                  parentAgentKey: agentKey,
                  subAgentKey: childAgent.key,
                  innerEvent: childEvent,
                ));
                if (childEvent is AgentFinalResultEvent) {
                  childResult = childEvent.response;
                }
              }
            } finally {
              _agents.remove(childAgent.key);
            }
            emit(AgentSubAgentCompletedEvent(
              parentAgentKey: agentKey,
              subAgentKey: childAgent.key,
              result: childResult,
            ));
            return childResult;
          },
        );
        localTools.add(delegateTool);
      }

      // 3. Dynamic Skills Tool Injection
      final activeSkillNames = <String>{};
      final dynamicSkillsMap = <String, SkillDefinition>{};

      for (final skill in agent.skills) {
        if (skill.isAlwaysOn) {
          activeSkillNames.add(skill.name);
          localTools.addAll(skill.tools);
        } else {
          dynamicSkillsMap[skill.name] = skill;
        }
      }

      final allTools = <MCPTool>[];

      if (dynamicSkillsMap.isNotEmpty) {
        final activateTool = ActivateSkillsTool(
          availableSkills: dynamicSkillsMap.keys.toList(),
          onActivate: (skillNames) async {
            final activated = <String>[];
            for (final name in skillNames) {
              final s = dynamicSkillsMap[name];
              if (s != null && !activeSkillNames.contains(name)) {
                activeSkillNames.add(name);
                activated.add(name);
                for (final tool in s.tools) {
                  if (!localTools.any((t) => t.name == tool.name)) {
                    localTools.add(tool);
                    allTools.add(tool.toMCPTool());
                  }
                }
              }
            }
            if (activated.isNotEmpty) {
              emit(AgentSkillsChangedEvent(
                activeSkills: activeSkillNames.toList(),
                deactivatedSkills: const [],
              ));
              return 'Skills successfully activated: ${activated.join(", ")}. Tools are now available.';
            } else {
              return 'No new skills were activated.';
            }
          },
        );

        final deactivateTool = DeactivateSkillsTool(
          onDeactivate: (skillNames) async {
            final deactivated = <String>[];
            for (final name in skillNames) {
              if (activeSkillNames.contains(name)) {
                activeSkillNames.remove(name);
                deactivated.add(name);
                final s = dynamicSkillsMap[name];
                if (s != null) {
                  localTools.removeWhere(
                    (t) => s.tools.any((st) => st.name == t.name),
                  );
                  allTools.removeWhere(
                    (t) => s.tools.any((st) => st.name == t.name),
                  );
                }
              }
            }
            if (deactivated.isNotEmpty) {
              emit(AgentSkillsChangedEvent(
                activeSkills: activeSkillNames.toList(),
                deactivatedSkills: deactivated,
              ));
              return 'Skills deactivated: ${deactivated.join(", ")}.';
            } else {
              return 'No active skills were deactivated.';
            }
          },
        );

        localTools.add(activateTool);
        localTools.add(deactivateTool);
      }

      if (agent.progressiveMcpDiscovery) {
        final listTool = McpListToolsTool(
          mcpManager: mcpManager,
          localTools: List.unmodifiable(localTools),
        );
        final callTool = McpCallToolTool(
          mcpManager: mcpManager,
          localTools: List.unmodifiable(localTools),
          fallbackLlmConfig: agent.llmConfig,
        );
        localTools.add(listTool);
        localTools.add(callTool);
        allTools.add(listTool.toMCPTool());
        allTools.add(callTool.toMCPTool());
      } else {
        allTools.addAll(localTools.map((t) => t.toMCPTool()));
        allTools.addAll(mcpManager.availableTools);
      }
      final sortedAllTools = LLMService.sortToolsDeterministically(allTools);
      allTools
        ..clear()
        ..addAll(sortedAllTools);

      final allHooks = [...hooks, ...agent.hooks];

      // ── Build messages list ────────────────────────────
      final messages = <ChatMessage>[...agent.initialMessages];

      // Add system prompt if present
      String effectiveSystem =
          agent.systemPrompt ??
          'You are an agent equipped with tools. '
              'Focus on the user\'s task. '
              'Use the tool schemas precisely. If you decide to call a tool, '
              'generate the tool call block. '
              'Present final answers directly.';

      effectiveSystem +=
          '\n\nTool execution rules:\n'
          '- Each tool execution result is returned in a JSON structure: '
          '{"tool": "name", "id": "unique_id", "tool_executed": true, "tool_result": ...}.\n'
          '- Once a tool has been successfully executed (tool_executed is true), '
          'you must NEVER call that tool with the same "id" or parameters again.\n'
          '- Instead, formulate your final response to the user using the result provided in tool_result.';

      final sortedAlwaysOnSkills = List<SkillDefinition>.from(agent.skills)
        ..sort((a, b) => a.name.compareTo(b.name));
      for (final skill in sortedAlwaysOnSkills) {
        if (skill.isAlwaysOn &&
            skill.systemPrompt != null &&
            skill.systemPrompt!.isNotEmpty) {
          effectiveSystem +=
              '\n\n[Active Skill: ${skill.name}]\n${skill.systemPrompt}';
        }
      }
      if (dynamicSkillsMap.isNotEmpty) {
        final sortedDynamicSkills = dynamicSkillsMap.values.toList()
          ..sort((a, b) => a.name.compareTo(b.name));
        effectiveSystem +=
            '\n\nAvailable Dynamic Skills (activate on demand via activate_skills):\n';
        for (final skill in sortedDynamicSkills) {
          effectiveSystem += '- ${skill.name}: ${skill.description}\n';
        }
      }

      // Inject tool descriptions into system prompt for non-native tool calling
      if (allTools.isNotEmpty && !agent.llmConfig.useNativeToolCall) {
        effectiveSystem += '\n\nAvailable Tools:\n';
        for (final tool in allTools) {
          effectiveSystem += '- Tool Name: ${tool.name}\n';
          if (tool.description != null && tool.description!.isNotEmpty) {
            effectiveSystem += '  Description: ${tool.description}\n';
          }
          if (tool.inputSchema != null) {
            effectiveSystem +=
                '  Input Schema: ${jsonEncode(LLMService.sanitizeSchemaForLlm(tool.inputSchema))}\n';
          }
        }
      }

      emit(AgentLogEvent('Agent "${agent.name}" started.'));
      onLog?.call('Agent "${agent.name}" started.');

      // ── Execute sub-prompts ────────────────────────────
      String? lastToolOutput;
      String? lastTaskResult;

      final steps = agent.prompts.isEmpty
          ? [const SubPromptStep(text: '')]
          : agent.prompts;

      for (int stepIdx = 0; stepIdx < steps.length; stepIdx++) {
        if (_cancelTokens[agentKey] == true) {
          final cancelMsg = 'Execution cancelled by user.';
          emit(AgentLogEvent(cancelMsg));
          onLog?.call(cancelMsg);
          messages.add(
            ChatMessage(
              id: _uuid.v4(),
              content: cancelMsg,
              role: ChatRole.system,
              type: MessageType.log,
              timestamp: DateTime.now(),
            ),
          );
          break;
        }

        final step = steps[stepIdx];
        String prompt = step.text;

        // Substitute placeholders from previous steps
        if (lastToolOutput != null) {
          prompt = prompt
              .replaceAll(r'${tool_result}', lastToolOutput)
              .replaceAll('[tool_result]', lastToolOutput);
          lastToolOutput = null;
        }
        if (lastTaskResult != null) {
          prompt = prompt
              .replaceAll(r'${task_result}', lastTaskResult)
              .replaceAll('[task_result]', lastTaskResult);
          lastTaskResult = null;
        }

        // Determine if next step needs tool result
        final nextNeedsToolResult =
            (stepIdx + 1 < steps.length) &&
            (steps[stepIdx + 1].text.contains(r'${tool_result}') ||
                steps[stepIdx + 1].text.contains('[tool_result]'));

        // Check session turn limit
        final userTurns = messages.where((m) => m.role == ChatRole.user).length;
        if (agent.llmConfig.turnLimit > 0 && userTurns >= agent.llmConfig.turnLimit) {
          final notice =
              '⚠️ Session turn limit (${agent.llmConfig.turnLimit}) reached. Turn stopped.';
          emit(AgentLogEvent(notice));
          onLog?.call(notice);
          final noticeMsg = ChatMessage(
            id: _uuid.v4(),
            content: notice,
            role: ChatRole.assistant,
            timestamp: DateTime.now(),
          );
          messages.add(noticeMsg);
          break;
        }

        // Reset loop tracking
        int toolIterationCount = 0;
        bool forceNoToolCalls = false;
        String? forcedNoToolHint;
        bool retriedLengthTruncation = false;
        String? transientLengthNudge;
        final executedIds = <String>{};
        final loopGuard = ToolLoopGuard();

        // Filter step tools
        final List<MCPTool> activeStepTools = step.isAllTools
            ? allTools
            : allTools.where((t) {
                return step.enabledToolNames?.contains(t.name) ?? false;
              }).toList();

        // Add user message for this step
        if (prompt.isNotEmpty) {
          final userMsg = ChatMessage(
            id: _uuid.v4(),
            content: prompt,
            role: ChatRole.user,
            timestamp: DateTime.now(),
          );
          messages.add(userMsg);
          emit(AgentLogEvent('User prompt [step ${stepIdx + 1}]: $prompt'));
          onLog?.call('User prompt [step ${stepIdx + 1}]: $prompt');
        }

        final stepNewMsgs = <ChatMessage>[];
        bool continueLoop = step.isNoTools ? false : true;

        void drainSteerMessages() {
          final queued = _pendingSteerMessages.remove(agentKey);
          if (queued == null || queued.isEmpty) return;
          for (final msg in queued) {
            messages.add(msg);
            stepNewMsgs.add(msg);
            emit(AgentSteerInjectedEvent(msg.content));
            _log('[Steer] Injected user message: ${msg.content}');
          }
        }

        while (continueLoop) {
          if (_cancelTokens[agentKey] == true) {
            final cancelMsg = 'Execution cancelled by user.';
            messages.add(
              ChatMessage(
                id: _uuid.v4(),
                content: cancelMsg,
                role: ChatRole.system,
                type: MessageType.log,
                timestamp: DateTime.now(),
              ),
            );
            emit(AgentLogEvent(cancelMsg));
            onLog?.call(cancelMsg);
            break;
          }

          drainSteerMessages();

          final effectiveMaxIterations =
              agent.maxToolIterations ?? agent.llmConfig.maxToolIterations;
          if (effectiveMaxIterations > 0 &&
              toolIterationCount >= effectiveMaxIterations) {
            if (!forceNoToolCalls) {
              _log(
                'Tool iteration limit ($effectiveMaxIterations) reached. Forcing final response synthesis...',
              );
              forceNoToolCalls = true;
              forcedNoToolHint =
                  'You have completed the exploration phase ($effectiveMaxIterations tool calls). '
                  'Now synthesize all findings and provide your comprehensive final analysis, implementation plan, and response to the user.';
              continueLoop = true;
              continue;
            } else {
              break;
            }
          }

          // Optional Context Auto-Compression
          final compressor = agent.contextCompressor ?? contextCompressor;
          if (compressor != null &&
              compressor.shouldCompress(messages, systemPrompt: effectiveSystem)) {
            final compression = await compressor.compress(
              messages: messages,
              llmConfig: agent.llmConfig,
              systemPrompt: effectiveSystem,
            );
            if (compression.compressedTurnCount > 0 &&
                compression.compressedTokens < compression.originalTokens) {
              messages.clear();
              messages.addAll(compression.compressedMessages);
              emit(AgentContextCompressedEvent(
                originalTokens: compression.originalTokens,
                compressedTokens: compression.compressedTokens,
                summary: compression.summary,
                compressedTurnCount: compression.compressedTurnCount,
              ));
              final compMsg =
                  'Context compressed from ${compression.originalTokens} to ${compression.compressedTokens} tokens (${compression.compressedTurnCount} turns summarized).';
              emit(AgentLogEvent(compMsg));
              onLog?.call(compMsg);
            }
          }

          final mcpTools = (!forceNoToolCalls && !step.isNoTools)
              ? activeStepTools
              : <MCPTool>[];

          List<ChatMessage> requestMsgs = List<ChatMessage>.from(messages);
          String callSystemPrompt = effectiveSystem;

          if (forceNoToolCalls && forcedNoToolHint != null) {
            requestMsgs.add(
              ChatMessage(
                id: _uuid.v4(),
                content: forcedNoToolHint,
                role: ChatRole.user,
                timestamp: DateTime.now(),
              ),
            );
            forceNoToolCalls = false;
            forcedNoToolHint = null;
          }
          if (transientLengthNudge != null) {
            requestMsgs.add(
              ChatMessage(
                id: _uuid.v4(),
                content: transientLengthNudge,
                role: ChatRole.user,
                timestamp: DateTime.now(),
              ),
            );
            transientLengthNudge = null;
          }

          // Before model call hook execution
          for (final hook in allHooks) {
            final hookDecision = await hook.beforeModelCall(
              ModelCallHookContext(
                messages: requestMsgs,
                systemPrompt: callSystemPrompt,
                tools: mcpTools,
                config: agent.llmConfig,
                agentKey: agentKey,
              ),
            );
            if (hookDecision.modifiedMessages != null) {
              requestMsgs = hookDecision.modifiedMessages!;
            }
            if (hookDecision.modifiedSystemPrompt != null) {
              callSystemPrompt = hookDecision.modifiedSystemPrompt!;
            }
          }

          _log('Generating LLM response (step ${stepIdx + 1})...');
          final int maxAttempts = maxLlmRetries < 0 ? 1 : maxLlmRetries + 1;
          LLMResponse? turnResponse;
          for (int attempt = 1; attempt <= maxAttempts; attempt++) {
            if (_cancelTokens[agentKey] == true) break;
            try {
              if (agent.llmConfig.useStreaming || agent.llmConfig.isSlm) {
                final textBuffer = StringBuffer();
                LLMResponse? finalResponse;
                final configuredTimeout = agent.llmConfig.timeout;
                final effectiveInterChunkTimeout = streamInterChunkTimeout ??
                    (configuredTimeout < defaultStreamInterChunkTimeout
                        ? configuredTimeout
                        : defaultStreamInterChunkTimeout);
                final stream = _withStallTimeout(
                  LLMService.generateStream(
                    config: agent.llmConfig,
                    messages: requestMsgs,
                    tools: mcpTools,
                    systemPrompt: callSystemPrompt,
                  ),
                  firstTokenTimeout: configuredTimeout,
                  interChunkTimeout: effectiveInterChunkTimeout,
                );
                await for (final chunk in stream) {
                  if (_cancelTokens[agentKey] == true) break;
                  if (chunk.statusMessage != null &&
                      chunk.statusMessage!.isNotEmpty) {
                    _log(chunk.statusMessage!);
                    emit(AgentLogEvent(chunk.statusMessage!));
                  }
                  if (chunk.textDelta.isNotEmpty) {
                    textBuffer.write(chunk.textDelta);
                    emit(AgentTextChunkEvent(chunk.textDelta));
                  }
                  if (chunk.isDone) {
                    finalResponse =
                        chunk.finalResponse ??
                        LLMResponse(text: textBuffer.toString());
                  }
                }
                if (_cancelTokens[agentKey] == true) break;
                if (finalResponse == null) {
                  throw IncompleteStreamException(
                    'LLM stream ended abruptly without a completion marker',
                    partialText: textBuffer.toString(),
                  );
                }
                turnResponse = finalResponse;
              } else {
                turnResponse = await LLMService.generate(
                  config: agent.llmConfig,
                  messages: requestMsgs,
                  tools: mcpTools,
                  systemPrompt: callSystemPrompt,
                ).timeout(agent.llmConfig.timeout);
              }
              break;
            } catch (e) {
              if (_cancelTokens[agentKey] == true) break;
              if (attempt < maxAttempts && _isRetryableLlmError(e)) {
                LLMService.clearCache();
                final retryMsg =
                    'LLM request stalled/failed — retrying (attempt ${attempt + 1}/$maxAttempts)...';
                _log('$retryMsg ($e)');
                emit(AgentLogEvent(retryMsg));
                final delay = llmRetryBaseDelay * (1 << (attempt - 1));
                if (delay > Duration.zero) {
                  await Future<void>.delayed(delay);
                }
                continue;
              }
              rethrow;
            }
          }

          if (_cancelTokens[agentKey] == true || turnResponse == null) break;
          final LLMResponse response = turnResponse;

          // After model call hook execution
          for (final hook in allHooks) {
            await hook.afterModelCall(
              ModelResultHookContext(
                response: response,
                agentKey: agentKey,
              ),
            );
          }

          // Emit token usage metrics
          if (response.usage != null) {
            emit(
              AgentUsageEvent(
                promptTokens: response.usage!.promptTokens,
                completionTokens: response.usage!.completionTokens,
                totalTokens: response.usage!.totalTokens,
              ),
            );
          } else {
            // Estimate tokens (approx 4 chars/token) if provider didn't return usage
            final inChars = requestMsgs.map((m) => m.content.length).fold(0, (a, b) => a + b) + effectiveSystem.length;
            final outChars = response.text.length + (response.toolCalls.isNotEmpty ? 100 : 0);
            final pTokens = (inChars / 4).ceil();
            final cTokens = (outChars / 4).ceil();
            emit(
              AgentUsageEvent(
                promptTokens: pTokens,
                completionTokens: cTokens,
                totalTokens: pTokens + cTokens,
              ),
            );
          }

          if (response.toolCalls.isEmpty) {
            final isLengthTruncated =
                response.finishReason == 'length' ||
                response.finishReason == 'max_tokens';
            if (response.text.trim().isEmpty && isLengthTruncated) {
              final warningMsg =
                  '⚠️ Response truncated (finish_reason=${response.finishReason}): model exhausted max_tokens${response.hadReasoning ? ' during internal reasoning' : ''} before emitting a reply or tool call. Increase max_tokens or lower reasoning_effort.';
              _log(warningMsg);
              emit(AgentLogEvent(warningMsg));
              onLog?.call(warningMsg);

              if (!retriedLengthTruncation) {
                retriedLengthTruncation = true;
                transientLengthNudge =
                    'Your previous response hit the output token limit before producing a reply or tool call. Keep internal reasoning very brief and immediately output your next tool call or final answer now.';
                continueLoop = true;
                continue;
              }

              final textMsg = ChatMessage(
                id: _uuid.v4(),
                content: warningMsg,
                role: ChatRole.assistant,
                timestamp: DateTime.now(),
              );
              messages.add(textMsg);
              stepNewMsgs.add(textMsg);

              final promptForEvent = prompt.isNotEmpty
                  ? prompt
                  : '[tool result]';
              emit(
                AgentAssistantResultEvent(
                  prompt: promptForEvent,
                  response: warningMsg,
                ),
              );
              onAssistantResult?.call(promptForEvent, warningMsg);

              lastResponse = warningMsg;
              continueLoop = false;
              continue;
            }

            final replyText = response.text.trim().isNotEmpty
                ? response.text
                : (toolIterationCount > 0
                    ? 'Completed tool executions.'
                    : 'The model returned an empty response.');
            final textMsg = ChatMessage(
              id: _uuid.v4(),
              content: replyText,
              role: ChatRole.assistant,
              timestamp: DateTime.now(),
            );
            messages.add(textMsg);
            stepNewMsgs.add(textMsg);

            final promptForEvent = prompt.isNotEmpty
                ? prompt
                : '[tool result]';
            emit(
              AgentAssistantResultEvent(
                prompt: promptForEvent,
                response: replyText,
              ),
            );
            onAssistantResult?.call(promptForEvent, replyText);

            _log('Assistant Response: $replyText');
            lastResponse = replyText;
            final hasSteer =
                _pendingSteerMessages[agentKey]?.isNotEmpty ?? false;
            continueLoop = hasSteer;
          } else {
            final call = response.toolCalls.first;
            _log(
              'Tool Call: ${call.name} with args: ${jsonEncode(call.arguments)}',
            );

            toolIterationCount++;
            final loopEval = loopGuard.evaluate(call.name, call.arguments);

            if (loopEval.action == LoopAction.block) {
              final blockText = loopEval.message ??
                  '⛔ [EXECUTION BLOCKED]: Infinite tool loop detected. Tool "${call.name}" was invoked ${loopEval.repeatCount} times consecutively with identical parameters without making progress. Execution halted. Please analyze why this failed and summarize your answer to the user.';
              _log('⛔ Loop guard blocked tool call: ${call.name} (${loopEval.repeatCount}x)');
              emit(AgentLogEvent(blockText));
              onLog?.call(blockText);

              final blockMsg = ChatMessage(
                id: call.id,
                content: blockText,
                role: ChatRole.tool,
                type: MessageType.toolResponse,
                toolName: call.name,
                toolResult: MCPToolResult.error(blockText),
                timestamp: DateTime.now(),
              );
              messages.add(blockMsg);
              stepNewMsgs.add(blockMsg);

              forceNoToolCalls = true;
              forcedNoToolHint = blockText;
              continueLoop = true;
              continue;
            }

            final hasDuplicateId = executedIds.contains(call.id);

            if (hasDuplicateId) {
              String previousResult = messages
                  .lastWhere(
                    (m) => m.role == ChatRole.tool && m.toolName == call.name,
                    orElse: () => ChatMessage(
                      id: '',
                      content: '',
                      role: ChatRole.tool,
                      timestamp: DateTime.now(),
                    ),
                  )
                  .content;

              if (previousResult.trim().startsWith('{')) {
                try {
                  final decoded = jsonDecode(previousResult);
                  if (decoded is Map && decoded.containsKey('tool_result')) {
                    previousResult = decoded['tool_result'].toString();
                  }
                } catch (_) {}
              }

              final loopCorrectionText =
                  'The tool "${call.name}" with call ID "${call.id}" was already executed. '
                  'Previous result: $previousResult';

              final dupMsg = ChatMessage(
                id: call.id,
                content: agent.llmConfig.provider == LlmProvider.ollama
                    ? jsonEncode({
                        'tool': call.name,
                        'id': call.id,
                        'tool_executed': true,
                        'tool_result': loopCorrectionText,
                      })
                    : loopCorrectionText,
                role: ChatRole.tool,
                type: MessageType.toolResponse,
                toolName: call.name,
                toolResult: MCPToolResult(
                  content: [MCPContent(type: 'text', text: loopCorrectionText)],
                  isError: false,
                ),
                timestamp: DateTime.now(),
              );
              messages.add(dupMsg);
              stepNewMsgs.add(dupMsg);

              continueLoop = true;
              continue;
            }

            executedIds.add(call.id);

            // If the model produced reasoning/speech text together with the tool call,
            // preserve it in message history so models (like DeepSeek) don't repeat it.
            if (response.text.trim().isNotEmpty) {
              final thoughtText = response.text.trim();
              final textMsg = ChatMessage(
                id: _uuid.v4(),
                content: thoughtText,
                role: ChatRole.assistant,
                timestamp: DateTime.now(),
              );
              messages.add(textMsg);
              stepNewMsgs.add(textMsg);
              _log('Assistant commentary: $thoughtText');
            }

            // Add tool call message
            final callMsg = ChatMessage(
              id: call.id,
              content:
                  'Calling tool: ${call.name} with args: ${jsonEncode(call.arguments)}',
              role: ChatRole.assistant,
              type: MessageType.toolCall,
              toolName: call.name,
              toolArguments: call.arguments,
              thoughtSignature: call.thoughtSignature,
              timestamp: DateTime.now(),
            );
            messages.add(callMsg);
            stepNewMsgs.add(callMsg);
            final logMessage =
                'Calling tool: ${call.name} with args: ${jsonEncode(call.arguments)}';
            emit(AgentLogEvent(logMessage));
            onLog?.call(logMessage);

            // Determine risk level
            final localMatch = localTools
                .where((t) => t.name == call.name)
                .toList();
            final riskLevel = localMatch.isNotEmpty
                ? localMatch.first.riskLevel
                : ToolRiskLevel.network;

            // Agent Hook interceptor (beforeToolCall)
            Map<String, dynamic> toolArgs = Map<String, dynamic>.from(call.arguments);
            bool toolDenied = false;
            String? toolDenialReason;

            for (final hook in allHooks) {
              final decision = await hook.beforeToolCall(
                ToolCallHookContext(
                  toolName: call.name,
                  arguments: toolArgs,
                  riskLevel: riskLevel,
                  agentKey: agentKey,
                  stepIndex: stepIdx,
                  messages: List.unmodifiable(messages),
                ),
              );
              if (decision.isDenied) {
                toolDenied = true;
                toolDenialReason = decision.denialReason ??
                    'Tool execution of "${call.name}" was blocked by policy.';
                break;
              }
              if (decision.modifiedArguments != null) {
                toolArgs = decision.modifiedArguments!;
              }
            }

            if (toolDenied) {
              final rejectMsg = toolDenialReason!;
              emit(AgentLogEvent(rejectMsg));
              onLog?.call(rejectMsg);

              final resMsg = ChatMessage(
                id: call.id,
                content: rejectMsg,
                role: ChatRole.tool,
                type: MessageType.toolResponse,
                toolName: call.name,
                toolResult: MCPToolResult.error(rejectMsg),
                timestamp: DateTime.now(),
              );
              messages.add(resMsg);
              stepNewMsgs.add(resMsg);
              continueLoop = true;
              continue;
            }

            // Human-in-the-loop approval check
            if (onToolApproval != null) {
              final approved = await onToolApproval(
                toolName: call.name,
                parameters: toolArgs,
                riskLevel: riskLevel,
              );
              if (!approved) {
                final rejectMsg =
                    'Tool execution of "${call.name}" was REJECTED by user.';
                emit(AgentLogEvent(rejectMsg));
                onLog?.call(rejectMsg);

                final resMsg = ChatMessage(
                  id: call.id,
                  content: rejectMsg,
                  role: ChatRole.tool,
                  type: MessageType.toolResponse,
                  toolName: call.name,
                  toolResult: MCPToolResult.error(rejectMsg),
                  timestamp: DateTime.now(),
                );
                messages.add(resMsg);
                stepNewMsgs.add(resMsg);
                continueLoop = true;
                continue;
              }
            }

                        // Execute tool
            MCPToolResult result;
            try {
              if (localMatch.isNotEmpty) {
                final localTool = localMatch.first;
                if (localTool is GenerateImageTool) {
                  result = await localTool.executeWithFallbackConfig(
                    toolArgs,
                    agent.llmConfig,
                  );
                } else {
                  result = await localTool.execute(toolArgs);
                }
              } else {
                result = await mcpManager.callTool(call.name, toolArgs);
              }
            } catch (e) {
              result = MCPToolResult.error('Tool execution error for "${call.name}": $e');
            }

            // Agent Hook interceptor (afterToolCall)
            for (final hook in allHooks) {
              await hook.afterToolCall(
                ToolResultHookContext(
                  toolName: call.name,
                  arguments: toolArgs,
                  result: result,
                  agentKey: agentKey,
                ),
              );
            }

            final responseContentText = result.content
                .where((c) => c.type == 'text')
                .map((c) => c.text ?? '')
                .join('\n');

            String finalContentText = responseContentText;
            if (loopEval.action == LoopAction.warn && loopEval.message != null) {
              finalContentText = '$finalContentText\n\n${loopEval.message}';
              emit(AgentLogEvent(loopEval.message!));
              onLog?.call(loopEval.message!);
            }

            final String finalContent;
            if (agent.llmConfig.provider == LlmProvider.ollama) {
              finalContent = jsonEncode({
                'tool': call.name,
                'id': call.id,
                'tool_executed': true,
                'tool_result': finalContentText.isNotEmpty
                    ? finalContentText
                    : 'Executed.',
              });
            } else {
              finalContent = finalContentText.isNotEmpty
                  ? finalContentText
                  : 'Executed.';
            }

            final resMsg = ChatMessage(
              id: call.id,
              content: finalContent,
              role: ChatRole.tool,
              type: MessageType.toolResponse,
              toolName: call.name,
              toolResult: result,
              timestamp: DateTime.now(),
            );
            messages.add(resMsg);
            stepNewMsgs.add(resMsg);

            emit(
              AgentToolResultEvent(
                toolName: call.name,
                parameters: toolArgs,
                result: responseContentText,
              ),
            );
            onToolResult?.call(call.name, toolArgs, responseContentText);
            _log('Tool Result: $responseContentText');

            drainSteerMessages();

            final bool shouldStop =
                step.stopAfterToolCall || nextNeedsToolResult || result.requestStop;
            if (shouldStop) {
              continueLoop = false;
            }
          }
        }

        // ── Capture step output ──────────────────────────
        final toolTexts = stepNewMsgs
            .where((m) => m.role == ChatRole.tool && m.content.isNotEmpty)
            .map((m) {
              if (m.content.trim().startsWith('{')) {
                try {
                  final decoded = jsonDecode(m.content);
                  if (decoded is Map && decoded.containsKey('tool_result')) {
                    return decoded['tool_result'].toString();
                  }
                } catch (_) {}
              }
              return m.content;
            })
            .join('\n\n');

        final assistantTexts = stepNewMsgs
            .where(
              (m) =>
                  m.role == ChatRole.assistant &&
                  m.content.isNotEmpty &&
                  m.type != MessageType.toolCall,
            )
            .map((m) => m.content)
            .join('\n\n');

        final stepOutput = toolTexts.isNotEmpty
            ? toolTexts
            : (assistantTexts.isNotEmpty ? assistantTexts : null);

        if (stepOutput != null) {
          lastTaskResult = stepOutput;
          if (nextNeedsToolResult) {
            lastToolOutput = stepOutput;
          }
        }
      }

      // ── Final result ────────────────────────────────────
      _statuses[agentKey] = AgentStatus.finished;
      if (lastResponse.trim().isEmpty) {
        for (final m in messages.reversed) {
          if (m.role == ChatRole.assistant && m.content.trim().isNotEmpty) {
            lastResponse = m.content;
            break;
          }
        }
      }
      emit(AgentFinalResultEvent(lastResponse, messages: List.unmodifiable(messages)));
      onFinalResult?.call(lastResponse);

      _log(
        'Agent "${agent.name}" completed. Final response: ${lastResponse.length} chars',
      );

      return lastResponse;
    } catch (e, stack) {
      _statuses[agentKey] = AgentStatus.error;
      emit(AgentErrorEvent(e));
      onError?.call(e);
      _log('Agent "${agent.name}" failed: $e\n$stack');
      rethrow;
    } finally {
      _pendingSteerMessages.remove(agentKey);
      // Clean up MCP connections
      final manager = _mcpManagers.remove(agentKey);
      if (manager != null) {
        await manager.disconnectAll();
        manager.dispose();
      }
    }
  }
}
