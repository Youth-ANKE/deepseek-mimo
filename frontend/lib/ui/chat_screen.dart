import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../models/chat_message.dart';
import '../services/sse_service.dart';
import '../services/audio_service.dart';
import '../services/app_settings.dart';

class ChatScreen extends StatefulWidget {
  final String initialPrompt;
  final String mode; // 'quick' | 'expert'
  final String sessionId;

  const ChatScreen({
    super.key,
    required this.initialPrompt,
    required this.mode,
    required this.sessionId,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _messages = <ChatMessage>[];
  final _scrollCtrl = ScrollController();
  final _inputCtrl = TextEditingController();
  final _uuid = const Uuid();

  late final SseService _sseService;
  late final AudioPlaybackService _audioService;
  StreamSubscription? _streamSub;
  bool _isLoading = false;
  Timer? _throttleTimer;
  bool _showCursor = false;

  // 用于节流 setState
  String _pendingText = '';

  @override
  void initState() {
    super.initState();
    final settings = AppSettings.instance;
    _sseService = SseService(baseUrl: settings.baseUrl);
    _audioService = AudioPlaybackService();
    _audioService.setSpeed(settings.playSpeed);

    // 启动首轮对话
    _sendMessage(widget.initialPrompt);
  }

  @override
  void dispose() {
    _throttleTimer?.cancel();
    _streamSub?.cancel();
    _sseService.cancel();
    _audioService.dispose();
    _scrollCtrl.dispose();
    _inputCtrl.dispose();
    super.dispose();
  }

  /// 发送新消息（支持多轮对话）
  Future<void> _sendMessage(String text) async {
    if (text.trim().isEmpty || _isLoading) return;
    _inputCtrl.clear();

    setState(() {
      _messages.add(ChatMessage(role: MessageRole.user, text: text));
      _isLoading = true;
      _pendingText = '';
      _showCursor = true;
    });

    // 创建助手消息占位
    final assistantId = _uuid.v4();
    final assistantMsg = ChatMessage(
      id: assistantId,
      role: MessageRole.assistant,
      text: '',
    );
    setState(() => _messages.add(assistantMsg));

    // 构建历史消息（不包含当前占位）
    final history = _buildHistory();

    try {
      final settings = AppSettings.instance;
      final stream = _sseService.startChat(
        text,
        history: history,
        mode: widget.mode,
        voice: settings.voice,
        emotion: settings.emotion,
        speed: settings.playSpeed,
        dialect: settings.dialect,
        ttsModel: settings.ttsModel,
        customStyle: settings.customStyle.isNotEmpty ? settings.customStyle : null,
        useAudioTags: settings.useAudioTags,
      );

      _streamSub = stream.listen(
        (event) {
          if (!mounted) return;
          if (event is StreamEvent) {
            _onStreamEvent(event, assistantId);
          } else if (event is StreamDone) {
            _onStreamDone(event, assistantId);
          }
        },
        onError: _onStreamError,
        onDone: () {
          if (mounted) {
            setState(() {
              _isLoading = false;
              _showCursor = false;
            });
            _scrollToBottom();
          }
        },
      );
    } catch (e) {
      _onStreamError(e);
    }
  }

  void _onStreamEvent(StreamEvent event, String assistantId) {
    // 节流：最多每 50ms 更新一次 UI
    _pendingText += event.text;

    // 音频入队
    if (event.audioBase64.isNotEmpty) {
      _audioService.enqueue(event.audioBase64);
    }

    _throttleTimer?.cancel();
    _throttleTimer = Timer(const Duration(milliseconds: 50), () {
      if (!mounted) return;
      final idx = _messages.indexWhere((m) => m.id == assistantId);
      if (idx != -1) {
        final currentText = _messages[idx].text + _pendingText;
        _pendingText = '';
        setState(() {
          _messages[idx] = _messages[idx].copyWith(text: currentText);
        });
        _scrollToBottom();
      }
    });
  }

  void _onStreamDone(StreamDone done, String assistantId) {
    _throttleTimer?.cancel();
    // 应用剩余的 pending text
    if (_pendingText.isNotEmpty && mounted) {
      final idx = _messages.indexWhere((m) => m.id == assistantId);
      if (idx != -1) {
        setState(() {
          _messages[idx] = _messages[idx].copyWith(
            text: _messages[idx].text + _pendingText,
          );
        });
      }
      _pendingText = '';
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
        _showCursor = false;
      });
      _scrollToBottom();

      // Token 用量提示
      if (done.usage != null) {
        final total = done.usage!['total_tokens'] ?? 0;
        if (total > 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('本次消耗 $total tokens'),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
    }
  }

  void _onStreamError(Object error) {
    if (!mounted) return;
    _throttleTimer?.cancel();
    _pendingText = '';

    // 移除空白的 assistant 消息
    setState(() {
      _isLoading = false;
      _showCursor = false;
      _messages.removeWhere(
        (m) => m.role == MessageRole.assistant && m.text.isEmpty,
      );
    });

    final msg = error is Exception ? error.toString() : '请求失败，请稍后重试';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        action: SnackBarAction(label: '重试', onPressed: _retryLast),
      ),
    );
  }

  /// 重试最后一条用户消息
  void _retryLast() {
    _streamSub?.cancel();
    _audioService.stop();

    // 找到最后一个用户消息
    final lastUser = _messages.lastWhere(
      (m) => m.role == MessageRole.user,
      orElse: () => _messages.first,
    );

    // 移除失败的 assistant 消息
    _messages.removeWhere(
      (m) => m.role == MessageRole.assistant && m.text.isEmpty,
    );

    _sendMessage(lastUser.text);
  }

  List<Map<String, String>> _buildHistory() {
    // 收集所有已完成的对话轮次（跳过空文本的占位消息）
    return _messages
        .where((m) => m.text.isNotEmpty)
        .map((m) => m.toApiFormat())
        .toList();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        elevation: 0,
        scrolledUnderElevation: 1,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.mode == 'expert' ? '专家模式' : '快速模式',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (_isLoading) ...[
              const SizedBox(width: 8),
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
          ],
        ),
        centerTitle: true,
        actions: [
          // TTS 播放状态 & 控制
          ValueListenableBuilder<PlaybackState>(
            valueListenable: _audioService.stateNotifier,
            builder: (_, state, __) {
              if (state == PlaybackState.playing) {
                return IconButton(
                  icon: const Icon(Icons.pause_circle_outline),
                  tooltip: '暂停语音',
                  onPressed: () => _audioService.pause(),
                );
              } else if (state == PlaybackState.paused) {
                return IconButton(
                  icon: const Icon(Icons.play_circle_outline),
                  tooltip: '继续语音',
                  onPressed: () => _audioService.resume(),
                );
              }
              return IconButton(
                icon: const Icon(Icons.volume_up),
                tooltip: '语音控制',
                onPressed: _showSpeedDialog,
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // ── 消息列表 ──
          Expanded(
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              itemCount: _messages.length,
              itemBuilder: (_, i) => _buildBubble(_messages[i], i),
            ),
          ),

          // ── 底部输入栏（多轮对话）──
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            decoration: BoxDecoration(
              color: Theme.of(context).scaffoldBackgroundColor,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 4000,
                    textInputAction: TextInputAction.send,
                    enabled: !_isLoading,
                    onSubmitted: (_) => _sendMessage(_inputCtrl.text),
                    decoration: InputDecoration(
                      hintText: '继续对话...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      filled: true,
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: IconButton(
                    icon: Icon(
                      Icons.arrow_upward,
                      color: Theme.of(context).colorScheme.onPrimary,
                      size: 20,
                    ),
                    onPressed: _isLoading
                        ? null
                        : () => _sendMessage(_inputCtrl.text),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBubble(ChatMessage msg, int index) {
    final isUser = msg.isUser;
    final cs = Theme.of(context).colorScheme;
    final isLastAssistant = !isUser &&
        index == _messages.length - 1 &&
        _showCursor;

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isUser ? cs.primary : cs.surfaceContainerHighest,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isUser ? 18 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 18),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Text(
                msg.text.isEmpty ? '...' : msg.text,
                style: TextStyle(
                  color: isUser ? cs.onPrimary : cs.onSurface,
                  fontSize: 15,
                  height: 1.5,
                ),
              ),
            ),
            if (isLastAssistant) ...[
              const SizedBox(width: 2),
              _TypingCursor(key: ValueKey(msg.id)),
            ],
          ],
        ),
      ),
    );
  }

  void _showSpeedDialog() {
    final settings = AppSettings.instance;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('语音控制'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.speed),
              title: const Text('播放速度'),
              subtitle: Slider(
                value: settings.playSpeed,
                min: 0.5,
                max: 2.0,
                divisions: 6,
                label: '${settings.playSpeed.toStringAsFixed(1)}x',
                onChanged: (v) {
                  settings.setPlaySpeed(v);
                  _audioService.setSpeed(v);
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.stop),
              title: const Text('停止语音'),
              onTap: () {
                _audioService.stop();
                Navigator.pop(context);
              },
            ),
            ListTile(
              leading: Icon(
                _audioService.state == PlaybackState.paused
                    ? Icons.play_arrow
                    : Icons.pause,
              ),
              title: Text(
                _audioService.state == PlaybackState.paused ? '恢复播放' : '暂停播放',
              ),
              onTap: () {
                if (_audioService.state == PlaybackState.paused) {
                  _audioService.resume();
                } else {
                  _audioService.pause();
                }
                Navigator.pop(context);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 闪烁的打字光标
class _TypingCursor extends StatefulWidget {
  const _TypingCursor({super.key});

  @override
  State<_TypingCursor> createState() => _TypingCursorState();
}

class _TypingCursorState extends State<_TypingCursor>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _ctrl,
      child: Container(
        width: 2,
        height: 16,
        color: Colors.grey.shade400,
      ),
    );
  }
}