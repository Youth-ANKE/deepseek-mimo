"""
FastAPI 主服务：流式聊天 + 边输出边TTS播放
v3.0 — 对接小米 MiMo-V2.5-TTS 全功能
"""
import asyncio
import json
import time
import re
import logging
from collections import defaultdict

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field, field_validator
from sse_starlette.sse import EventSourceResponse

from config import config, MIMO_PRESET_VOICES, MIMO_MODELS
from deepseek_api import stream_deepseek_response
from tts_service import (
    split_text_into_segments,
    synthesize_tts,
    EMOTION_MAP,
    DIALECT_TAGS,
)

# ── 日志 ─────────────────────────────────────────────

logging.basicConfig(
    level=getattr(logging, config.LOG_LEVEL.upper(), logging.INFO),
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
logger = logging.getLogger("deepseek_clone")

# ── 配置校验 ─────────────────────────────────────────

config.validate()

# ── FastAPI ──────────────────────────────────────────

app = FastAPI(
    title="DeepSeek Clone Backend",
    version="3.0.0",
    docs_url="/docs",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# ── 简单内存限流 ─────────────────────────────────────

_rate_limit_store: dict[str, list[float]] = defaultdict(list)


def _check_rate_limit(client_ip: str) -> None:
    now = time.time()
    window_start = now - 60.0
    _rate_limit_store[client_ip] = [
        ts for ts in _rate_limit_store[client_ip] if ts > window_start
    ]
    if len(_rate_limit_store[client_ip]) >= config.RATE_LIMIT_PER_MINUTE:
        raise HTTPException(status_code=429, detail="请求过于频繁，请稍后再试")
    _rate_limit_store[client_ip].append(now)


# ── 请求模型 ─────────────────────────────────────────

class ChatRequest(BaseModel):
    prompt: str = Field(..., min_length=1, max_length=config.MAX_PROMPT_LENGTH)
    history: list[dict] | None = Field(default=None, max_length=100)
    mode: str = Field(default="quick", pattern=r"^(quick|expert)$")
    # ── TTS 参数 ──
    voice: str = Field(
        default="冰糖",
        description="MiMo 预置音色 ID (仅 mimo-v2.5-tts 模型有效)",
    )
    emotion: str = Field(
        default="默认",
        description="情绪/风格快捷名: 默认/开心/悲伤/愤怒/温柔/激动/严肃/俏皮/慵懒/磁性/活泼/低沉/悬疑/新闻播报/故事讲述/客服",
    )
    speed: float = Field(
        default=1.0, ge=0.5, le=2.0, description="语速 0.5~2.0"
    )
    dialect: str = Field(
        default="普通话",
        description="方言: 普通话/东北话/四川话/河南话/粤语/台湾腔",
    )
    tts_model: str = Field(
        default="",
        description="MiMo TTS 模型 (空则使用 .env 配置)",
    )
    custom_style: str | None = Field(
        default=None,
        max_length=2000,
        description="自定义风格描述（自然语言或导演模式脚本）",
    )
    use_audio_tags: bool = Field(
        default=False,
        description="是否使用 MiMo 音频标签模式 (风格/音效嵌入文本)",
    )

    @field_validator("history")
    @classmethod
    def validate_history(cls, v):
        if v is None:
            return v
        for msg in v:
            role = msg.get("role", "")
            content = msg.get("content", "")
            if role not in ("user", "assistant", "system"):
                raise ValueError(f"无效的消息角色: {role}")
            if not isinstance(content, str) or len(content) > config.MAX_PROMPT_LENGTH:
                raise ValueError("消息内容无效或过长")
        return v

    @field_validator("voice")
    @classmethod
    def validate_voice(cls, v):
        # 放宽校验：voicedesign/clone 模型不需要 voice
        if v and v not in MIMO_PRESET_VOICES and v not in ("", "custom", "auto"):
            # 不阻断，仅记录：因为前端可能先传旧值
            pass
        return v

    @field_validator("dialect")
    @classmethod
    def validate_dialect(cls, v):
        if v not in DIALECT_TAGS:
            raise ValueError(f"不支持的方言: {v}。可选: {list(DIALECT_TAGS.keys())}")
        return v


# ── TTS 参数数据类 (简化流水线传参) ────────────────────

class TtsParams:
    voice: str
    emotion: str
    speed: float
    dialect: str
    tts_model: str | None
    custom_style: str | None
    use_audio_tags: bool

    def __init__(self, req: ChatRequest):
        self.voice = req.voice
        self.emotion = req.emotion
        self.speed = req.speed
        self.dialect = req.dialect
        self.tts_model = req.tts_model or None
        self.custom_style = req.custom_style
        self.use_audio_tags = req.use_audio_tags


# ── 健康检查 ─────────────────────────────────────────

@app.get("/health")
async def health():
    return {
        "status": "ok",
        "version": "3.0.0",
        "deepseek_model": config.DEEPSEEK_MODEL,
        "mimo_model": config.MIMO_TTS_MODEL,
        "mimo_voice": config.MIMO_VOICE,
    }


# ── MiMo 音色/风格配置端点 ───────────────────────────

@app.get("/api/voices")
async def list_voices():
    """返回所有可用的 MiMo 预置音色"""
    return {
        "model": config.MIMO_TTS_MODEL,
        "voices": {
            k: v for k, v in MIMO_PRESET_VOICES.items()
        },
    }


@app.get("/api/models")
async def list_tts_models():
    """返回所有 MiMo TTS 模型"""
    return {"models": MIMO_MODELS, "current": config.MIMO_TTS_MODEL}


@app.get("/api/emotions")
async def list_emotions():
    """返回所有快捷情绪/风格"""
    return {"emotions": list(EMOTION_MAP.keys())}


@app.get("/api/dialects")
async def list_dialects():
    """返回支持的方言列表"""
    return {"dialects": list(DIALECT_TAGS.keys())}


# ── 核心流水线（缓冲区 + 锚点 + TTS 参数透传）────────

async def _stream_pipeline(
    prompt: str,
    history: list[dict] | None,
    mode: str,
    tts: TtsParams,
):
    buffer = ""
    text_sent = 0
    usage_info = None

    async for event in stream_deepseek_response(prompt, history, mode):
        if event["finish"]:
            usage_info = event["usage"]
            break
        if event["usage"] is not None:
            usage_info = event["usage"]
            continue

        delta = event["delta"]
        if not delta:
            continue

        buffer += delta
        segments, consumed = _extract_closed_segments(buffer)
        buffer = buffer[consumed:]

        for seg in segments:
            text_sent += len(seg)
            audio_b64 = ""
            try:
                audio_b64 = await synthesize_tts(
                    text=seg,
                    voice=tts.voice,
                    emotion=tts.emotion,
                    speed=tts.speed,
                    dialect=tts.dialect,
                    custom_style=tts.custom_style,
                    use_audio_tags=tts.use_audio_tags,
                    model=tts.tts_model,
                )
            except Exception as e:
                logger.warning(f"TTS 失败 (将只发送文本): {e}")

            yield {
                "event": "message",
                "data": json.dumps({
                    "text": seg,
                    "audio": audio_b64,
                    "chars_sent": text_sent,
                }, ensure_ascii=False),
            }

    # 流结束：发送缓冲中剩余文本
    buffer = buffer.strip()
    if buffer:
        text_sent += len(buffer)
        audio_b64 = ""
        try:
            audio_b64 = await synthesize_tts(
                text=buffer,
                voice=tts.voice,
                emotion=tts.emotion,
                speed=tts.speed,
                dialect=tts.dialect,
                custom_style=tts.custom_style,
                use_audio_tags=tts.use_audio_tags,
                model=tts.tts_model,
            )
        except Exception as e:
            logger.warning(f"尾部 TTS 失败: {e}")

        yield {
            "event": "message",
            "data": json.dumps({
                "text": buffer,
                "audio": audio_b64,
                "chars_sent": text_sent,
            }, ensure_ascii=False),
        }

    # 结束标记 + Token 统计
    done_data = json.dumps({
        "total_chars": text_sent,
        "usage": usage_info,
    }, ensure_ascii=False)
    yield {"event": "done", "data": done_data}

    if usage_info:
        logger.info(
            f"Token 用量: prompt={usage_info.get('prompt_tokens')} "
            f"completion={usage_info.get('completion_tokens')} "
            f"total={usage_info.get('total_tokens')}"
        )


def _extract_closed_segments(buffer: str) -> tuple[list[str], int]:
    SENT_END = re.compile(r"[。！？.!?\n]")
    matches = list(SENT_END.finditer(buffer))
    if not matches:
        return [], 0
    last_match = matches[-1]
    end_pos = last_match.end()
    closed_text = buffer[:end_pos]
    segments = split_text_into_segments(closed_text)
    return segments, end_pos


# ── 路由 ─────────────────────────────────────────────

@app.post("/stream_chat")
async def stream_chat(req: ChatRequest, request=None):
    """SSE 端点：流式聊天 + 逐段 MiMo TTS"""
    client_ip = "unknown"
    if request:
        forwarded = request.headers.get("X-Forwarded-For")
        client_ip = (forwarded or "").split(",")[0].strip() if forwarded else (
            request.client.host if request.client else "unknown"
        )
    try:
        _check_rate_limit(client_ip)
    except HTTPException:
        raise

    tts = TtsParams(req)
    logger.info(
        f"收到请求 [{client_ip}] mode={req.mode} "
        f"prompt_len={len(req.prompt)} "
        f"tts={tts.voice}/{tts.emotion}/{tts.dialect}"
    )

    return EventSourceResponse(
        _stream_pipeline(req.prompt, req.history, req.mode, tts),
        ping=15,
    )


# ── 全局异常处理 ─────────────────────────────────────

@app.exception_handler(HTTPException)
async def http_exception_handler(request, exc):
    return JSONResponse(
        status_code=exc.status_code,
        content={"error": exc.detail},
    )


@app.exception_handler(Exception)
async def general_exception_handler(request, exc):
    logger.exception(f"未处理异常: {exc}")
    return JSONResponse(
        status_code=500,
        content={"error": "服务器内部错误，请稍后重试"},
    )


# ── 入口 ─────────────────────────────────────────────

if __name__ == "__main__":
    import uvicorn
    logger.info(
        f"启动服务: http://{config.HOST}:{config.PORT} | "
        f"MiMo={config.MIMO_TTS_MODEL}/{config.MIMO_VOICE}"
    )
    uvicorn.run(app, host=config.HOST, port=config.PORT)