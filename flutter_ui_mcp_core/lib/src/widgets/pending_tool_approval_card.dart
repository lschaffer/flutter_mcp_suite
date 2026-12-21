import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';
import '../services/tool_permission_service.dart';

/// Interactive Human-in-the-loop Tool Approval Card (matching Cline / Roo Code / ThiesCoder style).
class PendingToolApprovalCard extends StatelessWidget {
  final PendingToolApproval approval;
  final void Function(ToolApprovalDecision decision) onDecision;
  final void Function(Map<String, String>? answers)? onAskUserQuestionSubmitted;
  final bool showAcceptEditsInWorkspace;

  const PendingToolApprovalCard({
    super.key,
    required this.approval,
    required this.onDecision,
    this.onAskUserQuestionSubmitted,
    this.showAcceptEditsInWorkspace = true,
  });

  @override
  Widget build(BuildContext context) {
    if (approval.isAskUserQuestion) {
      return _AskUserQuestionCard(
        approval: approval,
        onSubmitted: onAskUserQuestionSubmitted,
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final riskColor = switch (approval.riskLevel) {
      ToolRiskLevel.execute => const Color(0xFFEF4444), // Red 500
      ToolRiskLevel.delete => const Color(0xFFE11D48), // Rose 600
      ToolRiskLevel.write => const Color(0xFFF97316), // Orange 500
      ToolRiskLevel.network => const Color(0xFF06B6D4), // Cyan 500
      ToolRiskLevel.read => const Color(0xFF22C55E), // Green 500
    };

    final accentTeal = isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488);
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFFFFFFF);
    final cardBorder = isDark ? const Color(0xFF0D9488) : const Color(0xFF0D9488);

    final codeBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9);
    final codeBorder = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    final codeTextColor = isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);

    final formattedArgs = const JsonEncoder.withIndent('  ').convert(approval.arguments);

    return Material(
      color: Colors.transparent,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: cardBorder, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: (isDark ? const Color(0xFF14B8A6) : const Color(0xFF0D9488)).withAlpha(35),
              blurRadius: 12,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accentTeal.withAlpha(35),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.shield_outlined, size: 18, color: accentTeal),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tool Approval Requested (Human-in-the-Loop)',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: riskColor.withAlpha(35),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: riskColor.withAlpha(150)),
                  ),
                  child: Text(
                    approval.riskLevel.name.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: riskColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Tool Name
            RichText(
              text: TextSpan(
                style: TextStyle(
                  color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
                  fontSize: 13,
                ),
                children: [
                  const TextSpan(
                    text: 'Tool: ',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(
                    text: approval.toolName,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: accentTeal,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // Arguments Container with Header and Copy Action
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: codeBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: codeBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B).withAlpha(180)
                          : const Color(0xFFE2E8F0),
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
                      border: Border(bottom: BorderSide(color: codeBorder)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          'Arguments',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF475569),
                          ),
                        ),
                        const Spacer(),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: formattedArgs));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  duration: Duration(seconds: 1),
                                  content: Text('Arguments copied to clipboard'),
                                ),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.copy_rounded,
                                    size: 12,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF475569),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Copy',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF475569),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(10),
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        formattedArgs,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          height: 1.45,
                          color: codeTextColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Action Buttons using Wrap to prevent any overflow on narrow widths
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.check_circle_outline, size: 16),
                  label: const Text('Accept'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => onDecision(ToolApprovalDecision.accept),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.cancel_outlined, size: 16),
                  label: const Text('Deny'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
                    side: BorderSide(
                      color: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
                      width: 1.2,
                    ),
                    backgroundColor: isDark
                        ? const Color(0xFFEF4444).withAlpha(30)
                        : const Color(0xFFFEE2E2),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => onDecision(ToolApprovalDecision.deny),
                ),
                if (showAcceptEditsInWorkspace &&
                    approval.riskLevel == ToolRiskLevel.write)
                  OutlinedButton.icon(
                    icon: const Icon(
                      Icons.edit_note_rounded,
                      size: 16,
                      color: Color(0xFFF97316),
                    ),
                    label: Text(
                      'Accept Edits in Workspace',
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFFB923C)
                            : const Color(0xFFC2410C),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                        color: const Color(0xFFF97316).withAlpha(160),
                        width: 1.2,
                      ),
                      backgroundColor: const Color(0xFFF97316).withAlpha(25),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () =>
                        onDecision(ToolApprovalDecision.acceptEditsInWorkspace),
                  ),
                OutlinedButton.icon(
                  icon: Icon(Icons.bolt, size: 16, color: accentTeal),
                  label: Text(
                    'Always Allow',
                    style: TextStyle(
                      color: accentTeal,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: accentTeal.withAlpha(150),
                      width: 1.2,
                    ),
                    backgroundColor: accentTeal.withAlpha(25),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => onDecision(ToolApprovalDecision.alwaysAccept),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AskUserQuestionCard extends StatefulWidget {
  final PendingToolApproval approval;
  final void Function(Map<String, String>? answers)? onSubmitted;

  const _AskUserQuestionCard({
    required this.approval,
    this.onSubmitted,
  });

  @override
  State<_AskUserQuestionCard> createState() => _AskUserQuestionCardState();
}

class _AskUserQuestionCardState extends State<_AskUserQuestionCard> {
  late final List<Map<String, dynamic>> _questions;
  final Map<int, String> _selectedSingle = {};
  final Map<int, Set<String>> _selectedMulti = {};
  final Map<int, TextEditingController> _customControllers = {};

  @override
  void initState() {
    super.initState();
    final raw = widget.approval.arguments['questions'];
    _questions = raw is List
        ? raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList()
        : const [];

    for (int i = 0; i < _questions.length; i++) {
      final q = _questions[i];
      final rawOpts = q['options'];
      final opts = rawOpts is List
          ? rawOpts
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList()
          : const <Map<String, dynamic>>[];
      _customControllers[i] = TextEditingController();
      if (q['multiSelect'] == true) {
        _selectedMulti[i] = <String>{};
      } else if (opts.isNotEmpty) {
        _selectedSingle[i] = (opts.first['label'] ?? '').toString();
      }
    }
  }

  @override
  void dispose() {
    for (final c in _customControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _complete(Map<String, String>? answers) {
    if (widget.onSubmitted != null) {
      widget.onSubmitted!(answers);
      return;
    }
    final completer = widget.approval.answersCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete(answers);
    }
  }

  void _submit() {
    final answers = <String, String>{};
    for (int i = 0; i < _questions.length; i++) {
      final q = _questions[i];
      final qText = (q['question'] ?? '').toString();
      final custom = _customControllers[i]?.text.trim() ?? '';
      if (custom.isNotEmpty) {
        answers[qText] = custom;
      } else if (q['multiSelect'] == true) {
        answers[qText] = (_selectedMulti[i] ?? const <String>{}).join(', ');
      } else {
        answers[qText] = _selectedSingle[i] ?? '';
      }
    }
    _complete(answers);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accentTeal =
        isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488);
    final cardBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFFFFFFF);
    const cardBorder = Color(0xFF0D9488);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: (isDark
                    ? const Color(0xFF14B8A6)
                    : const Color(0xFF0D9488))
                .withAlpha(35),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: cardBorder, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accentTeal.withAlpha(35),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.quiz_outlined,
                    size: 18,
                    color: accentTeal,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Claude Code Question',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (int i = 0; i < _questions.length; i++) ...[
              if (i > 0) const Divider(height: 20),
              if ((_questions[i]['header'] ?? '').toString().isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14B8A6).withAlpha(35),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    _questions[i]['header'].toString(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: accentTeal,
                    ),
                  ),
                ),
              Text(
                (_questions[i]['question'] ?? '').toString(),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 6),
              for (final opt in (_questions[i]['options'] is List
                  ? (_questions[i]['options'] as List)
                      .whereType<Map>()
                      .map((m) => Map<String, dynamic>.from(m))
                  : const <Map<String, dynamic>>[]))
                if (_questions[i]['multiSelect'] == true)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: (_selectedMulti[i] ?? const <String>{})
                        .contains((opt['label'] ?? '').toString()),
                    title: Text(
                      (opt['label'] ?? '').toString(),
                      style: const TextStyle(fontSize: 13),
                    ),
                    subtitle: (opt['description'] ?? '').toString().isNotEmpty
                        ? Text(
                            opt['description'].toString(),
                            style: const TextStyle(fontSize: 11),
                          )
                        : null,
                    onChanged: (v) {
                      setState(() {
                        final lbl = (opt['label'] ?? '').toString();
                        final set = _selectedMulti.putIfAbsent(i, () => <String>{});
                        if (v == true) {
                          set.add(lbl);
                        } else {
                          set.remove(lbl);
                        }
                      });
                    },
                  )
                else
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      _selectedSingle[i] == (opt['label'] ?? '').toString()
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 18,
                      color:
                          _selectedSingle[i] == (opt['label'] ?? '').toString()
                              ? accentTeal
                              : null,
                    ),
                    title: Text(
                      (opt['label'] ?? '').toString(),
                      style: const TextStyle(fontSize: 13),
                    ),
                    subtitle: (opt['description'] ?? '').toString().isNotEmpty
                        ? Text(
                            opt['description'].toString(),
                            style: const TextStyle(fontSize: 11),
                          )
                        : null,
                    onTap: () {
                      setState(() {
                        _selectedSingle[i] = (opt['label'] ?? '').toString();
                      });
                    },
                  ),
              const SizedBox(height: 6),
              TextField(
                controller: _customControllers[i],
                decoration: const InputDecoration(
                  hintText: 'Or type a custom answer (optional)...',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => _complete(null),
                  child: const Text('Dismiss'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _submit,
                  child: const Text('Submit Answer'),
                ),
              ],
            ),
          ],
          ),
        ),
      ),
    );
  }
}
