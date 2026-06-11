import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// SSE 流式事件
class StreamEvent {
  final String text;
  final String audioBase64;
  final int charsSent;

  StreamEvent({
    required this.text,
    required this.audioBase64,
    this.charsSent = 0,
  });
}

/// 对话结束事件
class StreamDone {
  final int totalChars;
  final Map<String, dynamic>? usage;

  StreamDone({this.totalChars = 0, this.usage});
}

/// SSE 流式服务（标准事件块解析 + 超时控制）
class SseService {
  static const Duration _connectTimeout = Duration(seconds: 10);
  static const Duration _readTimeout = Duration(seconds: 180);

  http.Client? _client;
  bool _isCancelled = false;

  /// 获取当前后端地址（由外部注入，支持运行时修改）
  String baseUrl;

  SseService({required this.baseUrl});

  /// 发起流式聊天请求（含完整 TTS 参数）
  Stream<Object> startChat(
    String prompt, {
    List<Map<String, String>>? history,
    String mode = 'quick',
    String voice = '冰糖',
    String emotion = '默认',
    double speed = 1.0,
    String dialect = '普通话',
    String ttsModel = '',
    String? customStyle,
    bool useAudioTags = false,
  }) async* {
    _isCancelled = false;
    _client?.close();
    _client = http.Client();

    final uri = Uri.parse('$baseUrl/stream_chat');

    try {
      final body = <String, dynamic>{
        'prompt': prompt,
        'history': history ?? [],
        'mode': mode,
        'voice': voice,
        'emotion': emotion,
        'speed': speed,
        'dialect': dialect,
        'tts_model': ttsModel,
        'use_audio_tags': useAudioTags,
      };
      if (customStyle != null && customStyle.isNotEmpty) {
        body['custom_style'] = customStyle;
      }

      final request = http.Request('POST', uri)
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);

      final streamedResp = await _client!
          .send(request)
          .timeout(_connectTimeout);

      // 按标准 SSE 事件块解析（event: + data: + 空行）
      final lines = streamedResp.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      String currentEvent = '';
      String currentData = '';

      await for (final line in lines) {
        if (_isCancelled) break;

        if (line.startsWith('event: ')) {
          currentEvent = line.substring(7).trim();
        } else if (line.startsWith('data: ')) {
          currentData = line.substring(6).trim();
        } else if (line.isEmpty) {
          // 空行 = 事件结束
          if (currentData.isNotEmpty) {
            if (currentEvent == 'done') {
              try {
                final doneData = jsonDecode(currentData);
                yield StreamDone(
                  totalChars: doneData['total_chars'] ?? 0,
                  usage: doneData['usage'],
                );
              } catch (_) {
                yield StreamDone();
              }
            } else {
              // message 事件
              try {
                final data = jsonDecode(currentData);
                yield StreamEvent(
                  text: data['text'] ?? '',
                  audioBase64: data['audio'] ?? '',
                  charsSent: data['chars_sent'] ?? 0,
                );
              } catch (_) {
                // 丢弃无法解析的帧
              }
            }
          }
          currentEvent = '';
          currentData = '';
        }
        // 忽略注释行 (以 : 开头) 和心跳 ping
      }
    } on TimeoutException {
      throw Exception('连接超时，请检查网络和后端服务');
    } on http.ClientException catch (e) {
      throw Exception('网络错误: ${e.message}');
    } finally {
      _client?.close();
      _client = null;
    }
  }

  void cancel() {
    _isCancelled = true;
    _client?.close();
    _client = null;
  }
}