"""
全局配置管理 v3.0
对接小米 MiMo-V2.5-TTS API
"""
import os
import sys
from pathlib import Path
from dataclasses import dataclass, field
from dotenv import load_dotenv

_ENV_FILE = Path(__file__).resolve().parent / ".env"
if _ENV_FILE.exists():
    load_dotenv(_ENV_FILE)
else:
    load_dotenv()


def _env_int(key: str, default: int) -> int:
    val = os.getenv(key, str(default))
    try:
        return int(val)
    except (ValueError, TypeError):
        print(f"[WARN] {key}={val} 不是有效整数，使用默认值 {default}", file=sys.stderr)
        return default


def _env_float(key: str, default: float) -> float:
    val = os.getenv(key, str(default))
    try:
        return float(val)
    except (ValueError, TypeError):
        print(f"[WARN] {key}={val} 不是有效数值，使用默认值 {default}", file=sys.stderr)
        return default


def _validate_not_placeholder(key: str, value: str) -> None:
    if not value or value.startswith("your-") or value.startswith("sk-your-"):
        raise SystemExit(
            f"配置错误: {key} 未设置或仍为占位符。"
            f"请编辑 {_ENV_FILE} 填入真实 API Key。"
        )


# ── MiMo 预置音色列表 ────────────────────────────────
MIMO_PRESET_VOICES: dict[str, dict] = {
    "mimo_default": {"name": "MiMo-默认", "language": "中文", "gender": "女性"},
    "冰糖":          {"name": "冰糖",    "language": "中文", "gender": "女性"},
    "茉莉":          {"name": "茉莉",    "language": "中文", "gender": "女性"},
    "苏打":          {"name": "苏打",    "language": "中文", "gender": "男性"},
    "白桦":          {"name": "白桦",    "language": "中文", "gender": "男性"},
    "Mia":          {"name": "Mia",     "language": "英文", "gender": "女性"},
    "Chloe":        {"name": "Chloe",   "language": "英文", "gender": "女性"},
    "Milo":         {"name": "Milo",    "language": "英文", "gender": "男性"},
    "Dean":         {"name": "Dean",    "language": "英文", "gender": "男性"},
}

# ── MiMo 模型列表 ─────────────────────────────────────
MIMO_MODELS = {
    "mimo-v2.5-tts":              "预置音色合成",
    "mimo-v2.5-tts-voicedesign":  "文本设计音色",
    "mimo-v2.5-tts-voiceclone":   "音频复刻音色",
}


@dataclass
class Config:
    # ── DeepSeek ──────────────────────────────────
    DEEPSEEK_API_KEY: str = field(
        default_factory=lambda: os.getenv("DEEPSEEK_API_KEY", "")
    )
    DEEPSEEK_BASE_URL: str = field(
        default_factory=lambda: os.getenv(
            "DEEPSEEK_BASE_URL", "https://api.deepseek.com/v1"
        ).rstrip("/")
    )
    DEEPSEEK_MODEL: str = field(
        default_factory=lambda: os.getenv("DEEPSEEK_MODEL", "deepseek-chat")
    )
    DEEPSEEK_TIMEOUT: int = field(
        default_factory=lambda: _env_int("DEEPSEEK_TIMEOUT", 120)
    )
    DEEPSEEK_MAX_RETRIES: int = field(
        default_factory=lambda: _env_int("DEEPSEEK_MAX_RETRIES", 2)
    )

    # ── MiMo TTS (小米 MiMo-V2.5-TTS) ────────────
    MIMO_API_KEY: str = field(
        default_factory=lambda: os.getenv("MIMO_API_KEY", "")
    )
    MIMO_BASE_URL: str = field(
        default_factory=lambda: os.getenv(
            "MIMO_BASE_URL", "https://api.xiaomimimo.com/v1"
        ).rstrip("/")
    )
    MIMO_TTS_MODEL: str = field(
        default_factory=lambda: os.getenv("MIMO_TTS_MODEL", "mimo-v2.5-tts")
    )
    MIMO_VOICE: str = field(
        default_factory=lambda: os.getenv("MIMO_VOICE", "冰糖")
    )
    MIMO_AUDIO_FORMAT: str = field(
        default_factory=lambda: os.getenv("MIMO_AUDIO_FORMAT", "wav")
    )
    MIMO_TIMEOUT: int = field(
        default_factory=lambda: _env_int("MIMO_TIMEOUT", 60)
    )
    MIMO_MAX_RETRIES: int = field(
        default_factory=lambda: _env_int("MIMO_MAX_RETRIES", 2)
    )
    # 默认情绪/风格（自然语言描述，放在 user message 中）
    MIMO_DEFAULT_EMOTION: str = field(
        default_factory=lambda: os.getenv(
            "MIMO_DEFAULT_EMOTION", "自然、亲切、流畅的语气朗读以下内容"
        )
    )
    # 默认语速 (0.5 ~ 2.0, 通过自然语言影响)
    MIMO_DEFAULT_SPEED: float = field(
        default_factory=lambda: _env_float("MIMO_DEFAULT_SPEED", 1.0)
    )
    # 默认语言方向
    MIMO_LANGUAGE: str = field(
        default_factory=lambda: os.getenv("MIMO_LANGUAGE", "zh")
    )

    # ── 分段策略 ──────────────────────────────────
    MAX_SEGMENT_LENGTH: int = field(
        default_factory=lambda: _env_int("MAX_SEGMENT_LENGTH", 80)
    )

    # ── 请求安全 ──────────────────────────────────
    MAX_PROMPT_LENGTH: int = field(
        default_factory=lambda: _env_int("MAX_PROMPT_LENGTH", 4000)
    )
    RATE_LIMIT_PER_MINUTE: int = field(
        default_factory=lambda: _env_int("RATE_LIMIT_PER_MINUTE", 20)
    )

    # ── 日志 ──────────────────────────────────────
    LOG_LEVEL: str = field(
        default_factory=lambda: os.getenv("LOG_LEVEL", "INFO")
    )

    # ── 服务 ──────────────────────────────────────
    HOST: str = field(default_factory=lambda: os.getenv("HOST", "0.0.0.0"))
    PORT: int = field(default_factory=lambda: _env_int("PORT", 8000))

    def validate(self) -> None:
        _validate_not_placeholder("DEEPSEEK_API_KEY", self.DEEPSEEK_API_KEY)
        _validate_not_placeholder("MIMO_API_KEY", self.MIMO_API_KEY)
        if self.MIMO_TTS_MODEL not in MIMO_MODELS:
            raise SystemExit(
                f"无效的 MIMO_TTS_MODEL: {self.MIMO_TTS_MODEL}。"
                f"可用: {list(MIMO_MODELS.keys())}"
            )
        if self.MIMO_TTS_MODEL == "mimo-v2.5-tts":
            if self.MIMO_VOICE not in MIMO_PRESET_VOICES:
                raise SystemExit(
                    f"无效的 MIMO_VOICE: {self.MIMO_VOICE}。"
                    f"可用: {list(MIMO_PRESET_VOICES.keys())}"
                )
        if self.MAX_SEGMENT_LENGTH < 10 or self.MAX_SEGMENT_LENGTH > 500:
            raise SystemExit("MAX_SEGMENT_LENGTH 应在 10-500 之间")
        if self.MAX_PROMPT_LENGTH < 100:
            raise SystemExit("MAX_PROMPT_LENGTH 不能小于 100")
        if self.MIMO_AUDIO_FORMAT not in ("wav", "mp3", "pcm16"):
            raise SystemExit("MIMO_AUDIO_FORMAT 仅支持 wav / mp3 / pcm16")

    def is_voice_design_model(self) -> bool:
        return self.MIMO_TTS_MODEL == "mimo-v2.5-tts-voicedesign"

    def is_voice_clone_model(self) -> bool:
        return self.MIMO_TTS_MODEL == "mimo-v2.5-tts-voiceclone"


config = Config()