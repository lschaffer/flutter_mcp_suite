import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'src/utils/platform_io/platform_io.dart';
import 'src/models/queued_prompt.dart';
import 'src/models/skill_def.dart';
import 'src/models/system_prompt_template.dart';
import 'src/models/workflow_def.dart';
import 'src/utils/mime_utils.dart';
import 'src/services/embedded_llm/embedded_llm_driver.dart';
import 'src/skills/file_system_skill_storage_adapter.dart';
import 'src/skills/web_skill_storage_adapter.dart';
import 'src/models/sub_agent_execution.dart';
import 'src/eval/eval_controller.dart';
import 'src/utils/image_optimizer.dart';
import 'src/services/flutter_token_store.dart';
import 'src/services/model_pricing_service.dart';
import 'src/services/tool_permission_service.dart';

/// Abstract delegate for storing and loading LLM configuration, server registry, and saved setups.
abstract class McpPlaygroundStorageDelegate {
  /// Saves the active LLM configuration.
  Future<void> saveLlmConfig(LlmConfig config);

  /// Loads the saved LLM configuration.
  Future<LlmConfig?> loadLlmConfig();

  /// Saves the list of registered MCP servers.
  Future<void> saveServers(List<McpServerConfig> servers);

  /// Loads the list of registered MCP servers.
  Future<List<McpServerConfig>> loadServers();

  /// Saves the list of user-created configuration setups.
  Future<void> saveSetups(List<SavedPlaygroundSetup> setups);

  /// Loads the list of user-created configuration setups.
  Future<List<SavedPlaygroundSetup>> loadSetups();

  /// Saves the list of skills.
  Future<void> saveSkills(List<SkillDef> skills) async {}

  /// Loads the list of skills.
  Future<List<SkillDef>> loadSkills() async => [];

  /// Saves the list of saved workflows.
  Future<void> saveWorkflows(List<PlaygroundWorkflow> workflows) async {}

  /// Loads the list of saved workflows.
  Future<List<PlaygroundWorkflow>> loadWorkflows() async => [];

  /// Saves the active enabled tool names.
  Future<void> saveEnabledTools(Set<String> tools) async {}

  /// Loads the saved enabled tool names.
  Future<Set<String>> loadEnabledTools() async => {};

  /// Saves the set of initialized client IDs.
  Future<void> saveInitializedClients(Set<String> clients) async {}

  /// Loads the set of initialized client IDs.
  Future<Set<String>> loadInitializedClients() async => {};

  /// Saves cached tools list for a server ID.
  Future<void> saveCachedServerTools(
    String serverId,
    List<MCPTool> tools,
  ) async {}

  /// Loads cached tools list for a server ID.
  Future<List<MCPTool>> loadCachedServerTools(String serverId) async => [];

  /// Saves the remote MCP server catalog response.
  Future<void> saveServerCatalog(String catalogJson) async {}

  /// Loads the saved server catalog response.
  Future<String?> loadServerCatalog() async => null;

  /// Saves the remote MCP server catalog timestamp.
  Future<void> saveServerCatalogTimestamp(int timestamp) async {}

  /// Loads the saved server catalog timestamp.
  Future<int?> loadServerCatalogTimestamp() async => null;

  /// Saves the root directory path for skill ZIP storage (desktop/mobile).
  Future<void> saveSkillsRootPath(String path) async {}

  /// Loads the root directory path for skill ZIP storage.
  Future<String?> loadSkillsRootPath() async => null;

  /// Saves the list of configured LLM profiles.
  Future<void> saveLlmConfigs(
    List<LlmConfig> configs, {
    String? selectedId,
  }) async {}

  /// Loads the saved list of configured LLM profiles and the selected profile ID.
  Future<({List<LlmConfig> configs, String? selectedId})?>
  loadLlmConfigs() async => null;

  /// Saves the global tool delivery strategy and execution rules.
  Future<void> saveToolStrategy({
    required String strategy,
    required bool injectRules,
    required String filterSource,
  }) async {}

  /// Loads the saved tool delivery strategy and execution rules.
  Future<({String strategy, bool injectRules, String filterSource})?>
  loadToolStrategy() async => null;
}

/// A default implementation of [McpPlaygroundStorageDelegate] using SharedPreferences.
class SharedPreferencesStorageDelegate implements McpPlaygroundStorageDelegate {
  static const _kLlm = 'mcp_playground_llm_config';
  static const _kLlmProfiles = 'mcp_playground_llm_profiles';
  static const _kSelectedLlmId = 'mcp_playground_selected_llm_id';
  static const _kToolDeliveryStrategy = 'mcp_playground_tool_delivery_strategy';
  static const _kInjectToolCallingRules =
      'mcp_playground_inject_tool_calling_rules';
  static const _kToolFilteringLlmSource =
      'mcp_playground_tool_filtering_llm_source';
  static const _kServers = 'mcp_playground_servers';
  static const _kSetups = 'mcp_playground_saved_setups';
  static const _kSkills = 'mcp_playground_skills_list';
  static const _kWorkflows = 'mcp_playground_workflows_list';
  static const _kEnabledTools = 'mcp_playground_enabled_tools';
  static const _kInitializedClients = 'mcp_playground_initialized_clients';
  static const _kCachedServerTools = 'mcp_playground_cached_server_tools';

  SharedPreferences? _cachedPrefs;

  Future<SharedPreferences> get _instance async =>
      _cachedPrefs ??= await SharedPreferences.getInstance();

  @override
  Future<void> saveLlmConfig(LlmConfig config) async {
    final prefs = await _instance;
    await prefs.setString(_kLlm, jsonEncode(config.toJson()));
  }

  @override
  Future<LlmConfig?> loadLlmConfig() async {
    final prefs = await _instance;
    final raw = prefs.getString(_kLlm);
    if (raw == null || raw.isEmpty) return null;
    try {
      return LlmConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveLlmConfigs(
    List<LlmConfig> configs, {
    String? selectedId,
  }) async {
    final prefs = await _instance;
    final list = configs.map((c) => c.toJson()).toList();
    await prefs.setString(_kLlmProfiles, jsonEncode(list));
    if (selectedId != null) {
      await prefs.setString(_kSelectedLlmId, selectedId);
    }
  }

  @override
  Future<({List<LlmConfig> configs, String? selectedId})?>
  loadLlmConfigs() async {
    final prefs = await _instance;
    final raw = prefs.getString(_kLlmProfiles);
    final sel = prefs.getString(_kSelectedLlmId);
    if (raw == null || raw.isEmpty) return null;
    try {
      final list = jsonDecode(raw) as List;
      final configs = list
          .map((item) => LlmConfig.fromJson(item as Map<String, dynamic>))
          .toList();
      return (configs: configs, selectedId: sel);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveToolStrategy({
    required String strategy,
    required bool injectRules,
    required String filterSource,
  }) async {
    final prefs = await _instance;
    await prefs.setString(_kToolDeliveryStrategy, strategy);
    await prefs.setBool(_kInjectToolCallingRules, injectRules);
    await prefs.setString(_kToolFilteringLlmSource, filterSource);
  }

  @override
  Future<({String strategy, bool injectRules, String filterSource})?>
  loadToolStrategy() async {
    final prefs = await _instance;
    final strategy = prefs.getString(_kToolDeliveryStrategy);
    final inject = prefs.getBool(_kInjectToolCallingRules);
    final filter = prefs.getString(_kToolFilteringLlmSource);
    if (strategy == null && inject == null && filter == null) return null;
    return (
      strategy: strategy ?? 'auto',
      injectRules: inject ?? true,
      filterSource: filter ?? 'llm1',
    );
  }

  @override
  Future<void> saveServers(List<McpServerConfig> servers) async {
    final prefs = await _instance;
    final list = servers.map((s) => s.toJson()).toList();
    await prefs.setString(_kServers, jsonEncode(list));
  }

  @override
  Future<List<McpServerConfig>> loadServers() async {
    final prefs = await _instance;
    final raw = prefs.getString(_kServers);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((item) => McpServerConfig.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveSetups(List<SavedPlaygroundSetup> setups) async {
    final prefs = await _instance;
    final list = setups.map((s) => s.toJson()).toList();
    await prefs.setString(_kSetups, jsonEncode(list));
  }

  @override
  Future<List<SavedPlaygroundSetup>> loadSetups() async {
    final prefs = await _instance;
    final raw = prefs.getString(_kSetups);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map(
            (item) =>
                SavedPlaygroundSetup.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveSkills(List<SkillDef> skills) async {
    final prefs = await _instance;
    final list = skills.map((s) => s.toJson()).toList();
    await prefs.setString(_kSkills, jsonEncode(list));
  }

  @override
  Future<List<SkillDef>> loadSkills() async {
    final prefs = await _instance;
    final raw = prefs.getString(_kSkills);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((item) => SkillDef.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveWorkflows(List<PlaygroundWorkflow> workflows) async {
    final prefs = await _instance;
    final list = workflows.map((w) => w.toJson()).toList();
    await prefs.setString(_kWorkflows, jsonEncode(list));
  }

  @override
  Future<List<PlaygroundWorkflow>> loadWorkflows() async {
    final prefs = await _instance;
    final raw = prefs.getString(_kWorkflows);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map(
            (item) => PlaygroundWorkflow.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveEnabledTools(Set<String> tools) async {
    final prefs = await _instance;
    await prefs.setStringList(_kEnabledTools, tools.toList());
  }

  @override
  Future<Set<String>> loadEnabledTools() async {
    final prefs = await _instance;
    final list = prefs.getStringList(_kEnabledTools);
    return list?.toSet() ?? {};
  }

  @override
  Future<void> saveInitializedClients(Set<String> clients) async {
    final prefs = await _instance;
    await prefs.setStringList(_kInitializedClients, clients.toList());
  }

  @override
  Future<Set<String>> loadInitializedClients() async {
    final prefs = await _instance;
    final list = prefs.getStringList(_kInitializedClients);
    return list?.toSet() ?? {};
  }

  @override
  Future<void> saveCachedServerTools(
    String serverId,
    List<MCPTool> tools,
  ) async {
    final prefs = await _instance;
    final list = tools.map((t) => t.toJson()).toList();
    await prefs.setString('${_kCachedServerTools}_$serverId', jsonEncode(list));
  }

  @override
  Future<List<MCPTool>> loadCachedServerTools(String serverId) async {
    final prefs = await _instance;
    final raw = prefs.getString('${_kCachedServerTools}_$serverId');
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((item) => MCPTool.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveServerCatalog(String catalogJson) async {
    final prefs = await _instance;
    await prefs.setString('mcp_playground_server_catalog', catalogJson);
  }

  @override
  Future<String?> loadServerCatalog() async {
    final prefs = await _instance;
    return prefs.getString('mcp_playground_server_catalog');
  }

  @override
  Future<void> saveServerCatalogTimestamp(int timestamp) async {
    final prefs = await _instance;
    await prefs.setInt('mcp_playground_server_catalog_ts', timestamp);
  }

  @override
  Future<int?> loadServerCatalogTimestamp() async {
    final prefs = await _instance;
    return prefs.getInt('mcp_playground_server_catalog_ts');
  }

  @override
  Future<void> saveSkillsRootPath(String path) async {
    final prefs = await _instance;
    await prefs.setString('mcp_playground_skills_root_path', path);
  }

  @override
  Future<String?> loadSkillsRootPath() async {
    final prefs = await _instance;
    return prefs.getString('mcp_playground_skills_root_path');
  }
}

/// Controller managing the state of the AI Agent Playground, chat messages, active tool loop execution, and server manager.
class PlaygroundController extends ChangeNotifier {
  final List<ChatMessage> _messages = [];
  LlmConfig _llmConfig;
  final List<McpServerConfig> _servers = [];
  final List<McpLocalTool> _localTools = [];
  final McpPlaygroundStorageDelegate _storage;

  bool _loading = false;
  bool _generating = false;
  bool _cancelRequested = false;
  bool _isDisposed = false;
  String? _errorMessage;
  bool _stopAfterToolCall = false;
  final Set<String> _enabledToolNames = {};
  final Set<String> _initializedClientIds = {};
  final bool enableLogging;

  /// Optional builder to customize rendering of chat bubble message contents dynamically.
  Widget? Function(BuildContext context, ChatMessage message)?
  messageContentBuilder;

  /// Optional callback for extracting plain text from non-text binary
  /// attachments (e.g. `.pdf`, `.docx`, `.xlsx`) before sending to the LLM.
  Future<String?> Function(MessageAttachment attachment)?
  attachmentTextExtractor;

  /// Optional decoration (e.g. background image, gradient, or color) for the chat/conversation view.
  Decoration? chatBackgroundDecoration;

  /// Whether to display the default welcome/empty state widget when there are no messages.
  /// Defaults to true. Set to false to show a clean background (e.g. background image without text).
  bool showEmptyChatState = true;

  /// Optional custom builder for the empty chat state.
  /// If provided, this overrides the default welcome/empty state widget.
  Widget Function(BuildContext context)? emptyChatBuilder;

  /// Updates the chat background decoration and notifies listeners.
  void setChatBackgroundDecoration(Decoration? decoration) {
    chatBackgroundDecoration = decoration;
    notifyListeners();
  }

  /// Sets whether the empty chat state text/icon should be displayed and notifies listeners.
  void setShowEmptyChatState(bool show) {
    showEmptyChatState = show;
    notifyListeners();
  }

  /// Sets a custom builder for the empty chat state and notifies listeners.
  void setEmptyChatBuilder(Widget Function(BuildContext context)? builder) {
    emptyChatBuilder = builder;
    notifyListeners();
  }

  /// Convenience helper to set a chat background image with optional fitting, opacity, and text suppression.
  void setChatBackgroundImage(
    ImageProvider image, {
    BoxFit fit = BoxFit.cover,
    Alignment alignment = Alignment.center,
    ColorFilter? colorFilter,
    double opacity = 1.0,
    bool showEmptyText = true,
  }) {
    chatBackgroundDecoration = BoxDecoration(
      image: DecorationImage(
        image: image,
        fit: fit,
        alignment: alignment,
        colorFilter: colorFilter,
        opacity: opacity,
      ),
    );
    showEmptyChatState = showEmptyText;
    notifyListeners();
  }

  // ── Execution limits & Tool loop guard ────────────────────────────
  /// Maximum number of tool call iterations per user turn (default 30, 0 = unlimited).
  int _maxToolIterations = 30;

  /// Maximum session conversation turns before auto-rotation (default 500).
  int _maxTurns = 500;

  /// Restricts maximum conversational turns in a session (default 0 = unlimited).
  int _turnLimit = 0;

  /// Optional callback invoked when max conversation turns are reached for session rotation.
  VoidCallback? onSessionRotate;

  /// Counts tool call iterations in the current request.
  int _toolIterationCount = 0;

  /// When true, the next LLM call must NOT receive any tool definitions
  /// so the model is forced to produce a final text answer.
  bool _forceNoToolCallsNextTurn = false;

  /// Hint message injected alongside the forced no-tools turn.
  String? _forcedNoToolHintNextTurn;

  /// Live server-side streaming status (e.g. Hypura prefill progress or reasoning heartbeat).
  String? _streamingStatus;

  /// Live status message emitted during streaming before the first content token.
  String? get streamingStatus => _streamingStatus;

  /// Updates the live streaming status banner (e.g. when an external
  /// controller such as `McpA2uiChatController` is streaming Hypura prefill
  /// progress or model reasoning heartbeats).
  void updateStreamingStatus(String? status) {
    final normalized = (status != null && status.trim().isNotEmpty)
        ? status.trim()
        : null;
    if (_streamingStatus == normalized || _isDisposed) return;
    _streamingStatus = normalized;
    notifyListeners();
  }

  // ── Local Claude Code CLI Engine (Desktop-Only) ───────────────
  ClaudeCodeService? _claudeCodeService;
  bool _ownsClaudeCodeService = false;
  StreamSubscription<ClaudeCodeEvent>? _claudeEventsSub;
  Completer<void>? _activeClaudeTurn;
  ClaudeRateLimitInfo? _claudeRateLimit;
  List<ClaudeModelOption> _claudeModels =
      List<ClaudeModelOption>.from(kFallbackClaudeModels);
  int _claudeToolsCount = 0;
  String? _claudeActiveModel;
  bool? _claudeLoggedIn;
  String? _claudeCliVersion;
  String? _claudeCliDetectedPath;
  int _claudePromptTokens = 0;
  int _claudeCompletionTokens = 0;
  int _claudeTotalTokens = 0;
  double? _claudeEstimatedCostUsd;
  bool _claudeCliMissingPromptPending = false;
  List<ClaudeBackgroundTaskInfo> _claudeBackgroundTasks = const [];

  /// Active background tasks currently running inside Claude Code CLI.
  List<ClaudeBackgroundTaskInfo> get claudeBackgroundTasks =>
      List.unmodifiable(_claudeBackgroundTasks);

  /// Triggers a manual continuation turn after Claude Code background tasks finish.
  Future<void> continueClaudeBackgroundTasks() async {
    if (_generating || !isClaudeCodeActive) return;
    await sendMessage(
      'Continue reviewing the completed background task outputs.',
    );
  }

  // ── Prompt Queue & Mid-Turn Steering (Todo #34) ────────────────
  final List<QueuedPrompt> _promptQueue = [];
  final List<ChatMessage> _pendingSteerMessages = [];
  bool _steerInterruptRequested = false;

  /// Prompts queued to run automatically after the active turn finishes.
  List<QueuedPrompt> get promptQueue => List.unmodifiable(_promptQueue);

  /// Appends a follow-up prompt (with optional attachments/parts) to the queue.
  QueuedPrompt enqueuePrompt(
    String text, {
    List<MessageAttachment>? attachments,
    List<ChatContentPart>? parts,
  }) {
    final item = QueuedPrompt(
      id: _uuid.v4(),
      text: text,
      attachments: attachments != null
          ? List<MessageAttachment>.unmodifiable(attachments)
          : const [],
      parts: parts != null
          ? List<ChatContentPart>.unmodifiable(parts)
          : const [],
      createdAt: DateTime.now(),
    );
    _promptQueue.add(item);
    notifyListeners();
    return item;
  }

  /// Moves a queued prompt one slot earlier in execution order.
  void moveQueuedPromptUp(String id) {
    final idx = _promptQueue.indexWhere((q) => q.id == id);
    if (idx <= 0) return;
    final item = _promptQueue.removeAt(idx);
    _promptQueue.insert(idx - 1, item);
    notifyListeners();
  }

  /// Moves a queued prompt one slot later in execution order.
  void moveQueuedPromptDown(String id) {
    final idx = _promptQueue.indexWhere((q) => q.id == id);
    if (idx == -1 || idx >= _promptQueue.length - 1) return;
    final item = _promptQueue.removeAt(idx);
    _promptQueue.insert(idx + 1, item);
    notifyListeners();
  }

  /// Reorders a queued prompt from [oldIndex] to [newIndex].
  void reorderQueuedPrompt(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _promptQueue.length) return;
    var target = newIndex;
    if (oldIndex < target) target -= 1;
    if (target < 0 || target >= _promptQueue.length || target == oldIndex) {
      return;
    }
    final item = _promptQueue.removeAt(oldIndex);
    _promptQueue.insert(target, item);
    notifyListeners();
  }

  /// Removes a single queued prompt by [id].
  void removeQueuedPrompt(String id) {
    final before = _promptQueue.length;
    _promptQueue.removeWhere((q) => q.id == id);
    if (_promptQueue.length != before) {
      notifyListeners();
    }
  }

  /// Removes all queued prompts.
  void clearPromptQueue() {
    if (_promptQueue.isEmpty) return;
    _promptQueue.clear();
    notifyListeners();
  }

  /// Immediately sends (or mid-turn steers) the queued prompt matching [id].
  Future<void> sendQueuedPromptNow(String id) async {
    final idx = _promptQueue.indexWhere((q) => q.id == id);
    if (idx == -1) return;
    final item = _promptQueue.removeAt(idx);
    notifyListeners();

    if (!_generating) {
      if (item.parts.isNotEmpty) {
        _pendingParts.addAll(item.parts);
      }
      await sendMessage(
        item.text,
        attachments: item.attachments.isNotEmpty ? item.attachments : null,
      );
      return;
    }

    final steerMsg = ChatMessage(
      id: _uuid.v4(),
      content: item.text,
      role: ChatRole.user,
      timestamp: DateTime.now(),
      attachments: item.attachments.isNotEmpty ? item.attachments : null,
      parts: item.parts.isNotEmpty ? item.parts : null,
    );

    void insertBeforeEmptyTrailingAssistant(ChatMessage msg) {
      if (_messages.isNotEmpty &&
          _messages.last.role == ChatRole.assistant &&
          _messages.last.type == MessageType.text &&
          _messages.last.content.isEmpty) {
        _messages.insert(_messages.length - 1, msg);
      } else {
        _messages.add(msg);
      }
    }

    if (isClaudeCodeActive) {
      final images = <({String mimeType, String base64Data})>[];
      for (final att in item.attachments) {
        if (att.bytes != null && ImageOptimizer.isImageMime(att.mimeType)) {
          images.add((
            mimeType: att.mimeType,
            base64Data: base64Encode(att.bytes!),
          ));
        }
      }
      final steered = claudeCodeService.steerPrompt(
        item.text,
        images: images,
      );
      if (steered) {
        insertBeforeEmptyTrailingAssistant(steerMsg);
        _log('[Steer] Sent mid-turn Claude Code frame: ${item.text}');
        notifyListeners();
      } else {
        // Turn already finished — queue/dispatch normally.
        enqueuePrompt(
          item.text,
          attachments: item.attachments,
          parts: item.parts,
        );
      }
      return;
    }

    insertBeforeEmptyTrailingAssistant(steerMsg);
    _pendingSteerMessages.add(steerMsg);
    _steerInterruptRequested = true;
    _log('[Steer] Injected mid-turn user message: ${item.text}');
    notifyListeners();
  }

  /// True when a `CLAUDE_NOT_FOUND` error occurred and the UI should offer
  /// the missing-CLI install prompt.
  bool get claudeCliMissingPromptPending => _claudeCliMissingPromptPending;

  /// Consumes and resets [claudeCliMissingPromptPending], returning `true` if
  /// the prompt was pending.
  bool consumeClaudeCliMissingPrompt() {
    final pending = _claudeCliMissingPromptPending;
    _claudeCliMissingPromptPending = false;
    return pending;
  }

  /// True when the active LLM profile uses the local Claude Code CLI engine.
  bool get isClaudeCodeActive => _llmConfig.provider == LlmProvider.claudeCode;

  /// Lazily initialized [ClaudeCodeService] instance (or injected test double).
  ClaudeCodeService get claudeCodeService {
    if (_claudeCodeService == null) {
      _claudeCodeService = ClaudeCodeService(
        initialConfig: ClaudeCodeConfig.fromLlmConfig(_llmConfig),
      );
      _ownsClaudeCodeService = true;
    }
    return _claudeCodeService!;
  }

  /// Latest Pro/Max rate-limit windows reported by Claude Code CLI.
  ClaudeRateLimitInfo? get claudeRateLimit => _claudeRateLimit;

  /// Live model options discovered from Claude Code CLI's `initialize` handshake.
  List<ClaudeModelOption> get claudeModels => List.unmodifiable(_claudeModels);

  /// Formats a stored Claude Code model alias/ID (e.g. `'default'`, `'sonnet'`)
  /// with its live resolved model version when available (e.g.
  /// `'Default (recommended) (claude-opus-5-5)'`).
  String formatClaudeModelLabel(String rawModel) {
    final trimmed = rawModel.trim();
    if (_claudeModels.isNotEmpty) {
      if (trimmed.isEmpty) {
        final def = _claudeModels.firstWhere(
          (m) => m.isDefault,
          orElse: () => _claudeModels.first,
        );
        return def.formattedLabel;
      }
      for (final m in _claudeModels) {
        if (m.name == trimmed ||
            m.model == trimmed ||
            m.resolvedModel == trimmed) {
          return m.formattedLabel;
        }
      }
    }
    return trimmed.isEmpty ? 'Default' : trimmed;
  }

  /// Number of active tools reported by the running Claude Code session.
  int get claudeToolsCount => _claudeToolsCount;

  /// Active resolved model ID reported by Claude Code CLI.
  String? get claudeActiveModel => _claudeActiveModel;

  /// Authentication status reported by Claude Code CLI (`null` until probed).
  bool? get claudeLoggedIn => _claudeLoggedIn;

  /// Detected `claude --version` string.
  String? get claudeCliVersion => _claudeCliVersion;

  /// Detected path to the local `claude` CLI executable.
  String? get claudeCliDetectedPath => _claudeCliDetectedPath;

  /// Accumulated prompt/input tokens reported by Claude Code CLI.
  int get claudePromptTokens => _claudePromptTokens;

  /// Accumulated completion/output tokens reported by Claude Code CLI.
  int get claudeCompletionTokens => _claudeCompletionTokens;

  /// Accumulated total tokens reported by Claude Code CLI.
  int get claudeTotalTokens => _claudeTotalTokens;

  /// Latest estimated cost in USD reported by Claude Code CLI (`result.total_cost_usd`).
  double? get claudeEstimatedCostUsd => _claudeEstimatedCostUsd;

  /// Probes the local `claude` CLI installation, version, auth status, and models.
  Future<ClaudeCodeDetectedInfo> probeClaudeCode({
    String? customCliPath,
  }) async {
    final svc = claudeCodeService;
    _ensureClaudeEventsSubscribed();
    final info = await svc.probeCli(
      customPath: customCliPath,
      workspaceDir: _workspaceDirectory.isNotEmpty ? _workspaceDirectory : null,
    );
    _claudeCliDetectedPath = info.path;
    _claudeCliVersion = info.version;
    if (info.loggedIn != null) _claudeLoggedIn = info.loggedIn;
    if (info.rateLimit != null) _claudeRateLimit = info.rateLimit;
    if (svc.models.isNotEmpty) {
      _claudeModels = List<ClaudeModelOption>.from(svc.models);
    }
    notifyListeners();
    return info;
  }

  /// Sends `/compact` to the active Claude Code CLI session.
  Future<void> compactClaudeContext() async {
    if (!isClaudeCodeActive) return;
    final svc = claudeCodeService;
    _ensureClaudeEventsSubscribed();
    if (!svc.isRunning) {
      await svc.start(
        workspaceDir: _workspaceDirectory,
        mode: _codingSubMode,
        mcpServers: _servers,
      );
    }
    if (svc.isRunning) {
      svc.compactContext();
    }
  }

  /// Path to `<workspace>/.claude/settings.local.json`, or empty if no workspace is set.
  String get claudeLocalSettingsPath {
    final ws = _workspaceDirectory.trim();
    if (ws.isEmpty || kIsWeb) return '';
    return p.join(ws, '.claude', 'settings.local.json');
  }

  /// Loads `permissions.{allow,ask,deny}` from `<workspace>/.claude/settings.local.json`.
  ClaudePermissionRules loadClaudePermissionRules() {
    final filePath = claudeLocalSettingsPath;
    if (filePath.isEmpty) return const ClaudePermissionRules();
    try {
      final raw = readTextFileSync(filePath);
      return parseClaudeLocalSettingsPermissions(raw);
    } catch (_) {
      return const ClaudePermissionRules();
    }
  }

  /// Saves `permissions.{allow,ask,deny}` into `<workspace>/.claude/settings.local.json`,
  /// preserving all unrelated JSON keys.
  void saveClaudePermissionRules(ClaudePermissionRules rules) {
    final filePath = claudeLocalSettingsPath;
    if (filePath.isEmpty) return;
    try {
      final existing = readTextFileSync(filePath);
      final merged = mergeClaudeLocalSettingsPermissions(existing, rules);
      writeTextFileSync(filePath, merged, createParent: true);
      notifyListeners();
    } catch (e) {
      _log('[ClaudeCode] Failed to save permission rules: $e');
    }
  }

  void _ensureClaudeEventsSubscribed() {
    if (_claudeEventsSub != null) return;
    _claudeEventsSub = claudeCodeService.events.listen(_handleClaudeGlobalEvent);
  }

  void _handleClaudeGlobalEvent(ClaudeCodeEvent event) {
    if (_isDisposed) return;
    switch (event) {
      case ClaudeModelsEvent(:final models):
        if (models.isNotEmpty) {
          _claudeModels = List<ClaudeModelOption>.from(models);
          notifyListeners();
        }
      case ClaudeAuthStatusEvent(:final loggedIn):
        _claudeLoggedIn = loggedIn;
        notifyListeners();
      case ClaudeReadyEvent(:final model, :final toolsCount):
        _claudeActiveModel = model;
        _claudeToolsCount = toolsCount;
        notifyListeners();
      case ClaudeRateLimitEvent(:final rateLimit):
        _claudeRateLimit = rateLimit;
        notifyListeners();
      case ClaudeUsageEvent(
          :final promptTokens,
          :final completionTokens,
          :final totalTokens,
          :final estimatedCostUsd,
        ):
        _claudePromptTokens += promptTokens;
        _claudeCompletionTokens += completionTokens;
        _claudeTotalTokens += totalTokens;
        if (estimatedCostUsd != null) {
          _claudeEstimatedCostUsd =
              (_claudeEstimatedCostUsd ?? 0.0) + estimatedCostUsd;
        }
        notifyListeners();
      case ClaudeBackgroundTaskStartedEvent(:final activeTasks):
        _claudeBackgroundTasks = List<ClaudeBackgroundTaskInfo>.from(
          activeTasks,
        );
        notifyListeners();
      case ClaudeBackgroundTaskProgressEvent(:final activeTasks):
        _claudeBackgroundTasks = List<ClaudeBackgroundTaskInfo>.from(
          activeTasks,
        );
        notifyListeners();
      case ClaudeBackgroundTaskDoneEvent(
          :final taskId,
          :final status,
          :final description,
          :final activeTasks,
        ):
        _claudeBackgroundTasks = List<ClaudeBackgroundTaskInfo>.from(
          activeTasks,
        );
        _log('[ClaudeCode] Background task $taskId ($status): $description');
        notifyListeners();
      case ClaudeStartEvent():
        if (!_generating && _activeClaudeTurn == null && isClaudeCodeActive) {
          unawaited(_attachToClaudeAutoContinuation());
        }
      case ClaudeErrorEvent(:final code):
        if (code == 'CLAUDE_NOT_FOUND') {
          _claudeCliMissingPromptPending = true;
          notifyListeners();
        }
      default:
        break;
    }
  }

  /// Tracks already-executed tool call IDs.
  final Set<String> _executedToolCallIds = {};
  // ────────────────────────────────────────────────────────────────

  String _systemPrompt = '';
  List<SystemPromptTemplate>? systemPromptTemplates;
  bool showSystemPromptTemplates = true;
  bool _chatMode = false;
  LlmConfig? _customLlmConfig;
  ModelPriceInfo? _activeModelPrice;
  bool _isLoadingPrice = false;
  bool _isInspectorVisible = true;

  final List<SavedPlaygroundSetup> _savedSetups = [];
  final List<SkillDef> _skills = [];
  SkillDef? _activeSkill;
  final List<PlaygroundWorkflow> _workflows = [];
  String? _loadedWorkflowId;
  final MultiMCPManager _mcpManager = MultiMCPManager();
  final Uuid _uuid = const Uuid();

  // ── v1.3.0 Strategic Primitives ─────────────────────────────────
  EpisodicMemoryStore? _episodicMemoryStore;
  bool _enableEpisodicMemory = true;

  bool _enableSubAgents = true;
  final Map<String, SubAgentExecution> _subAgents = {};

  final List<SkillDefinition> _dynamicSkills = [];
  final Set<String> _activeSkillNames = {};
  String? _dynamicTurnContext;

  /// Optional volatile per-turn context (e.g. current date/time, timezone, or
  /// active workspace metadata) injected onto the trailing `user` message
  /// instead of the leading `system` prompt so Disk KV prefix caches stay warm.
  String? get dynamicTurnContext => _dynamicTurnContext;
  set dynamicTurnContext(String? val) {
    final normalized = (val != null && val.trim().isNotEmpty)
        ? val.trim()
        : null;
    if (_dynamicTurnContext == normalized) return;
    _dynamicTurnContext = normalized;
    notifyListeners();
  }

  final List<ChatContentPart> _pendingParts = [];

  EvalController? _evalController;

  /// Minimum interval between consecutive `notifyListeners()` calls during streaming.
  Duration streamNotifyThrottle = const Duration(milliseconds: 80);
  Timer? _streamNotifyTimer;
  DateTime? _lastStreamNotifyAt;
  bool _hasPendingStreamNotify = false;
  // ────────────────────────────────────────────────────────────────

  SkillStorageAdapter? _skillStorage;

  /// The [SkillStorageAdapter] used for saving/loading skill ZIPs.
  ///
  /// Auto-selects a platform-appropriate default:
  /// - Desktop/mobile: [FileSystemSkillStorageAdapter] using [skillsRootPath]
  /// - Web: [WebSkillStorageAdapter]
  ///
  /// Users may inject a custom adapter via [setSkillStorageAdapter].
  SkillStorageAdapter get skillStorage {
    if (_skillStorage != null) return _skillStorage!;

    if (kIsWeb) {
      _skillStorage = WebSkillStorageAdapter();
    } else {
      _skillStorage = FileSystemSkillStorageAdapter(
        rootPath: _skillsRootPath ?? getDefaultSkillsRootPath(),
      );
    }
    return _skillStorage!;
  }

  /// Allows injecting a custom [SkillStorageAdapter] (e.g., DB-backed).
  void setSkillStorageAdapter(SkillStorageAdapter adapter) {
    _skillStorage = adapter;
  }

  String? _skillsRootPath;

  /// The root directory where skill ZIPs are stored (desktop/mobile only).
  String? get skillsRootPath => _skillsRootPath;

  bool _progressiveMcpDiscovery = false;

  /// Whether to use on-demand progressive tool discovery ([McpListToolsTool] & [McpCallToolTool])
  /// instead of sending all MCP tool schemas in the initial prompt context.
  bool get progressiveMcpDiscovery => _progressiveMcpDiscovery;
  set progressiveMcpDiscovery(bool val) {
    _progressiveMcpDiscovery = val;
    notifyListeners();
  }

  /// Direct access to the internal [MultiMCPManager].
  MultiMCPManager get mcpManager => _mcpManager;

  // ── Tool Permissions & Human-in-the-Loop ───────────────────────
  ToolPermissionSettings _permissions = ToolPermissionSettings.load();

  /// Tool permission settings controlling auto-approval per risk category.
  ToolPermissionSettings get permissions => _permissions;
  set permissions(ToolPermissionSettings p) {
    _permissions = p;
    notifyListeners();
  }

  List<String> _additionalAllowedProjectRoots = const [];

  /// Active project/workspace roots used for scoped auto-approval (such as
  /// [PermissionMode.acceptEdits]). Includes [workspaceDirectory] if set.
  List<String> get allowedProjectRoots {
    final roots = <String>[];
    final ws = _workspaceDirectory.trim();
    if (ws.isNotEmpty) roots.add(ws);
    for (final r in _additionalAllowedProjectRoots) {
      final trimmed = r.trim();
      if (trimmed.isNotEmpty && !roots.contains(trimmed)) {
        roots.add(trimmed);
      }
    }
    return List.unmodifiable(roots);
  }

  /// Sets additional allowed project roots beyond [workspaceDirectory].
  set allowedProjectRoots(List<String> roots) {
    _additionalAllowedProjectRoots = roots
        .map((r) => r.trim())
        .where((r) => r.isNotEmpty)
        .toList(growable: false);
    notifyListeners();
  }

  Future<MCPToolResult?> _evaluateHitlToolApproval({
    required String toolName,
    required Map<String, dynamic> arguments,
    ToolRiskLevel? explicitRisk,
    void Function(ToolRiskLevel risk)? onWaitingForApproval,
    void Function(ToolRiskLevel risk, ToolApprovalDecision decision)? onDecision,
  }) async {
    final risk = ToolPermissionPolicy.inferRiskLevel(toolName, explicitRisk);
    final isApproved = _permissions.shouldAutoApprove(
      toolName,
      arguments,
      explicitRisk: explicitRisk,
      allowedProjectRoots: allowedProjectRoots,
    );
    if (isApproved) return null;

    onWaitingForApproval?.call(risk);

    final completer = Completer<ToolApprovalDecision>();
    final pending = PendingToolApproval(
      id: const Uuid().v4(),
      toolName: toolName,
      arguments: arguments,
      riskLevel: risk,
      completer: completer,
    );
    _pendingToolApproval = pending;
    notifyListeners();

    final decision = await completer.future;
    _pendingToolApproval = null;
    notifyListeners();

    if (decision == ToolApprovalDecision.alwaysAccept) {
      _permissions.setAutoApproved(risk, true);
      _permissions.save();
    } else if (decision == ToolApprovalDecision.acceptEditsInWorkspace) {
      _permissions.mode = PermissionMode.acceptEdits;
      _permissions.save();
    }

    onDecision?.call(risk, decision);

    if (decision == ToolApprovalDecision.deny) {
      return MCPToolResult.error(
        'Tool execution of "$toolName" was REJECTED by user.',
      );
    }
    return null;
  }

  PendingToolApproval? _pendingToolApproval;

  /// Optional callback invoked when Claude Code sends an `AskUserQuestion`
  /// `can_use_tool` request. When `null`, a built-in inline question card is
  /// rendered inside `PendingToolApprovalCard`.
  AskUserQuestionHandler? onAskUserQuestion;

  /// Active tool call paused and waiting for human approval.
  PendingToolApproval? get pendingToolApproval => _pendingToolApproval;

  /// Submits the user's decision on a pending tool approval request.
  void respondToToolApproval(ToolApprovalDecision decision) {
    if (_pendingToolApproval != null && !_pendingToolApproval!.completer.isCompleted) {
      _pendingToolApproval!.completer.complete(decision);
    }
  }

  /// Submits the user's answers (or `null` to dismiss) for a pending
  /// Claude Code `AskUserQuestion` prompt.
  void respondToAskUserQuestion(Map<String, String>? answers) {
    final pending = _pendingToolApproval;
    final completer = pending?.answersCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(answers);
      notifyListeners();
    }
  }

  // ── Mode Policies & Workspace Directory ────────────────────────
  String _codingSubMode = '/code';

  /// Active working mode (/code, /plan, /ask, /rag).
  String get codingSubMode => _codingSubMode;
  set codingSubMode(String m) {
    _codingSubMode = m;
    notifyListeners();
  }

  String _workspaceDirectory = '';

  /// Active workspace root directory.
  String get workspaceDirectory => _workspaceDirectory;
  set workspaceDirectory(String dir) {
    _workspaceDirectory = dir;
    for (final tool in _localTools) {
      if (tool is BaseCodingTool) {
        tool.workingDirectory = dir;
      }
    }
    notifyListeners();
  }

  /// Updates or replaces the local tools catalog and preserves enabled tools.
  void updateLocalTools(List<McpLocalTool> tools) {
    _localTools.clear();
    for (final tool in tools) {
      if (tool is BaseCodingTool && _workspaceDirectory.isNotEmpty) {
        tool.workingDirectory = _workspaceDirectory;
      }
      if (tool is TerminalExecTool) {
        tool.shell = _terminalShell;
      }
      _localTools.add(tool);
    }
    notifyListeners();
  }

  /// Guards against modifying production source code in /plan mode.
  /// Permits modifying planning and task files (*.md, tasks.md, implementation_plan.md).
  MCPToolResult? checkPlanModeToolRestriction(
    String toolName,
    Map<String, dynamic> arguments,
  ) {
    if (_codingSubMode != '/plan') return null;
    if (toolName == 'fs_write_file' ||
        toolName == 'fs_replace_text' ||
        toolName == 'fs_delete_file' ||
        toolName == 'fs_delete' ||
        toolName == 'fs_create_dir' ||
        toolName == 'fs_move') {
      final targetPath = (arguments['path'] ??
              arguments['file_path'] ??
              arguments['target'] ??
              '')
          .toString();
      final lower = targetPath.toLowerCase();
      final isPlanOrDocFile = lower.endsWith('.md') ||
          lower.endsWith('.txt') ||
          lower.endsWith('.json') ||
          lower.endsWith('.yaml') ||
          lower.endsWith('.yml') ||
          lower.endsWith('tasks') ||
          lower.endsWith('plan');
      if (!isPlanOrDocFile && targetPath.isNotEmpty) {
        final rejectNotice =
            '⚠️ **Disallowed in /plan Mode**: Direct modification of source code file "$targetPath" is not allowed in /plan mode.\n'
            'Please formulate your planned changes inside `tasks.md` or `implementation_plan.md`.\n'
            'To implement code changes, please ask the user or switch to `/code` mode.';
        _log('Blocked source code edit in /plan mode: $targetPath');
        return MCPToolResult.error(rejectNotice);
      }
    }
    return null;
  }

  // ── Multi-LLM Profiles & Tool Execution Strategy ──────────────
  final List<LlmConfig> _llmConfigs = [];
  String _selectedLlmId = '';
  String _toolDeliveryStrategy = 'auto';
  bool _injectToolCallingRules = true;
  String _toolFilteringLlmSource = 'llm1';

  /// Creates a new [PlaygroundController] instance.
  PlaygroundController({
    LlmConfig? initialLlmConfig,
    List<LlmConfig>? initialLlmConfigs,
    List<McpServerConfig>? initialServers,
    List<McpLocalTool>? customLocalTools,
    McpPlaygroundStorageDelegate? storageDelegate,
    this.enableLogging = false,
    bool progressiveMcpDiscovery = false,
    String toolDeliveryStrategy = 'auto',
    this._injectToolCallingRules = true,
    this._toolFilteringLlmSource = 'llm1',
    this.systemPromptTemplates,
    this.showSystemPromptTemplates = true,
    this.attachmentTextExtractor,
    TokenStore? tokenStore,
    OAuthService? oauthService,
    this._claudeCodeService,
  }) : _llmConfig = _sanitizeInitialLlmConfig(
         (initialLlmConfigs != null && initialLlmConfigs.isNotEmpty)
             ? initialLlmConfigs.first
             : initialLlmConfig,
       ),
       _ownsClaudeCodeService = false,
       _toolDeliveryStrategy = toolDeliveryStrategy,
       // ignore: prefer_initializing_formals
       _progressiveMcpDiscovery =
           progressiveMcpDiscovery || toolDeliveryStrategy == 'progressive',
       _storage = storageDelegate ?? SharedPreferencesStorageDelegate() {
    if (tokenStore != null || oauthService != null) {
      FlutterAuthRegistry.configure(
        tokenStore: tokenStore,
        oauthService: oauthService,
      );
    } else {
      FlutterAuthRegistry.ensureInitialized();
    }
    if (initialLlmConfigs != null) {
      for (final c in initialLlmConfigs) {
        final sanitized = _sanitizeInitialLlmConfig(c);
        _llmConfigs.add(sanitized);
      }
      if (_llmConfigs.isNotEmpty) {
        _selectedLlmId = _llmConfigs.first.profileId;
        _llmConfig = _llmConfigs.first;
      }
    } else if (initialLlmConfig != null) {
      final sanitized = _sanitizeInitialLlmConfig(initialLlmConfig);
      if (sanitized.isConfigured ||
          sanitized.model.isNotEmpty ||
          sanitized.provider != LlmProvider.none) {
        _llmConfigs.add(sanitized);
        _selectedLlmId = sanitized.profileId;
      }
    }
    if (initialServers != null) {
      _servers.addAll(initialServers);
    }
    // Register custom local tools (if any) passed via constructor
    if (customLocalTools != null) {
      for (final tool in customLocalTools) {
        if (tool is TerminalExecTool) {
          tool.shell = _terminalShell;
        }
        _localTools.add(tool);
      }
    }
    _registerEmbeddedLlmHandlers();
    LLMService.addClaudeCodeEventListener(_handleClaudeGlobalEvent);
    GenerateImageTool.imageGenConfigProvider = () => _imageGenConfig;
    GenerateImageTool.activeConfigProvider = () => _llmConfig;
    GenerateImageTool.configuredProfilesProvider = () => List.unmodifiable(_llmConfigs);
    _mcpManager.addListener(notifyListeners);
    _initAndLoad();
    _loadImageGenConfig();
    _loadTerminalShell();
  }

  Future<void> _loadImageGenConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawImgCfg = prefs.getString(_kImageGenConfig);
      if (rawImgCfg != null && rawImgCfg.isNotEmpty) {
        _imageGenConfig = ImageGenConfig.fromJson(
          jsonDecode(rawImgCfg) as Map<String, dynamic>,
        );
        notifyListeners();
      }
    } catch (_) {}
  }

  static const _kImageGenConfig = 'mcp_playground_image_gen_config';
  ImageGenConfig _imageGenConfig = const ImageGenConfig();

  /// Active configuration for [GenerateImageTool] (preset or custom model/endpoint/API key).
  ImageGenConfig get imageGenConfig => _imageGenConfig;

  /// Updates and persists the [GenerateImageTool] configuration.
  Future<void> updateImageGenConfig(ImageGenConfig config) async {
    _imageGenConfig = config;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kImageGenConfig, jsonEncode(config.toJson()));
    } catch (_) {}
  }

  static const _kTerminalShell = 'mcp_playground_terminal_shell';
  String _terminalShell = TerminalExecTool.defaultShellForPlatform(
    operatingSystem: kIsWeb ? 'linux' : platformOperatingSystem,
  );

  /// Active terminal shell preset or executable path used by [TerminalExecTool]
  /// (defaults to `'powershell'` on Windows, `'zsh'` on macOS, `'bash'` on Linux).
  String get terminalShell => _terminalShell;

  Future<void> _loadTerminalShell() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_kTerminalShell);
      if (saved != null && saved.trim().isNotEmpty) {
        _terminalShell = saved.trim();
        for (final tool in _localTools) {
          if (tool is TerminalExecTool) {
            tool.shell = _terminalShell;
          }
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Updates and persists the shell used by [TerminalExecTool].
  Future<void> updateTerminalShell(String shell) async {
    final trimmed = shell.trim();
    final effective = trimmed.isNotEmpty
        ? trimmed
        : TerminalExecTool.defaultShellForPlatform(
            operatingSystem: kIsWeb ? 'linux' : platformOperatingSystem,
          );
    _terminalShell = effective;
    for (final tool in _localTools) {
      if (tool is TerminalExecTool) {
        tool.shell = effective;
      }
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kTerminalShell, effective);
    } catch (_) {}
  }

  /// Adds a message to the conversation history and notifies listeners.
  void addMessage(ChatMessage message) {
    _messages.add(message);
    notifyListeners();
  }

  /// Active OAuth service used for SSO login, refresh, and token lookup.
  OAuthService get oauthService => FlutterAuthRegistry.oauthService;

  static LlmConfig _sanitizeInitialLlmConfig(LlmConfig? config) {
    if (config == null) {
      return const LlmConfig(provider: LlmProvider.none, model: '', apiKey: '');
    }
    if (config.provider == LlmProvider.embedded &&
        !EmbeddedLlmRegistry.isAvailable) {
      return const LlmConfig(provider: LlmProvider.none, model: '', apiKey: '');
    }
    return config;
  }

  // --- Getters ---
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  LlmConfig get llmConfig => _llmConfig;
  List<LlmConfig> get llmConfigs => List.unmodifiable(_llmConfigs);
  String get selectedLlmId => _selectedLlmId;
  String get toolDeliveryStrategy => _toolDeliveryStrategy;
  bool get injectToolCallingRules => _injectToolCallingRules;
  String get toolFilteringLlmSource => _toolFilteringLlmSource;
  List<McpServerConfig> get servers => List.unmodifiable(_servers);
  List<McpLocalTool> get localTools => List.unmodifiable(_localTools);

  /// Selects an active LLM profile by ID and persists selection.
  Future<void> selectLlm(String id) async {
    final idx = _llmConfigs.indexWhere((c) => c.profileId == id || c.id == id);
    if (idx != -1) {
      _selectedLlmId = id;
      _llmConfig = _llmConfigs[idx];
      await _storage.saveLlmConfigs(_llmConfigs, selectedId: _selectedLlmId);
      await _storage.saveLlmConfig(_llmConfig);
      notifyListeners();
      unawaited(fetchActiveModelPrice());
    }
  }

  /// Saves or creates a named LLM profile.
  Future<void> saveProfile(LlmConfig profile) async {
    var sanitized = _sanitizeInitialLlmConfig(profile);
    if (sanitized.id == null || sanitized.id!.isEmpty) {
      sanitized = sanitized.copyWith(
        id: 'llm_${DateTime.now().millisecondsSinceEpoch}',
      );
    }
    if (sanitized.name == null || sanitized.name!.isEmpty) {
      sanitized = sanitized.copyWith(name: sanitized.displayName);
    }

    final targetId = sanitized.profileId;
    final idx = _llmConfigs.indexWhere(
      (c) =>
          (sanitized.id != null && c.id == sanitized.id) ||
          c.profileId == targetId,
    );

    if (idx != -1) {
      _llmConfigs[idx] = sanitized;
    } else {
      _llmConfigs.add(sanitized);
    }

    if (_selectedLlmId == targetId ||
        _selectedLlmId.isEmpty ||
        _llmConfigs.length == 1) {
      _selectedLlmId = targetId;
      _llmConfig = sanitized;
    }

    await _storage.saveLlmConfigs(_llmConfigs, selectedId: _selectedLlmId);
    await _storage.saveLlmConfig(_llmConfig);
    notifyListeners();
    unawaited(fetchActiveModelPrice());
  }

  /// Deletes a profile by ID.
  Future<void> deleteProfile(String id) async {
    _llmConfigs.removeWhere((c) => c.profileId == id || c.id == id);
    if (_selectedLlmId == id) {
      if (_llmConfigs.isNotEmpty) {
        _selectedLlmId = _llmConfigs.first.profileId;
        _llmConfig = _llmConfigs.first;
      } else {
        _selectedLlmId = '';
        _llmConfig = const LlmConfig(
          provider: LlmProvider.none,
          model: '',
          apiKey: '',
        );
      }
    }
    await _storage.saveLlmConfigs(_llmConfigs, selectedId: _selectedLlmId);
    await _storage.saveLlmConfig(_llmConfig);
    notifyListeners();
    unawaited(fetchActiveModelPrice());
  }

  /// Clones a profile and appends it to the profiles list.
  Future<LlmConfig> cloneProfile(String id, {String? newName}) async {
    final idx = _llmConfigs.indexWhere((c) => c.profileId == id || c.id == id);
    final source = idx != -1 ? _llmConfigs[idx] : _llmConfig;
    final cloned = source.clone(newName: newName);
    _llmConfigs.add(cloned);
    await _storage.saveLlmConfigs(_llmConfigs, selectedId: _selectedLlmId);
    notifyListeners();
    return cloned;
  }

  /// Updates global tool delivery strategy ('auto', 'progressive', 'prefilter', 'direct').
  Future<void> setToolDeliveryStrategy(String strategy) async {
    _toolDeliveryStrategy = strategy;
    _progressiveMcpDiscovery =
        (strategy == 'progressive' || strategy == 'auto');
    await _storage.saveToolStrategy(
      strategy: _toolDeliveryStrategy,
      injectRules: _injectToolCallingRules,
      filterSource: _toolFilteringLlmSource,
    );
    notifyListeners();
  }

  /// Toggles whether tool calling instructions are appended to system prompts.
  Future<void> setInjectToolCallingRules(bool value) async {
    _injectToolCallingRules = value;
    await _storage.saveToolStrategy(
      strategy: _toolDeliveryStrategy,
      injectRules: _injectToolCallingRules,
      filterSource: _toolFilteringLlmSource,
    );
    notifyListeners();
  }

  /// Updates the secondary model used for tool prefiltering.
  Future<void> setToolFilteringLlmSource(String source) async {
    _toolFilteringLlmSource = source;
    await _storage.saveToolStrategy(
      strategy: _toolDeliveryStrategy,
      injectRules: _injectToolCallingRules,
      filterSource: _toolFilteringLlmSource,
    );
    notifyListeners();
  }

  /// Dynamically registers an additional local tool at runtime.
  void registerLocalTool(McpLocalTool tool) {
    if (!_localTools.any((t) => t.name == tool.name)) {
      _localTools.add(tool);
      notifyListeners();
    }
  }

  /// Dynamically registers multiple local tools at runtime.
  void addLocalTools(Iterable<McpLocalTool> tools) {
    bool added = false;
    for (final tool in tools) {
      if (!_localTools.any((t) => t.name == tool.name)) {
        _localTools.add(tool);
        added = true;
      }
    }
    if (added) {
      notifyListeners();
    }
  }

  bool get isLoading => _loading;
  bool get isGenerating => _generating;
  String? get errorMessage => _errorMessage;

  /// Requests cancellation of the currently executing prompt/sub-prompt chain.
  /// Safe to call from any thread.
  void cancelGeneration() {
    if (_generating) {
      _cancelRequested = true;
      if (_pendingToolApproval != null) {
        final pending = _pendingToolApproval!;
        if (!pending.completer.isCompleted) {
          pending.completer.complete(ToolApprovalDecision.deny);
        }
        if (pending.answersCompleter != null &&
            !pending.answersCompleter!.isCompleted) {
          pending.answersCompleter!.complete(null);
        }
        _pendingToolApproval = null;
      }
      if (isClaudeCodeActive && _claudeCodeService != null) {
        _claudeCodeService!.cancel();
        if (_activeClaudeTurn != null && !_activeClaudeTurn!.isCompleted) {
          _activeClaudeTurn!.complete();
        }
      }
      notifyListeners();
    }
  }

  /// Alias for [cancelGeneration].
  void stopGeneration() => cancelGeneration();

  McpPlaygroundStorageDelegate get storage => _storage;

  bool get stopAfterToolCall => _stopAfterToolCall;
  set stopAfterToolCall(bool val) {
    _stopAfterToolCall = val;
    notifyListeners();
  }

  List<SavedPlaygroundSetup> get savedSetups => List.unmodifiable(_savedSetups);

  String get systemPrompt => _systemPrompt;
  set systemPrompt(String val) {
    _systemPrompt = val;
    notifyListeners();
  }

  bool get chatMode => _chatMode;
  set chatMode(bool val) {
    _chatMode = val;
    notifyListeners();
  }

  int get maxToolIterations => _maxToolIterations;
  int get maxToolCalls => _maxToolIterations;
  set maxToolIterations(int val) {
    _maxToolIterations = val;
    notifyListeners();
  }

  set maxToolCalls(int val) => maxToolIterations = val;

  int get maxTurns => _maxTurns;
  set maxTurns(int val) {
    _maxTurns = val;
    notifyListeners();
  }

  int get turnLimit => _turnLimit;
  set turnLimit(int val) {
    _turnLimit = val;
    notifyListeners();
  }

  LlmConfig? get customLlmConfig => _customLlmConfig;
  set customLlmConfig(LlmConfig? val) {
    _customLlmConfig = val;
    notifyListeners();
    unawaited(fetchActiveModelPrice());
  }

  LlmConfig get activeLlmConfig => _customLlmConfig ?? _llmConfig;

  ModelPriceInfo? get activeModelPrice => _activeModelPrice;
  bool get isLoadingPrice => _isLoadingPrice;

  /// Queries the live token price for the currently active model configuration.
  Future<void> fetchActiveModelPrice() async {
    final config = activeLlmConfig;
    if (config.provider == LlmProvider.none && config.model.trim().isEmpty) {
      _activeModelPrice = null;
      _isLoadingPrice = false;
      notifyListeners();
      return;
    }
    _isLoadingPrice = true;
    _safeNotifyListeners();
    try {
      _activeModelPrice = await ModelPricingService.fetchPrice(config);
    } catch (_) {
      _activeModelPrice = ModelPriceInfo.unknown;
    } finally {
      _isLoadingPrice = false;
      _safeNotifyListeners();
    }
  }

  void _safeNotifyListeners() {
    if (_isDisposed) return;
    try {
      final binding = WidgetsBinding.instance;
      if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
        binding.addPostFrameCallback((_) {
          if (!_isDisposed) notifyListeners();
        });
      } else {
        notifyListeners();
      }
    } catch (_) {
      if (!_isDisposed) {
        notifyListeners();
      }
    }
  }

  /// Whether the Agent Inspector pane/dialog is visible.
  bool get isInspectorVisible => _isInspectorVisible;
  set isInspectorVisible(bool val) {
    if (_isInspectorVisible != val) {
      _isInspectorVisible = val;
      notifyListeners();
    }
  }

  /// Toggles visibility of the Agent Inspector pane.
  void toggleInspector() {
    _isInspectorVisible = !_isInspectorVisible;
    notifyListeners();
  }

  Future<void> saveSetup(SavedPlaygroundSetup setup) async {
    final idx = _savedSetups.indexWhere((s) => s.id == setup.id);
    if (idx >= 0) {
      _savedSetups[idx] = setup;
    } else {
      _savedSetups.add(setup);
    }
    await _storage.saveSetups(_savedSetups);
    notifyListeners();
  }

  Future<void> deleteSetup(String id) async {
    _savedSetups.removeWhere((s) => s.id == id);
    await _storage.saveSetups(_savedSetups);
    notifyListeners();
  }

  // ── Skills Management ──
  List<SkillDef> get skills => List.unmodifiable(_skills);
  SkillDef? get activeSkill => _activeSkill;

  // ── Prompt & Input State ──
  String? _pendingInputPrompt;
  String? get pendingInputPrompt => _pendingInputPrompt;

  String currentInputPrompt = '';

  /// Sets a prompt to be populated into the chat input bar and notifies listeners.
  void setInputPrompt(String prompt) {
    _pendingInputPrompt = prompt;
    currentInputPrompt = prompt;
    notifyListeners();
  }

  /// Consumes and clears the pending input prompt.
  String? consumePendingInputPrompt() {
    final prompt = _pendingInputPrompt;
    _pendingInputPrompt = null;
    return prompt;
  }

  void setActiveSkill(SkillDef? skill) {
    _activeSkill = skill;
    notifyListeners();
  }

  Future<void> saveSkill(SkillDef skill) async {
    final idx = _skills.indexWhere((s) => s.id == skill.id);
    if (idx >= 0) {
      _skills[idx] = skill;
    } else {
      _skills.add(skill);
    }
    if (_activeSkill?.id == skill.id) {
      _activeSkill = skill;
    }
    await _storage.saveSkills(_skills);
    notifyListeners();
  }

  Future<void> deleteSkill(String id) async {
    _skills.removeWhere((s) => s.id == id);
    if (_activeSkill?.id == id) {
      _activeSkill = null;
    }
    await _storage.saveSkills(_skills);
    notifyListeners();
  }

  // ── v1.3.0 Episodic Memory ──────────────────────────────────────
  bool get enableEpisodicMemory => _enableEpisodicMemory;
  set enableEpisodicMemory(bool val) {
    _enableEpisodicMemory = val;
    notifyListeners();
  }

  EpisodicMemoryStore get episodicMemoryStore =>
      _episodicMemoryStore ??= EpisodicMemoryStore();

  List<EpisodicMemoryEntry> get memoryArchive => episodicMemoryStore.entries;

  void addMemoryEntry(EpisodicMemoryEntry entry) {
    episodicMemoryStore.addEntry(entry);
    notifyListeners();
  }

  void clearMemoryArchive() {
    episodicMemoryStore.clear();
    notifyListeners();
  }

  // ── v1.3.0 Sub-Agent Delegation ─────────────────────────────────
  bool get enableSubAgents => _enableSubAgents;
  set enableSubAgents(bool val) {
    _enableSubAgents = val;
    notifyListeners();
  }

  Map<String, SubAgentExecution> get subAgents => Map.unmodifiable(_subAgents);

  List<SubAgentExecution> get subAgentList =>
      _subAgents.values.toList()
        ..sort((a, b) => b.startedAt.compareTo(a.startedAt));

  // ── v1.3.0 Dynamic Skills ───────────────────────────────────────
  List<SkillDefinition> get dynamicSkills => List.unmodifiable(_dynamicSkills);
  Set<String> get activeSkillNames => Set.unmodifiable(_activeSkillNames);

  void registerDynamicSkill(SkillDefinition skill) {
    _dynamicSkills.removeWhere((s) => s.name == skill.name);
    _dynamicSkills.add(skill);

    final def = skill.toSkillDef();
    if (!_skills.any((s) => s.name == skill.name || s.id == def.id)) {
      _skills.add(def);
    }

    notifyListeners();
  }

  void registerDynamicSkills(List<SkillDefinition> skills) {
    for (final s in skills) {
      _dynamicSkills.removeWhere((existing) => existing.name == s.name);
      _dynamicSkills.add(s);
      final def = s.toSkillDef();
      if (!_skills.any(
        (existing) => existing.name == s.name || existing.id == def.id,
      )) {
        _skills.add(def);
      }
    }
    notifyListeners();
  }

  void toggleDynamicSkill(String name) {
    if (_activeSkillNames.contains(name)) {
      _activeSkillNames.remove(name);
    } else {
      _activeSkillNames.add(name);
    }
    notifyListeners();
  }

  void activateSkills(List<String> names) {
    _activeSkillNames.addAll(names);
    notifyListeners();
  }

  void deactivateSkills(List<String> names) {
    _activeSkillNames.removeAll(names);
    notifyListeners();
  }

  // ── v1.3.0 Multimodal Content Parts ─────────────────────────────
  List<ChatContentPart> get pendingParts => List.unmodifiable(_pendingParts);

  void addPendingPart(ChatContentPart part) {
    _pendingParts.add(part);
    notifyListeners();
  }

  void removePendingPart(int index) {
    if (index >= 0 && index < _pendingParts.length) {
      _pendingParts.removeAt(index);
      notifyListeners();
    }
  }

  void clearPendingParts() {
    _pendingParts.clear();
    notifyListeners();
  }

  // ── v1.3.0 Evaluations & Benchmarking ───────────────────────────
  EvalController get evalController => _evalController ??= EvalController();

  // ── Workflows Management ──
  List<PlaygroundWorkflow> get workflows => List.unmodifiable(_workflows);
  String? get loadedWorkflowId => _loadedWorkflowId;

  void setLoadedWorkflowId(String? id) {
    _loadedWorkflowId = id;
    notifyListeners();
  }

  Future<void> saveWorkflow(PlaygroundWorkflow workflow) async {
    final idx = _workflows.indexWhere((w) => w.id == workflow.id);
    if (idx >= 0) {
      _workflows[idx] = workflow;
    } else {
      _workflows.add(workflow);
    }
    _loadedWorkflowId = workflow.id;
    await _storage.saveWorkflows(_workflows);
    notifyListeners();
  }

  Future<void> deleteWorkflow(String id) async {
    _workflows.removeWhere((w) => w.id == id);
    if (_loadedWorkflowId == id) {
      _loadedWorkflowId = null;
    }
    await _storage.saveWorkflows(_workflows);
    notifyListeners();
  }

  List<MCPClientDef> get mcpClients => _mcpManager.clients;

  Set<String> get enabledToolNames => _enabledToolNames;
  void toggleToolEnabled(String toolName, bool enabled) {
    if (enabled) {
      _enabledToolNames.add(toolName);
    } else {
      _enabledToolNames.remove(toolName);
    }
    _storage.saveEnabledTools(_enabledToolNames);
    _syncMcpServers();
    notifyListeners();
  }

  void toggleToolsEnabled(Iterable<String> toolNames, bool enabled) {
    if (enabled) {
      _enabledToolNames.addAll(toolNames);
    } else {
      _enabledToolNames.removeAll(toolNames);
    }
    _storage.saveEnabledTools(_enabledToolNames);
    _syncMcpServers();
    notifyListeners();
  }

  void updateEnabledTools(Set<String> toolNames) {
    _enabledToolNames.clear();
    _enabledToolNames.addAll(toolNames);
    _storage.saveEnabledTools(_enabledToolNames);
    _syncMcpServers();
    notifyListeners();
  }

  List<MCPTool> get externalTools => _mcpManager.availableTools;

  static void _registerEmbeddedLlmHandlers() {
    LLMService.embeddedHandler =
        ({
          required LlmConfig config,
          required List<ChatMessage> messages,
          required List<MCPTool> tools,
          String? systemPrompt,
        }) async {
          final combinedMessages = <ChatMessage>[];
          if (systemPrompt != null && systemPrompt.trim().isNotEmpty) {
            combinedMessages.add(
              ChatMessage(
                id: 'system_prompt',
                content: systemPrompt,
                role: ChatRole.system,
                timestamp: DateTime.now(),
              ),
            );
          }
          combinedMessages.addAll(messages);

          if (!EmbeddedLlmRegistry.isAvailable) {
            throw StateError(
              'No EmbeddedLlmDriver registered. '
              'To use embedded GGUF models on-device, add `flutter_ui_mcp_embedded` '
              'to your pubspec.yaml and call `FlutterUiMcpEmbedded.register()`.',
            );
          }
          return await EmbeddedLlmRegistry.driver!.generateResponse(
            messages: combinedMessages,
            availableTools: tools,
            temperature: config.temperature,
            maxTokens: config.maxTokens > 0 ? config.maxTokens : 1024,
            topK: config.topK ?? 40,
            topP: config.topP ?? 0.9,
            penalty: config.repeatPenalty ?? 1.15,
          );
        };

    LLMService.embeddedStreamHandler =
        ({
          required LlmConfig config,
          required List<ChatMessage> messages,
          required List<MCPTool> tools,
          String? systemPrompt,
        }) {
          final controller = StreamController<LLMStreamChunk>();

          final combinedMessages = <ChatMessage>[];
          if (systemPrompt != null && systemPrompt.trim().isNotEmpty) {
            combinedMessages.add(
              ChatMessage(
                id: 'system_prompt',
                content: systemPrompt,
                role: ChatRole.system,
                timestamp: DateTime.now(),
              ),
            );
          }
          combinedMessages.addAll(messages);

          // Run in the background
          runZonedGuarded(
            () async {
              try {
                if (!EmbeddedLlmRegistry.isAvailable) {
                  throw StateError(
                    'No EmbeddedLlmDriver registered. '
                    'To use embedded GGUF models on-device, add `flutter_ui_mcp_embedded` '
                    'to your pubspec.yaml and call `FlutterUiMcpEmbedded.register()`.',
                  );
                }
                final response = await EmbeddedLlmRegistry.driver!
                    .generateResponse(
                      messages: combinedMessages,
                      availableTools: tools,
                      temperature: config.temperature,
                      maxTokens: config.maxTokens > 0 ? config.maxTokens : 1024,
                      topK: config.topK ?? 40,
                      topP: config.topP ?? 0.9,
                      penalty: config.repeatPenalty ?? 1.15,
                      onStreamChunk: (textChunk) {
                        controller.add(LLMStreamChunk(textDelta: textChunk));
                      },
                    );
                controller.add(
                  LLMStreamChunk(
                    textDelta: '',
                    isDone: true,
                    finalResponse: response,
                  ),
                );
                await controller.close();
              } catch (e, st) {
                controller.addError(e, st);
                await controller.close();
              }
            },
            (error, stack) {
              if (!controller.isClosed) {
                controller.addError(error, stack);
                controller.close();
              }
            },
          );

          return controller.stream;
        };
  }

  Future<void> _initAndLoad() async {
    _loading = true;
    notifyListeners();
    try {
      final savedStrategy = await _storage.loadToolStrategy();
      if (savedStrategy != null) {
        _toolDeliveryStrategy = savedStrategy.strategy;
        _injectToolCallingRules = savedStrategy.injectRules;
        _toolFilteringLlmSource = savedStrategy.filterSource;
        _progressiveMcpDiscovery =
            (_toolDeliveryStrategy == 'progressive' ||
            _toolDeliveryStrategy == 'auto');
      }

      final savedProfiles = await _storage.loadLlmConfigs();
      if (savedProfiles != null && savedProfiles.configs.isNotEmpty) {
        // Collect any initial configs from constructor that are not present in saved profiles
        final initialUnsaved = _llmConfigs.where(
          (init) => !savedProfiles.configs.any(
            (saved) =>
                (init.id != null && init.id!.isNotEmpty && saved.id == init.id) ||
                init.profileId == saved.profileId,
          ),
        ).toList();

        _llmConfigs.clear();
        _llmConfigs.addAll(
          savedProfiles.configs.map((c) {
            if (c.provider == LlmProvider.embedded &&
                !EmbeddedLlmRegistry.isAvailable) {
              return c.copyWith(provider: LlmProvider.none);
            }
            return c;
          }),
        );
        _llmConfigs.addAll(initialUnsaved);

        if (savedProfiles.selectedId != null &&
            _llmConfigs.any(
              (c) =>
                  c.profileId == savedProfiles.selectedId ||
                  c.id == savedProfiles.selectedId,
            )) {
          _selectedLlmId = savedProfiles.selectedId!;
          _llmConfig = _llmConfigs.firstWhere(
            (c) => c.profileId == _selectedLlmId || c.id == _selectedLlmId,
          );
        } else if (_llmConfigs.isNotEmpty) {
          _selectedLlmId = _llmConfigs.first.profileId;
          _llmConfig = _llmConfigs.first;
        }
      } else {
        final savedLlm = await _storage.loadLlmConfig();
        // Only use saved config if the initial config was not explicitly provided or if saved is configured
        if (savedLlm != null && (savedLlm.isConfigured || !_llmConfig.isConfigured)) {
          final sanitized =
              (savedLlm.provider == LlmProvider.embedded &&
                  !EmbeddedLlmRegistry.isAvailable)
              ? savedLlm.copyWith(provider: LlmProvider.none)
              : savedLlm;
          _llmConfig = sanitized;
          if (_llmConfigs.isEmpty &&
              (sanitized.isConfigured ||
                  sanitized.model.isNotEmpty ||
                  sanitized.provider != LlmProvider.none)) {
            _llmConfigs.add(sanitized);
            _selectedLlmId = sanitized.profileId;
          } else if (_llmConfigs.isNotEmpty && sanitized.isConfigured) {
            final idx = _llmConfigs.indexWhere(
              (c) =>
                  c.profileId == sanitized.profileId ||
                  (sanitized.id != null && c.id == sanitized.id),
            );
            if (idx != -1) {
              _llmConfigs[idx] = sanitized;
            } else {
              _llmConfigs.add(sanitized);
            }
            _selectedLlmId = sanitized.profileId;
          }
        }
      }
      final savedServers = await _storage.loadServers();
      if (savedServers.isNotEmpty) {
        _servers.clear();
        _servers.addAll(savedServers);
      }
      final setups = await _storage.loadSetups();
      _savedSetups.clear();
      _savedSetups.addAll(setups);

      final loadedSkills = await _storage.loadSkills();
      _skills.clear();
      _skills.addAll(loadedSkills);
      for (final ds in _dynamicSkills) {
        final def = ds.toSkillDef();
        if (!_skills.any((s) => s.name == ds.name || s.id == def.id)) {
          _skills.add(def);
        }
      }

      final loadedWorkflows = await _storage.loadWorkflows();
      _workflows.clear();
      _workflows.addAll(loadedWorkflows);

      // Load saved enabled tools, or start empty
      final savedTools = await _storage.loadEnabledTools();
      _enabledToolNames.clear();
      _enabledToolNames.addAll(savedTools);
      _enabledToolNames.removeWhere((t) => t.startsWith('gh_mcp_'));
      if (_progressiveMcpDiscovery) {
        _enabledToolNames.remove('mcp_list_tools');
        _enabledToolNames.remove('mcp_call_tool');
        if (_enabledToolNames.isEmpty && _localTools.isNotEmpty) {
          _enabledToolNames.addAll(_localTools.map((t) => t.name));
        }
      }

      final savedClients = await _storage.loadInitializedClients();
      _initializedClientIds.addAll(savedClients);

      await _syncMcpServers();
      unawaited(fetchActiveModelPrice());
    } catch (e) {
      _errorMessage = 'Failed to load configuration: $e';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> updateLlmConfig(LlmConfig config) async {
    if (config.provider == LlmProvider.embedded &&
        !EmbeddedLlmRegistry.isAvailable) {
      config = config.copyWith(provider: LlmProvider.none);
    }
    _llmConfig = config;
    final targetId = config.profileId;
    final idx = _llmConfigs.indexWhere(
      (c) =>
          c.profileId == targetId || (config.id != null && c.id == config.id),
    );
    if (idx != -1) {
      _llmConfigs[idx] = config;
    } else if (config.isConfigured ||
        config.model.isNotEmpty ||
        config.provider != LlmProvider.none) {
      _llmConfigs.add(config);
      if (_selectedLlmId.isEmpty) {
        _selectedLlmId = targetId;
      }
    }
    await _storage.saveLlmConfig(config);
    await _storage.saveLlmConfigs(_llmConfigs, selectedId: _selectedLlmId);
    notifyListeners();
    unawaited(fetchActiveModelPrice());
  }

  Future<void> addServer(
    McpServerConfig server, {
    bool autoSelectTools = true,
  }) async {
    _servers.add(server);
    await _storage.saveServers(_servers);
    if (!autoSelectTools) {
      _initializedClientIds.add(server.id);
      await _storage.saveInitializedClients(_initializedClientIds);
    } else if (server.enabled) {
      final cachedTools = await _storage.loadCachedServerTools(server.id);
      if (cachedTools.isNotEmpty) {
        for (final t in cachedTools) {
          _enabledToolNames.add(t.name);
        }
        await _storage.saveEnabledTools(_enabledToolNames);
      } else {
        _initializedClientIds.remove(server.id);
      }
    }
    await _syncMcpServers();
    notifyListeners();
  }

  Future<void> removeServer(String id) async {
    final cachedTools = await _storage.loadCachedServerTools(id);
    final existingClient =
        _mcpManager.clients.where((c) => c.name == id).firstOrNull;
    final toolNamesToRemove = <String>{
      ...cachedTools.map((t) => t.name),
      if (existingClient != null)
        ...existingClient.availableTools.map((t) => t.name),
    };
    if (toolNamesToRemove.isNotEmpty) {
      _enabledToolNames.removeAll(toolNamesToRemove);
      await _storage.saveEnabledTools(_enabledToolNames);
    }
    _servers.removeWhere((s) => s.id == id);
    await _storage.saveServers(_servers);
    await _syncMcpServers();
    notifyListeners();
  }

  Future<void> toggleServer(String id, bool enabled) async {
    final idx = _servers.indexWhere((s) => s.id == id);
    if (idx != -1) {
      _servers[idx] = _servers[idx].copyWith(enabled: enabled);
      await _storage.saveServers(_servers);
      final cachedTools = await _storage.loadCachedServerTools(id);
      if (enabled) {
        if (cachedTools.isNotEmpty) {
          for (final t in cachedTools) {
            _enabledToolNames.add(t.name);
          }
          await _storage.saveEnabledTools(_enabledToolNames);
        } else {
          _initializedClientIds.remove(id);
        }
      } else {
        final existingClient =
            _mcpManager.clients.where((c) => c.name == id).firstOrNull;
        final toolNamesToRemove = <String>{
          ...cachedTools.map((t) => t.name),
          if (existingClient != null)
            ...existingClient.availableTools.map((t) => t.name),
        };
        if (toolNamesToRemove.isNotEmpty) {
          _enabledToolNames.removeAll(toolNamesToRemove);
          await _storage.saveEnabledTools(_enabledToolNames);
        }
      }
      await _syncMcpServers();
      notifyListeners();
    }
  }

  Future<void> updateServer(McpServerConfig server) async {
    final idx = _servers.indexWhere((s) => s.id == server.id);
    if (idx != -1) {
      final wasEnabled = _servers[idx].enabled;
      _servers[idx] = server;
      await _storage.saveServers(_servers);
      if (!wasEnabled && server.enabled) {
        final cachedTools = await _storage.loadCachedServerTools(server.id);
        if (cachedTools.isNotEmpty) {
          for (final t in cachedTools) {
            _enabledToolNames.add(t.name);
          }
          await _storage.saveEnabledTools(_enabledToolNames);
        } else {
          _initializedClientIds.remove(server.id);
        }
      } else if (wasEnabled && !server.enabled) {
        final cachedTools = await _storage.loadCachedServerTools(server.id);
        final existingClient =
            _mcpManager.clients.where((c) => c.name == server.id).firstOrNull;
        final toolNamesToRemove = <String>{
          ...cachedTools.map((t) => t.name),
          if (existingClient != null)
            ...existingClient.availableTools.map((t) => t.name),
        };
        if (toolNamesToRemove.isNotEmpty) {
          _enabledToolNames.removeAll(toolNamesToRemove);
          await _storage.saveEnabledTools(_enabledToolNames);
        }
      }
      await _syncMcpServers();
      notifyListeners();
    }
  }

  Future<void> _syncMcpServers() async {
    final isDesktop =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS);
    final activeServers = _servers.where((s) {
      if (!s.enabled) return false;
      if (s.isLocal) {
        return isDesktop;
      }
      return s.url.trim().isNotEmpty;
    }).toList();

    final List<MCPClientDef> nextClients = [];
    final List<MCPClientDef> clientsToConnect = [];
    bool toolsAutoEnabled = false;

    for (final s in activeServers) {
      final cachedTools = await _storage.loadCachedServerTools(s.id);

      final MCPClient client;
      if (s.isLocal) {
        client = LocalMCPClient(
          s,
          logCallback: (msg, {bool isError = false}) =>
              debugPrint('[Playground Local MCP Log: ${s.name}] $msg'),
        );
      } else {
        client = MCPClient(
          s.url,
          mcpEndpoint: s.mcpEndpoint,
          bearerToken: s.apiKey,
          apiPassword: s.apiPassword,
          logCallback: (msg, {bool isError = false}) =>
              debugPrint('[Playground MCP Log: ${s.name}] $msg'),
        );
      }

      final clientDef = MCPClientDef(
        name: s.id,
        client: client,
        displayName: s.name,
      );
      if (cachedTools.isNotEmpty) {
        clientDef.cachedTools = cachedTools;
      }
      nextClients.add(clientDef);

      bool hasSelectedTool = cachedTools.any(
        (t) => _enabledToolNames.contains(t.name),
      );
      if (!hasSelectedTool && cachedTools.isNotEmpty) {
        for (final t in cachedTools) {
          _enabledToolNames.add(t.name);
        }
        hasSelectedTool = true;
        toolsAutoEnabled = true;
      }

      final shouldConnect =
          hasSelectedTool ||
          cachedTools.isEmpty ||
          !_initializedClientIds.contains(s.id);

      if (shouldConnect) {
        clientsToConnect.add(clientDef);
      }
    }

    // Disconnect everything currently running
    await _mcpManager.disconnectAll();
    _mcpManager.clear();

    // Register all active client definitions
    for (final c in nextClients) {
      _mcpManager.registerClient(c);
    }

    // Trigger actual connections for selected/undiscovered servers
    if (clientsToConnect.isNotEmpty) {
      await Future.wait(
        clientsToConnect.map((c) => _connectClientAndCacheTools(c)),
      );
    }

    bool changed = toolsAutoEnabled;
    for (final clientDef in _mcpManager.clients) {
      if (clientDef.isConnected &&
          !_initializedClientIds.contains(clientDef.name)) {
        _initializedClientIds.add(clientDef.name);
        changed = true;
      }
    }

    if (changed) {
      await _storage.saveInitializedClients(_initializedClientIds);
      await _storage.saveEnabledTools(_enabledToolNames);
    }
  }

  Future<void> _connectClientAndCacheTools(MCPClientDef c) async {
    try {
      final wasInitialized = _initializedClientIds.contains(c.name);
      final hadAnySelected = c.availableTools.any(
        (t) => _enabledToolNames.contains(t.name),
      );
      await c.client.connect();
      if (c.client.availableTools.isNotEmpty) {
        await _storage.saveCachedServerTools(c.name, c.client.availableTools);
        c.cachedTools = c.client.availableTools;
        if (!wasInitialized || !hadAnySelected) {
          for (final t in c.client.availableTools) {
            _enabledToolNames.add(t.name);
          }
          await _storage.saveEnabledTools(_enabledToolNames);
        }
        _initializedClientIds.add(c.name);
        await _storage.saveInitializedClients(_initializedClientIds);
      }
    } catch (e) {
      debugPrint(
        '[Playground] Failed to connect/discover tools for ${c.label}: $e',
      );
    }
  }

  Future<void> initializeAllUndiscoveredServers() async {
    final undiscovered = _mcpManager.clients.where((c) {
      final s = _servers.where((srv) => srv.id == c.name).firstOrNull;
      if (s == null || !s.enabled) return false;
      return !c.isConnected && c.availableTools.isEmpty;
    }).toList();

    if (undiscovered.isEmpty) return;

    await Future.wait(undiscovered.map((c) => _connectClientAndCacheTools(c)));

    bool changed = false;
    for (final clientDef in undiscovered) {
      if (clientDef.isConnected) {
        _initializedClientIds.add(clientDef.name);
        changed = true;
      }
    }

    if (changed) {
      await _storage.saveInitializedClients(_initializedClientIds);
    }

    await _syncMcpServers();
  }

  Future<void> connectServer(String id) async {
    var clients = _mcpManager.clients.where((c) => c.name == id);
    if (clients.isEmpty) {
      await _syncMcpServers();
      clients = _mcpManager.clients.where((c) => c.name == id);
    }
    if (clients.isEmpty) return;
    final clientDef = clients.first;
    if (clientDef.isConnected) return;

    await _connectClientAndCacheTools(clientDef);

    notifyListeners();
  }

  Future<void> syncMcpServers() async {
    await _syncMcpServers();
  }

  void clearChat() {
    _messages.clear();
    _subAgents.clear();
    _pendingParts.clear();
    _promptQueue.clear();
    _pendingSteerMessages.clear();
    _claudeBackgroundTasks = const [];
    _errorMessage = null;
    if (isClaudeCodeActive && _claudeCodeService != null) {
      _claudeCodeService!.clearSession();
    }
    _claudePromptTokens = 0;
    _claudeCompletionTokens = 0;
    _claudeTotalTokens = 0;
    _claudeEstimatedCostUsd = null;
    notifyListeners();
  }

  /// Loads external or restored messages into the conversation history.
  void loadMessages(List<ChatMessage> messages, {bool clearExisting = true}) {
    if (clearExisting) {
      _messages.clear();
      _subAgents.clear();
      _pendingParts.clear();
    }
    _messages.addAll(messages);
    _errorMessage = null;
    notifyListeners();
  }

  Future<List<ChatMessage>> _preprocessMessagesForLlm(
    List<ChatMessage> messages,
    bool isMultiModal,
  ) async {
    final List<ChatMessage> processed = [];
    for (final m in messages) {
      if (m.role == ChatRole.user &&
          ((m.attachments != null && m.attachments!.isNotEmpty) ||
              (m.parts != null && m.parts!.isNotEmpty))) {
        final buffer = StringBuffer(m.content);
        final imagesOnly = <MessageAttachment>[];
        final availableDocParts = (m.parts ?? const <ChatContentPart>[])
            .whereType<DocumentPart>()
            .where((p) => p.textContent != null && p.textContent!.trim().isNotEmpty)
            .toList();
        final consumedDocParts = <DocumentPart>{};

        if (m.attachments != null) {
          for (final att in m.attachments!) {
            final mime = att.mimeType.toLowerCase();
            final name = att.name.toLowerCase();
            final isText = isTextFile(mime, name);

            if (isText && att.bytes != null) {
              try {
                final content = utf8.decode(att.bytes!, allowMalformed: true);
                buffer.writeln('\n\n[Attached File: ${att.name}]');
                buffer.writeln('--- CONTENT START ---');
                buffer.writeln(content);
                buffer.writeln('--- CONTENT END ---');
              } catch (_) {}
            } else if (att.bytes != null && mime.startsWith('image/')) {
              imagesOnly.add(att);
            } else {
              DocumentPart? matchedDoc;
              for (final doc in availableDocParts) {
                if (!consumedDocParts.contains(doc) && doc.fileName == att.name) {
                  matchedDoc = doc;
                  break;
                }
              }
              if (matchedDoc != null) {
                consumedDocParts.add(matchedDoc);
                buffer.writeln('\n\n[Attached File: ${att.name}]');
                buffer.writeln('--- CONTENT START ---');
                buffer.writeln(matchedDoc.textContent!);
                buffer.writeln('--- CONTENT END ---');
              } else {
                buffer.writeln(
                  '\n\n[Attached binary file: ${att.name} (${att.mimeType}) — text extraction unavailable]',
                );
              }
            }
          }
        }

        List<ChatContentPart>? effectiveParts;
        if (m.parts != null && m.parts!.isNotEmpty) {
          final keptNonTextParts = <ChatContentPart>[];
          for (final part in m.parts!) {
            if (part is DocumentPart) {
              if (!consumedDocParts.contains(part)) {
                keptNonTextParts.add(part);
              }
            } else if (isMultiModal && part is! TextPart) {
              keptNonTextParts.add(part);
            }
          }
          if (keptNonTextParts.isNotEmpty) {
            final filtered = <ChatContentPart>[];
            for (final part in m.parts!) {
              if (part is TextPart) {
                filtered.add(part);
              } else if (keptNonTextParts.contains(part)) {
                filtered.add(part);
              }
            }
            if (filtered.isNotEmpty) {
              effectiveParts = filtered;
            }
          }
        }

        processed.add(
          ChatMessage(
            id: m.id,
            role: m.role,
            content: buffer.toString(),
            timestamp: m.timestamp,
            attachments: isMultiModal && imagesOnly.isNotEmpty
                ? imagesOnly
                : null,
            parts: effectiveParts,
          ),
        );
      } else if (m.role == ChatRole.tool) {
        final cleanedContent = _stripBase64AndBinary(m.content);
        processed.add(
          ChatMessage(
            id: m.id,
            role: m.role,
            content: cleanedContent,
            timestamp: m.timestamp,
            toolName: m.toolName,
            attachments: m.attachments,
            parts: m.parts,
          ),
        );
      } else {
        processed.add(m);
      }
    }

    if (_enableEpisodicMemory && processed.length > 20) {
      final compressor = ContextCompressor(
        tokenThreshold: 4000,
        memoryStore: episodicMemoryStore,
      );
      if (compressor.shouldCompress(processed)) {
        final compressionResult = await compressor.compress(
          llmConfig: activeLlmConfig,
          messages: processed,
        );
        if (compressionResult.compressedTurnCount > 0 &&
            compressionResult.compressedTokens <
                compressionResult.originalTokens) {
          _log(
            '[EpisodicMemory] Context auto-compressed (${compressionResult.originalTokens} -> ${compressionResult.compressedTokens} tokens).',
          );
          return compressionResult.compressedMessages;
        }
      }
    }

    return processed;
  }

  String _stripBase64AndBinary(String text) {
    var result = text;

    // 1. Check if the entire text is just a raw base64 string
    final cleanRaw = text.trim().replaceAll(RegExp(r'\s+'), '');
    if (cleanRaw.length > 100 && _looksLikeBase64(cleanRaw)) {
      return '[Binary/Image Data]';
    }

    // 2. Try JSON replacement (if the text is JSON containing base64)
    try {
      final decoded = jsonDecode(text.trim());
      final cleaned = _cleanJsonBase64(decoded);
      if (cleaned == null) {
        return '[Binary/Image Data]';
      }
      return const JsonEncoder.withIndent('  ').convert(cleaned);
    } catch (_) {
      // Not JSON
    }

    // 3. Fallback: regex search and replace base64 PNG blocks or general base64 blocks
    final base64Regex = RegExp(
      r'(iVBORw0KGgo[a-zA-Z0-9+/=\s\r\n]{50,})|([A-Za-z0-9+/]{100,}[=]{0,2})',
    );
    result = result.replaceAll(base64Regex, '[Binary/Image Data]');

    // Also strip data:image/... or data:application/... URI patterns
    final dataUriRegex = RegExp(
      r'data:[^/]+/[^;]+;base64,[a-zA-Z0-9+/=\s\r\n]+',
    );
    result = result.replaceAll(dataUriRegex, '[Binary/Image Data]');

    return result.trim();
  }

  bool _looksLikeBase64(String str) {
    if (str.startsWith('iVBORw0KGgo') || str.startsWith('data:')) return true;
    final clean = str.replaceAll(RegExp(r'\s+'), '');
    if (clean.length < 50) return false;
    final hasBase64Chars = RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(clean);
    return hasBase64Chars;
  }

  dynamic _cleanJsonBase64(dynamic val) {
    if (val is String) {
      final clean = val.trim().replaceAll(RegExp(r'\s+'), '');
      if (clean.length > 100 && _looksLikeBase64(clean)) {
        return '[Binary/Image Data]';
      }
      return val;
    } else if (val is Map) {
      final nextMap = <String, dynamic>{};
      for (final entry in val.entries) {
        nextMap[entry.key.toString()] = _cleanJsonBase64(entry.value);
      }
      return nextMap;
    } else if (val is List) {
      return val.map((item) => _cleanJsonBase64(item)).toList();
    }
    return val;
  }

  void _log(String message) {
    if (enableLogging) {
      debugPrint('[McpPlayground] $message');
    }
  }

  /// Sends a message and triggers the agentic tool call loop.
  /// Submits a user prompt, executing turns and tools.
  void submitPrompt(String text) => sendMessage(text);

  Future<void> sendMessage(
    String text, {
    List<MessageAttachment>? attachments,
  }) async {
    if (text.trim().isEmpty &&
        (attachments == null || attachments.isEmpty) &&
        _pendingParts.isEmpty) {
      return;
    }

    if (_generating) {
      final snapshotParts = List<ChatContentPart>.from(_pendingParts);
      _pendingParts.clear();
      enqueuePrompt(
        text,
        attachments: attachments,
        parts: snapshotParts.isNotEmpty ? snapshotParts : null,
      );
      return;
    }

    _errorMessage = null;
    _cancelRequested = false;
    _steerInterruptRequested = false;
    _generating = true;
    notifyListeners();

    _log('User Message: $text');

    try {
      // ── Downscale images to optimal dimension for LLM vision models ─────
      List<MessageAttachment>? processedAttachments = attachments;
      if (attachments != null && attachments.isNotEmpty) {
        final optList = <MessageAttachment>[];
        for (final att in attachments) {
          if (att.bytes != null && ImageOptimizer.isImageMime(att.mimeType)) {
            final optBytes = await ImageOptimizer.shrinkToOptimalSize(
              att.bytes!,
              maxDimension: 1024,
            );
            optList.add(
              att.copyWith(
                bytes: optBytes,
                size: optBytes.length,
                mimeType: ImageOptimizer.detectMimeType(
                  optBytes,
                  fallback: att.mimeType,
                ),
              ),
            );
          } else {
            optList.add(att);
          }
        }
        processedAttachments = optList;
      }

      if (_pendingParts.isNotEmpty) {
        final optParts = <ChatContentPart>[];
        for (final part in _pendingParts) {
          if (part is ImagePart) {
            final rawBytes = part.resolvedBytes;
            if (rawBytes != null) {
              final optBytes = await ImageOptimizer.shrinkToOptimalSize(
                rawBytes,
                maxDimension: 1024,
              );
              optParts.add(
                ImagePart.fromBytes(
                  optBytes,
                  mimeType: ImageOptimizer.detectMimeType(
                    optBytes,
                    fallback: part.mimeType,
                  ),
                ),
              );
            } else {
              optParts.add(part);
            }
          } else {
            optParts.add(part);
          }
        }
        _pendingParts
          ..clear()
          ..addAll(optParts);
      }

      final trimmedInput = text.trim();

      // ── Slash commands handling ────────────────────────────────────
      if (trimmedInput == '/turn_limit' ||
          trimmedInput.startsWith('/turn_limit ')) {
        final arg = trimmedInput
            .replaceFirst(RegExp(r'^/(turn_limit|turn-limit)'), '')
            .trim();
        if (arg.isEmpty) {
          final display = _turnLimit <= 0 ? '0 (unlimited)' : '$_turnLimit';
          _messages.add(
            ChatMessage(
              id: _uuid.v4(),
              content:
                  'Current turn limit: $display.\n\nUsage:\n- `/turn_limit 0` — Set to unlimited\n- `/turn_limit <number>` — Set turn limit\n- `/turn_limit` — Show current setting',
              role: ChatRole.assistant,
              timestamp: DateTime.now(),
            ),
          );
        } else {
          final val = int.tryParse(arg);
          if (val == null || val < 0) {
            _messages.add(
              ChatMessage(
                id: _uuid.v4(),
                content:
                    '⚠️ Invalid value: `$arg`. Please specify a positive number or 0 for unlimited.\n\nUsage: `/turn_limit 0` (unlimited) or `/turn_limit 10`',
                role: ChatRole.assistant,
                timestamp: DateTime.now(),
              ),
            );
          } else {
            _turnLimit = val;
            final display = _turnLimit <= 0 ? '0 (unlimited)' : '$_turnLimit';
            _messages.add(
              ChatMessage(
                id: _uuid.v4(),
                content: 'Turn limit set to $display.',
                role: ChatRole.assistant,
                timestamp: DateTime.now(),
              ),
            );
          }
        }
        notifyListeners();
        return;
      }

      if (trimmedInput == '/max_tool_calls' ||
          trimmedInput.startsWith('/max_tool_calls ') ||
          trimmedInput == '/max_tool_iterations' ||
          trimmedInput.startsWith('/max_tool_iterations ')) {
        final arg = trimmedInput
            .replaceFirst(
              RegExp(
                r'^/(max_tool_calls|max-tool-calls|max_tool_iterations|max-tool-iterations)',
              ),
              '',
            )
            .trim();
        if (arg.isEmpty) {
          final display = _maxToolIterations <= 0
              ? '0 (unlimited)'
              : '$_maxToolIterations';
          _messages.add(
            ChatMessage(
              id: _uuid.v4(),
              content:
                  'Current max tool calls: $display.\n\nUsage:\n- `/max_tool_calls 0` — Set to unlimited\n- `/max_tool_calls <number>` — Set max tool calls\n- `/max_tool_calls` — Show current setting',
              role: ChatRole.assistant,
              timestamp: DateTime.now(),
            ),
          );
        } else {
          final val = int.tryParse(arg);
          if (val == null || val < 0) {
            _messages.add(
              ChatMessage(
                id: _uuid.v4(),
                content:
                    '⚠️ Invalid value: `$arg`. Please specify a positive number or 0 for unlimited.\n\nUsage: `/max_tool_calls 0` (unlimited) or `/max_tool_calls 30`',
                role: ChatRole.assistant,
                timestamp: DateTime.now(),
              ),
            );
          } else {
            _maxToolIterations = val;
            final display = _maxToolIterations <= 0
                ? '0 (unlimited)'
                : '$_maxToolIterations';
            _messages.add(
              ChatMessage(
                id: _uuid.v4(),
                content: 'Max tool calls set to $display.',
                role: ChatRole.assistant,
                timestamp: DateTime.now(),
              ),
            );
          }
        }
        notifyListeners();
        return;
      }

      // Check session turn limit
      final currentTurnCount = _messages
          .where((m) => m.role == ChatRole.user)
          .length;
      if (_turnLimit > 0 && currentTurnCount >= _turnLimit) {
        _messages.add(
          ChatMessage(
            id: _uuid.v4(),
            content:
                '⚠️ Session turn limit ($_turnLimit) reached. Use /turn_limit <n> to increase or /turn_limit 0 for unlimited.',
            role: ChatRole.assistant,
            timestamp: DateTime.now(),
          ),
        );
        notifyListeners();
        return;
      }

      final extractedDocParts = <DocumentPart>[];
      if (processedAttachments != null && attachmentTextExtractor != null) {
        for (final att in processedAttachments) {
          final mime = att.mimeType.toLowerCase();
          final name = att.name.toLowerCase();
          if (!isTextFile(mime, name) && !mime.startsWith('image/')) {
            try {
              final extracted = await attachmentTextExtractor!(att);
              if (extracted != null && extracted.trim().isNotEmpty) {
                extractedDocParts.add(
                  DocumentPart(
                    fileName: att.name,
                    mimeType: att.mimeType,
                    textContent: extracted,
                  ),
                );
              }
            } catch (e) {
              _log('[AttachmentExtractor] Failed to extract ${att.name}: $e');
            }
          }
        }
      }

      final activeLlmConfig = _llmConfig;
      if (activeLlmConfig.provider == LlmProvider.claudeCode) {
        await _sendMessageViaClaudeCode(
          text,
          config: activeLlmConfig,
          attachments: processedAttachments,
          extractedDocParts: extractedDocParts,
        );
        return;
      }

      final subPrompts = parseSubPromptSteps(text);
      _log('Parsed ${subPrompts.length} sub-prompt steps.');

      String? lastToolOutput;
      String? lastTaskResult;

      for (int i = 0; i < subPrompts.length; i++) {
        // ── Cancellation check between sub-prompts ──────────────────────────
        if (_cancelRequested) {
          _messages.add(
            ChatMessage(
              id: _uuid.v4(),
              content:
                  'Execution cancelled by user. Remaining sub-prompts skipped.',
              role: ChatRole.system,
              type: MessageType.log,
              timestamp: DateTime.now(),
            ),
          );
          notifyListeners();
          break;
        }
        final step = subPrompts[i];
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
            (i + 1 < subPrompts.length) &&
            (subPrompts[i + 1].text.contains(r'${tool_result}') ||
                subPrompts[i + 1].text.contains('[tool_result]'));

        // Reset tool loop tracking for this step
        _toolIterationCount = 0;
        _forceNoToolCallsNextTurn = false;
        _forcedNoToolHintNextTurn = null;
        _executedToolCallIds.clear();
        final loopGuard = ToolLoopGuard();

        // 1. Add User Message (first step uses attachments if any, subsequent steps don't)
        List<ChatContentPart>? initialParts;
        if (i == 0 &&
            (_pendingParts.isNotEmpty || extractedDocParts.isNotEmpty)) {
          final staged = <ChatContentPart>[];
          if (prompt.trim().isNotEmpty) staged.add(TextPart(prompt));

          final existingAttachmentBytes =
              processedAttachments
                  ?.where(
                    (a) =>
                        a.bytes != null &&
                        ImageOptimizer.isImageMime(a.mimeType),
                  )
                  .map((a) => a.bytes!.length)
                  .toSet() ??
              <int>{};

          for (final part in _pendingParts) {
            if (part is ImagePart) {
              final partBytes = part.resolvedBytes;
              if (partBytes != null &&
                  existingAttachmentBytes.contains(partBytes.length)) {
                continue; // Prevent duplicate image across attachments and parts
              }
            }
            staged.add(part);
          }
          staged.addAll(extractedDocParts);
          if (staged.isNotEmpty) {
            initialParts = staged;
          }
        }

        final userMsg = ChatMessage(
          id: _uuid.v4(),
          content: prompt,
          role: ChatRole.user,
          attachments: (i == 0) ? processedAttachments : null,
          parts: initialParts,
          timestamp: DateTime.now(),
        );
        if (i == 0) {
          _pendingParts.clear();
        }
        _messages.add(userMsg);
        notifyListeners();

        final stepNewMsgs = <ChatMessage>[];

        // 3. Execution System Prompt
        String systemPrompt;
        if (_chatMode) {
          systemPrompt =
              _systemPrompt.trim().isNotEmpty &&
                  !_systemPrompt.contains('mcp_list_tools') &&
                  !_systemPrompt.contains('equipped with tools')
              ? _systemPrompt
              : 'You are a helpful AI assistant. Answer user questions directly and conversationally without tools.';
        } else {
          systemPrompt = _systemPrompt.trim().isNotEmpty
              ? _systemPrompt
              : 'You are an agent equipped with tools. Focus on the user\'s task. '
                    'Use the tool schemas precisely. If you decide to call a tool, generate the tool call block. '
                    'Present final answers directly. Present code and logs inside clean formatting.';
        }

        if (!_chatMode) {
          // Inject static tool-calling rules before variable skill/tool sections
          // so the leading system prompt prefix remains byte-identical for KV caching.
          if (_injectToolCallingRules) {
            systemPrompt +=
                '\n\n'
                'Tool execution rules:\n'
                '- Each tool execution result is returned in a JSON structure: {"tool": "name", "id": "unique_id", "tool_executed": true, "tool_result": ...}.\n'
                '- Once a tool has been successfully executed (tool_executed is true), you must NEVER call that tool with the same "id" or parameters again.\n'
                '- Instead, formulate your final response to the user using the result provided in tool_result.';
          }

          // Append static active skill instructions if present
          if (_activeSkill != null &&
              _activeSkill!.skillDef.trim().isNotEmpty) {
            systemPrompt +=
                '\n\n### Active Skill (${_activeSkill!.name}):\n${_activeSkill!.skillDef.trim()}';
          }

          // List dynamic skills deterministically by name without volatile
          // [Active]/[Inactive] flags so activating a skill does not invalidate
          // the cached system+tools prefix on Hypura / llama.cpp.
          if (_dynamicSkills.isNotEmpty) {
            final sortedSkills = List<SkillDefinition>.from(_dynamicSkills)
              ..sort((a, b) => a.name.compareTo(b.name));
            systemPrompt +=
                '\n\nAvailable Dynamic Skills (call activate_skills to activate):\n';
            for (final s in sortedSkills) {
              systemPrompt += '- ${s.name}: ${s.description}\n';
            }
          }
        }

        // Filter step tools
        final stepEnabled = step.enabledToolNames;
        final bool stepHasTools = stepEnabled != null
            ? stepEnabled.isNotEmpty
            : (_localTools.isNotEmpty || _mcpManager.availableTools.isNotEmpty);

        // Inject active tool descriptions into system prompt
        final List<MCPTool> allAvailableTools = [];

        if (_progressiveMcpDiscovery) {
          final activeCatalogTools = _localTools
              .where((t) => _enabledToolNames.contains(t.name))
              .toList();
          final listTool = McpListToolsTool(
            mcpManager: _mcpManager,
            localTools: activeCatalogTools,
          );
          final callTool = McpCallToolTool(
            mcpManager: _mcpManager,
            localTools: activeCatalogTools,
          );
          allAvailableTools.add(listTool.toMCPTool());
          allAvailableTools.add(callTool.toMCPTool());
        } else {
          allAvailableTools.addAll(_localTools.map((t) => t.toMCPTool()));
          allAvailableTools.addAll(_mcpManager.availableTools);
        }

        // Dynamic Skills Tools
        final activateTool = _dynamicSkills.isNotEmpty
            ? ActivateSkillsTool(
                availableSkills: _dynamicSkills.map((s) => s.name).toList(),
                onActivate: (skills) async {
                  _activeSkillNames.addAll(skills);
                  _log('[Skills] Activated: ${skills.join(", ")}');
                  notifyListeners();
                  return 'Activated skills: ${skills.join(", ")}';
                },
              )
            : null;
        final deactivateTool = _dynamicSkills.isNotEmpty
            ? DeactivateSkillsTool(
                onDeactivate: (skills) async {
                  _activeSkillNames.removeAll(skills);
                  _log('[Skills] Deactivated: ${skills.join(", ")}');
                  notifyListeners();
                  return 'Deactivated skills: ${skills.join(", ")}';
                },
              )
            : null;

        // Episodic Memory Tool
        final memoryTool = _enableEpisodicMemory
            ? RetrieveMemoryTool(memoryStore: episodicMemoryStore)
            : null;

        // Sub-Agent Delegation Tool
        final delegateTool = _enableSubAgents
            ? DelegateTaskTool(
                runner:
                    ({
                      required String assignee,
                      required String task,
                      List<String>? enabledTools,
                      String? model,
                    }) async {
                      final subId = _uuid.v4();
                      final subExec = SubAgentExecution(
                        id: subId,
                        task: task,
                        depth: 1,
                        startedAt: DateTime.now(),
                      );
                      _subAgents[subId] = subExec;
                      _log(
                        '[SubAgent] Started: $task (assignee: $assignee, model: ${model ?? activeLlmConfig.model})',
                      );
                      notifyListeners();

                      try {
                        final subTools = enabledTools != null
                            ? allAvailableTools
                                  .where((t) => enabledTools.contains(t.name))
                                  .toList()
                            : allAvailableTools
                                  .where((t) => t.name != 'delegate_task')
                                  .toList();

                        final subMessages = <ChatMessage>[
                          ChatMessage.user(task),
                        ];

                        final subConfig = (model != null && model.isNotEmpty)
                            ? activeLlmConfig.copyWith(model: model)
                            : activeLlmConfig;

                        String resultText = '';
                        int subIterations = 0;
                        const maxSubIterations = 5;

                        while (subIterations < maxSubIterations) {
                          subIterations++;
                          final subResponse = await LLMService.generate(
                            config: subConfig,
                            messages: subMessages,
                            tools: subTools,
                            systemPrompt:
                                'You are an autonomous specialist sub-agent ($assignee) tasked with: $task\n'
                                'You have access to specialized tools. You must actively execute the tools to inspect code, query telemetry, or audit dependencies. '
                                'Do not just state your intent or give conversational preamble. Run the tools immediately, analyze their results, and provide the complete audit report.',
                          );

                          if (subResponse.toolCalls.isEmpty) {
                            resultText = subResponse.text;
                            break;
                          }

                          // Execute each tool call and feed results back to the sub-agent
                          for (final call in subResponse.toolCalls) {
                            subExec.addProgress(
                              'Executing tool ${call.name}...',
                            );
                            notifyListeners();

                            final localMatch = _localTools
                                .where((t) => t.name == call.name)
                                .toList();
                            MCPToolResult? toolRes;

                            // 1. Plan Mode Guard
                            final planGuard = checkPlanModeToolRestriction(call.name, call.arguments);
                            if (planGuard != null) {
                              toolRes = planGuard;
                            } else {
                              // 2. Human-in-the-Loop Tool Permissions
                              final explicitRisk = localMatch.isNotEmpty
                                  ? localMatch.first.riskLevel
                                  : null;
                              toolRes = await _evaluateHitlToolApproval(
                                toolName: call.name,
                                arguments: call.arguments,
                                explicitRisk: explicitRisk,
                                onWaitingForApproval: (_) {
                                  subExec.addProgress(
                                    'Waiting for approval for ${call.name}...',
                                  );
                                  notifyListeners();
                                },
                              );

                              if (toolRes == null) {
                                if (localMatch.isNotEmpty) {
                                  toolRes = await localMatch.first.execute(
                                    call.arguments,
                                  );
                                } else {
                                  toolRes = await _mcpManager.callTool(
                                    call.name,
                                    call.arguments,
                                  );
                                }
                              }
                            }

                            final textRes = toolRes.content
                                .where((c) => c.type == 'text')
                                .map((c) => c.text ?? '')
                                .join('\n');

                            subExec.addProgress(
                              'Received output from ${call.name}',
                            );
                            notifyListeners();

                            subMessages.add(
                              ChatMessage(
                                id: call.id,
                                content: 'Calling tool: ${call.name}',
                                role: ChatRole.assistant,
                                type: MessageType.toolCall,
                                toolName: call.name,
                                toolArguments: call.arguments,
                                timestamp: DateTime.now(),
                              ),
                            );
                            subMessages.add(
                              ChatMessage(
                                id: call.id,
                                role: ChatRole.tool,
                                type: MessageType.toolResponse,
                                toolName: call.name,
                                content: textRes,
                                timestamp: DateTime.now(),
                              ),
                            );
                          }
                        }

                        if (resultText.isEmpty && subMessages.isNotEmpty) {
                          resultText = subMessages.last.content;
                        }
                        if (resultText.isEmpty) {
                          resultText = 'Completed task.';
                        }

                        subExec.complete(resultText);
                        _log('[SubAgent] Completed: $task');
                        notifyListeners();
                        return resultText;
                      } catch (e) {
                        subExec.fail(e.toString());
                        _log('[SubAgent] Failed: $e');
                        notifyListeners();
                        rethrow;
                      }
                    },
              )
            : null;

        if (activateTool != null) {
          allAvailableTools.add(activateTool.toMCPTool());
        }
        if (deactivateTool != null) {
          allAvailableTools.add(deactivateTool.toMCPTool());
        }
        if (memoryTool != null) allAvailableTools.add(memoryTool.toMCPTool());
        if (delegateTool != null) {
          allAvailableTools.add(delegateTool.toMCPTool());
        }

        final List<MCPTool> activeStepTools = LLMService.sortToolsDeterministically(
          allAvailableTools.where((t) {
            if (stepEnabled != null) {
              return stepEnabled.contains(t.name);
            }
            if (_progressiveMcpDiscovery &&
                (t.name == 'mcp_list_tools' || t.name == 'mcp_call_tool')) {
              return true;
            }
            if (_enableEpisodicMemory && t.name == 'retrieve_memory') return true;
            if (_enableSubAgents && t.name == 'delegate_task') return true;
            if (_dynamicSkills.isNotEmpty &&
                (t.name == 'activate_skills' || t.name == 'deactivate_skills')) {
              return true;
            }
            return _enabledToolNames.contains(t.name);
          }).toList(),
        );

        if (stepHasTools &&
            activeStepTools.isNotEmpty &&
            !activeLlmConfig.useNativeToolCall) {
          systemPrompt += '\n\nAvailable Tools:\n';
          for (final tool in activeStepTools) {
            systemPrompt += '- Tool Name: ${tool.name}\n';
            if (tool.description != null && tool.description!.isNotEmpty) {
              systemPrompt += '  Description: ${tool.description}\n';
            }
            if (tool.inputSchema != null) {
              systemPrompt +=
                  '  Input Schema: ${jsonEncode(LLMService.sanitizeSchemaForLlm(tool.inputSchema))}\n';
            }
          }
        }

        _log('System Prompt for step ${i + 1}:\n$systemPrompt');

        bool continueLoop = true;

        while (continueLoop) {
          // ── Cancellation check between tool iterations ───────────────────
          if (_cancelRequested) {
            _messages.add(
              ChatMessage(
                id: _uuid.v4(),
                content: '⏹️ Generation stopped by user.',
                role: ChatRole.assistant,
                type: MessageType.text,
                timestamp: DateTime.now(),
              ),
            );
            notifyListeners();
            break;
          }

          _pendingSteerMessages.clear();
          _steerInterruptRequested = false;

          if (_maxToolIterations > 0 &&
              _toolIterationCount >= _maxToolIterations) {
            final limitMsg = ChatMessage(
              id: _uuid.v4(),
              content:
                  'Maximum tool iteration limit ($_maxToolIterations) reached. '
                  'Please refine your request or ask for help.',
              role: ChatRole.assistant,
              timestamp: DateTime.now(),
            );
            _messages.add(limitMsg);
            stepNewMsgs.add(limitMsg);
            notifyListeners();
            break;
          }

          // Build tools list (may be suppressed on forced-final turn)
          final List<MCPTool> mcpTools = [];
          if (!_chatMode && !_forceNoToolCallsNextTurn) {
            mcpTools.addAll(activeStepTools);
          }

          final volatileParts = <String>[];
          if (_dynamicTurnContext != null &&
              _dynamicTurnContext!.trim().isNotEmpty) {
            volatileParts.add(_dynamicTurnContext!.trim());
          }
          if (!_chatMode && _activeSkillNames.isNotEmpty) {
            final sortedActiveSkills = _dynamicSkills
                .where((s) => _activeSkillNames.contains(s.name))
                .toList()
              ..sort((a, b) => a.name.compareTo(b.name));
            if (sortedActiveSkills.isNotEmpty) {
              final names = sortedActiveSkills.map((s) => s.name).join(', ');
              volatileParts.add('Active Dynamic Skills: $names');
              for (final skill in sortedActiveSkills) {
                final prompt = skill.systemPrompt?.trim() ?? '';
                if (prompt.isNotEmpty) {
                  volatileParts.add(
                    '### Active Skill (${skill.name}):\n$prompt',
                  );
                }
              }
            }
          }
          final List<ChatMessage> requestMsgs =
              LLMService.attachDynamicContextToUserTurn(
                await _preprocessMessagesForLlm(
                  _messages,
                  activeLlmConfig.isMultiModal,
                ),
                volatileParts.isNotEmpty ? volatileParts.join('\n\n') : null,
              );
          if (_forceNoToolCallsNextTurn && _forcedNoToolHintNextTurn != null) {
            requestMsgs.add(
              ChatMessage(
                id: _uuid.v4(),
                content: _forcedNoToolHintNextTurn!,
                role: ChatRole.user,
                timestamp: DateTime.now(),
              ),
            );
            _forceNoToolCallsNextTurn = false;
            _forcedNoToolHintNextTurn = null;
          }

          _log('Generating LLM response...');
          final LLMResponse response;
          if (activeLlmConfig.useStreaming ||
              activeLlmConfig.isSlm ||
              activeLlmConfig.provider == LlmProvider.ollama) {
            final assistantId = _uuid.v4();
            final streamMsg = ChatMessage(
              id: assistantId,
              content: '',
              role: ChatRole.assistant,
              timestamp: DateTime.now(),
            );
            _messages.add(streamMsg);
            notifyListeners();

            final textBuffer = StringBuffer();
            LLMResponse? finalResponse;

            try {
              _streamingStatus = null;
              await for (final chunk in LLMService.generateStream(
                config: activeLlmConfig,
                messages: requestMsgs,
                tools: mcpTools,
                systemPrompt: systemPrompt,
              )) {
                if (_cancelRequested || _steerInterruptRequested) break;
                if (chunk.statusMessage != null &&
                    chunk.statusMessage!.isNotEmpty) {
                  _streamingStatus = chunk.statusMessage;
                  _notifyStreamingListeners();
                }
                if (chunk.textDelta.isNotEmpty) {
                  _streamingStatus = null;
                  textBuffer.write(chunk.textDelta);
                  final idx = _messages.indexWhere((m) => m.id == assistantId);
                  if (idx != -1) {
                    _messages[idx] = streamMsg.copyWith(
                      content: textBuffer.toString(),
                    );
                    _notifyStreamingListeners();
                  }
                }
                if (chunk.isDone) {
                  _streamingStatus = null;
                  finalResponse = chunk.finalResponse;
                  _flushStreamingListeners();
                }
              }
            } finally {
              _streamingStatus = null;
              _cancelStreamingThrottle();
              _messages.removeWhere((m) => m.id == assistantId);
            }

            if (_cancelRequested) break;
            if (_steerInterruptRequested) continue;
            response =
                finalResponse ?? LLMResponse(text: textBuffer.toString());
          } else {
            response = await LLMService.generate(
              config: activeLlmConfig,
              messages: requestMsgs,
              tools: mcpTools,
              systemPrompt: systemPrompt,
            );
          }

          // ── Cancellation check after LLM returns ──────────────────────
          if (_cancelRequested) {
            _messages.add(
              ChatMessage(
                id: _uuid.v4(),
                content: '⏹️ Generation stopped by user.',
                role: ChatRole.assistant,
                type: MessageType.text,
                timestamp: DateTime.now(),
              ),
            );
            notifyListeners();
            break;
          }

          if (response.toolCalls.isEmpty) {
            final hasSteer = _pendingSteerMessages.isNotEmpty;
            final replyText = response.text.trim().isNotEmpty
                ? response.text
                : (_chatMode
                      ? 'I do not have access to real-time tools or capabilities in Direct Chat mode to determine that.'
                      : (_toolIterationCount > 0
                            ? 'Completed tool executions.'
                            : 'The model returned an empty response.'));
            final textMsg = ChatMessage(
              id: _uuid.v4(),
              content: replyText,
              role: ChatRole.assistant,
              timestamp: DateTime.now(),
              isIntermediate: hasSteer,
            );
            if (!hasSteer || response.text.trim().isNotEmpty) {
              if (hasSteer) {
                final steerIdx = _messages.indexWhere(
                  (m) => m.id == _pendingSteerMessages.first.id,
                );
                if (steerIdx != -1) {
                  _messages.insert(steerIdx, textMsg);
                } else {
                  _messages.add(textMsg);
                }
              } else {
                _messages.add(textMsg);
              }
              stepNewMsgs.add(textMsg);
            }
            _log('Assistant Response: $replyText');
            continueLoop = hasSteer;
          } else {
            if (response.text.trim().isNotEmpty) {
              final noteMsg = ChatMessage(
                id: _uuid.v4(),
                content: response.text.trim(),
                role: ChatRole.assistant,
                timestamp: DateTime.now(),
                isIntermediate: true,
              );
              _messages.add(noteMsg);
              stepNewMsgs.add(noteMsg);
            }
            final call = response.toolCalls.first;
            _log(
              'Assistant Tool Call: ${call.name} with arguments: ${jsonEncode(call.arguments)}',
            );

            _toolIterationCount++;
            final loopEval = loopGuard.evaluate(call.name, call.arguments);

            if (loopEval.action == LoopAction.block) {
              final blockText =
                  loopEval.message ??
                  '⛔ [EXECUTION BLOCKED]: Infinite tool loop detected. Tool "${call.name}" was invoked ${loopEval.repeatCount} times consecutively with identical parameters without making progress. Execution halted. Please analyze why this failed and summarize your answer to the user.';
              _log(
                '⛔ Loop guard blocked tool call: ${call.name} (${loopEval.repeatCount}x)',
              );

              final blockMsg = ChatMessage(
                id: call.id,
                content: blockText,
                role: ChatRole.tool,
                type: MessageType.toolResponse,
                toolName: call.name,
                toolResult: MCPToolResult.error(blockText),
                timestamp: DateTime.now(),
              );
              _messages.add(blockMsg);
              stepNewMsgs.add(blockMsg);
              notifyListeners();

              _forceNoToolCallsNextTurn = true;
              _forcedNoToolHintNextTurn = blockText;
              continueLoop = true;
              continue;
            }

            final hasDuplicateId = _executedToolCallIds.contains(call.id);

            if (hasDuplicateId) {
              String previousResult = _messages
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
                content: activeLlmConfig.provider == LlmProvider.ollama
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
              _messages.add(dupMsg);
              stepNewMsgs.add(dupMsg);
              notifyListeners();

              continueLoop = true;
              continue;
            }

            _executedToolCallIds.add(call.id);

            final callMsg = ChatMessage(
              id: call.id,
              content:
                  'Calling tool: ${call.name} with arguments: ${jsonEncode(call.arguments)}',
              role: ChatRole.assistant,
              type: MessageType.toolCall,
              toolName: call.name,
              toolArguments: call.arguments,
              timestamp: DateTime.now(),
            );
            _messages.add(callMsg);
            stepNewMsgs.add(callMsg);
            notifyListeners();

            _log('Executing Tool: ${call.name}');
            MCPToolResult? result;
            final localMatch = _localTools
                .where((t) => t.name == call.name)
                .toList();

            final activeCatalogTools = _localTools
                .where((t) => _enabledToolNames.contains(t.name))
                .toList();

            // 1. Plan Mode Guard: block source code modifications in /plan mode
            final planGuard = checkPlanModeToolRestriction(call.name, call.arguments);
            if (planGuard != null) {
              result = planGuard;
            }

            // 2. Human-in-the-Loop Tool Permissions
            if (result == null) {
              final explicitRisk =
                  localMatch.isNotEmpty ? localMatch.first.riskLevel : null;
              result = await _evaluateHitlToolApproval(
                toolName: call.name,
                arguments: call.arguments,
                explicitRisk: explicitRisk,
                onWaitingForApproval: (risk) => _log(
                  '⚠️ Tool Approval Requested for: ${call.name} ($risk)',
                ),
                onDecision: (risk, decision) {
                  if (decision == ToolApprovalDecision.alwaysAccept) {
                    _log('Auto-approval enabled for risk level: $risk');
                  } else if (decision ==
                      ToolApprovalDecision.acceptEditsInWorkspace) {
                    _log(
                      'Session permission mode switched to acceptEdits within workspace.',
                    );
                  } else if (decision == ToolApprovalDecision.deny) {
                    _log(
                      '❌ Tool execution of "${call.name}" was REJECTED by user.',
                    );
                  }
                },
              );
            }

            result ??= await _executeToolWithCancellation(() async {
                if (_progressiveMcpDiscovery && call.name == 'mcp_list_tools') {
                  return await McpListToolsTool(
                    mcpManager: _mcpManager,
                    localTools: activeCatalogTools,
                  ).execute(call.arguments);
                } else if (_progressiveMcpDiscovery &&
                    call.name == 'mcp_call_tool') {
                  return await McpCallToolTool(
                    mcpManager: _mcpManager,
                    localTools: activeCatalogTools,
                    fallbackLlmConfig: _llmConfig,
                  ).execute(call.arguments);
                } else if (memoryTool != null && call.name == 'retrieve_memory') {
                  return await memoryTool.execute(call.arguments);
                } else if (delegateTool != null && call.name == 'delegate_task') {
                  return await delegateTool.execute(call.arguments);
                } else if (activateTool != null && call.name == 'activate_skills') {
                  return await activateTool.execute(call.arguments);
                } else if (deactivateTool != null &&
                    call.name == 'deactivate_skills') {
                  return await deactivateTool.execute(call.arguments);
                } else if (localMatch.isNotEmpty) {
                  return await localMatch.first.execute(call.arguments);
                } else {
                  return await _mcpManager.callTool(call.name, call.arguments);
                }
              });

            if (_cancelRequested) {
              _log('🛑 Tool execution cancelled by user. Terminating generation.');
              final stopMsg = ChatMessage(
                id: _uuid.v4(),
                content: '⏹️ Generation stopped by user.',
                role: ChatRole.assistant,
                type: MessageType.text,
                timestamp: DateTime.now(),
              );
              _messages.add(stopMsg);
              stepNewMsgs.add(stopMsg);
              notifyListeners();
              continueLoop = false;
              break;
            }

            final finalResult = result;
            final String responseContentText = finalResult.content
                .where((c) => c.type == 'text')
                .map((c) => c.text ?? '')
                .join('\n');

            _log('Tool Result: $responseContentText');

            String finalContentText = responseContentText;
            if (loopEval.action == LoopAction.warn &&
                loopEval.message != null) {
              finalContentText = '$finalContentText\n\n${loopEval.message}';
              _log(
                '⚠️ Injected loop warning into tool response for ${call.name} (${loopEval.repeatCount}x)',
              );
            }

            final String finalContent;
            if (activeLlmConfig.provider == LlmProvider.ollama) {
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
              toolResult: finalResult,
              timestamp: DateTime.now(),
            );
            _messages.add(resMsg);
            stepNewMsgs.add(resMsg);
            notifyListeners();

            final bool shouldStop =
                step.stopAfterToolCall ||
                _stopAfterToolCall ||
                nextNeedsToolResult;
            if (shouldStop) {
              continueLoop = false;
            }
          }
        }

        // Post-step processing: capture step output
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
            _log(
              'Captured step output for \${tool_result}/\${task_result} (${stepOutput.length} chars)',
            );
          } else {
            _log(
              'Captured step output for \${task_result} (${stepOutput.length} chars)',
            );
          }
        }

        final bool globalStopActive =
            _stopAfterToolCall && !nextNeedsToolResult;
        if (globalStopActive) {
          final nextWantsResult =
              (i + 1 < subPrompts.length) &&
              (subPrompts[i + 1].text.contains(r'${task_result}') ||
                  subPrompts[i + 1].text.contains('[task_result]'));
          if (!nextWantsResult &&
              stepNewMsgs.any((m) => m.role == ChatRole.tool)) {
            _log(
              '[stopAfterToolCall] Breaking sub-prompt chain after step ${i + 1} — no result consumer in next step',
            );
            break;
          }
        }
      }

      // Check session turns and trigger auto-rotation if max turns reached
      final totalUserTurns = _messages
          .where((m) => m.role == ChatRole.user)
          .length;
      if (_maxTurns > 0 && totalUserTurns >= _maxTurns) {
        _log('[Session] Reached max turns ($_maxTurns). Rotating session...');
        onSessionRotate?.call();
      }
    } catch (e) {
      _errorMessage = 'Execution error: $e';
      _log('Execution error: $e');
      _messages.add(
        ChatMessage(
          id: _uuid.v4(),
          content: '⚠️ Execution error: $e',
          role: ChatRole.assistant,
          type: MessageType.text,
          timestamp: DateTime.now(),
        ),
      );
    } finally {
      final wasCancelled = _cancelRequested;
      _generating = false;
      _cancelRequested = false;
      _steerInterruptRequested = false;
      notifyListeners();
      if (!wasCancelled && _promptQueue.isNotEmpty && !_isDisposed) {
        final next = _promptQueue.removeAt(0);
        if (next.parts.isNotEmpty) {
          _pendingParts.addAll(next.parts);
        }
        notifyListeners();
        Future.microtask(() {
          if (!_isDisposed && !_generating) {
            unawaited(
              sendMessage(
                next.text,
                attachments: next.attachments.isNotEmpty
                    ? next.attachments
                    : null,
              ),
            );
          }
        });
      }
    }
  }

  Future<MCPToolResult> _executeToolWithCancellation(
    Future<MCPToolResult> Function() runTool,
  ) async {
    if (_cancelRequested) {
      return MCPToolResult.error('Execution cancelled by user.');
    }
    final completer = Completer<MCPToolResult>();
    runTool().then((res) {
      if (!completer.isCompleted) completer.complete(res);
    }).catchError((err) {
      if (!completer.isCompleted) {
        completer.complete(MCPToolResult.error('Tool error: $err'));
      }
    });

    while (!completer.isCompleted) {
      if (_cancelRequested) {
        return MCPToolResult.error('Execution cancelled by user.');
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    return completer.future;
  }

  void _notifyStreamingListeners() {
    if (_isDisposed) return;
    final now = DateTime.now();
    final elapsed = _lastStreamNotifyAt == null
        ? streamNotifyThrottle
        : now.difference(_lastStreamNotifyAt!);
    if (elapsed >= streamNotifyThrottle) {
      _streamNotifyTimer?.cancel();
      _streamNotifyTimer = null;
      _hasPendingStreamNotify = false;
      _lastStreamNotifyAt = now;
      notifyListeners();
      return;
    }

    _hasPendingStreamNotify = true;
    if (_streamNotifyTimer != null) return;
    final remaining = streamNotifyThrottle - elapsed;
    _streamNotifyTimer = Timer(remaining, () {
      _streamNotifyTimer = null;
      if (_isDisposed || !_hasPendingStreamNotify) return;
      _hasPendingStreamNotify = false;
      _lastStreamNotifyAt = DateTime.now();
      notifyListeners();
    });
  }

  void _flushStreamingListeners() {
    _streamNotifyTimer?.cancel();
    _streamNotifyTimer = null;
    if (_hasPendingStreamNotify && !_isDisposed) {
      _hasPendingStreamNotify = false;
      _lastStreamNotifyAt = DateTime.now();
      notifyListeners();
    }
  }

  void _cancelStreamingThrottle() {
    _streamNotifyTimer?.cancel();
    _streamNotifyTimer = null;
    _hasPendingStreamNotify = false;
  }

  @visibleForTesting
  void debugNotifyStreamingListeners() => _notifyStreamingListeners();

  @visibleForTesting
  void debugFlushStreamingListeners() => _flushStreamingListeners();

  Future<void> _attachToClaudeAutoContinuation() async {
    if (_generating || _activeClaudeTurn != null || _isDisposed) return;
    _generating = true;
    _cancelRequested = false;
    notifyListeners();
    try {
      await _runClaudeTurn(claudeCodeService, alreadyStarted: true);
    } finally {
      final wasCancelled = _cancelRequested;
      _generating = false;
      _cancelRequested = false;
      notifyListeners();
      if (!wasCancelled && _promptQueue.isNotEmpty && !_isDisposed) {
        final next = _promptQueue.removeAt(0);
        if (next.parts.isNotEmpty) {
          _pendingParts.addAll(next.parts);
        }
        notifyListeners();
        Future.microtask(() {
          if (!_isDisposed && !_generating) {
            unawaited(
              sendMessage(
                next.text,
                attachments: next.attachments.isNotEmpty
                    ? next.attachments
                    : null,
              ),
            );
          }
        });
      }
    }
  }

  Future<void> _sendMessageViaClaudeCode(
    String text, {
    required LlmConfig config,
    List<MessageAttachment>? attachments,
    List<DocumentPart> extractedDocParts = const [],
  }) async {
    final svc = claudeCodeService;
    _ensureClaudeEventsSubscribed();

    final userMsg = ChatMessage(
      id: _uuid.v4(),
      content: text,
      role: ChatRole.user,
      timestamp: DateTime.now(),
      attachments: attachments,
      parts: extractedDocParts.isNotEmpty
          ? [
              if (text.trim().isNotEmpty) TextPart(text),
              ...extractedDocParts,
            ]
          : null,
    );
    _messages.add(userMsg);

    final desiredCfg = ClaudeCodeConfig.fromLlmConfig(config);
    svc.updateConfig(desiredCfg, restartIfRunning: false);

    final mode = (_codingSubMode == '/plan' || _codingSubMode == '/ask')
        ? 'plan'
        : 'code';

    final images = <({String mimeType, String base64Data})>[];
    if (attachments != null) {
      for (final att in attachments) {
        if (att.bytes != null && ImageOptimizer.isImageMime(att.mimeType)) {
          images.add((
            mimeType: att.mimeType,
            base64Data: base64Encode(att.bytes!),
          ));
        }
      }
    }
    final promptParts = <String>[
      if (text.trim().isNotEmpty) text,
      for (final doc in extractedDocParts)
        if (doc.textContent != null && doc.textContent!.trim().isNotEmpty)
          '[Attached File: ${doc.fileName}]\n${doc.textContent}',
    ];

    await _runClaudeTurn(
      svc,
      initialPrompt: promptParts.join('\n\n'),
      images: images,
      mode: mode,
      alreadyStarted: false,
    );
  }

  Future<void> _runClaudeTurn(
    ClaudeCodeService svc, {
    String? initialPrompt,
    List<({String mimeType, String base64Data})> images = const [],
    String mode = 'code',
    bool alreadyStarted = false,
  }) async {
    var currentAssistantId = _uuid.v4();
    var currentStreamMsg = ChatMessage(
      id: currentAssistantId,
      content: '',
      role: ChatRole.assistant,
      timestamp: DateTime.now(),
    );
    _messages.add(currentStreamMsg);
    _streamingStatus = null;
    notifyListeners();

    final turnCompleter = Completer<void>();
    _activeClaudeTurn = turnCompleter;
    final textBuffer = StringBuffer();

    void insertCardSplittingNarration(ChatMessage cardMsg) {
      final hasNarration = textBuffer.toString().trim().isNotEmpty;
      final idx = _messages.indexWhere((m) => m.id == currentAssistantId);
      if (hasNarration && idx != -1) {
        _messages[idx] = currentStreamMsg.copyWith(
          content: textBuffer.toString().trim(),
          isIntermediate: true,
        );
        textBuffer.clear();
        _messages.insert(idx + 1, cardMsg);
        currentAssistantId = _uuid.v4();
        currentStreamMsg = ChatMessage(
          id: currentAssistantId,
          content: '',
          role: ChatRole.assistant,
          timestamp: DateTime.now(),
        );
        _messages.insert(idx + 2, currentStreamMsg);
      } else if (idx != -1) {
        _messages.insert(idx, cardMsg);
      } else {
        _messages.add(cardMsg);
      }
      notifyListeners();
    }

    final turnSub = svc.events.listen((event) {
      if (_isDisposed) {
        if (!turnCompleter.isCompleted) turnCompleter.complete();
        return;
      }
      switch (event) {
        case ClaudeChunkEvent(:final text):
          _streamingStatus = null;
          textBuffer.write(text);
          final idx = _messages.indexWhere((m) => m.id == currentAssistantId);
          if (idx != -1) {
            _messages[idx] = currentStreamMsg.copyWith(
              content: textBuffer.toString(),
              isIntermediate: false,
            );
            _notifyStreamingListeners();
          }
        case ClaudeStatusEvent(:final message):
          _streamingStatus = message;
          _log('[ClaudeCode] $message');
          _notifyStreamingListeners();
        case ClaudeToolUseEvent(:final toolId, :final toolName, :final input):
          _log('[ClaudeCode] Tool call: $toolName');
          final callMsg = ChatMessage(
            id: toolId.isNotEmpty ? toolId : _uuid.v4(),
            content: 'Calling tool: $toolName with arguments: ${jsonEncode(input)}',
            role: ChatRole.assistant,
            type: MessageType.toolCall,
            toolName: toolName,
            toolArguments: input,
            timestamp: DateTime.now(),
          );
          insertCardSplittingNarration(callMsg);
        case ClaudeToolResultEvent(
            :final toolId,
            :final toolName,
            :final isError,
            :final output,
          ):
          _log('[ClaudeCode] Tool result: $toolName (error=$isError)');
          final resMsg = ChatMessage(
            id: toolId.isNotEmpty ? '${toolId}_res' : _uuid.v4(),
            content: output,
            role: ChatRole.tool,
            type: MessageType.toolResponse,
            toolName: toolName,
            toolResult: MCPToolResult(
              content: [MCPContent(type: 'text', text: output)],
              isError: isError,
            ),
            timestamp: DateTime.now(),
          );
          insertCardSplittingNarration(resMsg);
        case ClaudePermissionRequestEvent(
            :final requestId,
            :final toolName,
            :final input,
            :final riskLevel,
          ):
          unawaited(() async {
            if (toolName == 'AskUserQuestion' && input['questions'] is List) {
              final questions = (input['questions'] as List)
                  .whereType<Map>()
                  .map((m) => Map<String, dynamic>.from(m))
                  .toList();
              if (questions.isNotEmpty) {
                Map<String, String>? answers;
                if (onAskUserQuestion != null) {
                  answers = await onAskUserQuestion!(questions);
                } else {
                  final answersCompleter = Completer<Map<String, String>?>();
                  _pendingToolApproval = PendingToolApproval(
                    id: requestId,
                    toolName: toolName,
                    arguments: input,
                    riskLevel: riskLevel,
                    completer: Completer<ToolApprovalDecision>(),
                    answersCompleter: answersCompleter,
                  );
                  notifyListeners();
                  answers = await answersCompleter.future;
                  _pendingToolApproval = null;
                  notifyListeners();
                }

                if (answers != null && answers.isNotEmpty) {
                  svc.respondPermission(
                    requestId,
                    approved: true,
                    always: false,
                    updatedInput: <String, dynamic>{
                      ...input,
                      'answers': answers,
                    },
                  );
                } else {
                  svc.respondPermission(
                    requestId,
                    approved: false,
                    always: false,
                  );
                }
                return;
              }
            }

            final completer = Completer<ToolApprovalDecision>();
            _pendingToolApproval = PendingToolApproval(
              id: requestId,
              toolName: toolName,
              arguments: input,
              riskLevel: riskLevel,
              completer: completer,
            );
            notifyListeners();
            final decision = await completer.future;
            _pendingToolApproval = null;
            notifyListeners();
            svc.respondPermission(
              requestId,
              approved: decision != ToolApprovalDecision.deny,
              always: decision == ToolApprovalDecision.alwaysAccept ||
                  decision == ToolApprovalDecision.acceptEditsInWorkspace,
            );
          }());
        case ClaudeErrorEvent(:final message, :final code):
          _errorMessage = message;
          if (code == 'CLAUDE_NOT_FOUND') {
            _claudeCliMissingPromptPending = true;
            notifyListeners();
          }
          _log('[ClaudeCode ERROR] $message');
          _messages.add(
            ChatMessage(
              id: _uuid.v4(),
              content: message,
              role: ChatRole.system,
              type: MessageType.log,
              timestamp: DateTime.now(),
            ),
          );
          if (!turnCompleter.isCompleted) turnCompleter.complete();
        case ClaudeDoneEvent():
          if (!turnCompleter.isCompleted) turnCompleter.complete();
        case ClaudeProcessClosedEvent():
          if (!turnCompleter.isCompleted) turnCompleter.complete();
        default:
          break;
      }
    });

    try {
      if (!alreadyStarted) {
        if (!svc.isRunning) {
          await svc.start(
            workspaceDir: _workspaceDirectory,
            mode: mode,
            mcpServers: _servers,
          );
        }
        if (!turnCompleter.isCompleted && svc.isRunning) {
          svc.sendPrompt(initialPrompt ?? '', images: images);
          await turnCompleter.future;
        }
      } else {
        await turnCompleter.future;
      }
    } finally {
      await turnSub.cancel();
      if (identical(_activeClaudeTurn, turnCompleter)) {
        _activeClaudeTurn = null;
      }
      _streamingStatus = null;
      _flushStreamingListeners();
      _cancelStreamingThrottle();
      final idx = _messages.indexWhere((m) => m.id == currentAssistantId);
      if (idx != -1 && _messages[idx].content.trim().isEmpty) {
        _messages.removeAt(idx);
      }
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _cancelStreamingThrottle();
    LLMService.removeClaudeCodeEventListener(_handleClaudeGlobalEvent);
    unawaited(_claudeEventsSub?.cancel());
    if (_ownsClaudeCodeService && _claudeCodeService != null) {
      unawaited(_claudeCodeService!.dispose());
    }
    _mcpManager.removeListener(notifyListeners);
    _mcpManager.disconnectAll();
    _mcpManager.dispose();
    super.dispose();
  }
}
