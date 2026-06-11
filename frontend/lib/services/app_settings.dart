import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 全局可配置设置 v3.0 — TTS 全面对接 MiMo-V2.5
class AppSettings extends ChangeNotifier {
  // ── 持久化键 ──
  static const _kBaseUrl = 'base_url';
  static const _kDarkMode = 'dark_mode';
  static const _kPlaySpeed = 'play_speed';
  static const _kVoice = 'voice';
  static const _kEmotion = 'emotion';
  static const _kDialect = 'dialect';
  static const _kTtsModel = 'tts_model';
  static const _kUseAudioTags = 'use_audio_tags';
  static const _kCustomStyle = 'custom_style';

  // ── 字段 ──
  String _baseUrl = 'http://10.0.2.2:8000';
  bool _darkMode = false;
  double _playSpeed = 1.0;
  String _voice = '冰糖';
  String _emotion = '默认';
  String _dialect = '普通话';
  String _ttsModel = '';
  bool _useAudioTags = false;
  String _customStyle = '';

  // ── Getters ──
  String get baseUrl => _baseUrl;
  bool get darkMode => _darkMode;
  double get playSpeed => _playSpeed;
  String get voice => _voice;
  String get emotion => _emotion;
  String get dialect => _dialect;
  String get ttsModel => _ttsModel;
  bool get useAudioTags => _useAudioTags;
  String get customStyle => _customStyle;

  // ── 预置数据 ──
  static const voices = {
    '冰糖':   {'name': '冰糖',  'lang': '中文', 'gender': '女'},
    '茉莉':   {'name': '茉莉',  'lang': '中文', 'gender': '女'},
    '苏打':   {'name': '苏打',  'lang': '中文', 'gender': '男'},
    '白桦':   {'name': '白桦',  'lang': '中文', 'gender': '男'},
    'Mia':   {'name': 'Mia',   'lang': '英文', 'gender': '女'},
    'Chloe': {'name': 'Chloe', 'lang': '英文', 'gender': '女'},
    'Milo':  {'name': 'Milo',  'lang': '英文', 'gender': '男'},
    'Dean':  {'name': 'Dean',  'lang': '英文', 'gender': '男'},
  };

  static const emotions = [
    '默认', '开心', '悲伤', '愤怒', '温柔', '激动', '严肃',
    '俏皮', '慵懒', '磁性', '活泼', '低沉', '悬疑',
    '新闻播报', '故事讲述', '客服',
  ];

  static const dialects = [
    '普通话', '东北话', '四川话', '河南话', '粤语', '台湾腔',
  ];

  static const ttsModels = {
    'mimo-v2.5-tts':             '预置音色合成',
    'mimo-v2.5-tts-voicedesign': '文本设计音色',
    'mimo-v2.5-tts-voiceclone':  '音频复刻音色',
  };

  AppSettings._();

  static final AppSettings _instance = AppSettings._();
  static AppSettings get instance => _instance;

  /// 从持久化存储加载
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _baseUrl = prefs.getString(_kBaseUrl) ?? _baseUrl;
    _darkMode = prefs.getBool(_kDarkMode) ?? false;
    _playSpeed = prefs.getDouble(_kPlaySpeed) ?? 1.0;
    _voice = prefs.getString(_kVoice) ?? '冰糖';
    _emotion = prefs.getString(_kEmotion) ?? '默认';
    _dialect = prefs.getString(_kDialect) ?? '普通话';
    _ttsModel = prefs.getString(_kTtsModel) ?? '';
    _useAudioTags = prefs.getBool(_kUseAudioTags) ?? false;
    _customStyle = prefs.getString(_kCustomStyle) ?? '';
    notifyListeners();
  }

  // ── Setters ──

  Future<void> setBaseUrl(String url) async {
    _baseUrl = url.trim().replaceAll(RegExp(r'/$'), '');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBaseUrl, _baseUrl);
    notifyListeners();
  }

  Future<void> setDarkMode(bool v) async {
    _darkMode = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kDarkMode, v);
    notifyListeners();
  }

  Future<void> setPlaySpeed(double v) async {
    _playSpeed = v.clamp(0.5, 2.0);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kPlaySpeed, _playSpeed);
    notifyListeners();
  }

  Future<void> setVoice(String v) async {
    _voice = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kVoice, v);
    notifyListeners();
  }

  Future<void> setEmotion(String v) async {
    _emotion = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kEmotion, v);
    notifyListeners();
  }

  Future<void> setDialect(String v) async {
    _dialect = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDialect, v);
    notifyListeners();
  }

  Future<void> setTtsModel(String v) async {
    _ttsModel = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTtsModel, v);
    notifyListeners();
  }

  Future<void> setUseAudioTags(bool v) async {
    _useAudioTags = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kUseAudioTags, v);
    notifyListeners();
  }

  Future<void> setCustomStyle(String v) async {
    _customStyle = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCustomStyle, v);
    notifyListeners();
  }
}