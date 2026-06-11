import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'services/app_settings.dart';
import 'services/sse_service.dart';
import 'services/audio_service.dart';
import 'models/chat_message.dart';
import 'ui/chat_screen.dart';
import 'ui/settings_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 启动时加载已保存的设置
  await AppSettings.instance.load();
  runApp(const DeepSeekCloneApp());
}

class DeepSeekCloneApp extends StatelessWidget {
  const DeepSeekCloneApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (context, _) {
        final dark = AppSettings.instance.darkMode;
        return MaterialApp(
          title: 'DeepSeek Clone',
          debugShowCheckedModeBanner: false,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF4F6BF7),
              brightness: Brightness.light,
            ),
            useMaterial3: true,
            scaffoldBackgroundColor: Colors.white,
          ),
          darkTheme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF6B7FFF),
              brightness: Brightness.dark,
            ),
            useMaterial3: true,
          ),
          home: const HomeScreen(),
        );
      },
    );
  }
}

/// 主页面：模式切换 + 输入区 + 最近对话入口
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _isQuickMode = true;
  final _inputCtrl = TextEditingController();
  final _focusNode = FocusNode();
  final _uuid = const Uuid();

  void _startChat() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;

    final sessionId = _uuid.v4();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          initialPrompt: text,
          mode: _isQuickMode ? 'quick' : 'expert',
          sessionId: sessionId,
        ),
      ),
    );
    _inputCtrl.clear();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        elevation: 0,
        scrolledUnderElevation: 1,
        leading: IconButton(
          icon: Icon(Icons.menu, color: cs.onSurface),
          onPressed: () {},
        ),
        title: Text(
          'DeepSeek',
          style: TextStyle(
            color: cs.onSurface,
            fontWeight: FontWeight.bold,
            fontSize: 22,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(Icons.settings, color: cs.onSurface),
            tooltip: '设置',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
          ),
          IconButton(
            icon: Icon(Icons.add_circle_outline, color: cs.onSurface),
            onPressed: () {},
          ),
        ],
      ),
      body: Column(
        children: [
          // ── 中间区域：Logo + 模式切换 ──
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('\u{1F433}', style: const TextStyle(fontSize: 48)),
                  const SizedBox(height: 16),
                  Text(
                    _isQuickMode ? '使用快速模式开始对话' : '使用专家模式深度分析',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 24),
                  // 模式切换
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                        color: cs.outline.withOpacity(0.3),
                      ),
                    ),
                    child: ToggleButtons(
                      isSelected: [_isQuickMode, !_isQuickMode],
                      borderRadius: BorderRadius.circular(30),
                      selectedColor: cs.onPrimary,
                      fillColor: cs.primary,
                      color: cs.onSurface.withOpacity(0.6),
                      constraints: const BoxConstraints(
                        minWidth: 120,
                        minHeight: 44,
                      ),
                      children: [
                        _toggleChild(Icons.flash_on, '快速模式'),
                        _toggleChild(Icons.diamond, '专家模式'),
                      ],
                      onPressed: (i) => setState(() => _isQuickMode = i == 0),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _isQuickMode ? '适合日常对话，即时响应' : '深度分析，专业解答',
                    style: TextStyle(
                      color: cs.onSurface.withOpacity(0.5),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── 底部输入区 ──
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            decoration: BoxDecoration(
              color: Theme.of(context).scaffoldBackgroundColor,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Column(
              children: [
                TextField(
                  controller: _inputCtrl,
                  focusNode: _focusNode,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 4000,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _startChat(),
                  decoration: InputDecoration(
                    hintText: '发消息或按住说话',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    filled: true,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _actionChip(Icons.lightbulb_outline, '深度思考'),
                    _actionChip(Icons.search, '智能搜索'),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () {},
                    ),
                    IconButton(
                      icon: Icon(Icons.mic, color: cs.primary),
                      onPressed: () {},
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: IconButton(
                        icon: Icon(Icons.arrow_upward,
                            color: cs.onPrimary, size: 20),
                        onPressed: _startChat,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toggleChild(IconData icon, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 15)),
        ],
      ),
    );
  }

  Widget _actionChip(IconData icon, String label) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {},
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            border: Border.all(color: cs.outline.withOpacity(0.3)),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: cs.onSurface),
              const SizedBox(width: 4),
              Text(label,
                  style: TextStyle(fontSize: 13, color: cs.onSurface)),
            ],
          ),
        ),
      ),
    );
  }
}