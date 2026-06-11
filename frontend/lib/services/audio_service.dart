import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';

/// 播放状态
enum PlaybackState { idle, playing, paused }

/// 音频队列播放服务（修复监听器泄漏 + 支持暂停/恢复）
class AudioPlaybackService {
  final AudioPlayer _player = AudioPlayer();
  final List<Uint8List> _queue = [];
  static const int _maxQueueSize = 30; // 队列上限防止内存溢出

  PlaybackState _state = PlaybackState.idle;
  StreamSubscription<void>? _completeSub;

  /// 当前播放状态
  PlaybackState get state => _state;

  /// 队列中待播放数量
  int get queueLength => _queue.length;

  /// 状态变化回调
  final ValueNotifier<PlaybackState> stateNotifier =
      ValueNotifier(PlaybackState.idle);

  void _setState(PlaybackState newState) {
    _state = newState;
    stateNotifier.value = newState;
  }

  /// 将 Base64 音频加入播放队列
  void enqueue(String audioBase64) {
    if (audioBase64.isEmpty) return;
    if (_queue.length >= _maxQueueSize) {
      // 丢弃最旧的未播放片段避免内存溢出
      _queue.removeAt(0);
    }
    final bytes = base64Decode(audioBase64);
    _queue.add(bytes);
    _tryPlayNext();
  }

  void _tryPlayNext() {
    if (_state == PlaybackState.paused) return;
    if (_state == PlaybackState.playing) return;
    if (_queue.isEmpty) {
      _setState(PlaybackState.idle);
      return;
    }

    _setState(PlaybackState.playing);

    // 先取消上次的订阅（防止泄漏）
    _completeSub?.cancel();

    final bytes = _queue.removeAt(0);
    _player.play(BytesSource(bytes)).then((_) {
      // 监听播放完成（只订阅一次）
      _completeSub = _player.onPlayerComplete.listen((_) {
        _setState(PlaybackState.idle);
        _tryPlayNext();
      });
    }).catchError((_) {
      _setState(PlaybackState.idle);
      _tryPlayNext(); // 跳过失败片段，继续播下一个
    });
  }

  /// 暂停播放
  void pause() {
    if (_state == PlaybackState.playing) {
      _player.pause();
      _setState(PlaybackState.paused);
    }
  }

  /// 恢复播放
  void resume() {
    if (_state == PlaybackState.paused) {
      _player.resume();
      _setState(PlaybackState.playing);
      // 监听完成事件
      _completeSub?.cancel();
      _completeSub = _player.onPlayerComplete.listen((_) {
        _setState(PlaybackState.idle);
        _tryPlayNext();
      });
    }
  }

  /// 设置播放速率 (0.5 ~ 2.0)
  Future<void> setSpeed(double speed) async {
    await _player.setPlaybackRate(speed.clamp(0.5, 2.0));
  }

  /// 停止并清空队列
  void stop() {
    _queue.clear();
    _player.stop();
    _setState(PlaybackState.idle);
  }

  void dispose() {
    _completeSub?.cancel();
    stop();
    _player.dispose();
    stateNotifier.dispose();
  }
}