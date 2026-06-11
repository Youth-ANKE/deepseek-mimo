/// 聊天消息数据模型（增强版）
import 'package:uuid/uuid.dart';

enum MessageRole { user, assistant, system }

class ChatMessage {
  final String id;
  final MessageRole role;
  final String text;
  final DateTime timestamp;

  ChatMessage({
    String? id,
    required this.role,
    required this.text,
    DateTime? timestamp,
  })  : id = id ?? const Uuid().v4(),
        timestamp = timestamp ?? DateTime.now();

  bool get isUser => role == MessageRole.user;

  /// 从 JSON 反序列化（用于持久化）
  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] as String,
      role: MessageRole.values.firstWhere((r) => r.name == json['role']),
      text: json['text'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
    );
  }

  /// 序列化为 JSON
  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role.name,
        'text': text,
        'timestamp': timestamp.toIso8601String(),
      };

  /// 转为后端 API 所需格式
  Map<String, String> toApiFormat() => {
        'role': role == MessageRole.assistant ? 'assistant' : 'user',
        'content': text,
      };

  /// 复制并覆盖指定字段
  ChatMessage copyWith({String? text}) {
    return ChatMessage(
      id: id,
      role: role,
      text: text ?? this.text,
      timestamp: timestamp,
    );
  }
}