#!/usr/bin/env bash
# ComfyBridge local launcher — run ComfyUI + a Cloudflare quick tunnel on any
# Linux/macOS machine. Prints a public https://*.trycloudflare.com link.
set -euo pipefail

PORT="8188"
BRANCH="master"
MODEL_URL="https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/diffusion_models/wan2.1_t2v_1.3B_fp16.safetensors"
MODEL_FILE="wan2.1_t2v_1.3B_fp16.safetensors"
DIR="${HOME}/comfybridge"

log() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }

command -v python3 >/dev/null || { echo "python3 is required"; exit 1; }

if ! command -v cloudflared >/dev/null; then
  log "Installing cloudflared"
  if [[ "$OSTYPE" == "darwin"* ]]; then
    brew install cloudflare/cloudflare/cloudflared
  else
    curl -fsSL -o /tmp/cloudflared.deb https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64.deb
    sudo dpkg -i /tmp/cloudflared.deb
  fi
fi

mkdir -p "$DIR"
cd "$DIR"

if [ ! -d comfy ]; then
  log "Cloning ComfyUI ($BRANCH)"
  git clone --depth 1 --branch "$BRANCH" https://github.com/comfyanonymous/ComfyUI.git comfy
  python3 -m pip install --upgrade pip
  pip install torch torchvision torchaudio
  pip install -r comfy/requirements.txt
fi

mkdir -p comfy/models/checkpoints
if [ ! -f "comfy/models/checkpoints/$MODEL_FILE" ]; then
  log "Downloading $MODEL_FILE"
  curl -fsSL -L --fail --retry 3 -o "comfy/models/checkpoints/$MODEL_FILE" "$MODEL_URL"
fi

log "Starting ComfyUI on port $PORT"
pkill -f "comfy/main.py --port $PORT" 2>/dev/null || true
nohup python3 comfy/main.py --port "$PORT" --listen 127.0.0.1 --disable-auto-launch > comfy.log 2>&1 &
for i in $(seq 1 90); do
  curl -sf "http://127.0.0.1:$PORT/system_stats" >/dev/null && break
  sleep 2
done

log "Starting Cloudflare quick tunnel"
pkill -f "cloudflared tunnel --url http://127.0.0.1:$PORT" 2>/dev/null || true
nohup cloudflared tunnel --no-autoupdate --url "http://127.0.0.1:$PORT" > tunnel.log 2>&1 &
for i in $(seq 1 90); do
  URL=$(grep -o 'https://[a-z0-9-]*\.trycloudflare\.com' tunnel.log | head -1 || true)
  [ -n "$URL" ] && break
  sleep 2
done

if [ -z "${URL:-}" ]; then echo "Failed to detect tunnel URL"; tail -50 tunnel.log; exit 1; fi

echo
echo "  🔗  ComfyUI is live:  $URL"
echo
echo "  Open that link on your phone. Stop with:  pkill -f comfy/main.py ; pkill cloudflared"
echo
tail -f /dev/null
