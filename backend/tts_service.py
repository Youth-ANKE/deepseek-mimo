"""
小米 MiMo-V2.5-TTS 语音合成服务 v3.0
对接 https://api.xiaomimimo.com/v1 (OpenAI 兼容 API)

支持三种模型：
- mimo-v2.5-tts:           预置精品音色（9种）+ 唱歌模式 + 风格控制
- mimo-v2.5-tts-voicedesign: 文本描述设计音色
- mimo-v2.5-tts-voiceclone:  音频样本复刻音色

风格控制：
- 自然语言控制: user message 中描述语气/情绪/语速
- 音频标签控制: assistant text 中插入 (情绪) [音频标签]
- 导演模式: 角色+场景+指导 三维刻画
"""
import base64
import time
import logging
import re
from collections import OrderedDict

from config import config

logger = logging.getLogger(__name__)

# ── LRU 缓存 ─────────────────────────────────────────
_AUDIO_CACHE: OrderedDict[str, str] = OrderedDict()
_CACHE_MAX_SIZE = 128


def _cache_key(voice: str, emotion: str, text: str) -> str:
    return f"{config.MIMO_TTS_MODEL}:{voice}:{emotion}:{text}"


def _cache_get(voice: str, emotion: str, text: str) -> str | None:
    key = _cache_key(voice, emotion, text)
    if key in _AUDIO_CACHE:
        _AUDIO_CACHE.move_to_end(key)
        return _AUDIO_CACHE[key]
    return None


def _cache_set(voice: str, emotion: str, text: str, audio_b64: str) -> None:
    key = _cache_key(voice, emotion, text)
    _AUDIO_CACHE[key] = audio_b64
    _AUDIO_CACHE.move_to_end(key)
    while len(_AUDIO_CACHE) > _CACHE_MAX_SIZE:
        _AUDIO_CACHE.popitem(last=False)


# ── 情绪/风格自然语言模板 ────────────────────────────

# 常用情绪快捷映射（中文→英文提示词，也可直接用中文）
EMOTION_MAP = {
    "默认":   "自然、亲切、流畅的语气朗读以下内容",
    "开心":   "Happy and cheerful tone, slightly faster pace, bright and lively voice",
    "悲伤":   "Sad and melancholic tone, slow pace, soft and gentle voice with a hint of sorrow",
    "愤怒":   "Angry and intense tone, slightly faster pace with sharp emphasis on key words",
    "温柔":   "Gentle and warm tone, slow and soothing pace, like a bedtime story",
    "激动":   "Excited and enthusiastic tone, fast pace with rising pitch, bursting with energy",
    "严肃":   "Serious and formal tone, steady pace, authoritative and professional",
    "俏皮":   "Playful and cheeky tone, bouncy rhythm, slightly teasing",
    "慵懒":   "Lazy and relaxed tone, slow pace, slightly drowsy and casual",
    "磁性":   "Deep and magnetic voice, smooth and rich, like a late-night radio host",
    "活泼":   "Lively and energetic tone, bouncy pace, youthful and vibrant",
    "低沉":   "Low and deep voice, slow and deliberate, heavy and somber",
    "悬疑":   "Mysterious and suspenseful tone, slow pace, dramatic pauses, whispering quality",
    "新闻播报": "Professional news anchor tone, clear articulation, steady and neutral pace",
    "故事讲述": "Storytelling tone, warm and engaging, varied pace with dramatic moments",
    "客服":   "Polite and helpful customer service tone, clear and patient",
}

# 方言映射
DIALECT_TAGS = {
    "普通话":  "",
    "东北话":  "(东北话)",
    "四川话":  "(四川话)",
    "河南话":  "(河南话)",
    "粤语":   "(粤语)",
    "台湾腔":  "(台湾腔)",
}


def build_style_instruction(emotion: str, speed: float, dialect: str,
                            custom_style: str | None = None) -> str:
    """
    构建 MiMo API 的 user message 中的风格指令。

    MiMo 支持自然语言控制，在 role=user 的 content 中描述即可。
    """
    parts: list[str] = []

    # 情绪/风格
    if emotion and emotion != "默认":
        mapped = EMOTION_MAP.get(emotion, emotion)
        parts.append(mapped)
    else:
        parts.append(EMOTION_MAP["默认"])

    # 语速
    if speed != 1.0:
        if speed > 1.3:
            parts.append("语速很快")
        elif speed > 1.1:
            parts.append("语速稍快")
        elif speed < 0.8:
            parts.append("语速很慢")
        elif speed < 0.95:
            parts.append("语速稍慢")

    # 方言提示
    if dialect and dialect != "普通话" and dialect in DIALECT_TAGS:
        parts.append(f"用{dialect}朗读")

    # 自定义风格
    if custom_style and custom_style.strip():
        parts.append(custom_style.strip())

    return "，".join(parts)


def apply_dialect_tag(text: str, dialect: str) -> str:
    """在文本前添加 MiMo 风格标签（用于方言/角色等）"""
    tag = DIALECT_TAGS.get(dialect, "")
    if not tag:
        return text
    # 避免重复添加
    if text.strip().startswith("("):
        return text
    return f"{tag}{text}"


# ── 分段策略（保留标点，三级优先级）─────────────

_SENTENCE_BOUNDARY = re.compile(r"([。！？.!?\n])")
_CLAUSE_BOUNDARY = re.compile(r"([，,；;：:])")


def split_text_into_segments(text: str) -> list[str]:
    """三级分段：句子边界 → 从句边界 → 强制字数"""
    if not text or not text.strip():
        return []

    result: list[str] = []
    parts = _SPLIT_KEEP_DELIM(_SENTENCE_BOUNDARY, text)

    for part in parts:
        part = part.strip()
        if not part:
            continue
        if len(part) <= config.MAX_SEGMENT_LENGTH:
            result.append(part)
        else:
            sub_parts = _SPLIT_KEEP_DELIM(_CLAUSE_BOUNDARY, part)
            for sub in sub_parts:
                sub = sub.strip()
                if not sub:
                    continue
                if len(sub) <= config.MAX_SEGMENT_LENGTH:
                    result.append(sub)
                else:
                    for chunk in _force_split_by_length(sub):
                        if chunk.strip():
                            result.append(chunk.strip())
    return result


def _SPLIT_KEEP_DELIM(pattern: re.Pattern, text: str) -> list[str]:
    parts = pattern.split(text)
    merged = []
    i = 0
    while i < len(parts):
        if i + 1 < len(parts) and pattern.fullmatch(parts[i + 1]):
            merged.append(parts[i] + parts[i + 1])
            i += 2
        else:
            if parts[i].strip():
                merged.append(parts[i])
            i += 1
    return merged


def _force_split_by_length(text: str) -> list[str]:
    max_len = config.MAX_SEGMENT_LENGTH
    chunks = []
    start = 0
    while start < len(text):
        end = min(start + max_len, len(text))
        if end < len(text):
            for probe in range(end, start + max_len // 2, -1):
                if text[probe] in (" ", "\u3000"):
                    end = probe + 1
                    break
        chunks.append(text[start:end])
        start = end
    return chunks


# ── MiMo TTS 核心调用 ────────────────────────────────

def _build_messages(text: str, style_instruction: str,
                    use_audio_tags: bool = False) -> list[dict]:
    """
    构建 MiMo API 的 messages 列表。

    MiMo 要求:
    - role=user: 风格控制指令（自然语言），不会出现在合成语音中
    - role=assistant: 需要合成的目标文本

    音频标签模式：在 assistant text 中嵌入 (情绪) [音效标签]
    """
    if use_audio_tags:
        # 音频标签模式：风格放在 assistant text 中的括号标签
        return [
            {"role": "user", "content": "请用指定的风格标签朗读文本。"},
            {"role": "assistant", "content": text},  # text 已包含标签
        ]
    else:
        # 自然语言模式：风格放在 user message
        return [
            {"role": "user", "content": style_instruction},
            {"role": "assistant", "content": text},
        ]


async def synthesize_tts(
    text: str,
    voice: str | None = None,
    emotion: str = "默认",
    speed: float = 1.0,
    dialect: str = "普通话",
    custom_style: str | None = None,
    use_audio_tags: bool = False,
    model: str | None = None,
) -> str:
    """
    调用小米 MiMo-V2.5-TTS API 合成语音。

    Args:
        text: 待合成文本
        voice: 音色 ID (仅 mimo-v2.5-tts 模型有效)
        emotion: 情绪/风格名称
        speed: 语速 (0.5~2.0)
        dialect: 方言选择
        custom_style: 自定义风格指令（自然语言或导演模式脚本）
        use_audio_tags: 是否使用 MiMo 音频标签模式
        model: 覆盖默认模型

    Returns:
        str: Base64 编码的音频数据，失败返回空字符串
    """
    if not text or not text.strip():
        return ""

    effective_voice = voice or config.MIMO_VOICE
    effective_model = model or config.MIMO_TTS_MODEL
    effective_emotion = emotion or "默认"

    # 缓存查重
    cached = _cache_get(effective_voice, effective_emotion, text)
    if cached is not None:
        logger.debug(f"MiMo TTS 缓存命中 ({len(text)}字, voice={effective_voice})")
        return cached

    # 构建风格指令
    style_instruction = build_style_instruction(
        effective_emotion, speed, dialect, custom_style
    )

    # 方言标签（用于音频标签模式时前置）
    if dialect and dialect != "普通话":
        text = apply_dialect_tag(text, dialect)

    messages = _build_messages(text, style_instruction, use_audio_tags)

    # 构建 audio 参数
    audio_params: dict = {"format": config.MIMO_AUDIO_FORMAT}
    if effective_model == "mimo-v2.5-tts":
        audio_params["voice"] = effective_voice
    elif effective_model == "mimo-v2.5-tts-voicedesign":
        # voicedesign 模型：voice 不起作用，可设 optimize_text_preview
        audio_params["optimize_text_preview"] = False

    payload: dict = {
        "model": effective_model,
        "messages": messages,
        "audio": audio_params,
    }

    headers = {
        "api-key": config.MIMO_API_KEY,  # MiMo 使用 api-key 而非 Bearer
        "Content-Type": "application/json",
    }

    last_error = None
    for attempt in range(1, config.MIMO_MAX_RETRIES + 1):
        try:
            # 直接使用 httpx 而非 openai 库，以保持项目依赖简洁
            import httpx

            async with httpx.AsyncClient(
                timeout=httpx.Timeout(config.MIMO_TIMEOUT)
            ) as client:
                resp = await client.post(
                    f"{config.MIMO_BASE_URL}/chat/completions",
                    headers=headers,
                    json=payload,
                )
                resp.raise_for_status()
                data = resp.json()

                # 提取 base64 音频
                choices = data.get("choices", [])
                if not choices:
                    raise ValueError("MiMo 返回空 choices")

                message = choices[0].get("message", {})
                audio_data = message.get("audio", {})
                audio_b64 = audio_data.get("data", None)

                if audio_b64 is None:
                    # 可能 audio 直接在 message 外
                    audio_b64 = message.get("data", "")

                if not audio_b64:
                    logger.warning(f"MiMo 未返回音频数据: {data.keys()}")
                    return ""

                _cache_set(effective_voice, effective_emotion, text, audio_b64)
                logger.debug(
                    f"MiMo TTS 合成成功 ({len(text)}字, "
                    f"model={effective_model}, voice={effective_voice}, "
                    f"emotion={effective_emotion})"
                )
                return audio_b64

        except httpx.HTTPStatusError as e:
            last_error = e
            logger.warning(
                f"MiMo HTTP {e.response.status_code} "
                f"(尝试 {attempt}/{config.MIMO_MAX_RETRIES})"
            )
            if e.response.status_code < 500:
                break
        except httpx.TimeoutException as e:
            last_error = e
            logger.warning(
                f"MiMo 超时 (尝试 {attempt}/{config.MIMO_MAX_RETRIES})"
            )
        except Exception as e:
            last_error = e
            logger.warning(
                f"MiMo 异常 (尝试 {attempt}/{config.MIMO_MAX_RETRIES}): {e}"
            )
            break

        if attempt < config.MIMO_MAX_RETRIES:
            time.sleep(0.5 * attempt)

    logger.error(f"MiMo TTS 最终失败 ({len(text)}字): {last_error}")
    return ""


async def synthesize_tts_with_voice_design(
    text: str,
    voice_design_prompt: str,
    speed: float = 1.0,
) -> str:
    """
    使用 mimo-v2.5-tts-voicedesign 模型，通过文本描述设计音色后合成。

    Args:
        text: 待合成文本
        voice_design_prompt: 音色设计描述
        speed: 语速

    Returns:
        Base64 编码的音频数据
    """
    return await synthesize_tts(
        text=text,
        voice=None,
        custom_style=voice_design_prompt,
        speed=speed,
        model="mimo-v2.5-tts-voicedesign",
    )


def build_director_mode_prompt(
    character: str,
    scene: str,
    direction: str,
) -> str:
    """
    构建 MiMo 导演模式提示词。

    从 角色、场景、指导 三维度构建高表现力语音指令。

    Args:
        character: 角色描述（身份、性格、气质）
        scene: 场景描述（时间、地点、事件）
        direction: 表演指导（语速、气息、重音等）

    Returns:
        完整的导演模式 prompt 字符串
    """
    parts = []
    if character:
        parts.append(f"角色：{character}")
    if scene:
        parts.append(f"场景：{scene}")
    if direction:
        parts.append(f"指导：{direction}")
    return "\n\n".join(parts)


def build_audio_tags(
    text: str,
    global_style: str | None = None,
    tags: list[dict] | None = None,
) -> str:
    """
    构建带 MiMo 音频标签的文本。

    Args:
        text: 原始文本
        global_style: 全局风格名称 (如 "温柔 磁性")
        tags: 细粒度标签列表，如 [{"pos": 5, "tag": "笑"}, ...]
              pos 是基于原始 text 的字符位置

    Returns:
        带标签的文本
    """
    result = text

    # 细粒度标签（在原始 text 位置插入，先处理避免被全局标签影响位置）
    if tags:
        for tag in sorted(tags, key=lambda t: t.get("pos", 0), reverse=True):
            pos = tag.get("pos", 0)
            tag_text = tag.get("tag", "")
            if 0 <= pos <= len(result) and tag_text:
                result = result[:pos] + f"[{tag_text}]" + result[pos:]

    # 全局风格标签（放在最前面）
    if global_style and global_style.strip():
        styles = global_style.strip()
        if not result.startswith("("):
            result = f"({styles}){result}"

    return result