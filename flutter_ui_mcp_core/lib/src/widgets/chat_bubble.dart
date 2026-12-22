import 'dart:convert';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import '../utils/html_preview/html_preview.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';
import '../utils/markdown_style_sheet.dart';
import 'package:file_picker/file_picker.dart';
import 'package:dart_mcp_core/dart_mcp_core.dart';
import '../../playground_controller.dart';
import '../mcp_localizations.dart';
import '../services/document_export_service.dart';
import 'stepped_thinking_indicator.dart';

class ChatBubble extends StatelessWidget {
  final ChatMessage message;
  final PlaygroundController? controller;

  const ChatBubble({super.key, required this.message, this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isUser = message.role == ChatRole.user;
    final isSystem = message.role == ChatRole.system;

    if (controller?.messageContentBuilder != null) {
      final customWidget = controller!.messageContentBuilder!(context, message);
      if (customWidget != null) {
        return customWidget;
      }
    }

    if (message.type == MessageType.toolCall) {
      return _buildToolCallBubble(context, theme);
    }

    if (message.type == MessageType.toolResponse &&
        message.toolResult != null) {
      return _buildToolResponseBubble(context, theme);
    }

    if (isSystem || message.type == MessageType.log) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: theme.colorScheme.error.withValues(alpha: 0.3),
          ),
        ),
        child: Text(
          message.content,
          style: TextStyle(
            color: theme.colorScheme.onErrorContainer,
            fontFamily: 'monospace',
            fontSize: 12,
          ),
        ),
      );
    }

    final isDark = theme.brightness == Brightness.dark;

    final isActive =
        controller != null &&
        controller!.isGenerating &&
        controller!.messages.isNotEmpty &&
        controller!.messages.last.id == message.id;

    final showTypingIndicator = isActive && !isUser && message.content.isEmpty;

    if (!isUser &&
        !isSystem &&
        message.isIntermediate &&
        !showTypingIndicator &&
        message.content.trim().isNotEmpty) {
      return _IntermediateStepCard(
        message: message,
        onFullScreen: () => _showFullScreenOutput(context, message.content),
      );
    }

    final contentToShow = (isActive && !isUser && message.content.isNotEmpty)
        ? '${message.content} ▌'
        : message.content;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 12.0),
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser)
            CircleAvatar(
              backgroundColor: isDark
                  ? Colors.white.withValues(alpha: 0.1)
                  : theme.colorScheme.primaryContainer,
              radius: 16,
              child: Icon(
                Icons.smart_toy_outlined,
                size: 18,
                color: isDark
                    ? Colors.white
                    : theme.colorScheme.onPrimaryContainer,
              ),
            ),
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                color: isUser
                    ? (isDark
                          ? const Color(0xFF7C3AED).withValues(alpha: 0.15)
                          : const Color(0xFF7C3AED).withValues(alpha: 0.08))
                    : (isDark
                          ? Colors.white.withValues(alpha: 0.04)
                          : Colors.black.withValues(alpha: 0.03)),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isUser
                      ? (isDark
                            ? const Color(0xFF7C3AED).withValues(alpha: 0.35)
                            : const Color(0xFF7C3AED).withValues(alpha: 0.2))
                      : (isDark ? Colors.white10 : Colors.black12),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message.attachments != null &&
                      message.attachments!.isNotEmpty)
                    _buildAttachments(context, message.attachments!, theme),
                  if (message.parts != null && message.parts!.isNotEmpty)
                    _buildParts(
                      context,
                      message.parts!,
                      theme,
                      attachments: message.attachments,
                    ),
                  if (!isUser && !isSystem && DocumentExportService.isExportableAnalysisOrPlan(message.content, mode: controller?.codingSubMode))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          PopupMenuButton<String>(
                            tooltip: 'Export Plan / Analysis (PDF, Word, Markdown)',
                            icon: const Icon(
                              Icons.file_download_outlined,
                              size: 18,
                              color: Color(0xFFEA580C),
                            ),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                            itemBuilder: (ctx) => [
                              const PopupMenuItem(
                                value: 'pdf',
                                height: 38,
                                child: Row(
                                  children: [
                                    Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 18),
                                    SizedBox(width: 10),
                                    Text('Export to PDF (.pdf)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                                  ],
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'docx',
                                height: 38,
                                child: Row(
                                  children: [
                                    Icon(Icons.description, color: Colors.blueAccent, size: 18),
                                    SizedBox(width: 10),
                                    Text('Export to Word (.docx)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                                  ],
                                ),
                              ),
                              const PopupMenuDivider(),
                              const PopupMenuItem(
                                value: 'md',
                                height: 38,
                                child: Row(
                                  children: [
                                    Icon(Icons.article_outlined, color: Colors.grey, size: 18),
                                    SizedBox(width: 10),
                                    Text('Export to Markdown (.md)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                                  ],
                                ),
                              ),
                            ],
                            onSelected: (format) {
                              DocumentExportService.exportDocument(
                                context: context,
                                markdownContent: message.content,
                                format: format,
                                workspaceDirectory: controller?.workspaceDirectory,
                              );
                            },
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: const Icon(Icons.search, size: 18, color: Color(0xFFEA580C)),
                            tooltip: 'View full screen',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                            onPressed: () => _showFullScreenOutput(context, message.content),
                          ),
                        ],
                      ),
                    ),
                  if (showTypingIndicator)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8.0,
                        horizontal: 4.0,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SteppedTypingIndicator(),
                          if (controller?.streamingStatus != null) ...[
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                controller!.streamingStatus!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  else if (_isHtmlContent(contentToShow))
                    _buildTextContent(context, contentToShow, theme)
                  else
                    _buildMarkdownWithEmbeddedDataUris(
                      context,
                      contentToShow,
                      theme,
                    ),
                  if (!isUser && !isSystem && _extractOptions(message.content).isNotEmpty)
                    _buildOptionButtons(context, _extractOptions(message.content)),
                  if (message.content.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        InkWell(
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(text: message.content),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Copied to clipboard'),
                                duration: Duration(seconds: 1),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Padding(
                            padding: const EdgeInsets.all(4.0),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.content_copy_outlined,
                                  size: 13,
                                  color: theme.colorScheme.onSurfaceVariant
                                      .withValues(alpha: 0.6),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Copy',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: theme.colorScheme.onSurfaceVariant
                                        .withValues(alpha: 0.6),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (isUser)
            CircleAvatar(
              backgroundColor: isDark
                  ? const Color(0xFF7C3AED).withValues(alpha: 0.3)
                  : theme.colorScheme.primary,
              radius: 16,
              child: Icon(
                Icons.person_outline,
                size: 18,
                color: isDark ? Colors.white : theme.colorScheme.onPrimary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildToolCallBubble(BuildContext context, ThemeData theme) {
    final toolName = message.toolName ?? 'Unknown';
    final isSubAgent = toolName == 'delegate_task';
    final isMemory = toolName == 'retrieve_memory';
    final isSkill =
        toolName == 'activate_skills' || toolName == 'deactivate_skills';

    final Color accentColor = isSubAgent
        ? Colors.indigo
        : (isMemory
            ? Colors.purple
            : (isSkill ? Colors.teal : Colors.amber));

    final IconData iconData = isSubAgent
        ? Icons.account_tree_outlined
        : (isMemory
            ? Icons.psychology_outlined
            : (isSkill ? Icons.auto_awesome : Icons.build_outlined));

    final String displayTitle = isSubAgent
        ? 'Delegating Sub-Agent: ${message.toolArguments?['task'] ?? 'task'}'
        : (isMemory
            ? 'Recalling Episodic Memory: "${message.toolArguments?['query'] ?? 'search'}"'
            : (isSkill
                ? 'Dynamic Skill Action: $toolName'
                : 'Tool Execution Call: $toolName'));

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 16),
      child: ExpansionTile(
        dense: true,
        leading: CircleAvatar(
          backgroundColor: accentColor.withValues(alpha: 0.15),
          radius: 14,
          child: Icon(
            iconData,
            size: 14,
            color: accentColor,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                displayTitle,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.copy_all_outlined, size: 16),
              tooltip: 'Copy arguments',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              onPressed: () {
                final argsStr = const JsonEncoder.withIndent(
                  '  ',
                ).convert(message.toolArguments ?? {});
                Clipboard.setData(ClipboardData(text: argsStr));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Arguments copied to clipboard.'),
                  ),
                );
              },
            ),
          ],
        ),
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            color: theme.colorScheme.surfaceContainerLowest,
            child: Text(
              const JsonEncoder.withIndent(
                '  ',
              ).convert(message.toolArguments ?? {}),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  /// Extracts interactive choice options from text (e.g. [Accept, Deny], [Yes, No], [y/n]).
  List<String> _extractOptions(String text) {
    if (text.isEmpty) return const [];

    // Strip code blocks and inline code spans so code arrays like `['/', 'login']` are never parsed
    final sanitizedText = text
        .replaceAll(RegExp(r'```[\s\S]*?```'), '')
        .replaceAll(RegExp(r'`[^`\n]+`'), '');

    final bracketMatches = RegExp(r'\[([^\]\n]{2,120})\]').allMatches(sanitizedText);
    for (final match in bracketMatches.toList().reversed) {
      final inside = match.group(1)?.trim() ?? '';

      // Skip markdown links or citations like [foo](http...), [1], [L10-L20]
      final endPos = match.end;
      if (endPos < sanitizedText.length && sanitizedText[endPos] == '(') {
        continue;
      }
      if (RegExp(r'^(https?://|file://|\d+$|L\d+)').hasMatch(inside)) {
        continue;
      }

      final parts = inside.contains(',')
          ? inside.split(',')
          : (inside.contains('/') ? inside.split('/') : inside.split('|'));

      final cleaned = parts
          .map((p) => p.trim())
          .map((p) {
            var s = p;
            if ((s.startsWith("'") && s.endsWith("'")) ||
                (s.startsWith('"') && s.endsWith('"'))) {
              s = s.substring(1, s.length - 1).trim();
            }
            return s;
          })
          .where((p) => p.isNotEmpty)
          .toList();

      if (cleaned.length >= 2 && cleaned.length <= 6) {
        final hasKnownChoice = cleaned.any((p) {
          final l = p.toLowerCase();
          return l == 'accept' ||
              l == 'denied' ||
              l == 'deny' ||
              l == 'approved' ||
              l == 'approve' ||
              l == 'reject' ||
              l == 'yes' ||
              l == 'no' ||
              l == 'y' ||
              l == 'n' ||
              l == 'always' ||
              l == 'always allow' ||
              l == 'cancel' ||
              l == 'proceed' ||
              l == 'continue' ||
              l == 'deny-all';
        });

        final prefixIdx = match.start;
        final prefix = prefixIdx > 0 ? sanitizedText.substring(0, prefixIdx).trimRight() : '';
        final isPromptContext = prefix.endsWith('?') || prefix.endsWith(':');

        final allCleanWords = cleaned.every(
          (p) => p.length <= 25 && !p.contains('{') && !p.contains(';') && !p.contains('('),
        );

        if ((hasKnownChoice || isPromptContext) && allCleanWords) {
          return cleaned;
        }
      }
    }

    return const [];
  }
  /// Renders interactive action buttons for multiple-choice questions matching Cline/Roo Code style.
  Widget _buildOptionButtons(BuildContext context, List<String> options) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: options.map((opt) {
          final lower = opt.toLowerCase();
          final isAccept = lower.contains('accept') ||
              lower.contains('approve') ||
              lower == 'yes' ||
              lower == 'y';
          final isDeny = lower.contains('deni') ||
              lower.contains('deny') ||
              lower.contains('reject') ||
              lower == 'no' ||
              lower == 'n';

          final color = isAccept
              ? Colors.green.shade600
              : (isDeny ? Colors.redAccent : const Color(0xFF0D9488));

          return ActionChip(
            label: Text(
              opt,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
            side: BorderSide(color: color.withAlpha(140)),
            backgroundColor: color.withAlpha(25),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            onPressed: () {
              controller?.submitPrompt(opt);
            },
          );
        }).toList(),
      ),
    );
  }

  void _showFullScreenOutput(BuildContext context, String text) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        insetPadding: EdgeInsets.zero,
        child: Container(
          width: MediaQuery.of(context).size.width,
          height: MediaQuery.of(context).size.height,
          color: Theme.of(context).colorScheme.surface,
          child: Column(
            children: [
              // Header
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  border: Border(
                    bottom: BorderSide(
                      color: Theme.of(
                        context,
                      ).colorScheme.outline.withValues(alpha: 0.2),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.code,
                      size: 20,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Tool Output',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const Spacer(),
                    if (DocumentExportService.isExportableAnalysisOrPlan(text)) ...[
                      PopupMenuButton<String>(
                        tooltip: 'Export Plan / Analysis (PDF, Word, Markdown)',
                        icon: const Icon(Icons.file_download_outlined, color: Color(0xFFEA580C)),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                        itemBuilder: (ctx) => [
                          const PopupMenuItem(
                            value: 'pdf',
                            child: Row(
                              children: [
                                Icon(Icons.picture_as_pdf, color: Colors.redAccent, size: 18),
                                SizedBox(width: 8),
                                Text('Export to PDF (.pdf)'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'docx',
                            child: Row(
                              children: [
                                Icon(Icons.description, color: Colors.blueAccent, size: 18),
                                SizedBox(width: 8),
                                Text('Export to Word (.docx)'),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(),
                          const PopupMenuItem(
                            value: 'md',
                            child: Row(
                              children: [
                                Icon(Icons.article_outlined, color: Colors.grey, size: 18),
                                SizedBox(width: 8),
                                Text('Export to Markdown (.md)'),
                              ],
                            ),
                          ),
                        ],
                        onSelected: (format) {
                          DocumentExportService.exportDocument(
                            context: context,
                            markdownContent: text,
                            format: format,
                            workspaceDirectory: controller?.workspaceDirectory,
                          );
                        },
                      ),
                      const SizedBox(width: 6),
                    ],
                    IconButton(
                      icon: const Icon(Icons.copy),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: text));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied to clipboard')),
                        );
                      },
                      tooltip: 'Copy',
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: 'Close',
                    ),
                  ],
                ),
              ),
              // Content
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    text,
                    style: const TextStyle(
                      fontSize: 13,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolResponseBubble(BuildContext context, ThemeData theme) {
    final contents = message.toolResult?.content ?? [];
    final isError = message.toolResult?.isError ?? false;
    final textLength = contents.fold(
      0,
      (sum, c) => sum + (c.text?.length ?? 0),
    );

    final toolName = message.toolName ?? '';
    final isSubAgent = toolName == 'delegate_task';
    final isMemory = toolName == 'retrieve_memory';
    final isSkill =
        toolName == 'activate_skills' || toolName == 'deactivate_skills';

    final Color statusColor = isError
        ? Colors.red
        : (isSubAgent
            ? Colors.indigo
            : (isMemory
                ? Colors.purple
                : (isSkill ? Colors.teal : Colors.green)));

    final IconData iconData = isError
        ? Icons.error_outline
        : (isSubAgent
            ? Icons.account_tree_outlined
            : (isMemory
                ? Icons.history_edu_outlined
                : (isSkill ? Icons.auto_awesome : Icons.check_circle_outline)));

    final String titleText = isError
        ? 'Tool Error: $toolName'
        : (isSubAgent
            ? 'Sub-Agent Delegation Result'
            : (isMemory
                ? 'Episodic Memory Recalled'
                : (isSkill
                    ? 'Dynamic Skills Updated'
                    : 'Tool Result: $toolName')));

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 16),
      child: Material(
        color: statusColor.withValues(alpha: 0.1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: statusColor.withValues(alpha: 0.3),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          dense: true,
          initiallyExpanded: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          childrenPadding: const EdgeInsets.only(
            left: 12,
            right: 12,
            bottom: 12,
          ),
          iconColor: statusColor,
          collapsedIconColor: statusColor,
          leading: CircleAvatar(
            backgroundColor: statusColor.withValues(alpha: 0.15),
            radius: 14,
            child: Icon(
              iconData,
              size: 14,
              color: statusColor,
            ),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  titleText,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: statusColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$textLength chars',
                  style: TextStyle(fontSize: 10, color: Colors.grey[700]),
                ),
              ),
            ],
          ),
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              color: theme.colorScheme.surfaceContainerLowest,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: contents.map((c) {
                  if (c.type == 'image' ||
                      c.mimeType?.startsWith('image/') == true) {
                    return _buildImageContent(
                      context,
                      c.data ?? c.text ?? '',
                      c.mimeType,
                      theme,
                    );
                  } else {
                    return _buildTextContent(context, c.text ?? '', theme);
                  }
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _downloadImage(
    BuildContext context,
    Uint8List bytes,
    String? mimeType,
  ) async {
    try {
      final extension = mimeType != null && mimeType.contains('/')
          ? mimeType.split('/').last
          : 'png';
      final fileName = 'generated_image.$extension';

      final savedUri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
      );

      if (savedUri != null) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Image saved successfully.')),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to save image: $e')));
      }
    }
  }

  Future<void> _downloadFile(
    BuildContext context,
    Uint8List bytes,
    String fileName,
  ) async {
    try {
      final savedUri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
      );

      if (savedUri != null) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('File saved successfully: $fileName')),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to save file: $e')));
      }
    }
  }

  Widget _buildImageContent(
    BuildContext context,
    String base64Data,
    String? mimeType,
    ThemeData theme,
  ) {
    try {
      String cleanBase64 = base64Data.trim();
      if (cleanBase64.startsWith('data:')) {
        final commaIndex = cleanBase64.indexOf(',');
        if (commaIndex != -1) {
          cleanBase64 = cleanBase64.substring(commaIndex + 1);
        }
      }
      final bytes = base64Decode(cleanBase64);
      return Stack(
        children: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            constraints: const BoxConstraints(maxHeight: 400),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: theme.colorScheme.outline.withValues(alpha: 0.2),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: InteractiveViewer(
                child: Image.memory(
                  bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) {
                    return Container(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.broken_image,
                            size: 32,
                            color: Colors.red,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Failed to display image',
                            style: TextStyle(color: Colors.red),
                          ),
                          if (mimeType != null)
                            Text(
                              'MIME type: $mimeType',
                              style: theme.textTheme.bodySmall,
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          Positioned(
            top: 16,
            right: 16,
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh.withValues(
                alpha: 0.8,
              ),
              borderRadius: BorderRadius.circular(20),
              child: IconButton(
                icon: const Icon(Icons.download),
                tooltip: 'Download Image',
                onPressed: () => _downloadImage(context, bytes, mimeType),
              ),
            ),
          ),
        ],
      );
    } catch (e) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.red.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          'Error decoding image: $e',
          style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
        ),
      );
    }
  }

  Widget _buildTextContent(BuildContext context, String text, ThemeData theme) {
    if (text.isEmpty) return const SizedBox.shrink();
    final l10n = McpPlaygroundLocalizations.of(context);

    final embeddedImages = _extractBase64Images(text);

    // Check if the text is JSON containing an embedded file
    Map<String, String>? embeddedFile;
    String strippedText = text;

    try {
      final decoded = jsonDecode(text.trim());
      if (decoded is Map) {
        String? content;
        String? fileName;
        String? mimeType;

        // Try extracting from root level
        final rootContent =
            decoded['content'] ??
            decoded['data'] ??
            decoded['bytes'] ??
            decoded['base64'] ??
            decoded['fileContent'];
        if (rootContent is String) {
          content = rootContent;
        }
        fileName =
            decoded['fileName']?.toString() ?? decoded['filename']?.toString();
        mimeType =
            decoded['mimeType']?.toString() ?? decoded['mimetype']?.toString();

        // If not found, try extracting from nested 'data' or other map values
        final dataVal = decoded['data'];
        if (dataVal is Map) {
          final nestedContent =
              dataVal['content'] ??
              dataVal['bytes'] ??
              dataVal['base64'] ??
              dataVal['fileContent'] ??
              dataVal['data'];
          if (nestedContent is String) {
            content = nestedContent;
          }
          fileName ??=
              dataVal['fileName']?.toString() ??
              dataVal['filename']?.toString();
          mimeType ??=
              dataVal['mimeType']?.toString() ??
              dataVal['mimetype']?.toString();
        }

        // Search recursively/flatly if still missing
        if (content == null || fileName == null) {
          for (final entry in decoded.entries) {
            final val = entry.value;
            if (val is Map) {
              final possibleContent =
                  val['content'] ??
                  val['bytes'] ??
                  val['base64'] ??
                  val['fileContent'] ??
                  val['data'];
              if (possibleContent is String &&
                  _looksLikeBase64String(
                    possibleContent.trim().replaceAll(RegExp(r'\s+'), ''),
                  )) {
                content = possibleContent;
                fileName ??=
                    val['fileName']?.toString() ?? val['filename']?.toString();
                mimeType ??=
                    val['mimeType']?.toString() ?? val['mimetype']?.toString();
              }
            }
          }
        }

        if (content != null && fileName != null) {
          final cleanContent = content.trim().replaceAll(RegExp(r'\s+'), '');
          if (_looksLikeBase64String(cleanContent)) {
            mimeType ??= 'application/octet-stream';
            embeddedFile = {
              'content': cleanContent,
              'fileName': fileName,
              'mimeType': mimeType,
            };

            // Clone and strip the huge base64 content
            final cleanMap = _cloneAndStripBase64(decoded);
            strippedText = const JsonEncoder.withIndent('  ').convert(cleanMap);
          }
        } else {
          strippedText = _stripBase64Images(text);
        }
      } else {
        strippedText = _stripBase64Images(text);
      }
    } catch (_) {
      strippedText = _stripBase64Images(text);
    }

    if (strippedText.isEmpty) {
      final widgets = <Widget>[];
      if (embeddedImages.isNotEmpty) {
        widgets.addAll(
          embeddedImages.map(
            (imgData) =>
                _buildImageContent(context, imgData, 'image/png', theme),
          ),
        );
      }
      if (embeddedFile != null) {
        widgets.add(
          _buildEmbeddedFile(
            context,
            embeddedFile['content']!,
            embeddedFile['mimeType']!,
            embeddedFile['fileName']!,
            theme,
          ),
        );
      }
      if (widgets.isNotEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: widgets,
        );
      }
      return const SizedBox.shrink();
    }

    final isHtml = _isHtmlContent(strippedText);
    String processedText = strippedText;
    bool isFormatted = false;

    // Direct JSON check (only if not HTML)
    if (!isHtml) {
      try {
        final cleaned = strippedText.trim();
        final dynamic jsonData = jsonDecode(cleaned);
        processedText = const JsonEncoder.withIndent('  ').convert(jsonData);
        isFormatted = true;
      } catch (_) {
        // Not direct JSON
      }
    }

    final outputLines = processedText.split('\n');
    const maxPreviewLines = 15;
    const maxPreviewChars = 2000;
    final shouldTruncate =
        isHtml ||
        outputLines.length > maxPreviewLines ||
        processedText.length > maxPreviewChars;

    var previewText = processedText;
    if (shouldTruncate) {
      final limitedLines = outputLines.take(maxPreviewLines).join('\n');
      if (limitedLines.length > maxPreviewChars) {
        previewText = '${limitedLines.substring(0, maxPreviewChars)}\n...';
      } else {
        previewText = '$limitedLines\n...';
      }
    }

    final textWidget = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: theme.colorScheme.outline.withValues(alpha: 0.15),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (message.toolResult?.isError == true &&
              message.toolResult!.content.any((c) => (c.text ?? '').contains('REJECTED by user')))
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.red.withAlpha(35),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.redAccent.withAlpha(120)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.block, size: 14, color: Colors.redAccent),
                  SizedBox(width: 6),
                  Text(
                    'Tool Denied by User',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.redAccent,
                    ),
                  ),
                ],
              ),
            ),
          if (isHtml)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(
                    Icons.html_outlined,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    l10n.get('htmlDocumentPreview'),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(
                      Icons.zoom_in,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    onPressed: () =>
                        _showHtmlFullScreen(context, processedText),
                    tooltip: l10n.get('tapMagnifierTooltip'),
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            )
          else if (isFormatted)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(Icons.code, size: 16, color: theme.colorScheme.primary),
                  const SizedBox(width: 4),
                  const Text(
                    'JSON Format',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF00ACC1),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(
                      Icons.search,
                      size: 18,
                      color: Color(0xFF00ACC1),
                    ),
                    onPressed: () =>
                        _showFullScreenOutput(context, processedText),
                    tooltip: 'View full screen',
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            )
          else if (shouldTruncate)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Text(
                    'Preview (${outputLines.length} lines)',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(
                      Icons.search,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    onPressed: () =>
                        _showFullScreenOutput(context, processedText),
                    tooltip: 'View full screen',
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
          SelectableText(
            previewText,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          ),
        ],
      ),
    );

    if (embeddedImages.isEmpty && embeddedFile == null) {
      return textWidget;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        textWidget,
        const SizedBox(height: 8),
        ...embeddedImages.map((imgData) {
          return _buildImageContent(context, imgData, 'image/png', theme);
        }),
        if (embeddedFile != null)
          _buildEmbeddedFile(
            context,
            embeddedFile['content']!,
            embeddedFile['mimeType']!,
            embeddedFile['fileName']!,
            theme,
          ),
      ],
    );
  }

  String _stripBase64Images(String text) {
    var result = text;

    // 1. If the text itself is just a raw base64 string
    final cleanRaw = text.trim().replaceAll(RegExp(r'\s+'), '');
    if (cleanRaw.length > 100 && _looksLikeBase64String(cleanRaw)) {
      return '';
    }

    // 2. Try JSON replacement (if the text is JSON containing base64)
    try {
      final decoded = jsonDecode(text.trim());
      final strippedJson = _stripJsonImages(decoded);
      if (strippedJson == null) {
        return '';
      }
      return const JsonEncoder.withIndent('  ').convert(strippedJson);
    } catch (_) {
      // Not JSON
    }

    // 3. Fallback: regex search and replace base64 PNG block
    final regex = RegExp(r'(iVBORw0KGgo[a-zA-Z0-9+/=\s\r\n]{50,})');
    result = result.replaceAll(regex, '');

    // Also strip data:image/... URI pattern if it's there
    final dataUriRegex = RegExp(
      r'data:image/[^;]+;base64,[a-zA-Z0-9+/=\s\r\n]+',
    );
    result = result.replaceAll(dataUriRegex, '');

    // Clean up empty JSON markdown code blocks
    result = result.replaceAll(RegExp(r'```json\s*```'), '');
    result = result.replaceAll(RegExp(r'```\s*```'), '');

    return result.trim();
  }

  bool _looksLikeBase64String(String str) {
    if (str.startsWith('iVBORw0KGgo') || str.startsWith('data:')) return true;
    final clean = str.replaceAll(RegExp(r'\s+'), '');
    if (clean.length < 50) return false;
    final hasBase64Chars = RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(clean);
    return hasBase64Chars;
  }

  dynamic _stripJsonImages(dynamic val) {
    if (val is String) {
      final clean = val.trim().replaceAll(RegExp(r'\s+'), '');
      if (clean.length > 100 && _looksLikeBase64String(clean)) {
        return null; // Strip this value
      }
      return val;
    } else if (val is Map) {
      final nextMap = <String, dynamic>{};
      for (final entry in val.entries) {
        final stripped = _stripJsonImages(entry.value);
        if (stripped != null) {
          nextMap[entry.key.toString()] = stripped;
        }
      }
      return nextMap.isEmpty ? null : nextMap;
    } else if (val is List) {
      final nextList = [];
      for (final item in val) {
        final stripped = _stripJsonImages(item);
        if (stripped != null) {
          nextList.add(stripped);
        }
      }
      return nextList.isEmpty ? null : nextList;
    }
    return val;
  }

  dynamic _cloneAndStripBase64(dynamic val) {
    if (val is String) {
      final clean = val.trim().replaceAll(RegExp(r'\s+'), '');
      if (clean.length > 100 && _looksLikeBase64String(clean)) {
        return '[Base64 Content]';
      }
      return val;
    } else if (val is Map) {
      final nextMap = <String, dynamic>{};
      for (final entry in val.entries) {
        nextMap[entry.key.toString()] = _cloneAndStripBase64(entry.value);
      }
      return nextMap;
    } else if (val is List) {
      final nextList = [];
      for (final item in val) {
        nextList.add(_cloneAndStripBase64(item));
      }
      return nextList;
    }
    return val;
  }

  bool _isHtmlContent(String content) {
    final lower = content.toLowerCase();
    if (lower.contains('```html') || lower.contains('```xml')) {
      return true;
    }
    if (lower.contains('<!doctype') || lower.contains('<! doctype')) {
      return true;
    }
    final hasHtmlOpen = lower.contains('<html');
    final hasHtmlClose = lower.contains('</html>');
    if (hasHtmlOpen && hasHtmlClose) {
      return true;
    }
    if (hasHtmlOpen &&
        (lower.contains('<head') ||
            lower.contains('<body') ||
            lower.contains('<style'))) {
      return true;
    }
    return false;
  }

  String _extractHtmlCode(String text) {
    // 1. Check inside ```html ... ``` block
    final codeBlockRegex = RegExp(
      r'```(?:html|xml)?([\s\S]*?)```',
      caseSensitive: false,
    );
    final match = codeBlockRegex.firstMatch(text);
    if (match != null) {
      final code = match.group(1)?.trim();
      if (code != null && code.isNotEmpty) {
        return code;
      }
    }

    // 2. Otherwise, extract starting from <!DOCTYPE html> or <html...
    final docTypeIndex = text.toLowerCase().indexOf('<!doctype');
    if (docTypeIndex != -1) {
      return text.substring(docTypeIndex).trim();
    }
    final htmlOpenIndex = text.toLowerCase().indexOf('<html');
    if (htmlOpenIndex != -1) {
      return text.substring(htmlOpenIndex).trim();
    }

    return text;
  }

  void _showHtmlFullScreen(BuildContext context, String rawHtml) {
    final html = _extractHtmlCode(rawHtml);
    final l10n = McpPlaygroundLocalizations.of(context);
    showDialog(
      context: context,
      builder: (ctx) => DefaultTabController(
        length: 2,
        child: Dialog.fullscreen(
          child: Scaffold(
            appBar: AppBar(
              title: Text(l10n.get('htmlPreview')),
              bottom: const TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.preview), text: 'Rendered'),
                  Tab(icon: Icon(Icons.code), text: 'Source'),
                ],
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.copy),
                  tooltip: l10n.get('copyHtmlSource'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: html));
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(l10n.get('htmlSourceCopied'))),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.open_in_browser),
                  tooltip: 'Open in Browser',
                  onPressed: () => _openHtmlInBrowser(ctx, html),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            body: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  color: Colors.orange.shade100,
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber,
                        size: 16,
                        color: Colors.orange.shade800,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'JavaScript is not active in preview. For interactive charts, use "Open in Browser".',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFFE65100),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: HtmlWidget(
                          html,
                          textStyle: Theme.of(ctx).textTheme.bodyMedium,
                        ),
                      ),
                      Container(
                        color: Theme.of(ctx).colorScheme.surfaceContainerLowest,
                        padding: const EdgeInsets.all(12),
                        child: SingleChildScrollView(
                          child: SelectableText(
                            html,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openHtmlInBrowser(BuildContext context, String html) async {
    try {
      await openHtmlInBrowserPlatform(context, html);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to open browser: $e')));
      }
    }
  }

  List<String> _extractBase64Images(String text) {
    final images = <String>[];
    final trimmed = text.trim();

    // 1. Check if the raw text is a base64 image directly
    final cleanRaw = trimmed.replaceAll(RegExp(r'\s+'), '');
    if (cleanRaw.startsWith('iVBORw0KGgo') ||
        cleanRaw.startsWith('data:image/')) {
      images.add(cleanRaw);
      return images;
    }

    // 2. Check if it's JSON and search for image fields
    try {
      final parsed = jsonDecode(trimmed);
      _searchJsonForImages(parsed, images);
    } catch (_) {
      // Not valid JSON, or error parsing
    }

    // 3. Fallback regex search for base64 PNG block in the text
    if (images.isEmpty) {
      // A base64 PNG block typically starts with iVBORw0KGgo and is long
      final regex = RegExp(r'(iVBORw0KGgo[a-zA-Z0-9+/=\s\r\n]{50,})');
      for (final match in regex.allMatches(trimmed)) {
        final matchedStr = match.group(1)!.replaceAll(RegExp(r'\s+'), '');
        // Validate length is multiple of 4 or looks like valid base64
        if (matchedStr.length >= 100) {
          images.add(matchedStr);
        }
      }
    }

    return images;
  }

  void _searchJsonForImages(dynamic val, List<String> images) {
    if (val is String) {
      final clean = val.trim().replaceAll(RegExp(r'\s+'), '');
      if (clean.startsWith('iVBORw0KGgo') || clean.startsWith('data:image/')) {
        images.add(clean);
      }
    } else if (val is Map) {
      for (final v in val.values) {
        _searchJsonForImages(v, images);
      }
    } else if (val is List) {
      for (final v in val) {
        _searchJsonForImages(v, images);
      }
    }
  }

  static final RegExp _markdownDataUriPattern = RegExp(
    r'\[([^\]]+)\]\(\s*data:([^;\s\)]+);base64,([A-Za-z0-9+/=\s\r\n]+)\s*\)',
    dotAll: true,
    caseSensitive: false,
  );

  Widget _buildMarkdownWithEmbeddedDataUris(
    BuildContext context,
    String content,
    ThemeData theme,
  ) {
    final match = _markdownDataUriPattern.firstMatch(content);
    final isDark = theme.brightness == Brightness.dark;
    final syntaxHighlighter = McpMarkdownSyntaxHighlighter(isDark: isDark);
    final styleSheet = markdownStyleSheetFromMaterialUiTheme(theme);

    if (match == null) {
      return MarkdownBody(
        data: content,
        styleSheet: styleSheet,
        syntaxHighlighter: syntaxHighlighter,
        extensionSet: md.ExtensionSet.gitHubFlavored,
        onTapLink: (text, href, title) => _handleLinkTap(text, href, title),
      );
    }

    final fileName = (match.group(1) ?? 'file').trim();
    final mimeType = (match.group(2) ?? 'application/octet-stream').trim();
    final payload = (match.group(3) ?? '').replaceAll(RegExp(r'\s+'), '');
    var beforeText = content.substring(0, match.start);
    if (beforeText.endsWith('!')) {
      beforeText = beforeText.substring(0, beforeText.length - 1);
    }
    final afterText = content.substring(match.end);

    Widget embeddedWidget;
    if (mimeType.toLowerCase().startsWith('image/')) {
      embeddedWidget = _buildEmbeddedImage(context, payload, mimeType, theme);
    } else {
      embeddedWidget = _buildEmbeddedFile(
        context,
        payload,
        mimeType,
        fileName,
        theme,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (beforeText.trim().isNotEmpty)
          MarkdownBody(
            data: beforeText,
            styleSheet: styleSheet,
            syntaxHighlighter: syntaxHighlighter,
            extensionSet: md.ExtensionSet.gitHubFlavored,
            onTapLink: (text, href, title) => _handleLinkTap(text, href, title),
          ),
        embeddedWidget,
        if (afterText.trim().isNotEmpty)
          _buildMarkdownWithEmbeddedDataUris(context, afterText, theme),
      ],
    );
  }

  Future<void> _handleLinkTap(String text, String? href, String title) async {
    var target = (href != null && href.trim().isNotEmpty) ? href.trim() : text.trim();
    if (target.isEmpty) return;

    if (!target.startsWith('http://') &&
        !target.startsWith('https://') &&
        !target.startsWith('mailto:') &&
        !target.startsWith('file://')) {
      target = 'https://$target';
    }

    final uri = Uri.tryParse(target);
    if (uri != null) {
      try {
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
          return;
        }
      } catch (_) {}
      try {
        await launchUrl(uri);
      } catch (_) {}
    }
  }

  Widget _buildEmbeddedImage(
    BuildContext context,
    String base64Data,
    String mimeType,
    ThemeData theme,
  ) {
    return _buildImageContent(context, base64Data, mimeType, theme);
  }

  Widget _buildEmbeddedFile(
    BuildContext context,
    String base64Data,
    String mimeType,
    String fileName,
    ThemeData theme,
  ) {
    Uint8List bytes;
    try {
      bytes = base64Decode(base64Data);
    } catch (e) {
      return Padding(
        padding: const EdgeInsets.all(8.0),
        child: Text(
          'Error decoding file: $e',
          style: const TextStyle(color: Colors.red),
        ),
      );
    }
    final sizeInKb = (bytes.length / 1024).toStringAsFixed(1);

    IconData fileIcon = Icons.insert_drive_file_outlined;
    Color fileColor = theme.colorScheme.primary;
    if (mimeType.contains('spreadsheet') ||
        mimeType.contains('excel') ||
        fileName.endsWith('.xlsx') ||
        fileName.endsWith('.xls')) {
      fileIcon = Icons.table_chart_outlined;
      fileColor = Colors.green;
    } else if (mimeType.contains('pdf') || fileName.endsWith('.pdf')) {
      fileIcon = Icons.picture_as_pdf_outlined;
      fileColor = Colors.red;
    } else if (mimeType.contains('word') ||
        mimeType.contains('document') ||
        fileName.endsWith('.docx')) {
      fileIcon = Icons.description_outlined;
      fileColor = Colors.blue;
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outline.withValues(alpha: 0.15),
        ),
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: fileColor.withValues(alpha: 0.15),
          child: Icon(fileIcon, color: fileColor),
        ),
        title: Text(
          fileName,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        subtitle: Text(
          '$sizeInKb KB · $mimeType',
          style: TextStyle(
            fontSize: 11,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: IconButton(
          icon: const Icon(Icons.download_outlined),
          onPressed: () => _downloadFile(context, bytes, fileName),
          tooltip: 'Download File',
        ),
      ),
    );
  }

  Widget _buildAttachments(
    BuildContext context,
    List<MessageAttachment> attachments,
    ThemeData theme,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: attachments.map((att) {
          final mime = att.mimeType.toLowerCase();
          final name = att.name.toLowerCase();
          final isImage = mime.startsWith('image/') ||
              name.endsWith('.png') ||
              name.endsWith('.jpg') ||
              name.endsWith('.jpeg') ||
              name.endsWith('.webp') ||
              name.endsWith('.gif');

          if (isImage && att.bytes != null && att.bytes!.isNotEmpty) {
            return GestureDetector(
              onTap: () => _showImagePreviewDialog(context, att),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  constraints: const BoxConstraints(
                    maxWidth: 240,
                    maxHeight: 180,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: theme.colorScheme.outline.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      Image.memory(
                        att.bytes!,
                        fit: BoxFit.cover,
                        errorBuilder: (ctx, err, stack) => Container(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.broken_image, size: 20),
                              const SizedBox(width: 6),
                              Text(att.name, style: const TextStyle(fontSize: 12)),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        margin: const EdgeInsets.all(4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${((att.bytes?.length ?? att.size ?? 0) / 1024).toStringAsFixed(0)} KB',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.5,
              ),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: theme.colorScheme.outline.withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.attach_file,
                  size: 16,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    att.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${((att.bytes?.length ?? att.size ?? 0) / 1024).toStringAsFixed(0)} KB',
                  style: TextStyle(
                    fontSize: 10,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildParts(
    BuildContext context,
    List<ChatContentPart> parts,
    ThemeData theme, {
    List<MessageAttachment>? attachments,
  }) {
    final attByteLengths = attachments
            ?.where((a) => a.bytes != null)
            .map((a) => a.bytes!.length)
            .toSet() ??
        <int>{};
    final attNames = attachments
            ?.map((a) => a.name.trim().toLowerCase())
            .where((n) => n.isNotEmpty)
            .toSet() ??
        <String>{};

    final nonTextParts = parts.where((p) {
      if (p is TextPart) return false;
      if (p is ImagePart) {
        final imgBytes = p.resolvedBytes;
        if (imgBytes != null && attByteLengths.contains(imgBytes.length)) {
          return false;
        }
      }
      if (p is DocumentPart &&
          attNames.contains(p.fileName.trim().toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
    if (nonTextParts.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: nonTextParts.map((part) {
          if (part is ImagePart) {
            return _buildImagePartPreview(context, part, theme);
          } else if (part is DocumentPart) {
            return _buildDocumentPartChip(context, part, theme);
          } else if (part is AudioPart) {
            return _buildAudioPartChip(context, part, theme);
          }
          return const SizedBox.shrink();
        }).toList(),
      ),
    );
  }

  Widget _buildImagePartPreview(
    BuildContext context,
    ImagePart part,
    ThemeData theme,
  ) {
    final imgBytes = part.resolvedBytes;
    final hasBytes = imgBytes != null && imgBytes.isNotEmpty;
    final hasUrl = part.url != null && part.url!.isNotEmpty;
    if (!hasBytes && !hasUrl) return const SizedBox.shrink();

    return GestureDetector(
      onTap: () => _showImagePartPreviewDialog(context, part),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 240, maxHeight: 180),
          decoration: BoxDecoration(
            color: Colors.black26,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: theme.colorScheme.outline.withValues(alpha: 0.2),
            ),
          ),
          child: hasBytes
              ? Image.memory(
                  imgBytes,
                  fit: BoxFit.cover,
                  errorBuilder: (ctx, err, stack) => const Icon(Icons.broken_image, size: 24),
                )
              : Image.network(
                  part.url!,
                  fit: BoxFit.cover,
                  errorBuilder: (ctx, err, stack) => const Icon(Icons.broken_image, size: 24),
                ),
        ),
      ),
    );
  }

  Widget _buildDocumentPartChip(
    BuildContext context,
    DocumentPart part,
    ThemeData theme,
  ) {
    final rawBytes = part.bytes;
    final textContent = part.textContent;
    final String sizeLabel;
    if (rawBytes != null && rawBytes.isNotEmpty) {
      sizeLabel = '${(rawBytes.length / 1024).toStringAsFixed(0)} KB';
    } else if (textContent != null && textContent.isNotEmpty) {
      final utf8Len = utf8.encode(textContent).length;
      if (utf8Len >= 1024) {
        sizeLabel = '~${(utf8Len / 1024).toStringAsFixed(0)} KB';
      } else {
        sizeLabel = '${textContent.length} chars';
      }
    } else {
      sizeLabel = '0 KB';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.description_outlined, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              part.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            sizeLabel,
            style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildAudioPartChip(
    BuildContext context,
    AudioPart part,
    ThemeData theme,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outline.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.graphic_eq_outlined, size: 16, color: theme.colorScheme.secondary),
          const SizedBox(width: 6),
          Text(
            'Audio (${((part.bytes?.length ?? 0) / 1024).toStringAsFixed(0)} KB)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  void _showImagePartPreviewDialog(BuildContext context, ImagePart part) {
    final imgBytes = part.resolvedBytes;
    final hasBytes = imgBytes != null && imgBytes.isNotEmpty;
    final hasUrl = part.url != null && part.url!.isNotEmpty;
    if (!hasBytes && !hasUrl) return;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            InteractiveViewer(
              clipBehavior: Clip.none,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: hasBytes
                    ? Image.memory(imgBytes, fit: BoxFit.contain)
                    : Image.network(part.url!, fit: BoxFit.contain),
              ),
            ),
            IconButton(
              icon: const CircleAvatar(
                backgroundColor: Colors.black54,
                radius: 16,
                child: Icon(Icons.close, color: Colors.white, size: 18),
              ),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    );
  }

  void _showImagePreviewDialog(BuildContext context, MessageAttachment att) {
    if (att.bytes == null) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            InteractiveViewer(
              clipBehavior: Clip.none,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  att.bytes!,
                  fit: BoxFit.contain,
                ),
              ),
            ),
            IconButton(
              icon: const CircleAvatar(
                backgroundColor: Colors.black54,
                radius: 16,
                child: Icon(Icons.close, color: Colors.white, size: 18),
              ),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

class _IntermediateStepCard extends StatefulWidget {
  final ChatMessage message;
  final VoidCallback onFullScreen;

  const _IntermediateStepCard({
    required this.message,
    required this.onFullScreen,
  });

  @override
  State<_IntermediateStepCard> createState() => _IntermediateStepCardState();
}

class _IntermediateStepCardState extends State<_IntermediateStepCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final text = widget.message.content.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 12.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: 40),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.03)
                    : Colors.black.withValues(alpha: 0.025),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: isDark ? 0.35 : 0.6,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.notes_rounded,
                        size: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Step note',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: Icon(
                          _expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        tooltip: _expanded ? 'Collapse' : 'Expand',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 24,
                          minHeight: 24,
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            setState(() => _expanded = !_expanded),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.zoom_in,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                        tooltip: 'View full screen',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 24,
                          minHeight: 24,
                        ),
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.onFullScreen,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  _expanded
                      ? SelectableText(
                          text,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        )
                      : Text(
                          text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: theme.colorScheme.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}