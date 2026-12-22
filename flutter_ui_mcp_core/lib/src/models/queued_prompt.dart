import 'package:dart_mcp_core/dart_mcp_core.dart';

/// Represents a follow-up user prompt waiting in the composer queue while an
/// agent turn is running.
class QueuedPrompt {
  final String id;
  final String text;
  final List<MessageAttachment> attachments;
  final List<ChatContentPart> parts;
  final DateTime createdAt;

  const QueuedPrompt({
    required this.id,
    required this.text,
    this.attachments = const [],
    this.parts = const [],
    required this.createdAt,
  });

  QueuedPrompt copyWith({
    String? id,
    String? text,
    List<MessageAttachment>? attachments,
    List<ChatContentPart>? parts,
    DateTime? createdAt,
  }) {
    return QueuedPrompt(
      id: id ?? this.id,
      text: text ?? this.text,
      attachments: attachments ?? this.attachments,
      parts: parts ?? this.parts,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
