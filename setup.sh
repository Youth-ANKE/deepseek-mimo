#!/usr/bin/env bash
# ──────────────────────────────────────────────────────
# DeepSeek Clone - 一键初始化脚本 v2.0
# 用法: chmod +x setup.sh && ./setup.sh
# ──────────────────────────────────────────────────────
set -e

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BACKEND_DIR="$ROOT_DIR/backend"
FRONTEND_DIR="$ROOT_DIR/frontend"

echo "========================================"
echo " DeepSeek Clone - 项目初始化 (v2.0)"
echo "========================================"

# ── 1. 检查依赖 ───────────────────────
echo ""
echo "[1/4] 检查运行环境..."

if ! command -v python3 &>/dev/null; then
    echo "❌ 未检测到 python3，请先安装 Python 3.10+"
    exit 1
fi

# 检查 Python 版本
PY_VER=$(python3 -c 'import sys; print(f"{sys.version_info.major}.{sys.version_info.minor}")')
PY_MAJOR=$(echo "$PY_VER" | cut -d. -f1)
PY_MINOR=$(echo "$PY_VER" | cut -d. -f2)
if [ "$PY_MAJOR" -lt 3 ] || { [ "$PY_MAJOR" -eq 3 ] && [ "$PY_MINOR" -lt 10 ]; }; then
    echo "❌ 需要 Python >= 3.10，当前版本 $PY_VER"
    exit 1
fi
echo "  ✓ python $PY_VER"

if ! command -v flutter &>/dev/null; then
    echo "  ⚠ 未检测到 flutter，请手动完成:"
    echo "      cd frontend && flutter create . && flutter pub get"
else
    echo "  ✓ flutter $(flutter --version | head -1 | cut -d ' ' -f 2)"
fi

# ── 2. 后端环境 ───────────────────────
echo ""
echo "[2/4] 配置 Python 后端..."

cd "$BACKEND_DIR"

# 创建虚拟环境（不推荐破坏系统包，venv 更安全）
if [ ! -d "venv" ]; then
    echo "  创建 Python 虚拟环境..."
    python3 -m venv venv
fi

echo "  安装依赖..."
source venv/bin/activate
pip install --upgrade pip >/dev/null 2>&1
pip install -r requirements.txt

# .env 配置提示
if [ ! -f ".env" ]; then
    cp .env.sample .env
    echo ""
    echo "  ⚠ 已创建 $BACKEND_DIR/.env，请填入真实 API Key："
    echo "    - DEEPSEEK_API_KEY (从 https://platform.deepseek.com/api_keys 获取)"
    echo "    - MIMIO_API_KEY (你的 TTS 服务密钥)"
fi

# ── 3. 前端环境 ───────────────────────
echo ""
echo "[3/4] 配置 Flutter 前端..."

cd "$FRONTEND_DIR"

if command -v flutter &>/dev/null; then
    if [ ! -f "android/app/build.gradle" ] && [ ! -f "ios/Runner/Info.plist" ]; then
        echo "  初始化 Flutter 项目..."
        flutter create . --org com.yourname deepseek_clone
    fi
    flutter pub get
    echo "  ✓ Flutter 依赖已安装"
else
    echo "  ⚠ 跳过（Flutter 未安装），后续请手动执行: "
    echo "    cd frontend && flutter create . && flutter pub get"
fi

# ── 4. 完成 ──────────────────────────
echo ""
echo "[4/4] ✅ 初始化完成！"
echo ""
echo "========================================"
echo "  启动方式:"
echo "========================================"
echo ""
echo "  1. 填入 API Key:"
echo "     $BACKEND_DIR/.env"
echo ""
echo "  2. 启动后端（终端 1）："
echo "     cd backend && source venv/bin/activate && python main.py"
echo ""
echo "  3. 启动前端（终端 2）："
echo "     cd frontend && flutter run"
echo ""
echo "  4. 前端使用说明:"
echo "     - 右上角齿轮进入设置，可修改后端地址、切换暗色模式、调整播放速度"
echo "     - 聊天页右上角可暂停/恢复语音、调节速度、停止语音"
echo "     - 支持多轮对话，最后一个 assistant 消息会显示打字光标"
echo "========================================"