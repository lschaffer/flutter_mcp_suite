import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'local_tools.dart';

/// Permission evaluation mode for Human-in-the-Loop (HITL) tool execution.
enum PermissionMode {
  /// Auto-approve read-only (and configured network) tools; prompt for write,
  /// delete, and execute actions.
  ask,

  /// Auto-approve read-only tools and file/directory edits (`ToolRiskLevel.write`)
  /// strictly when all target paths resolve within `allowedProjectRoots`;
  /// prompt for `delete`, writes outside allowed roots, and `execute`.
  acceptEdits,

  /// Auto-approve read, write, execute, and network tools; `delete` remains
  /// separately controlled by `autoApproveDelete` (default `false`).
  fullAuto,

  /// Evaluate each `ToolRiskLevel` using its explicit per-category boolean flag.
  custom;

  /// Canonical wire/config identifier stored in YAML and JSON files.
  String get wireName => switch (this) {
        PermissionMode.ask => 'ask',
        PermissionMode.acceptEdits => 'accept_edits',
        PermissionMode.fullAuto => 'full_auto',
        PermissionMode.custom => 'custom',
      };

  /// Human-readable label for UI menus and status badges.
  String get displayName => switch (this) {
        PermissionMode.ask => 'Ask',
        PermissionMode.acceptEdits => 'Accept Edits',
        PermissionMode.fullAuto => 'Full Auto',
        PermissionMode.custom => 'Custom',
      };

  /// Parses snake_case or camelCase mode strings (returns `null` if unknown).
  static PermissionMode? tryParse(String? raw) {
    if (raw == null) return null;
    final normalized = raw.trim().toLowerCase().replaceAll('-', '_');
    return switch (normalized) {
      'ask' => PermissionMode.ask,
      'accept_edits' || 'acceptedits' => PermissionMode.acceptEdits,
      'full_auto' || 'fullauto' => PermissionMode.fullAuto,
      'custom' => PermissionMode.custom,
      _ => null,
    };
  }
}

/// Pure-Dart, platform-agnostic Human-in-the-Loop permission policy evaluator.
///
/// Shared across Flutter App, CLI, VS Code, Visual Studio, and other hosts
/// without requiring `dart:io`.
class ToolPermissionPolicy {
  /// Argument keys that may contain filesystem target paths for write/move tools.
  static const List<String> pathArgumentKeys = [
    'path',
    'file',
    'filePath',
    'file_path',
    'destination',
    'destinationPath',
    'destination_path',
    'target',
    'targetPath',
    'target_path',
    'source',
    'sourcePath',
    'source_path',
  ];

  /// Active permission mode.
  final PermissionMode mode;

  /// Auto-approve `ToolRiskLevel.read` calls.
  final bool autoApproveRead;

  /// Auto-approve `ToolRiskLevel.write` calls (used directly in `custom` mode).
  final bool autoApproveWrite;

  /// Auto-approve `ToolRiskLevel.delete` calls (used in `fullAuto` & `custom`).
  final bool autoApproveDelete;

  /// Auto-approve `ToolRiskLevel.execute` calls (used directly in `custom`).
  final bool autoApproveExecute;

  /// Auto-approve `ToolRiskLevel.network` calls.
  final bool autoApproveNetwork;

  const ToolPermissionPolicy({
    this.mode = PermissionMode.ask,
    this.autoApproveRead = true,
    this.autoApproveWrite = false,
    this.autoApproveDelete = false,
    this.autoApproveExecute = false,
    this.autoApproveNetwork = true,
  });

  /// Returns a copy with specified fields overridden.
  ToolPermissionPolicy copyWith({
    PermissionMode? mode,
    bool? autoApproveRead,
    bool? autoApproveWrite,
    bool? autoApproveDelete,
    bool? autoApproveExecute,
    bool? autoApproveNetwork,
  }) {
    return ToolPermissionPolicy(
      mode: mode ?? this.mode,
      autoApproveRead: autoApproveRead ?? this.autoApproveRead,
      autoApproveWrite: autoApproveWrite ?? this.autoApproveWrite,
      autoApproveDelete: autoApproveDelete ?? this.autoApproveDelete,
      autoApproveExecute: autoApproveExecute ?? this.autoApproveExecute,
      autoApproveNetwork: autoApproveNetwork ?? this.autoApproveNetwork,
    );
  }

  /// Infers a [ToolRiskLevel] from [toolName] and optional [explicitRisk].
  ///
  /// Non-`read` explicit risks take precedence; otherwise tool names are
  /// inspected for `execute`, `delete`, `write`, and `network` patterns.
  static ToolRiskLevel inferRiskLevel(
    String toolName, [
    ToolRiskLevel? explicitRisk,
  ]) {
    if (explicitRisk != null && explicitRisk != ToolRiskLevel.read) {
      return explicitRisk;
    }

    final lower = toolName.toLowerCase();

    // Execute risk
    if (lower.contains('exec') ||
        lower.contains('terminal') ||
        lower.contains('shell') ||
        lower.contains('bash') ||
        lower.contains('powershell') ||
        lower.contains('cmd') ||
        lower.startsWith('run_') ||
        lower == 'execute') {
      return ToolRiskLevel.execute;
    }

    // Delete risk (evaluated before write)
    if (lower.contains('delete') ||
        lower.contains('remove') ||
        lower.contains('unlink') ||
        lower.contains('rmdir') ||
        lower.contains('erase') ||
        lower.contains('purge') ||
        lower.contains('rm_file') ||
        lower == 'fs_rm') {
      return ToolRiskLevel.delete;
    }

    // Write risk
    if (lower.contains('write') ||
        lower.contains('replace') ||
        lower.contains('create_dir') ||
        lower.contains('mkdir') ||
        lower.contains('move') ||
        lower.contains('rename') ||
        lower.contains('edit') ||
        lower.contains('patch') ||
        lower.contains('append') ||
        lower.contains('create_file')) {
      return ToolRiskLevel.write;
    }

    // Network risk
    if (lower.contains('web_search') ||
        lower.contains('search_web') ||
        lower.contains('fetch_web') ||
        lower.contains('read_url') ||
        lower.contains('http') ||
        lower.contains('crawl') ||
        lower.contains('download')) {
      return ToolRiskLevel.network;
    }

    return explicitRisk ?? ToolRiskLevel.read;
  }

  /// Category-level auto-approval check without per-call path inspection.
  ///
  /// For [PermissionMode.acceptEdits], `write` returns `false` because target
  /// paths must be verified against `allowedProjectRoots` via [shouldAutoApprove].
  bool isCategoryAutoApproved(ToolRiskLevel risk) {
    return switch (mode) {
      PermissionMode.ask => switch (risk) {
          ToolRiskLevel.read => autoApproveRead,
          ToolRiskLevel.network => autoApproveNetwork,
          ToolRiskLevel.write ||
          ToolRiskLevel.delete ||
          ToolRiskLevel.execute =>
            false,
        },
      PermissionMode.acceptEdits => switch (risk) {
          ToolRiskLevel.read => autoApproveRead,
          ToolRiskLevel.network => autoApproveNetwork,
          ToolRiskLevel.write ||
          ToolRiskLevel.delete ||
          ToolRiskLevel.execute =>
            false,
        },
      PermissionMode.fullAuto => switch (risk) {
          ToolRiskLevel.delete => autoApproveDelete,
          ToolRiskLevel.read ||
          ToolRiskLevel.write ||
          ToolRiskLevel.execute ||
          ToolRiskLevel.network =>
            true,
        },
      PermissionMode.custom => switch (risk) {
          ToolRiskLevel.read => autoApproveRead,
          ToolRiskLevel.write => autoApproveWrite,
          ToolRiskLevel.delete => autoApproveDelete,
          ToolRiskLevel.execute => autoApproveExecute,
          ToolRiskLevel.network => autoApproveNetwork,
        },
    };
  }

  /// Evaluates whether executing [toolName] with [arguments] should bypass the
  /// human approval prompt under the active [mode] and [allowedProjectRoots].
  bool shouldAutoApprove(
    String toolName,
    Map<String, dynamic> arguments,
    ToolRiskLevel? riskLevel, {
    List<String> allowedProjectRoots = const [],
  }) {
    final effectiveRisk = inferRiskLevel(toolName, riskLevel);

    return switch (mode) {
      PermissionMode.ask => switch (effectiveRisk) {
          ToolRiskLevel.read => autoApproveRead,
          ToolRiskLevel.network => autoApproveNetwork,
          ToolRiskLevel.write ||
          ToolRiskLevel.delete ||
          ToolRiskLevel.execute =>
            false,
        },
      PermissionMode.acceptEdits => switch (effectiveRisk) {
          ToolRiskLevel.read => autoApproveRead,
          ToolRiskLevel.network => autoApproveNetwork,
          ToolRiskLevel.write =>
            areTargetPathsWithinRoots(arguments, allowedProjectRoots),
          ToolRiskLevel.delete || ToolRiskLevel.execute => false,
        },
      PermissionMode.fullAuto => switch (effectiveRisk) {
          ToolRiskLevel.delete => autoApproveDelete,
          ToolRiskLevel.read ||
          ToolRiskLevel.write ||
          ToolRiskLevel.execute ||
          ToolRiskLevel.network =>
            true,
        },
      PermissionMode.custom => isCategoryAutoApproved(effectiveRisk),
    };
  }

  /// Canonicalizes every path argument in [arguments] and returns `true` iff
  /// at least one target path is present and ALL resolve inside
  /// [allowedProjectRoots]. Fails closed on empty roots, missing paths, or
  /// traversal escapes (`../`).
  static bool areTargetPathsWithinRoots(
    Map<String, dynamic> arguments,
    List<String> allowedProjectRoots,
  ) {
    final cleanedRoots = allowedProjectRoots
        .map((r) => r.trim())
        .where((r) => r.isNotEmpty)
        .toList(growable: false);
    if (cleanedRoots.isEmpty) return false;

    final rawPaths = <String>[];
    for (final key in pathArgumentKeys) {
      if (!arguments.containsKey(key)) continue;
      final value = arguments[key];
      if (value == null) continue;
      if (value is! String) return false;
      final trimmed = value.trim();
      if (trimmed.isEmpty || trimmed.contains('\u0000')) {
        return false;
      }
      rawPaths.add(trimmed);
    }

    if (rawPaths.isEmpty) return false;

    final primaryRoot = cleanedRoots.first;
    final primaryCtx = _contextForRoot(primaryRoot);

    for (final rawPath in rawPaths) {
      // Reject Windows drive or UNC paths when evaluating against a POSIX root.
      if (primaryCtx.style == p.Style.posix && _looksWindowsPath(rawPath)) {
        return false;
      }

      var anyRootContains = false;
      for (final root in cleanedRoots) {
        final ctx = _contextForRoot(root);
        final normalizedRoot = ctx.normalize(root);
        final normalizedInput = ctx.style == p.Style.posix
            ? rawPath.replaceAll('\\', '/')
            : rawPath;

        final isAbsOrRootRel =
            ctx.isAbsolute(normalizedInput) || ctx.isRootRelative(normalizedInput);

        final resolved = isAbsOrRootRel
            ? ctx.normalize(normalizedInput)
            : ctx.normalize(ctx.join(ctx.normalize(primaryRoot), normalizedInput));

        if (ctx.isWithin(normalizedRoot, resolved) ||
            ctx.equals(normalizedRoot, resolved)) {
          anyRootContains = true;
          break;
        }
      }

      if (!anyRootContains) return false;
    }

    return true;
  }

  static bool _looksWindowsPath(String path) =>
      RegExp(r'^[a-zA-Z]:([\\/]|$)|^\\\\').hasMatch(path);

  static p.Context _contextForRoot(String root) {
    if (_looksWindowsPath(root)) {
      return p.Context(style: p.Style.windows);
    }
    if (root.startsWith('/')) {
      return p.Context(style: p.Style.posix);
    }
    return p.context;
  }

  /// Serializes this policy to YAML (`permissions.yaml`).
  String toYaml() {
    return '''# TealKit Human-in-the-Loop Tool Permissions
mode: ${mode.wireName}
auto_approve_read: $autoApproveRead
auto_approve_write: $autoApproveWrite
auto_approve_delete: $autoApproveDelete
auto_approve_execute: $autoApproveExecute
auto_approve_network: $autoApproveNetwork
''';
  }

  /// Parses YAML configuration with backward compatibility for legacy
  /// `permissions.yaml` files that omit `mode` or `auto_approve_delete`.
  factory ToolPermissionPolicy.fromYaml(String raw) {
    final values = <String, dynamic>{};
    try {
      final parsed = loadYaml(raw);
      if (parsed is YamlMap) {
        for (final entry in parsed.entries) {
          values[entry.key.toString().trim()] = entry.value;
        }
      }
    } catch (_) {
      // Fall back to permissive line parser below.
    }

    if (values.isEmpty) {
      for (final line in raw.split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
        final colonIdx = trimmed.indexOf(':');
        if (colonIdx <= 0) continue;
        final key = trimmed.substring(0, colonIdx).trim();
        var value = trimmed.substring(colonIdx + 1).trim();
        if ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'"))) {
          if (value.length >= 2) {
            value = value.substring(1, value.length - 1);
          }
        }
        values[key] = value;
      }
    }

    return ToolPermissionPolicy.fromJson(values);
  }

  /// Serializes this policy to JSON using snake_case wire keys.
  Map<String, dynamic> toJson() => {
        'mode': mode.wireName,
        'auto_approve_read': autoApproveRead,
        'auto_approve_write': autoApproveWrite,
        'auto_approve_delete': autoApproveDelete,
        'auto_approve_execute': autoApproveExecute,
        'auto_approve_network': autoApproveNetwork,
      };

  /// Deserializes a policy from JSON/map with backward-compatible inference when
  /// `mode` is absent in legacy files.
  factory ToolPermissionPolicy.fromJson(Map<String, dynamic> json) {
    final readVal =
        _parseBool(json['auto_approve_read'] ?? json['autoApproveRead']) ??
            true;
    final writeVal =
        _parseBool(json['auto_approve_write'] ?? json['autoApproveWrite']) ??
            false;
    final deleteVal =
        _parseBool(json['auto_approve_delete'] ?? json['autoApproveDelete']) ??
            false;
    final executeVal =
        _parseBool(json['auto_approve_execute'] ?? json['autoApproveExecute']) ??
            false;
    final networkVal =
        _parseBool(json['auto_approve_network'] ?? json['autoApproveNetwork']) ??
            true;

    final parsedMode = PermissionMode.tryParse(json['mode']?.toString());
    final resolvedMode = parsedMode ??
        ((writeVal || executeVal || deleteVal || !readVal)
            ? PermissionMode.custom
            : PermissionMode.ask);

    return ToolPermissionPolicy(
      mode: resolvedMode,
      autoApproveRead: readVal,
      autoApproveWrite: writeVal,
      autoApproveDelete: deleteVal,
      autoApproveExecute: executeVal,
      autoApproveNetwork: networkVal,
    );
  }

  static bool? _parseBool(dynamic value) {
    if (value is bool) return value;
    if (value is String) {
      final lower = value.trim().toLowerCase();
      if (lower == 'true') return true;
      if (lower == 'false') return false;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ToolPermissionPolicy &&
          runtimeType == other.runtimeType &&
          mode == other.mode &&
          autoApproveRead == other.autoApproveRead &&
          autoApproveWrite == other.autoApproveWrite &&
          autoApproveDelete == other.autoApproveDelete &&
          autoApproveExecute == other.autoApproveExecute &&
          autoApproveNetwork == other.autoApproveNetwork;

  @override
  int get hashCode => Object.hash(
        mode,
        autoApproveRead,
        autoApproveWrite,
        autoApproveDelete,
        autoApproveExecute,
        autoApproveNetwork,
      );

  @override
  String toString() =>
      'ToolPermissionPolicy(mode: ${mode.name}, read: $autoApproveRead, '
      'write: $autoApproveWrite, delete: $autoApproveDelete, '
      'execute: $autoApproveExecute, network: $autoApproveNetwork)';
}
