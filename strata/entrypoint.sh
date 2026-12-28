#!/bin/sh
# Cyber-Frost on Strata. Downloads the Q4 trunk and the unchanged PLE table,
# then lets the image's own launcher prepare the pack and DFlash2 drafter.
set -eu

PY=/opt/strata/terminal/python/bin/python3
STRATA=/opt/strata/terminal/bin/strata
MODELS=/models
PORT="${PORT:-8080}"
PRESET="${PRESET:-cyberfrost-8gb}"
API_KEY="${API_KEY:-}"

mkdir -p "$MODELS" /data/state /data/home /data/config /data/Strata-data /data/install /data/components /run
export HOME=/data/home
export XDG_CONFIG_HOME=/data/config
export XDG_STATE_HOME=/data/state
export XDG_DATA_HOME=/data/xdg
# Engines live on the data volume. The image copy is only the seed for an empty cache.
export STRATA_COMPONENTS_DIR=/data/components
if [ ! -d /data/components/engine ]; then
  echo "Seeding the engine cache from the image."
  cp -a /opt/strata/components/. /data/components/
fi

# Trunk is taksas's already-split Cyber-Frost UD-Q4_K_XL view, saved under the
# shard-1 name Strata's installer looks up. Size differs from Unsloth's stock
# shard, which is how Strata accepts a fine-tune. Shard 2 is Unsloth's PLE
# table; Cyber-Frost does not change it.
SHARD1="$MODELS/Qwen4-35B-A3B-UD-Q4_K_XL-00001-of-00002.gguf"
SHARD2="$MODELS/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf"
TRUNK_URL="https://huggingface.co/taksas/Cyber-Frost-35B-UD-Q4_K_XL-Strata/resolve/main/trunk40.gguf"
PLE_URL="https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/252c8a4e6592fd0e6e9a603f0230eb55eddcbe5c/UD-Q4_K_XL/Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf"
TRUNK_BYTES=24125226112
PLE_BYTES=11520258240

echo "Fetching Cyber-Frost UD-Q4_K_XL into /models (reuse if the files are already the expected size)."
"$PY" /usr/local/bin/cyberfrost-strata-download.py "$TRUNK_URL" "$SHARD1" "$TRUNK_BYTES"
"$PY" /usr/local/bin/cyberfrost-strata-download.py "$PLE_URL" "$SHARD2" "$PLE_BYTES"

# The downloaded trunk is already the 40-block view. Setup's splitter expects
# the unsplit shard and, given this file, writes a short trunk that iq_pack
# then rejects. Keep a full-size copy where setup looks, and stamp it so the
# splitter is not run again.
PREPARED_DIR=/data/Strata-data/models/qwen4-35b-a3b/prepared/UD-Q4_K_XL
PREPARED="$PREPARED_DIR/trunk40.gguf"
prepared_bytes=0
if [ -f "$PREPARED" ]; then
  prepared_bytes=$(stat -c %s "$PREPARED")
fi
if [ "$prepared_bytes" -ne "$TRUNK_BYTES" ]; then
  echo "Replacing the short prepared trunk ($prepared_bytes bytes) with the full file."
  mkdir -p "$PREPARED_DIR"
  rm -f "$PREPARED" "$PREPARED.prepared.json"
  cp -f "$SHARD1" "$PREPARED"
  "$PY" - "$SHARD1" "$PREPARED" << 'PY'
import sys
sys.path.insert(0, "/opt/strata/terminal")
from pathlib import Path
from strata_control import prepared_files
src, dst = Path(sys.argv[1]), Path(sys.argv[2])
prepared_files.stamp(dst, "qwen4_split_gguf", source=prepared_files.source_identity(src))
print(f"stamped {dst} ({dst.stat().st_size} bytes)", flush=True)
PY
fi

set -- launch --no-tui --yes --access lan --port "$PORT" \
  --family qwen4-35b-a3b \
  --model UD-Q4_K_XL \
  --model-path "$MODELS" \
  --custom-label Cyber-Frost \
  --data-dir /data/Strata-data \
  --context "${CONTEXT:-131072}" \
  --kv "${KV:-int8}" \
  --vision "${VISION:-off}" \
  --parallel "${PARALLEL:-1}" \
  --loop "${LOOP:-off}" \
  --effort "${EFFORT:-high}" \
  --drafting "${DRAFTING:-dflash2}" \
  --mtp off \
  --draft-vocab "${DRAFT_VOCAB:-en}" \
  --tune skip \
  --save-preset "$PRESET"

# An empty API_KEY means the server takes requests with no key. --no-api-key
# also drops a key saved in the preset on an earlier start.
if [ -n "$API_KEY" ]; then
  set -- "$@" --api-key-env API_KEY
else
  set -- "$@" --no-api-key
fi

# --preset loads a saved file and refuses to start when that file is missing.
# The first start only saves it. Later starts load it, then save these flags over it.
if "$STRATA" launch --list-presets --output json 2>/dev/null | grep -q "\"name\": *\"$PRESET\""; then
  set -- "$@" --preset "$PRESET"
fi

if [ -n "${STRATA_SET:-}" ]; then
  # shellcheck disable=SC2086
  for kv in $STRATA_SET; do
    set -- "$@" --set "$kv"
  done
fi

stopping=""
launch_pid=""
on_term() {
  stopping=1
  echo "Stop requested."
  if [ -n "$launch_pid" ] && kill -0 "$launch_pid" 2>/dev/null; then
    kill -INT "$launch_pid" 2>/dev/null || true
    i=0
    while kill -0 "$launch_pid" 2>/dev/null && [ "$i" -lt 30 ]; do
      sleep 1
      i=$((i + 1))
    done
    kill -TERM "$launch_pid" 2>/dev/null || true
  fi
  "$STRATA" launch --stop --preset "$PRESET" || true
  exit 0
}
trap on_term TERM INT

echo "Preparing and serving Cyber-Frost (first start also builds the Strata pack and fetches DFlash2)."
"$PY" -c 'import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execv(sys.argv[1], sys.argv[1:])' "$STRATA" "$@" &
launch_pid=$!
wait "$launch_pid" || rc=$?
rc=${rc:-0}
launch_pid=""
if [ -n "$stopping" ]; then
  exit 0
fi
if [ "$rc" -ne 0 ]; then
  echo "strata launch stopped with code $rc" >&2
  exit "$rc"
fi

echo "Serving on port $PORT."
bad=0
while [ -z "$stopping" ]; do
  sleep 10 &
  wait $! || true
  if [ -n "$stopping" ]; then
    break
  fi
  if "$STRATA" launch --status --output json 2>/dev/null | grep -q '"state": *"ready"'; then
    bad=0
  else
    bad=$((bad + 1))
  fi
  if [ "$bad" -ge 6 ]; then
    echo "The server is no longer running." >&2
    exit 1
  fi
done
exit 0
