"""
DeepSeek API 流式调用（含重试、Token 统计、history 不突变）
"""
import json
import time
import logging
import httpx
from config import config

logger = logging.getLogger(__name__)


async def stream_deepseek_response(
    prompt: str,
    history: list[dict] | None = None,
    mode: str = "quick",
) -> dict:
    """
    异步生成器：逐块获取 DeepSeek 回复，同时统计 token 用量。

    Args:
        prompt: 用户输入
        history: 历史消息（不会被修改）
        mode: "quick" 快速模式 | "expert" 专家模式

    Yields:
        dict: {"delta": str, "finish": bool, "usage": dict | None}
              流结束时 finish=True 且附带 usage
    """
    # 深拷贝防止意外修改调用方数据
    messages = [dict(m) for m in (history or [])]
    messages.append({"role": "user", "content": prompt})

    # 专家模式：添加系统指令
    if mode == "expert":
        messages.insert(0, {
            "role": "system",
            "content": (
                "你是一位资深专家，请提供详尽、专业、结构化的回答。"
                "如有需要，分点列出，并给出深入分析。"
            ),
        })

    headers = {
        "Authorization": f"Bearer {config.DEEPSEEK_API_KEY}",
        "Content-Type": "application/json",
    }
    payload = {
        "model": config.DEEPSEEK_MODEL,
        "messages": messages,
        "stream": True,
        "stream_options": {"include_usage": True},
    }

    last_error = None
    for attempt in range(1, config.DEEPSEEK_MAX_RETRIES + 1):
        try:
            async with httpx.AsyncClient(
                timeout=httpx.Timeout(config.DEEPSEEK_TIMEOUT)
            ) as client:
                async with client.stream(
                    "POST",
                    f"{config.DEEPSEEK_BASE_URL}/chat/completions",
                    headers=headers,
                    json=payload,
                ) as response:
                    response.raise_for_status()
                    async for line in response.aiter_lines():
                        if not line or not line.startswith("data:"):
                            continue
                        data_str = line[len("data:"):].strip()
                        if data_str == "[DONE]":
                            return
                        try:
                            data = json.loads(data_str)
                            choices = data.get("choices", [])
                            if choices:
                                delta = choices[0].get("delta", {})
                                content = delta.get("content", "")
                                if content:
                                    yield {"delta": content, "finish": False, "usage": None}
                            usage = data.get("usage")
                            if usage:
                                yield {"delta": "", "finish": True, "usage": usage}
                        except (json.JSONDecodeError, KeyError, IndexError):
                            continue
            return  # 流正常结束

        except httpx.HTTPStatusError as e:
            last_error = e
            if e.response.status_code < 500:
                raise  # 4xx 不重试
            logger.warning(f"DeepSeek HTTP {e.response.status_code} (尝试 {attempt}/{config.DEEPSEEK_MAX_RETRIES})")
        except (httpx.TimeoutException, httpx.ConnectError, httpx.RemoteProtocolError) as e:
            last_error = e
            logger.warning(f"DeepSeek 网络异常 (尝试 {attempt}/{config.DEEPSEEK_MAX_RETRIES}): {e}")

        if attempt < config.DEEPSEEK_MAX_RETRIES:
            time.sleep(1.0 * attempt)

    raise last_error or RuntimeError("DeepSeek API 调用失败")