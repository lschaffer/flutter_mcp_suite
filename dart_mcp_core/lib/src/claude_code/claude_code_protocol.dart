import 'dart:convert';

import '../mcp/local_tools.dart';
import '../models/models.dart';

/// Describes a model option reported by `claude` CLI's `initialize` handshake.
class ClaudeModelOption {
  final String name;
  final String model;
  final String? resolvedModel;
  final String displayName;
  final String? description;
  final bool isDefault;
  final bool supportsEffort;
  final List<String> supportedEffortLevels;

  const ClaudeModelOption({
    required this.name,
    required this.model,
    this.resolvedModel,
    required this.displayName,
    this.description,
    this.isDefault = false,
    this.supportsEffort = true,
    this.supportedEffortLevels = const ['low', 'medium', 'high', 'max'],
  });

  /// Display label matching `cli.vs` / `cli.vscode`, e.g.
  /// `Default (recommended) (claude-opus-5-5)` or `Sonnet (claude-sonnet-5)`.
  String get formattedLabel {
    final versionTag = (resolvedModel != null && resolvedModel!.isNotEmpty)
        ? resolvedModel!
        : (displayName != name ? name : '');
    if (versionTag.isNotEmpty && !displayName.contains(versionTag)) {
      return '$displayName ($versionTag)';
    }
    return displayName.isNotEmpty ? displayName : name;
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'model': model,
        if (resolvedModel != null) 'resolvedModel': resolvedModel,
        'displayName': displayName,
        if (description != null) 'description': description,
        'isDefault': isDefault,
        'supportsEffort': supportsEffort,
        'supportedEffortLevels': supportedEffortLevels,
      };

  factory ClaudeModelOption.fromJson(Map<String, dynamic> json) {
    final levels = (json['supportedEffortLevels'] as List?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false) ??
        const <String>[];
    final supportsEffort = json['supportsEffort'] as bool? ?? levels.isNotEmpty;
    return ClaudeModelOption(
      name: (json['name'] ?? 'default').toString(),
      model: (json['model'] ?? json['name'] ?? 'default').toString(),
      resolvedModel: json['resolvedModel'] as String?,
      displayName:
          (json['displayName'] ?? json['model'] ?? json['name'] ?? 'default')
              .toString(),
      description: json['description'] as String?,
      isDefault: json['isDefault'] as bool? ?? false,
      supportsEffort: supportsEffort,
      supportedEffortLevels: supportsEffort ? levels : const [],
    );
  }
}

/// Fallback model list used before the CLI's `initialize` response arrives
/// (or on older CLI builds that do not emit `models`).
const List<ClaudeModelOption> kFallbackClaudeModels = [
  ClaudeModelOption(
    name: 'default',
    model: 'default',
    displayName: 'Default (Account Default)',
    isDefault: true,
    supportsEffort: true,
    supportedEffortLevels: ['low', 'medium', 'high', 'max'],
  ),
  ClaudeModelOption(
    name: 'opus',
    model: 'opus',
    displayName: 'Claude Opus (Latest)',
    supportsEffort: true,
    supportedEffortLevels: ['low', 'medium', 'high', 'xhigh', 'max'],
  ),
  ClaudeModelOption(
    name: 'sonnet',
    model: 'sonnet',
    displayName: 'Claude Sonnet (Latest)',
    supportsEffort: true,
    supportedEffortLevels: ['low', 'medium', 'high', 'max'],
  ),
  ClaudeModelOption(
    name: 'haiku',
    model: 'haiku',
    displayName: 'Claude Haiku (Fast)',
    supportsEffort: false,
    supportedEffortLevels: [],
  ),
];

/// A single rate-limit window reported by Claude Code (`rate_limit_event`).
class ClaudeRateLimitWindow {
  /// Fraction used in `0.0..1.0`.
  final double utilization;

  /// Optional reset timestamp as Unix epoch seconds.
  final int? resetsAt;

  const ClaudeRateLimitWindow({
    required this.utilization,
    this.resetsAt,
  });

  /// Percentage used clamped to `0..100`.
  int get percent => (utilization * 100).round().clamp(0, 100);
}

/// Live Pro/Max subscription rate-limit windows reported by Claude Code CLI.
class ClaudeRateLimitInfo {
  final String status;
  final ClaudeRateLimitWindow? fiveHour;
  final ClaudeRateLimitWindow? sevenDay;
  final int updatedAtMs;

  const ClaudeRateLimitInfo({
    required this.status,
    this.fiveHour,
    this.sevenDay,
    required this.updatedAtMs,
  });
}

/// Configuration snapshot passed to [ClaudeCodeService].
class ClaudeCodeConfig {
  final String cliPath;
  final String permissionMode;
  final String effort;
  final String model;
  final List<String> additionalDirs;
  final bool shareTealKitMcp;
  final bool autoContinueBackgroundTasks;

  const ClaudeCodeConfig({
    this.cliPath = '',
    this.permissionMode = 'default',
    this.effort = '',
    this.model = '',
    this.additionalDirs = const [],
    this.shareTealKitMcp = false,
    this.autoContinueBackgroundTasks = true,
  });

  factory ClaudeCodeConfig.fromLlmConfig(LlmConfig cfg) => ClaudeCodeConfig(
        cliPath: cfg.claudeCliPath.trim(),
        permissionMode: cfg.claudePermissionMode.trim().isEmpty
            ? 'default'
            : cfg.claudePermissionMode.trim(),
        effort: cfg.reasoningEffort?.trim() ?? '',
        model: cfg.model.trim(),
        additionalDirs: cfg.claudeAdditionalDirs,
        shareTealKitMcp: cfg.shareTealKitMcp,
        autoContinueBackgroundTasks: true,
      );

  ClaudeCodeConfig copyWith({
    String? cliPath,
    String? permissionMode,
    String? effort,
    String? model,
    List<String>? additionalDirs,
    bool? shareTealKitMcp,
    bool? autoContinueBackgroundTasks,
  }) {
    return ClaudeCodeConfig(
      cliPath: cliPath ?? this.cliPath,
      permissionMode: permissionMode ?? this.permissionMode,
      effort: effort ?? this.effort,
      model: model ?? this.model,
      additionalDirs: additionalDirs ?? this.additionalDirs,
      shareTealKitMcp: shareTealKitMcp ?? this.shareTealKitMcp,
      autoContinueBackgroundTasks:
          autoContinueBackgroundTasks ?? this.autoContinueBackgroundTasks,
    );
  }
}

/// Snapshot of a background task reported by Claude Code CLI
/// (`system/task_started`, `system/task_progress`, `system/task_notification`).
class ClaudeBackgroundTaskInfo {
  final String taskId;
  final String? taskType;
  final String description;
  final String status;
  final String? lastToolName;
  final String? summary;
  final String? outputFile;
  final int startedAtMs;
  final int updatedAtMs;

  const ClaudeBackgroundTaskInfo({
    required this.taskId,
    this.taskType,
    required this.description,
    this.status = 'running',
    this.lastToolName,
    this.summary,
    this.outputFile,
    required this.startedAtMs,
    required this.updatedAtMs,
  });

  ClaudeBackgroundTaskInfo copyWith({
    String? taskId,
    String? taskType,
    String? description,
    String? status,
    String? lastToolName,
    String? summary,
    String? outputFile,
    int? startedAtMs,
    int? updatedAtMs,
  }) {
    return ClaudeBackgroundTaskInfo(
      taskId: taskId ?? this.taskId,
      taskType: taskType ?? this.taskType,
      description: description ?? this.description,
      status: status ?? this.status,
      lastToolName: lastToolName ?? this.lastToolName,
      summary: summary ?? this.summary,
      outputFile: outputFile ?? this.outputFile,
      startedAtMs: startedAtMs ?? this.startedAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }
}

/// Detected installation/auth status of the local `claude` CLI binary.
class ClaudeCodeDetectedInfo {
  final bool available;
  final String? path;
  final String? version;
  final bool? loggedIn;
  final ClaudeRateLimitInfo? rateLimit;

  const ClaudeCodeDetectedInfo({
    required this.available,
    this.path,
    this.version,
    this.loggedIn,
    this.rateLimit,
  });
}

/// Fine-grained permission rules stored in `.claude/settings.local.json`.
class ClaudePermissionRules {
  final List<String> allow;
  final List<String> ask;
  final List<String> deny;

  const ClaudePermissionRules({
    this.allow = const [],
    this.ask = const [],
    this.deny = const [],
  });

  ClaudePermissionRules copyWith({
    List<String>? allow,
    List<String>? ask,
    List<String>? deny,
  }) =>
      ClaudePermissionRules(
        allow: allow ?? this.allow,
        ask: ask ?? this.ask,
        deny: deny ?? this.deny,
      );
}

/// Parses `.permissions.{allow,ask,deny}` from `.claude/settings.local.json`.
ClaudePermissionRules parseClaudeLocalSettingsPermissions(String? rawJson) {
  if (rawJson == null || rawJson.trim().isEmpty) {
    return const ClaudePermissionRules();
  }
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) return const ClaudePermissionRules();
    final perms = decoded['permissions'];
    if (perms is! Map) return const ClaudePermissionRules();
    List<String> clean(Object? raw) {
      if (raw is! List) return const [];
      return raw
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    }

    return ClaudePermissionRules(
      allow: clean(perms['allow']),
      ask: clean(perms['ask']),
      deny: clean(perms['deny']),
    );
  } catch (_) {
    return const ClaudePermissionRules();
  }
}

/// Merges [rules] into [existingJson] while preserving all unrelated keys in
/// `.claude/settings.local.json` and deduplicating/trimming entries.
String mergeClaudeLocalSettingsPermissions(
  String? existingJson,
  ClaudePermissionRules rules,
) {
  final root = <String, dynamic>{};
  if (existingJson != null && existingJson.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(existingJson);
      if (decoded is Map) {
        decoded.forEach((k, v) => root[k.toString()] = v);
      }
    } catch (_) {}
  }

  List<String> cleanUnique(List<String> input) {
    final seen = <String>{};
    final out = <String>[];
    for (final item in input) {
      final trimmed = item.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        out.add(trimmed);
      }
    }
    return out;
  }

  final existingPerms = root['permissions'];
  final permsMap = existingPerms is Map
      ? Map<String, dynamic>.from(existingPerms)
      : <String, dynamic>{};

  permsMap['allow'] = cleanUnique(rules.allow);
  permsMap['ask'] = cleanUnique(rules.ask);
  permsMap['deny'] = cleanUnique(rules.deny);
  root['permissions'] = permsMap;

  return '${const JsonEncoder.withIndent('  ').convert(root)}\n';
}

/// Pending `can_use_tool` control request awaiting user approval.
class ClaudePendingControlRequest {
  final String toolName;
  final Map<String, dynamic> input;
  final List<dynamic>? permissionSuggestions;

  const ClaudePendingControlRequest({
    required this.toolName,
    required this.input,
    this.permissionSuggestions,
  });
}

/// Base class for typed events emitted by [translateClaudeStreamObject] and
/// `ClaudeCodeService`.
sealed class ClaudeCodeEvent {
  const ClaudeCodeEvent();
}

class ClaudeReadyEvent extends ClaudeCodeEvent {
  final String model;
  final int toolsCount;
  final String? sessionId;

  const ClaudeReadyEvent({
    required this.model,
    required this.toolsCount,
    this.sessionId,
  });
}

class ClaudeModelsEvent extends ClaudeCodeEvent {
  final List<ClaudeModelOption> models;

  const ClaudeModelsEvent(this.models);
}

class ClaudeAuthStatusEvent extends ClaudeCodeEvent {
  final bool loggedIn;
  final String tokenSource;

  const ClaudeAuthStatusEvent({
    required this.loggedIn,
    required this.tokenSource,
  });
}

class ClaudeStartEvent extends ClaudeCodeEvent {
  const ClaudeStartEvent();
}

class ClaudeChunkEvent extends ClaudeCodeEvent {
  final String text;

  const ClaudeChunkEvent(this.text);
}

class ClaudeStatusEvent extends ClaudeCodeEvent {
  final String message;

  const ClaudeStatusEvent(this.message);
}

class ClaudeToolUseEvent extends ClaudeCodeEvent {
  final String toolId;
  final String toolName;
  final Map<String, dynamic> input;

  const ClaudeToolUseEvent({
    required this.toolId,
    required this.toolName,
    required this.input,
  });
}

class ClaudeToolResultEvent extends ClaudeCodeEvent {
  final String toolId;
  final String toolName;
  final bool isError;
  final String output;

  const ClaudeToolResultEvent({
    required this.toolId,
    required this.toolName,
    required this.isError,
    required this.output,
  });
}

class ClaudePermissionRequestEvent extends ClaudeCodeEvent {
  final String requestId;
  final String toolName;
  final Map<String, dynamic> input;
  final ToolRiskLevel riskLevel;

  const ClaudePermissionRequestEvent({
    required this.requestId,
    required this.toolName,
    required this.input,
    required this.riskLevel,
  });
}

class ClaudeUsageEvent extends ClaudeCodeEvent {
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final double? estimatedCostUsd;

  const ClaudeUsageEvent({
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    this.estimatedCostUsd,
  });
}

class ClaudeRateLimitEvent extends ClaudeCodeEvent {
  final ClaudeRateLimitInfo rateLimit;

  const ClaudeRateLimitEvent(this.rateLimit);
}

class ClaudeBackgroundTaskStartedEvent extends ClaudeCodeEvent {
  final ClaudeBackgroundTaskInfo task;
  final List<ClaudeBackgroundTaskInfo> activeTasks;

  const ClaudeBackgroundTaskStartedEvent({
    required this.task,
    required this.activeTasks,
  });
}

class ClaudeBackgroundTaskProgressEvent extends ClaudeCodeEvent {
  final ClaudeBackgroundTaskInfo task;
  final List<ClaudeBackgroundTaskInfo> activeTasks;

  const ClaudeBackgroundTaskProgressEvent({
    required this.task,
    required this.activeTasks,
  });
}

class ClaudeBackgroundTaskDoneEvent extends ClaudeCodeEvent {
  final String taskId;
  final String? taskType;
  final String description;
  final String status;
  final String summary;
  final String? outputFile;
  final int remainingCount;
  final List<ClaudeBackgroundTaskInfo> activeTasks;

  const ClaudeBackgroundTaskDoneEvent({
    required this.taskId,
    this.taskType,
    required this.description,
    required this.status,
    required this.summary,
    this.outputFile,
    required this.remainingCount,
    required this.activeTasks,
  });
}

class ClaudeDoneEvent extends ClaudeCodeEvent {
  final String? sessionId;

  const ClaudeDoneEvent({this.sessionId});
}

class ClaudeErrorEvent extends ClaudeCodeEvent {
  final String message;
  final String? code;

  const ClaudeErrorEvent(this.message, {this.code});
}

class ClaudeProcessClosedEvent extends ClaudeCodeEvent {
  final int exitCode;

  const ClaudeProcessClosedEvent(this.exitCode);
}

/// Mutable state maintained while translating NDJSON lines from `claude` CLI.
class ClaudeParserState {
  String? sessionId;
  String activeModel = 'default';
  int toolsCount = 0;
  bool isTurnActive = false;
  bool streamedTextInTurn = false;
  int lastThinkingHeartbeatMs = 0;
  final Map<String, String> toolNamesById = {};
  final Map<String, ClaudePendingControlRequest> pendingControlRequests = {};
  final Map<String, ClaudeBackgroundTaskInfo> activeBackgroundTasks = {};
  final Set<String> notifiedTaskIds = {};
  List<ClaudeModelOption> models = List<ClaudeModelOption>.from(
    kFallbackClaudeModels,
  );
  bool? loggedIn;
  ClaudeRateLimitInfo? rateLimit;

  void reset() {
    sessionId = null;
    activeModel = 'default';
    toolsCount = 0;
    isTurnActive = false;
    streamedTextInTurn = false;
    lastThinkingHeartbeatMs = 0;
    toolNamesById.clear();
    pendingControlRequests.clear();
    activeBackgroundTasks.clear();
    notifiedTaskIds.clear();
  }
}

String _extractXmlTag(String xml, String tag) {
  final re = RegExp('<$tag>([\\s\\S]*?)</$tag>', caseSensitive: false);
  final m = re.firstMatch(xml);
  return m?.group(1)?.trim() ?? '';
}

String _normalizeBgTaskStatus(Object? raw) {
  final lower = (raw ?? 'completed').toString().trim().toLowerCase();
  if (lower == 'failed' || lower == 'error') return 'failed';
  if (lower == 'stopped' || lower == 'cancelled' || lower == 'killed') {
    return 'stopped';
  }
  return 'completed';
}

/// Parses Claude Code's `<task-notification>...</task-notification>` XML block
/// emitted inside `user` messages when a background command finishes.
({String taskId, String status, String summary, String? outputFile})?
    parseTaskNotificationXml(String text) {
  if (text.isEmpty || !text.contains('<task-notification>')) return null;
  final blockMatch = RegExp(
    r'<task-notification>([\s\S]*?)</task-notification>',
    caseSensitive: false,
  ).firstMatch(text);
  if (blockMatch == null) return null;
  final inner = blockMatch.group(1) ?? '';
  final taskId = _extractXmlTag(inner, 'task-id').isNotEmpty
      ? _extractXmlTag(inner, 'task-id')
      : _extractXmlTag(inner, 'task_id');
  if (taskId.isEmpty) return null;
  final status = _normalizeBgTaskStatus(
    _extractXmlTag(inner, 'status').isNotEmpty
        ? _extractXmlTag(inner, 'status')
        : 'completed',
  );
  final summary = _extractXmlTag(inner, 'summary').isNotEmpty
      ? _extractXmlTag(inner, 'summary')
      : _extractXmlTag(inner, 'result');
  final rawOut = _extractXmlTag(inner, 'output-file').isNotEmpty
      ? _extractXmlTag(inner, 'output-file')
      : _extractXmlTag(inner, 'output_file');
  return (
    taskId: taskId,
    status: status,
    summary: summary,
    outputFile: rawOut.isNotEmpty ? rawOut : null,
  );
}

/// Normalizes a workspace path into Claude Code's `~/.claude/projects/<slug>`.
String encodeClaudeProjectSlug(String workspaceDir) {
  return workspaceDir.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '-');
}

/// Infers a [ToolRiskLevel] for a Claude Code native tool name.
ToolRiskLevel inferClaudeToolRisk(String toolName) {
  final lower = toolName.toLowerCase();
  if (lower.contains('bash') ||
      lower.contains('shell') ||
      lower.contains('exec')) {
    return ToolRiskLevel.execute;
  }
  if (lower.contains('delete') || lower.contains('remove')) {
    return ToolRiskLevel.delete;
  }
  if (lower.contains('write') ||
      lower.contains('edit') ||
      lower.contains('notebook')) {
    return ToolRiskLevel.write;
  }
  if (lower.contains('web') || lower.contains('fetch')) {
    return ToolRiskLevel.network;
  }
  return ToolRiskLevel.read;
}

/// Normalizes `models` / `supported_models` from `control_response`.
List<ClaudeModelOption> normalizeClaudeModels(List<dynamic> rawModels) {
  final out = <ClaudeModelOption>[];
  for (int i = 0; i < rawModels.length; i++) {
    final m = rawModels[i];
    if (m is! Map) continue;
    final value = (m['value'] ?? m['id'] ?? m['model'] ?? m['name'] ?? '')
        .toString()
        .trim();
    if (value.isEmpty) continue;
    final displayName =
        (m['displayName'] ?? m['display_name'] ?? m['label'] ?? value)
            .toString()
            .trim();
    final rawResolved =
        (m['resolvedModel'] ?? m['resolved_model'] ?? '').toString().trim();
    final resolvedModel = rawResolved.isEmpty ? null : rawResolved;
    final rawDesc = m['description']?.toString().trim();
    final description =
        (rawDesc == null || rawDesc.isEmpty) ? null : rawDesc;

    final rawLevels = m['supportedEffortLevels'] ?? m['supported_effort_levels'];
    final levels = rawLevels is List
        ? rawLevels
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false)
        : null;

    final explicitSupports = m['supportsEffort'] ?? m['supports_effort'];
    final bool supportsEffort = explicitSupports is bool
        ? explicitSupports
        : (levels != null
            ? levels.isNotEmpty
            : !value.toLowerCase().contains('haiku'));

    out.add(
      ClaudeModelOption(
        name: value,
        model: resolvedModel ?? (displayName != value ? displayName : value),
        resolvedModel: resolvedModel,
        displayName: displayName,
        description: description,
        isDefault: i == 0 || value == 'default',
        supportsEffort: supportsEffort,
        supportedEffortLevels: supportsEffort
            ? ((levels != null && levels.isNotEmpty)
                ? levels
                : const ['low', 'medium', 'high', 'max'])
            : const [],
      ),
    );
  }
  return out.isNotEmpty
      ? out
      : List<ClaudeModelOption>.from(kFallbackClaudeModels);
}

/// Converts enabled local [McpServerConfig] entries into Claude Code's
/// `--mcp-config` JSON structure (`{ mcpServers: { name: { command, args, env } } }`),
/// expanding `${VAR}` placeholders from [envLookup].
Map<String, dynamic> buildClaudeMcpConfigObject(
  List<McpServerConfig> servers, {
  Map<String, String> envLookup = const {},
}) {
  String expandEnv(String input) => input.replaceAllMapped(
        RegExp(r'\$\{([^}]+)\}'),
        (m) => envLookup[(m.group(1) ?? '').trim()] ?? '',
      );

  final mcpServers = <String, dynamic>{};
  for (final s in servers) {
    if (!s.enabled || !s.isLocal) continue;
    final name = s.name.trim();
    final rawCmd = (s.customLaunchCommand?.trim().isNotEmpty == true
            ? s.customLaunchCommand!
            : (s.localCommand ?? ''))
        .trim();
    if (name.isEmpty || rawCmd.isEmpty) continue;

    final parts = RegExp(r'(?:[^\s"]+|"[^"]*")+')
        .allMatches(rawCmd)
        .map((m) => m.group(0)!.replaceAll('"', ''))
        .toList();
    if (parts.isEmpty) continue;

    final cmd = expandEnv(parts.first);
    final args = parts.skip(1).map(expandEnv).toList();

    final envOut = <String, String>{};
    if (s.localEnvVars != null) {
      s.localEnvVars!.forEach((k, v) {
        if (k.trim().isNotEmpty) {
          envOut[k.trim()] = expandEnv(v);
        }
      });
    }

    mcpServers[name] = {
      'command': cmd,
      'args': args,
      if (envOut.isNotEmpty) 'env': envOut,
    };
  }

  return {'mcpServers': mcpServers};
}

/// Defensive translator from a single Claude Code `stream-json` NDJSON object
/// into zero or more typed [ClaudeCodeEvent] instances. Unknown event types and
/// subtypes are safely ignored so CLI updates never crash the host UI.
List<ClaudeCodeEvent> translateClaudeStreamObject(
  Map<String, dynamic> obj,
  ClaudeParserState state, {
  int? nowMs,
}) {
  final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final events = <ClaudeCodeEvent>[];
  final type = (obj['type'] ?? '').toString().trim();

  final rawSessionId = obj['session_id'];
  if (rawSessionId is String && rawSessionId.trim().isNotEmpty) {
    state.sessionId = rawSessionId.trim();
  }

  switch (type) {
    case 'system':
      final subtype = (obj['subtype'] ?? '').toString().trim();
      if (subtype == 'init') {
        final rawModel = obj['model'];
        if (rawModel is String && rawModel.trim().isNotEmpty) {
          state.activeModel = rawModel.trim();
        }
        final rawTools = obj['tools'];
        if (rawTools is List) {
          state.toolsCount = rawTools.length;
        }
        final rawModels = obj['models'];
        if (rawModels is List && rawModels.isNotEmpty) {
          state.models = normalizeClaudeModels(rawModels);
          events.add(ClaudeModelsEvent(state.models));
        }
        events.add(
          ClaudeReadyEvent(
            model: state.activeModel,
            toolsCount: state.toolsCount,
            sessionId: state.sessionId,
          ),
        );
      } else if (subtype == 'status' && obj['status'] != null) {
        events.add(ClaudeStatusEvent(obj['status'].toString()));
      } else if (subtype == 'task_started') {
        final taskId = (obj['task_id'] ?? obj['taskId'] ?? 'bg_$ts')
            .toString()
            .trim();
        final rawType = (obj['task_type'] ?? obj['taskType'] ?? '')
            .toString()
            .trim();
        final taskType = rawType.isEmpty ? null : rawType;
        final description =
            (obj['description'] ?? obj['summary'] ?? 'Background task')
                .toString()
                .trim();
        state.notifiedTaskIds.remove(taskId);
        final task = ClaudeBackgroundTaskInfo(
          taskId: taskId,
          taskType: taskType,
          description: description,
          status: 'running',
          startedAtMs: ts,
          updatedAtMs: ts,
        );
        state.activeBackgroundTasks[taskId] = task;
        events.add(
          ClaudeBackgroundTaskStartedEvent(
            task: task,
            activeTasks: List.unmodifiable(state.activeBackgroundTasks.values),
          ),
        );
      } else if (subtype == 'task_progress') {
        final taskId = (obj['task_id'] ?? obj['taskId'] ?? '').toString().trim();
        if (taskId.isNotEmpty) {
          final existing = state.activeBackgroundTasks[taskId];
          final description = (obj['description'] ??
                  existing?.description ??
                  'Background task')
              .toString()
              .trim();
          final rawTool = (obj['last_tool_name'] ??
                  obj['lastToolName'] ??
                  existing?.lastToolName ??
                  '')
              .toString()
              .trim();
          final rawSummary =
              (obj['summary'] ?? existing?.summary ?? '').toString().trim();
          final rawType = (obj['task_type'] ?? obj['taskType'] ?? '')
              .toString()
              .trim();
          final updated = ClaudeBackgroundTaskInfo(
            taskId: taskId,
            taskType:
                existing?.taskType ?? (rawType.isEmpty ? null : rawType),
            description: description,
            status: 'running',
            lastToolName: rawTool.isEmpty ? null : rawTool,
            summary: rawSummary.isEmpty ? null : rawSummary,
            startedAtMs: existing?.startedAtMs ?? ts,
            updatedAtMs: ts,
          );
          state.activeBackgroundTasks[taskId] = updated;
          events.add(
            ClaudeBackgroundTaskProgressEvent(
              task: updated,
              activeTasks:
                  List.unmodifiable(state.activeBackgroundTasks.values),
            ),
          );
        }
      } else if (subtype == 'task_notification') {
        final taskId = (obj['task_id'] ?? obj['taskId'] ?? 'bg_$ts')
            .toString()
            .trim();
        if (state.notifiedTaskIds.add(taskId)) {
          final existing = state.activeBackgroundTasks.remove(taskId);
          final status = _normalizeBgTaskStatus(obj['status']);
          final description = (obj['description'] ??
                  existing?.description ??
                  'Background task')
              .toString()
              .trim();
          final summary =
              (obj['summary'] ?? obj['result'] ?? description).toString().trim();
          final rawOut =
              (obj['output_file'] ?? obj['outputFile'] ?? '').toString().trim();
          final rawType = (obj['task_type'] ?? obj['taskType'] ?? '')
              .toString()
              .trim();
          events.add(
            ClaudeBackgroundTaskDoneEvent(
              taskId: taskId,
              taskType:
                  existing?.taskType ?? (rawType.isEmpty ? null : rawType),
              description: description,
              status: status,
              summary: summary,
              outputFile: rawOut.isEmpty ? null : rawOut,
              remainingCount: state.activeBackgroundTasks.length,
              activeTasks:
                  List.unmodifiable(state.activeBackgroundTasks.values),
            ),
          );
        }
      }
      break;

    case 'control_response':
      final outerResp = obj['response'];
      final resp = (outerResp is Map && outerResp['response'] is Map)
          ? outerResp['response'] as Map
          : (outerResp is Map ? outerResp : const {});
      final rawModels =
          resp['models'] ?? resp['supported_models'] ?? resp['supportedModels'];
      if (rawModels is List && rawModels.isNotEmpty) {
        state.models = normalizeClaudeModels(rawModels);
        events.add(ClaudeModelsEvent(state.models));
      }
      final account = resp['account'];
      if (account is Map) {
        final tokenSource = (account['tokenSource'] ??
                account['token_source'] ??
                '')
            .toString()
            .trim()
            .toLowerCase();
        if (tokenSource.isNotEmpty) {
          state.loggedIn = tokenSource != 'none';
          events.add(
            ClaudeAuthStatusEvent(
              loggedIn: state.loggedIn!,
              tokenSource: tokenSource,
            ),
          );
        } else {
          final email = (account['email'] ?? '').toString().trim();
          final subType = (account['subscriptionType'] ??
                  account['subscription_type'] ??
                  '')
              .toString()
              .trim();
          final apiProvider =
              (account['apiProvider'] ?? account['api_provider'] ?? '')
                  .toString()
                  .trim();
          if (email.isNotEmpty || subType.isNotEmpty || apiProvider.isNotEmpty) {
            state.loggedIn = true;
            events.add(
              ClaudeAuthStatusEvent(
                loggedIn: true,
                tokenSource: subType.isNotEmpty ? subType : apiProvider,
              ),
            );
          }
        }
      }
      break;

    case 'stream_event':
      final inner = obj['event'];
      if (inner is! Map) break;
      final innerType = (inner['type'] ?? '').toString();
      if (innerType == 'content_block_delta') {
        final delta = inner['delta'];
        if (delta is! Map) break;
        final deltaType = delta['type'];
        if (deltaType == 'text_delta') {
          final text = delta['text'];
          if (text is String && text.isNotEmpty) {
            if (!state.isTurnActive) {
              state.isTurnActive = true;
              events.add(const ClaudeStartEvent());
            }
            state.streamedTextInTurn = true;
            events.add(ClaudeChunkEvent(text));
          }
        } else if (deltaType == 'thinking_delta') {
          if (ts - state.lastThinkingHeartbeatMs >= 4000) {
            state.lastThinkingHeartbeatMs = ts;
            events.add(const ClaudeStatusEvent('Claude is reasoning...'));
          }
        }
      } else if (innerType == 'content_block_start') {
        final block = inner['content_block'];
        if (block is Map && block['type'] == 'text') {
          if (state.streamedTextInTurn) {
            events.add(const ClaudeChunkEvent('\n\n'));
          }
        } else if (block is Map && block['type'] == 'tool_use') {
          final name = (block['name'] ?? 'tool').toString();
          final id = block['id']?.toString();
          if (id != null && id.isNotEmpty) {
            state.toolNamesById[id] = name;
          }
          events.add(ClaudeStatusEvent('Calling tool: $name...'));
        }
      }
      break;

    case 'assistant':
      final msg = obj['message'];
      if (msg is! Map) break;
      final rawModel = msg['model'];
      if (rawModel is String && rawModel.trim().isNotEmpty) {
        state.activeModel = rawModel.trim();
      }
      final content = msg['content'];
      if (content is! List) break;
      for (final block in content) {
        if (block is! Map) continue;
        final blockType = block['type'];
        if (blockType == 'text') {
          final text = block['text'];
          if (text is String && text.isNotEmpty && !state.streamedTextInTurn) {
            if (!state.isTurnActive) {
              state.isTurnActive = true;
              events.add(const ClaudeStartEvent());
            }
            events.add(ClaudeChunkEvent(text));
          }
        } else if (blockType == 'tool_use') {
          final toolName = (block['name'] ?? 'tool').toString();
          final toolId = (block['id'] ?? '').toString();
          if (toolId.isNotEmpty) {
            state.toolNamesById[toolId] = toolName;
          }
          final rawInput = block['input'];
          final input = rawInput is Map
              ? Map<String, dynamic>.from(rawInput)
              : <String, dynamic>{};
          events.add(
            ClaudeToolUseEvent(
              toolId: toolId,
              toolName: toolName,
              input: input,
            ),
          );
        }
      }
      break;

    case 'user':
      final msg = obj['message'];
      final rawMsgContent = msg is Map ? msg['content'] : null;

      void emitXmlTaskNotification(String rawText) {
        final parsed = parseTaskNotificationXml(rawText);
        if (parsed == null || !state.notifiedTaskIds.add(parsed.taskId)) return;
        final existing = state.activeBackgroundTasks.remove(parsed.taskId);
        final description = existing?.description ??
            (parsed.summary.isNotEmpty ? parsed.summary : 'Background task');
        events.add(
          ClaudeBackgroundTaskDoneEvent(
            taskId: parsed.taskId,
            taskType: existing?.taskType,
            description: description,
            status: parsed.status,
            summary: parsed.summary.isNotEmpty ? parsed.summary : description,
            outputFile: parsed.outputFile,
            remainingCount: state.activeBackgroundTasks.length,
            activeTasks: List.unmodifiable(state.activeBackgroundTasks.values),
          ),
        );
      }

      if (rawMsgContent is String) {
        emitXmlTaskNotification(rawMsgContent);
      }
      if (rawMsgContent is! List) break;
      for (final block in rawMsgContent) {
        if (block is! Map) continue;
        if (block['type'] == 'text' && block['text'] is String) {
          emitXmlTaskNotification(block['text'] as String);
          continue;
        }
        if (block['type'] != 'tool_result') continue;
        final toolId = (block['tool_use_id'] ?? '').toString();
        final toolName = state.toolNamesById[toolId] ?? 'tool';
        final isError = block['is_error'] == true;
        final rawOut = block['content'];
        final String output;
        if (rawOut is String) {
          output = rawOut;
        } else if (rawOut is List) {
          output = rawOut
              .map((c) => c is String
                  ? c
                  : (c is Map && c['text'] != null
                      ? c['text'].toString()
                      : jsonEncode(c)))
              .join('\n');
        } else if (rawOut != null) {
          output = jsonEncode(rawOut);
        } else {
          output = '';
        }
        events.add(
          ClaudeToolResultEvent(
            toolId: toolId,
            toolName: toolName,
            isError: isError,
            output: output,
          ),
        );
      }
      break;

    case 'control_request':
      final reqId = (obj['request_id'] ?? 'cc_$ts').toString();
      final req = obj['request'];
      if (req is! Map) break;
      final subtype = (req['subtype'] ?? '').toString();
      if (subtype == 'can_use_tool') {
        final toolName =
            (req['tool_name'] ?? req['toolName'] ?? 'tool').toString();
        final rawInput = req['input'];
        final input = rawInput is Map
            ? Map<String, dynamic>.from(rawInput)
            : <String, dynamic>{};
        final suggestions = req['permission_suggestions'] is List
            ? List<dynamic>.from(req['permission_suggestions'] as List)
            : null;
        state.pendingControlRequests[reqId] = ClaudePendingControlRequest(
          toolName: toolName,
          input: input,
          permissionSuggestions: suggestions,
        );
        events.add(
          ClaudePermissionRequestEvent(
            requestId: reqId,
            toolName: toolName,
            input: input,
            riskLevel: inferClaudeToolRisk(toolName),
          ),
        );
      }
      break;

    case 'result':
      final usage = obj['usage'];
      int inputTokens = 0;
      int outputTokens = 0;
      if (usage is Map) {
        inputTokens = _asInt(usage['input_tokens']) +
            _asInt(usage['cache_read_input_tokens']);
        outputTokens = _asInt(usage['output_tokens']);
      }
      final rawCost = obj['total_cost_usd'];
      final costUsd = rawCost is num ? rawCost.toDouble() : null;
      if (inputTokens > 0 || outputTokens > 0 || costUsd != null) {
        events.add(
          ClaudeUsageEvent(
            promptTokens: inputTokens,
            completionTokens: outputTokens,
            totalTokens: inputTokens + outputTokens,
            estimatedCostUsd: costUsd,
          ),
        );
      }
      final resultText = obj['result'];
      if (obj['is_error'] == true &&
          resultText is String &&
          resultText.trim().isNotEmpty) {
        events.add(ClaudeErrorEvent(resultText.trim()));
      } else if (!state.streamedTextInTurn &&
          resultText is String &&
          resultText.trim().isNotEmpty) {
        if (!state.isTurnActive) {
          state.isTurnActive = true;
          events.add(const ClaudeStartEvent());
        }
        events.add(ClaudeChunkEvent(resultText));
      }
      state.isTurnActive = false;
      state.streamedTextInTurn = false;
      events.add(ClaudeDoneEvent(sessionId: state.sessionId));
      break;

    case 'rate_limit_event':
      final info = obj['rate_limit_info'] ?? obj['rateLimitInfo'];
      if (info is! Map) break;
      final uw = info['unifiedWindows'] ?? info['unified_windows'];
      final fiveRaw = uw is Map ? (uw['five_hour'] ?? uw['fiveHour']) : null;
      final sevenRaw = uw is Map ? (uw['seven_day'] ?? uw['sevenDay']) : null;

      ClaudeRateLimitWindow? fiveHour;
      ClaudeRateLimitWindow? sevenDay;

      if (fiveRaw is Map && fiveRaw['utilization'] is num) {
        fiveHour = ClaudeRateLimitWindow(
          utilization: (fiveRaw['utilization'] as num).toDouble(),
          resetsAt: _asNullableInt(fiveRaw['resetsAt'] ?? info['resetsAt']),
        );
      } else if (info['rateLimitType'] == 'five_hour' &&
          info['utilization'] is num) {
        fiveHour = ClaudeRateLimitWindow(
          utilization: (info['utilization'] as num).toDouble(),
          resetsAt: _asNullableInt(info['resetsAt']),
        );
      }

      if (sevenRaw is Map && sevenRaw['utilization'] is num) {
        sevenDay = ClaudeRateLimitWindow(
          utilization: (sevenRaw['utilization'] as num).toDouble(),
          resetsAt: _asNullableInt(sevenRaw['resetsAt']),
        );
      }

      if (fiveHour != null || sevenDay != null) {
        final rateLimit = ClaudeRateLimitInfo(
          status: (info['status'] ?? 'allowed').toString(),
          fiveHour: fiveHour,
          sevenDay: sevenDay,
          updatedAtMs: ts,
        );
        state.rateLimit = rateLimit;
        events.add(ClaudeRateLimitEvent(rateLimit));
      }
      break;

    default:
      // Safely ignore unknown future event types.
      break;
  }

  return events;
}

int _asInt(Object? raw) =>
    raw is num ? raw.toInt() : (int.tryParse(raw?.toString() ?? '') ?? 0);

int? _asNullableInt(Object? raw) =>
    raw is num ? raw.toInt() : int.tryParse(raw?.toString() ?? '');
