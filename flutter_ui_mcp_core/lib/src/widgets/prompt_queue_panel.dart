import 'package:dart_mcp_core/dart_mcp_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../playground_controller.dart';
import '../models/queued_prompt.dart';
import 'stepped_thinking_indicator.dart';

/// Compact Antigravity-style tray shown directly above the chat composer when
/// prompts are queued or Claude Code background tasks are active.
class PromptQueuePanel extends StatelessWidget {
  final PlaygroundController controller;
  final EdgeInsetsGeometry padding;

  const PromptQueuePanel({
    super.key,
    required this.controller,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final queue = controller.promptQueue;
        final bgTasks = controller.claudeBackgroundTasks;
        if (queue.isEmpty && bgTasks.isEmpty) {
          return const SizedBox.shrink();
        }
        final theme = Theme.of(context);
        return Padding(
          padding: padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (bgTasks.isNotEmpty)
                _buildBackgroundTasksBanner(theme, bgTasks),
              if (bgTasks.isNotEmpty && queue.isNotEmpty)
                const SizedBox(height: 4),
              if (queue.isNotEmpty) _buildQueueTray(context, theme, queue),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBackgroundTasksBanner(
    ThemeData theme,
    List<ClaudeBackgroundTaskInfo> tasks,
  ) {
    final first = tasks.first;
    final label = tasks.length == 1
        ? 'Background task: ${first.description}'
        : '${tasks.length} background tasks running: ${first.description}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        children: [
          const SteppedThinkingSpinner(size: 13),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11.5,
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQueueTray(
    BuildContext context,
    ThemeData theme,
    List<QueuedPrompt> queue,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 5, 6, 3),
            child: Row(
              children: [
                Icon(
                  Icons.queue_outlined,
                  size: 14,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Queued (${queue.length})',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: controller.clearPromptQueue,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      'Clear',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 150),
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
              itemCount: queue.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final item = queue[index];
                final isFirst = index == 0;
                final isLast = index == queue.length - 1;
                final preview = item.text.trim().isNotEmpty
                    ? item.text.trim().replaceAll(RegExp(r'\s+'), ' ')
                    : '(${item.attachments.length} attachment${item.attachments.length == 1 ? '' : 's'})';
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.45,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 18,
                        height: 18,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer.withValues(
                            alpha: 0.7,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Tooltip(
                          message: item.text.trim().isNotEmpty
                              ? item.text.trim()
                              : preview,
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                      if (item.attachments.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.attach_file, size: 11),
                              const SizedBox(width: 2),
                              Text(
                                '${item.attachments.length}',
                                style: const TextStyle(fontSize: 10),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(width: 2),
                      _QueueIconButton(
                        icon: Icons.arrow_forward_rounded,
                        tooltip: 'Send now',
                        color: theme.colorScheme.primary,
                        onPressed: () =>
                            controller.sendQueuedPromptNow(item.id),
                      ),
                      _QueueIconButton(
                        icon: Icons.arrow_upward_rounded,
                        tooltip: 'Move up',
                        onPressed: isFirst
                            ? null
                            : () => controller.moveQueuedPromptUp(item.id),
                      ),
                      _QueueIconButton(
                        icon: Icons.arrow_downward_rounded,
                        tooltip: 'Move down',
                        onPressed: isLast
                            ? null
                            : () => controller.moveQueuedPromptDown(item.id),
                      ),
                      _QueueIconButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Remove',
                        onPressed: () =>
                            controller.removeQueuedPrompt(item.id),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _QueueIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  const _QueueIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 15, color: onPressed != null ? color : null),
      tooltip: tooltip,
      padding: const EdgeInsets.all(2),
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
    );
  }
}
