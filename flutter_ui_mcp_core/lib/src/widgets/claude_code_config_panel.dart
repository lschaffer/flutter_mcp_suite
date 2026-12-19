import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';

import '../../playground_controller.dart';
import '../utils/platform_io/platform_io.dart';
import 'stepped_thinking_indicator.dart';

/// Dedicated configuration panel for [LlmProvider.claudeCode] (Local Claude
/// Code CLI engine, desktop-only). Mirrors `cli.vs` / `cli.vscode` Settings:
/// - **Card 1**: `Claude Code CLI Settings` (executable path, live model list,
///   permission mode, model-aware reasoning effort, `--add-dir`, `--mcp-config`,
///   and quick actions `/compact Context`, `CLAUDE.md`, `.claude/settings.local.json`).
/// - **Card 2**: `Permission Rules (.claude/settings.local.json)` (`Allow`,
///   `Ask`, `Deny` pattern editor persisted cleanly to the workspace).
class ClaudeCodeConfigPanel extends StatefulWidget {
  final TextEditingController modelCtrl;
  final TextEditingController reasoningEffortCtrl;
  final TextEditingController claudeCliPathCtrl;
  final TextEditingController claudeAdditionalDirsCtrl;
  final String claudePermissionMode;
  final ValueChanged<String>? onClaudePermissionModeChanged;
  final bool shareTealKitMcp;
  final ValueChanged<bool>? onShareTealKitMcpChanged;
  final PlaygroundController? controller;
  final List<ClaudeModelOption>? overrideModels;

  const ClaudeCodeConfigPanel({
    super.key,
    required this.modelCtrl,
    required this.reasoningEffortCtrl,
    required this.claudeCliPathCtrl,
    required this.claudeAdditionalDirsCtrl,
    this.claudePermissionMode = 'default',
    this.onClaudePermissionModeChanged,
    this.shareTealKitMcp = false,
    this.onShareTealKitMcpChanged,
    this.controller,
    this.overrideModels,
  });

  @override
  State<ClaudeCodeConfigPanel> createState() => _ClaudeCodeConfigPanelState();
}

class _ClaudeCodeConfigPanelState extends State<ClaudeCodeConfigPanel> {
  static const List<({String value, String label})> _permissionModes = [
    (value: 'default', label: 'default (Ask on edits & commands)'),
    (value: 'acceptEdits', label: 'acceptEdits (Auto-accept workspace edits)'),
    (value: 'plan', label: 'plan (Read-only planning mode)'),
    (value: 'auto', label: 'auto (Full autonomous mode)'),
  ];

  bool _probing = false;
  ClaudeCodeDetectedInfo? _detected;
  ClaudePermissionRules _rules = const ClaudePermissionRules();
  String _selectedRuleBucket = 'allow';
  final TextEditingController _rulePatternCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadRulesFromWorkspace();
    final ctrl = widget.controller;
    if (ctrl != null && ctrl.claudeCliDetectedPath != null) {
      _detected = ClaudeCodeDetectedInfo(
        available: true,
        path: ctrl.claudeCliDetectedPath,
        version: ctrl.claudeCliVersion,
        loggedIn: ctrl.claudeLoggedIn,
        rateLimit: ctrl.claudeRateLimit,
      );
    }
    widget.controller?.addListener(_onControllerUpdated);
    if (ctrl != null &&
        widget.overrideModels == null &&
        ctrl.claudeCliDetectedPath == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_probing) {
          _probeCli();
        }
      });
    }
  }

  @override
  void didUpdateWidget(ClaudeCodeConfigPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onControllerUpdated);
      widget.controller?.addListener(_onControllerUpdated);
      _loadRulesFromWorkspace();
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onControllerUpdated);
    _rulePatternCtrl.dispose();
    super.dispose();
  }

  void _onControllerUpdated() {
    if (!mounted) return;
    setState(() {});
  }

  List<ClaudeModelOption> get _effectiveModels {
    final override = widget.overrideModels;
    if (override != null && override.isNotEmpty) return override;
    final fromCtrl = widget.controller?.claudeModels;
    if (fromCtrl != null && fromCtrl.isNotEmpty) return fromCtrl;
    return kFallbackClaudeModels;
  }

  ClaudeModelOption? _findSelectedModel(List<ClaudeModelOption> models) {
    final current = widget.modelCtrl.text.trim();
    if (current.isEmpty) {
      return models.isNotEmpty ? models.first : null;
    }
    for (final m in models) {
      if (m.name == current || m.model == current || m.resolvedModel == current) {
        return m;
      }
    }
    return models.isNotEmpty ? models.first : null;
  }

  Future<void> _probeCli() async {
    final ctrl = widget.controller;
    if (ctrl == null || _probing) return;
    setState(() => _probing = true);
    try {
      final customPath = widget.claudeCliPathCtrl.text.trim();
      final info = await ctrl.probeClaudeCode(
        customCliPath: customPath.isEmpty ? null : customPath,
      );
      if (mounted) {
        setState(() {
          _detected = info;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _probing = false);
      }
    }
  }

  void _loadRulesFromWorkspace() {
    final ctrl = widget.controller;
    if (ctrl == null || ctrl.claudeLocalSettingsPath.isEmpty) {
      _rules = const ClaudePermissionRules();
      return;
    }
    _rules = ctrl.loadClaudePermissionRules();
  }

  void _addRule() {
    final pattern = _rulePatternCtrl.text.trim();
    if (pattern.isEmpty) return;
    final ctrl = widget.controller;
    if (ctrl == null || ctrl.claudeLocalSettingsPath.isEmpty) return;

    final next = switch (_selectedRuleBucket) {
      'ask' => _rules.copyWith(ask: [..._rules.ask, pattern]),
      'deny' => _rules.copyWith(deny: [..._rules.deny, pattern]),
      _ => _rules.copyWith(allow: [..._rules.allow, pattern]),
    };
    ctrl.saveClaudePermissionRules(next);
    setState(() {
      _rules = ctrl.loadClaudePermissionRules();
      _rulePatternCtrl.clear();
    });
  }

  void _removeRule(String bucket, String pattern) {
    final ctrl = widget.controller;
    if (ctrl == null || ctrl.claudeLocalSettingsPath.isEmpty) return;

    final next = switch (bucket) {
      'ask' => _rules.copyWith(
          ask: _rules.ask.where((r) => r != pattern).toList(growable: false),
        ),
      'deny' => _rules.copyWith(
          deny: _rules.deny.where((r) => r != pattern).toList(growable: false),
        ),
      _ => _rules.copyWith(
          allow:
              _rules.allow.where((r) => r != pattern).toList(growable: false),
        ),
    };
    ctrl.saveClaudePermissionRules(next);
    setState(() {
      _rules = ctrl.loadClaudePermissionRules();
    });
  }

  Future<void> _openWorkspaceFile(String relativePath, String defaultBody) async {
    final ctrl = widget.controller;
    if (ctrl == null || ctrl.workspaceDirectory.trim().isEmpty) return;
    final filePath = p.join(ctrl.workspaceDirectory.trim(), relativePath);
    try {
      final existing = readTextFileSync(filePath);
      if (existing == null) {
        writeTextFileSync(filePath, defaultBody, createParent: true);
      }
      final uri = Uri.file(filePath);
      final launched = await launchUrl(uri);
      if (!launched && mounted) {
        await Clipboard.setData(ClipboardData(text: filePath));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Copied path: $filePath')),
          );
        }
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: filePath));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Copied path: $filePath')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final models = _effectiveModels;
    final selectedModelOpt = _findSelectedModel(models);
    final currentModelVal = models.any((m) => m.name == widget.modelCtrl.text.trim())
        ? widget.modelCtrl.text.trim()
        : (selectedModelOpt?.name ?? 'default');
    final supportsEffort = selectedModelOpt?.supportsEffort ?? false;
    final effortLevels = selectedModelOpt?.supportedEffortLevels ?? const [];
    final currentEffort = widget.reasoningEffortCtrl.text.trim();
    final safeEffort =
        effortLevels.contains(currentEffort) ? currentEffort : '';

    final effectiveMode =
        _permissionModes.any((m) => m.value == widget.claudePermissionMode)
            ? widget.claudePermissionMode
            : 'default';

    final detected = _detected;
    final cliAvailable = detected?.available;
    final hasWorkspace =
        widget.controller?.claudeLocalSettingsPath.isNotEmpty ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Card 1: Claude Code CLI Settings ────────────────────────────
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: const Color(0xFF0D9488).withValues(alpha: 0.4),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.auto_awesome_mosaic_outlined,
                          size: 18,
                          color: Color(0xFF0D9488),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Claude Code CLI Settings',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: const Color(0xFF14B8A6),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (cliAvailable != null)
                          _StatusPill(
                            label: cliAvailable
                                ? (detected?.version != null
                                    ? 'v${detected!.version}'
                                    : 'Detected')
                                : 'CLI not found',
                            color: cliAvailable ? Colors.green : Colors.orange,
                          ),
                        if (detected?.loggedIn == true) ...[
                          const SizedBox(width: 6),
                          const _StatusPill(
                            label: 'Logged in',
                            color: Colors.green,
                          ),
                        ] else if (detected?.loggedIn == false) ...[
                          const SizedBox(width: 6),
                          const _StatusPill(
                            label: 'Not logged in',
                            color: Colors.orange,
                          ),
                        ],
                        const SizedBox(width: 4),
                        if (_probing)
                          const Padding(
                            padding: EdgeInsets.all(6),
                            child: SteppedThinkingSpinner(size: 16),
                          )
                        else if (widget.controller != null)
                          IconButton(
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            tooltip: 'Detect CLI & refresh models',
                            visualDensity: VisualDensity.compact,
                            onPressed: _probeCli,
                          ),
                      ],
                    ),
                  ],
                ),
                if (cliAvailable == false) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.orange.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      'Local `claude` CLI was not found on PATH.\n'
                      'Install: npm install -g @anthropic-ai/claude-code\n'
                      'Authenticate: claude auth login',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),

                // CLI Executable Path
                TextFormField(
                  controller: widget.claudeCliPathCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Claude CLI Executable Path (optional)',
                    hintText: "Auto-detect 'claude' on PATH",
                    helperText:
                        'Uses your local Claude Code CLI and existing `claude auth login` session.',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),

                // Dynamic Model Dropdown
                DropdownButtonFormField<String>(
                  key: ValueKey('cc_model_$currentModelVal'),
                  initialValue: currentModelVal,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Model',
                    helperText: selectedModelOpt?.description,
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: widget.controller != null
                        ? IconButton(
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            tooltip: 'Refresh models from Claude CLI',
                            onPressed: _probing ? null : _probeCli,
                          )
                        : null,
                  ),
                  items: models.map((m) {
                    return DropdownMenuItem(
                      value: m.name,
                      child: Text(
                        m.formattedLabel,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    setState(() {
                      widget.modelCtrl.text = val;
                      final nextModel = _findSelectedModel(models);
                      if (nextModel != null &&
                          (!nextModel.supportsEffort ||
                              !nextModel.supportedEffortLevels.contains(
                                widget.reasoningEffortCtrl.text.trim(),
                              ))) {
                        widget.reasoningEffortCtrl.clear();
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),

                // Permission Mode & Reasoning Effort
                LayoutBuilder(
                  builder: (context, constraints) {
                    final permDropdown = DropdownButtonFormField<String>(
                      key: ValueKey('cc_perm_$effectiveMode'),
                      initialValue: effectiveMode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Permission Mode (--permission-mode)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: _permissionModes
                          .map(
                            (pm) => DropdownMenuItem(
                              value: pm.value,
                              child: Text(
                                pm.label,
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          widget.onClaudePermissionModeChanged?.call(val);
                        }
                      },
                    );

                    final effortField = supportsEffort
                        ? DropdownButtonFormField<String>(
                            key: ValueKey(
                              'cc_effort_${currentModelVal}_$safeEffort',
                            ),
                            initialValue: safeEffort,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Default Reasoning Effort (--effort)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Model Default'),
                              ),
                              ...effortLevels.map(
                                (lvl) => DropdownMenuItem(
                                  value: lvl,
                                  child: Text(lvl),
                                ),
                              ),
                            ],
                            onChanged: (val) {
                              setState(() {
                                widget.reasoningEffortCtrl.text = val ?? '';
                              });
                            },
                          )
                        : Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: theme.colorScheme.outlineVariant,
                              ),
                            ),
                            child: Text(
                              'Reasoning Effort: Not supported by this model',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          );

                    if (constraints.maxWidth < 460) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          permDropdown,
                          const SizedBox(height: 12),
                          effortField,
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: permDropdown),
                        const SizedBox(width: 12),
                        Expanded(child: effortField),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),

                // Additional Allowed Directories
                TextFormField(
                  controller: widget.claudeAdditionalDirsCtrl,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText:
                        'Additional Allowed Directories (--add-dir, one per line)',
                    hintText: 'C:\\projects\\shared-lib\nC:\\projects\\sibling-repo',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),

                // Optional Share MCP Servers toggle
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Share MCP Servers (--mcp-config)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  subtitle: const Text(
                    'Forward enabled local MCP servers from this app to Claude Code.',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: widget.shareTealKitMcp,
                  onChanged: widget.onShareTealKitMcpChanged,
                ),

                // Quick Actions Row
                if (widget.controller != null) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.compress_rounded, size: 15),
                        label: const Text('/compact Context'),
                        onPressed: widget.controller!.isClaudeCodeActive
                            ? () => widget.controller!.compactClaudeContext()
                            : null,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.description_outlined, size: 15),
                        label: const Text('CLAUDE.md'),
                        onPressed: hasWorkspace
                            ? () => _openWorkspaceFile(
                                  'CLAUDE.md',
                                  '# Project Instructions\n\n',
                                )
                            : null,
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.tune_outlined, size: 15),
                        label: const Text('.claude/settings.local.json'),
                        onPressed: hasWorkspace
                            ? () => _openWorkspaceFile(
                                  p.join('.claude', 'settings.local.json'),
                                  '{\n  "permissions": {\n    "allow": [],\n    "ask": [],\n    "deny": []\n  }\n}\n',
                                )
                            : null,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // ── Card 2: Permission Rules (.claude/settings.local.json) ──────
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Permission Rules (.claude/settings.local.json)',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF14B8A6),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      tooltip: 'Reload .claude/settings.local.json',
                      visualDensity: VisualDensity.compact,
                      onPressed: hasWorkspace
                          ? () => setState(_loadRulesFromWorkspace)
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  hasWorkspace
                      ? 'Fine-grained Claude tool patterns, e.g. Read(//c/projects/shared/**), Bash(git status:*), WebFetch.'
                      : 'Select a workspace directory to edit .claude/settings.local.json permission rules.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: DropdownButtonFormField<String>(
                        initialValue: _selectedRuleBucket,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'allow', child: Text('Allow')),
                          DropdownMenuItem(value: 'ask', child: Text('Ask')),
                          DropdownMenuItem(value: 'deny', child: Text('Deny')),
                        ],
                        onChanged: hasWorkspace
                            ? (v) {
                                if (v != null) {
                                  setState(() => _selectedRuleBucket = v);
                                }
                              }
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _rulePatternCtrl,
                        enabled: hasWorkspace,
                        decoration: const InputDecoration(
                          hintText:
                              'e.g. Bash(dotnet test:*) or Read(//c/projects/**)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _addRule(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: hasWorkspace ? _addRule : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF0D9488),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                      ),
                      child: const Text('+ Add'),
                    ),
                  ],
                ),
                if (_rules.allow.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildRuleGroup('ALLOW', 'allow', _rules.allow, Colors.green),
                ],
                if (_rules.ask.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _buildRuleGroup('ASK', 'ask', _rules.ask, Colors.orange),
                ],
                if (_rules.deny.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _buildRuleGroup('DENY', 'deny', _rules.deny, Colors.redAccent),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRuleGroup(
    String label,
    String bucket,
    List<String> patterns,
    Color badgeColor,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$label (${patterns.length})',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        ...patterns.map(
          (pattern) => Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.4,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: badgeColor.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: badgeColor,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    pattern,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 15),
                  tooltip: 'Remove rule',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                  onPressed: () => _removeRule(bucket, pattern),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
