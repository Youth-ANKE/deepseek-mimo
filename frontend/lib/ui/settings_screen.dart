import 'package:flutter/material.dart';
import '../services/app_settings.dart';

/// MiMo TTS 设置页面 v3.0
/// 完整控制：模型、音色、情绪、方言、风格、音频标签
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _customStyleCtrl;
  final _settings = AppSettings.instance;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(text: _settings.baseUrl);
    _customStyleCtrl = TextEditingController(text: _settings.customStyle);
    _settings.addListener(_onChanged);
  }

  @override
  void dispose() {
    _settings.removeListener(_onChanged);
    _urlCtrl.dispose();
    _customStyleCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _saveUrl() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) return;
    await _settings.setBaseUrl(url);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('后端地址已保存'), duration: Duration(seconds: 1)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── 后端地址 ──
          const _SectionTitle('后端服务'),
          const SizedBox(height: 8),
          TextField(
            controller: _urlCtrl,
            decoration: const InputDecoration(
              labelText: 'API 服务地址',
              hintText: 'http://192.168.1.100:8000',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _saveUrl(),
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.save, size: 16),
              label: const Text('保存'),
              onPressed: _saveUrl,
            ),
          ),

          const Divider(height: 32),

          // ═══════════════════════════════════════════
          //  MiMo TTS 模型选择
          // ═══════════════════════════════════════════
          const _SectionTitle('MiMo TTS 模型'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: AppSettings.ttsModels.entries.map((e) {
              final isSelected = (_settings.ttsModel.isEmpty && e.key == 'mimo-v2.5-tts')
                  ? _settings.ttsModel.isEmpty  // 默认
                  : _settings.ttsModel == e.key;
              return ChoiceChip(
                label: Text(e.value, style: const TextStyle(fontSize: 12)),
                selected: isSelected,
                onSelected: (_) => _settings.setTtsModel(e.key),
              );
            }).toList(),
          ),
          const SizedBox(height: 4),
          Text(
            '当前: ${AppSettings.ttsModels[_settings.ttsModel.isEmpty ? "mimo-v2.5-tts" : _settings.ttsModel] ?? "预置音色合成"}',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),

          const Divider(height: 28),

          // ═══════════════════════════════════════════
          //  音色选择
          // ═══════════════════════════════════════════
          const _SectionTitle('MiMo 预置音色'),
          const SizedBox(height: 8),
          SizedBox(
            height: 80,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: AppSettings.voices.entries.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final entry = AppSettings.voices.entries.elementAt(i);
                final isSelected = _settings.voice == entry.key;
                final info = entry.value;
                return GestureDetector(
                  onTap: () => _settings.setVoice(entry.key),
                  child: Container(
                    width: 90,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      border: isSelected
                          ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          info['gender'] == '男' ? Icons.person : Icons.person_outline,
                          size: 22,
                          color: isSelected
                              ? Theme.of(context).colorScheme.primary
                              : Colors.grey,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          info['name'] ?? entry.key,
                          style: TextStyle(
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          '${info['lang']}·${info['gender']}',
                          style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          const Divider(height: 28),

          // ═══════════════════════════════════════════
          //  情绪/风格
          // ═══════════════════════════════════════════
          const _SectionTitle('情绪 / 风格'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: AppSettings.emotions.map((emo) {
              final isSelected = _settings.emotion == emo;
              return ChoiceChip(
                label: Text(emo, style: const TextStyle(fontSize: 13)),
                selected: isSelected,
                onSelected: (_) => _settings.setEmotion(emo),
              );
            }).toList(),
          ),

          const Divider(height: 28),

          // ═══════════════════════════════════════════
          //  方言
          // ═══════════════════════════════════════════
          const _SectionTitle('方言'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: AppSettings.dialects.map((d) {
              final isSelected = _settings.dialect == d;
              return ChoiceChip(
                label: Text(d, style: const TextStyle(fontSize: 13)),
                selected: isSelected,
                onSelected: (_) => _settings.setDialect(d),
              );
            }).toList(),
          ),

          const Divider(height: 28),

          // ═══════════════════════════════════════════
          //  语速
          // ═══════════════════════════════════════════
          const _SectionTitle('语速'),
          Row(
            children: [
              const Text('慢'),
              Expanded(
                child: Slider(
                  value: _settings.playSpeed,
                  min: 0.5, max: 2.0, divisions: 6,
                  label: '${_settings.playSpeed.toStringAsFixed(1)}x',
                  onChanged: (v) => _settings.setPlaySpeed(v),
                ),
              ),
              const Text('快'),
              SizedBox(
                width: 36,
                child: Text('${_settings.playSpeed.toStringAsFixed(1)}x',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),

          const Divider(height: 28),

          // ═══════════════════════════════════════════
          //  音频标签模式
          // ═══════════════════════════════════════════
          SwitchListTile(
            title: const Text('音频标签模式'),
            subtitle: const Text('启用后在合成文本中嵌入 (风格) [音效] 标签'),
            value: _settings.useAudioTags,
            onChanged: (v) => _settings.setUseAudioTags(v),
          ),

          const Divider(height: 20),

          // ═══════════════════════════════════════════
          //  自定义风格 / 导演模式
          // ═══════════════════════════════════════════
          const _SectionTitle('自定义风格 / 导演模式'),
          const SizedBox(height: 8),
          TextField(
            controller: _customStyleCtrl,
            maxLines: 5,
            decoration: const InputDecoration(
              hintText: '例: 用温柔但略带疲惫的声音，缓慢朗读...\n\n导演模式格式:\n角色：深夜电台DJ\n场景：午夜时分，对着空荡荡的城市\n指导：声音醇厚磁性，语速极慢，每句后留长停顿',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => _settings.setCustomStyle(v),
          ),

          const Divider(height: 28),

          // ═══════════════════════════════════════════
          //  外观
          // ═══════════════════════════════════════════
          const _SectionTitle('外观'),
          SwitchListTile(
            title: const Text('暗色模式'),
            subtitle: const Text('切换深色/浅色主题'),
            value: _settings.darkMode,
            onChanged: (v) => _settings.setDarkMode(v),
          ),

          const Divider(height: 28),

          // ═══════════════════════════════════════════
          //  关于
          // ═══════════════════════════════════════════
          const _SectionTitle('关于'),
          const ListTile(
            title: Text('DeepSeek Clone'),
            subtitle: Text('版本 3.0.0\nFlutter + FastAPI + 小米 MiMo-V2.5-TTS'),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
    );
  }
}