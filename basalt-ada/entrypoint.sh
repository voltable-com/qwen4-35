#!/bin/sh
# Qwen4-35B-A3B STQ 4.000 bpw (v4) on Basalt-Ada v0.12.0-ada.3.
# Downloads the engine archive and self-contained .basalt pack once, then serves
# the OpenAI-compatible API.
set -eu

ENGINE_DIR=/engine
MODELS=/models
DATA=/data
PORT="${PORT:-8080}"
MODEL_ALIAS="${MODEL_ALIAS:-qwen4-35b-a3b}"
CONTEXT="${CONTEXT:-262144}"
KV="${KV:-int8}"
KV_RESIDENT="${KV_RESIDENT:-20480}"
SPEC="${SPEC:-8}"
PREFILL="${PREFILL:-4096}"
PLE_IO="${PLE_IO:-ram}"
VISION="${VISION:-dynamic}"
VRAM_RESERVE_MIB="${VRAM_RESERVE_MIB:-512}"
NO_UI="${NO_UI:-true}"
HOST="${HOST:-0.0.0.0}"
# Without an API key, Basalt refuses Host names other than localhost and IPs.
# The Gateway lists this machine as slim.local, so that name must be allowed.
ALLOWED_HOSTS="${ALLOWED_HOSTS:-slim.local}"
# Basalt accepts off, dynamic, cpu, or a GPU number. `on` is not one of those.
case "$VISION" in
  on|true|1) VISION=dynamic ;;
esac

ENGINE_VERSION="v0.12.0-ada.3"
ENGINE_URL="https://github.com/KurrynDev13/Basalt-Ada/releases/download/v0.12.0-ada.3/basalt-v0.12.0-ada.3-linux-x64.tar.gz"
ENGINE_BYTES=78730258
ENGINE_SHA256=6e6cf22bb05bb9b8bc6e860328846c28c7520e21c96303a18cfa28b7ca1be58c
ENGINE_TAR="$ENGINE_DIR/basalt-v0.12.0-ada.3-linux-x64.tar.gz"
ENGINE_ROOT="$ENGINE_DIR/$ENGINE_VERSION"

# Direct-from-BF16 STQ-Trellis v4 pack (15.15 GiB experts, dense_i8, head_i8,
# hc_fp8, IQ4_NL PLE, DFlash 2, Dec-7 MTP, BF16 vision). Works on v0.11.0+ / v0.12.0+.
PACK_URL="https://huggingface.co/florian862-art/Qwen4-35B-A3B-STQ-Basalt/resolve/main/Qwen4-35B-A3B-STQ-4.000bpw-24GB-v4.basalt"
PACK_BYTES=32526190143
PACK_SHA256=ad173c6003817fb20b8a1e1d494d04b578c8237c6a991f63f89407e5a3b59281
PACK="$MODELS/Qwen4-35B-A3B-STQ-4.000bpw-24GB-v4.basalt"
PACK_STAMP="$DATA/pack-verified.sha256"

mkdir -p "$ENGINE_DIR" "$MODELS" "$DATA" /data/home /data/config /data/state
export HOME=/data/home
export XDG_CONFIG_HOME=/data/config
export XDG_STATE_HOME=/data/state

echo "Fetching Basalt-Ada $ENGINE_VERSION (about 79 MB on the first start)."
python3 /usr/local/bin/cyberfrost-basalt-download.py "$ENGINE_URL" "$ENGINE_TAR" "$ENGINE_BYTES"
echo "$ENGINE_SHA256  $ENGINE_TAR" | sha256sum -c -

if [ ! -x "$ENGINE_ROOT/bin/basalt" ]; then
  echo "Unpacking Basalt-Ada $ENGINE_VERSION."
  rm -rf "$ENGINE_ROOT"
  mkdir -p "$ENGINE_ROOT"
  tar -xzf "$ENGINE_TAR" -C "$ENGINE_ROOT" --strip-components=1
fi

if [ ! -x "$ENGINE_ROOT/.venv/bin/python3" ]; then
  echo "Making the Basalt-Ada Python environment."
  cd "$ENGINE_ROOT"
  uv sync --python /usr/bin/python3
  cd /
fi

echo "Fetching Qwen4-35B-A3B STQ 4.000bpw v4 pack into /models (reuses file if already complete)."
python3 /usr/local/bin/cyberfrost-basalt-download.py "$PACK_URL" "$PACK" "$PACK_BYTES"

if [ ! -f "$PACK_STAMP" ] || [ "$(cat "$PACK_STAMP")" != "$PACK_SHA256  $PACK" ]; then
  echo "Verifying SHA-256 of $PACK (runs once per pack)."
  echo "$PACK_SHA256  $PACK" | sha256sum -c -
  printf '%s  %s\n' "$PACK_SHA256" "$PACK" > "$PACK_STAMP"
fi

case "$PREFILL" in
  ''|*[!0-9]*) PREFILL_JSON="\"$PREFILL\"" ;;
  *) PREFILL_JSON="$PREFILL" ;;
esac

if [ "$SPEC" -ge 2 ]; then
  echo "Drafting with DFlash 2, spec $SPEC."
fi

CONFIG="$DATA/basalt_config.json"
cat > "$CONFIG" << EOF
{
  "version": 2,
  "models": [{
    "model": "$PACK",
    "alias": "$MODEL_ALIAS",
    "gpu": 0,
    "kv": "$KV",
    "kv-resident": $KV_RESIDENT,
    "max-context": $CONTEXT,
    "spec": $SPEC,
    "prefill": $PREFILL_JSON,
    "ple-io": "$PLE_IO",
    "vision": "$VISION",
    "vram-reserve-mib": $VRAM_RESERVE_MIB,
    "max-running": 1,
    "expert-cache": "auto"
  }],
  "server": { "host": "$HOST", "port": $PORT }
}
EOF

echo "Serving $MODEL_ALIAS on Basalt-Ada $ENGINE_VERSION, port $PORT (ple-io=$PLE_IO, kv=$KV, vision=$VISION)."
set -- "$ENGINE_ROOT/bin/basalt" serve --config "$CONFIG" --host "$HOST" --request-lines
case "$NO_UI" in
  true|1|yes|on) set -- "$@" --no-ui ;;
esac
# Repeatable flag: comma-separated names in ALLOWED_HOSTS.
OLDIFS=$IFS
IFS=,
for allowed in $ALLOWED_HOSTS; do
  allowed=$(printf '%s' "$allowed" | tr -d '[:space:]')
  [ -n "$allowed" ] || continue
  set -- "$@" --allowed-host "$allowed"
done
IFS=$OLDIFS
# If an entry credential exists in the data volume, require it on /v1/*.
if [ -f "$DATA/api_key" ]; then
  set -- "$@" --api-key-file "$DATA/api_key"
fi
exec "$@"
