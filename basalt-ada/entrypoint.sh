#!/bin/sh
# Cyber-Frost Q4_K_M on Basalt-Ada. Downloads the engine archive and the GGUF,
# converts a .basalt pack once, then serves the OpenAI-compatible API.
set -eu

ENGINE_DIR=/engine
MODELS=/models
DATA=/data
PORT="${PORT:-8080}"
CONTEXT="${CONTEXT:-262144}"
KV="${KV:-int8}"
KV_RESIDENT="${KV_RESIDENT:-20480}"
SPEC="${SPEC:-8}"
PREFILL="${PREFILL:-4096}"
PLE_IO="${PLE_IO:-direct}"
VISION="${VISION:-off}"
HOST="${HOST:-0.0.0.0}"
# Without an API key, Basalt refuses Host names other than localhost and IPs.
# The Gateway lists this machine as slim.local, so that name must be allowed.
ALLOWED_HOSTS="${ALLOWED_HOSTS:-slim.local}"
# Basalt accepts off, dynamic, cpu, or a GPU number. `on` is not one of those.
# On this 8 GB card, pictures go through the CPU reader so the expert cache stays put.
case "$VISION" in
  on|true|1) VISION=cpu ;;
esac

ENGINE_URL="https://github.com/KurrynDev13/Basalt-Ada/releases/download/v0.10.0-ada.2/basalt-v0.10.0-ada.2-linux-x64.tar.gz"
ENGINE_BYTES=90141774
ENGINE_SHA256=9cd053b980a9b3acadad7103417ed19994ace1282d421d1b6c6d299ac83047a0
ENGINE_TAR="$ENGINE_DIR/basalt-v0.10.0-ada.2-linux-x64.tar.gz"
ENGINE_ROOT="$ENGINE_DIR/root"
# The Linux archive ships the server, not tools/convert. The converter comes from the matching source tag.
SRC_URL="https://github.com/KurrynDev13/Basalt-Ada/archive/refs/tags/v0.10.0-ada.2.tar.gz"
SRC_BYTES=16205802
SRC_SHA256=63ef5fe1dab2fd799a67972b14537b71c3187b3e67abb587fb064adcaafdff4b
SRC_TAR="$ENGINE_DIR/Basalt-Ada-0.10.0-ada.2.tar.gz"
SRC_ROOT="$ENGINE_DIR/src"

# Q5_K_M, not Q4_K_M: Xylolabs Q4_K_M mixes Q5_K gate with Q4_K up and Q6_K down
# on layer 0, and this engine has no kernel for that triple.
GGUF_URL="https://huggingface.co/Xylolabs/Cyber-Frost-35B-GGUF/resolve/main/Cyber-Frost-35B-Q5_K_M.gguf"
GGUF_BYTES=41007898464
GGUF="$MODELS/Cyber-Frost-35B-Q5_K_M.gguf"
MMPROJ_URL="https://huggingface.co/Xylolabs/Cyber-Frost-35B-GGUF/resolve/main/mmproj-Cyber-Frost-35B-BF16.gguf"
MMPROJ_BYTES=902822528
MMPROJ="$MODELS/mmproj-Cyber-Frost-35B-BF16.gguf"
PACK="$MODELS/Cyber-Frost-35B-Q5_K_M-DFlash2.basalt"
# Basalt-Ada drops the GGUF next-n block (blk.40). Drafting comes from the
# Cyber-Frost DFlash2 safetensors, attached after the GGUF conversion.
DFLASH_DIR="$MODELS/Cyber-Frost-35B-DFlash2"
DFLASH_CFG_URL="https://huggingface.co/Blackfrost-AI/Cyber-Frost-35B-DFlash2/resolve/main/config.json"
DFLASH_CFG_BYTES=2103
DFLASH_CFG_SHA256=4dd6495fc03966f9696b1fbeefe54be7e34273cd7bf558cff2eea3953c534d74
DFLASH_ST_URL="https://huggingface.co/Blackfrost-AI/Cyber-Frost-35B-DFlash2/resolve/main/model.safetensors"
DFLASH_ST_BYTES=790326352
DFLASH_ST_SHA256=8d34d6f518801346f304962971b9242db37bf8854ad9d3eb19acca74829d8a9b

mkdir -p "$ENGINE_DIR" "$MODELS" "$DATA" /data/home /data/config /data/state
export HOME=/data/home
export XDG_CONFIG_HOME=/data/config
export XDG_STATE_HOME=/data/state

echo "Fetching Basalt-Ada v0.10.0-ada.2 (about 90 MB on the first start)."
python3 /usr/local/bin/cyberfrost-basalt-download.py "$ENGINE_URL" "$ENGINE_TAR" "$ENGINE_BYTES"
echo "$ENGINE_SHA256  $ENGINE_TAR" | sha256sum -c -

if [ ! -x "$ENGINE_ROOT/bin/basalt" ]; then
  echo "Unpacking Basalt-Ada."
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

echo "Fetching Basalt-Ada converter sources."
python3 /usr/local/bin/cyberfrost-basalt-download.py "$SRC_URL" "$SRC_TAR" "$SRC_BYTES"
echo "$SRC_SHA256  $SRC_TAR" | sha256sum -c -
if [ ! -f "$SRC_ROOT/tools/convert/convert.py" ]; then
  echo "Unpacking the converter."
  rm -rf "$SRC_ROOT"
  mkdir -p "$SRC_ROOT"
  tar -xzf "$SRC_TAR" -C "$SRC_ROOT" --strip-components=1
fi

echo "Fetching Cyber-Frost Q5_K_M into /models (reuse if the files are already the expected size)."
python3 /usr/local/bin/cyberfrost-basalt-download.py "$GGUF_URL" "$GGUF" "$GGUF_BYTES"
python3 /usr/local/bin/cyberfrost-basalt-download.py "$MMPROJ_URL" "$MMPROJ" "$MMPROJ_BYTES"
mkdir -p "$DFLASH_DIR"
python3 /usr/local/bin/cyberfrost-basalt-download.py "$DFLASH_CFG_URL" "$DFLASH_DIR/config.json" "$DFLASH_CFG_BYTES"
echo "$DFLASH_CFG_SHA256  $DFLASH_DIR/config.json" | sha256sum -c -
python3 /usr/local/bin/cyberfrost-basalt-download.py "$DFLASH_ST_URL" "$DFLASH_DIR/model.safetensors" "$DFLASH_ST_BYTES"
echo "$DFLASH_ST_SHA256  $DFLASH_DIR/model.safetensors" | sha256sum -c -

if [ ! -f "$PACK" ]; then
  echo "Converting the GGUF into a Basalt pack. This runs once."
  PACK_TMP="$PACK.partial"
  rm -f "$PACK_TMP"
  # Xylolabs stores blk.1.ple_conv1d.weight as BF16. The converter refuses that
  # unless --compat-bf16 rounds those small projections to nearest-even.
  # The converter also drops blk.40; DFlash2 is attached in the next step.
  "$ENGINE_ROOT/.venv/bin/python3" "$SRC_ROOT/tools/convert/convert.py" \
    --gguf "$GGUF" \
    --mmproj "$MMPROJ" \
    --compat-bf16 \
    --out "$PACK_TMP" \
    --name Cyber-Frost-35B-Q5_K_M
  mv "$PACK_TMP" "$PACK"
  echo "Attaching the Cyber-Frost DFlash2 drafter."
  rm -rf "$PACK.undo"
  "$ENGINE_ROOT/.venv/bin/python3" "$SRC_ROOT/tools/convert/convert.py" \
    --drafter "$DFLASH_DIR" \
    --into "$PACK" \
    --undo-dir "$PACK.undo"
fi

# Prefill must be a chunk size. spec 0 turns drafting off; T >= 2 needs the
# attached DFlash2 section.
if [ "$SPEC" -ge 2 ]; then
  echo "Drafting with DFlash2, spec $SPEC."
fi

CONFIG="$DATA/basalt_config.json"
cat > "$CONFIG" << EOF
{
  "version": 2,
  "models": [{
    "model": "$PACK",
    "alias": "cyber-frost",
    "gpu": 0,
    "kv": "$KV",
    "kv-resident": $KV_RESIDENT,
    "max-context": $CONTEXT,
    "spec": $SPEC,
    "prefill": $PREFILL,
    "ple-io": "$PLE_IO",
    "vision": "$VISION",
    "max-running": 1,
    "expert-cache": "auto"
  }],
  "server": { "host": "$HOST", "port": $PORT }
}
EOF

echo "Serving Cyber-Frost on Basalt-Ada, port $PORT."
set -- "$ENGINE_ROOT/bin/basalt" serve --config "$CONFIG" --host "$HOST"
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
