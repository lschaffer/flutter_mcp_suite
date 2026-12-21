import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:path/path.dart' as p;
import '../utils/platform_io/platform_io.dart';

/// User decisions when approving or denying a tool call in Human-in-the-Loop mode.
enum ToolApprovalDecision {
  /// Approve this single tool execution.
  accept,

  /// Deny execution of this tool call.
  deny,

  /// Permanently auto-approve all tools in this risk category.
  alwaysAccept,

  /// Switch session permissions to [PermissionMode.acceptEdits] so edits
  /// strictly inside the active workspace are auto-approved.
  acceptEditsInWorkspace,
}

/// Optional callback invoked when Claude Code emits an `AskUserQuestion`
/// `can_use_tool` request. Return a map of `question -> answer`, or `null`
/// to dismiss/skip.
typedef AskUserQuestionHandler = Future<Map<String, String>?> Function(
  List<Map<String, dynamic>> questions,
);

/// Represents a paused tool call waiting for human confirmation.
class PendingToolApproval {
  final String id;
  final String toolName;
  final Map<String, dynamic> arguments;
  final ToolRiskLevel riskLevel;
  final Completer<ToolApprovalDecision> completer;
  final Completer<Map<String, String>?>? answersCompleter;

  PendingToolApproval({
    required this.id,
    required this.toolName,
    required this.arguments,
    required this.riskLevel,
    required this.completer,
    this.answersCompleter,
  });

  /// True when this pending request is a Claude Code `AskUserQuestion` prompt
  /// expecting structured `answers` via [answersCompleter].
  bool get isAskUserQuestion =>
      toolName == 'AskUserQuestion' &&
      arguments['questions'] is List &&
      answersCompleter != null;
}

/// Manages human-in-the-loop tool permissions across read, write, delete,
/// execute, and network categories, backed by [ToolPermissionPolicy].
class ToolPermissionSettings with ChangeNotifier {
  ToolPermissionPolicy _policy;

  ToolPermissionSettings({
    PermissionMode? mode,
    bool autoApproveRead = true,
    bool autoApproveWrite = false,
    bool autoApproveDelete = false,
    bool autoApproveExecute = false,
    bool autoApproveNetwork = true,
  }) : _policy = ToolPermissionPolicy(
          mode: mode ??
              ((autoApproveWrite ||
                      autoApproveExecute ||
                      autoApproveDelete ||
                      !autoApproveRead)
                  ? PermissionMode.custom
                  : PermissionMode.ask),
          autoApproveRead: autoApproveRead,
          autoApproveWrite: autoApproveWrite,
          autoApproveDelete: autoApproveDelete,
          autoApproveExecute: autoApproveExecute,
          autoApproveNetwork: autoApproveNetwork,
        );

  /// Creates UI settings initialized from a pure-Dart [ToolPermissionPolicy].
  ToolPermissionSettings.fromPolicy(ToolPermissionPolicy policy)
      : _policy = policy;

  /// Returns an immutable [ToolPermissionPolicy] snapshot of current settings.
  ToolPermissionPolicy get policy => _policy;

  /// Active permission mode (`ask`, `acceptEdits`, `fullAuto`, `custom`).
  PermissionMode get mode => _policy.mode;
  set mode(PermissionMode value) {
    if (_policy.mode == value) return;
    _policy = _policy.copyWith(mode: value);
    notifyListeners();
  }

  bool get autoApproveRead => _policy.autoApproveRead;
  set autoApproveRead(bool value) {
    if (_policy.autoApproveRead == value &&
        _policy.mode == PermissionMode.custom) {
      return;
    }
    _policy = _policy.copyWith(
      mode: PermissionMode.custom,
      autoApproveRead: value,
    );
    notifyListeners();
  }

  bool get autoApproveWrite => _policy.autoApproveWrite;
  set autoApproveWrite(bool value) {
    if (_policy.autoApproveWrite == value &&
        _policy.mode == PermissionMode.custom) {
      return;
    }
    _policy = _policy.copyWith(
      mode: PermissionMode.custom,
      autoApproveWrite: value,
    );
    notifyListeners();
  }

  bool get autoApproveDelete => _policy.autoApproveDelete;
  set autoApproveDelete(bool value) {
    final targetMode = _policy.mode == PermissionMode.fullAuto
        ? PermissionMode.fullAuto
        : PermissionMode.custom;
    if (_policy.autoApproveDelete == value && _policy.mode == targetMode) {
      return;
    }
    _policy = _policy.copyWith(
      mode: targetMode,
      autoApproveDelete: value,
    );
    notifyListeners();
  }

  bool get autoApproveExecute => _policy.autoApproveExecute;
  set autoApproveExecute(bool value) {
    if (_policy.autoApproveExecute == value &&
        _policy.mode == PermissionMode.custom) {
      return;
    }
    _policy = _policy.copyWith(
      mode: PermissionMode.custom,
      autoApproveExecute: value,
    );
    notifyListeners();
  }

  bool get autoApproveNetwork => _policy.autoApproveNetwork;
  set autoApproveNetwork(bool value) {
    if (_policy.autoApproveNetwork == value &&
        _policy.mode == PermissionMode.custom) {
      return;
    }
    _policy = _policy.copyWith(
      mode: PermissionMode.custom,
      autoApproveNetwork: value,
    );
    notifyListeners();
  }

  /// Evaluates whether [toolName] with [arguments] should auto-approve under
  /// the active [policy] and [allowedProjectRoots].
  bool shouldAutoApprove(
    String toolName,
    Map<String, dynamic> arguments, {
    ToolRiskLevel? explicitRisk,
    List<String> allowedProjectRoots = const [],
  }) {
    return _policy.shouldAutoApprove(
      toolName,
      arguments,
      explicitRisk,
      allowedProjectRoots: allowedProjectRoots,
    );
  }

  /// Checks if a tool risk level is auto-approved at the category level.
  bool isAutoApproved(ToolRiskLevel risk) => _policy.isCategoryAutoApproved(risk);

  /// Sets auto-approval status for a given risk level.
  ///
  /// Toggling individual flags switches [mode] to [PermissionMode.custom]
  /// (except toggling `delete` while in [PermissionMode.fullAuto]).
  void setAutoApproved(ToolRiskLevel risk, bool value) {
    switch (risk) {
      case ToolRiskLevel.read:
        _policy = _policy.copyWith(
          mode: PermissionMode.custom,
          autoApproveRead: value,
        );
        break;
      case ToolRiskLevel.write:
        _policy = _policy.copyWith(
          mode: PermissionMode.custom,
          autoApproveWrite: value,
        );
        break;
      case ToolRiskLevel.delete:
        _policy = _policy.copyWith(
          mode: _policy.mode == PermissionMode.fullAuto
              ? PermissionMode.fullAuto
              : PermissionMode.custom,
          autoApproveDelete: value,
        );
        break;
      case ToolRiskLevel.execute:
        _policy = _policy.copyWith(
          mode: PermissionMode.custom,
          autoApproveExecute: value,
        );
        break;
      case ToolRiskLevel.network:
        _policy = _policy.copyWith(
          mode: PermissionMode.custom,
          autoApproveNetwork: value,
        );
        break;
    }
    notifyListeners();
  }

  void update({
    PermissionMode? mode,
    bool? autoApproveRead,
    bool? autoApproveWrite,
    bool? autoApproveDelete,
    bool? autoApproveExecute,
    bool? autoApproveNetwork,
  }) {
    final PermissionMode nextMode;
    if (mode != null) {
      nextMode = mode;
    } else if (autoApproveRead != null ||
        autoApproveWrite != null ||
        autoApproveExecute != null ||
        autoApproveNetwork != null ||
        (autoApproveDelete != null && _policy.mode != PermissionMode.fullAuto)) {
      nextMode = PermissionMode.custom;
    } else {
      nextMode = _policy.mode;
    }

    _policy = _policy.copyWith(
      mode: nextMode,
      autoApproveRead: autoApproveRead,
      autoApproveWrite: autoApproveWrite,
      autoApproveDelete: autoApproveDelete,
      autoApproveExecute: autoApproveExecute,
      autoApproveNetwork: autoApproveNetwork,
    );
    notifyListeners();
  }

  /// Reload permissions from disk.
  void reload([String? customPath]) {
    final loaded = ToolPermissionSettings.load(customPath);
    _policy = loaded._policy;
    notifyListeners();
  }

  /// Path to persistent permissions configuration file.
  static String get defaultStoragePath {
    if (kIsWeb) return '';
    try {
      final home = platformEnvVar('USERPROFILE') ??
          platformEnvVar('HOME') ??
          currentWorkingDirectoryPath();
      if (home.isEmpty) return '';
      return p.join(home, '.tealkit', 'permissions.yaml');
    } catch (_) {
      return '';
    }
  }

  /// Load permissions from YAML storage file via [ToolPermissionPolicy.fromYaml].
  static ToolPermissionSettings load([String? customPath]) {
    if (kIsWeb) return ToolPermissionSettings();

    try {
      final path = customPath ?? defaultStoragePath;
      if (path.isEmpty) return ToolPermissionSettings();
      final raw = readTextFileSync(path);
      if (raw == null) {
        return ToolPermissionSettings();
      }
      return ToolPermissionSettings.fromPolicy(
        ToolPermissionPolicy.fromYaml(raw),
      );
    } catch (_) {
      return ToolPermissionSettings();
    }
  }

  /// Save permissions to YAML storage file.
  void save([String? customPath]) {
    if (kIsWeb) return;
    try {
      final path = customPath ?? defaultStoragePath;
      if (path.isEmpty) return;
      writeTextFileSync(
        path,
        policy.toYaml(),
        createParent: true,
      );
    } catch (_) {}
  }

  /// Helper to deduce tool risk level from tool name and explicit risk.
  static ToolRiskLevel inferRiskLevel(
    String toolName, [
    ToolRiskLevel? explicitRisk,
  ]) {
    return ToolPermissionPolicy.inferRiskLevel(toolName, explicitRisk);
  }
}
