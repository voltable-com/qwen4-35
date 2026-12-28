# Cyber-Frost 35B on Strata

Strata server for this laptop: RTX 4070 Laptop (8 GB) and Ryzen 7 8845HS. It serves the Cyber-Frost UD-Q4_K_XL weights, not stock Qwen4, with DFlash2 drafting. The llama.cpp stack in the parent directory is separate and is not started from here.

On a 400-token reply with reasoning off, this machine measured about 70 tok/s after the CPU expert pool was left at one worker per core. Forcing misses across the GPU link, or pinning every logical CPU, dropped that to roughly 4–37 tok/s.

## Run

```bash
cd /home/toni/Apps/Qwen4-35/strata
cp -n .env.example .env   # skip if .env is already there
docker compose up -d --build
docker compose logs -f
```

The first start downloads about 36 GB (the trunk and the PLE table) into [`../models/`](../models/), then builds the pack and fetches the DFlash2 drafter into `strata-data`. Later starts reuse any file already in `../models/` at the expected size. The Qwen engine is copied onto `strata-data` and downloaded again only when that copy is missing.

OpenAI-compatible API, no key when `API_KEY` is empty:

```bash
curl http://127.0.0.1:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen4-35b-a3b-custom-cyber-frost",
    "messages": [{"role": "user", "content": "Say hello in one sentence."}],
    "chat_template_kwargs": {"reasoning_effort": "off"}
  }'
```

`HOST` in `.env` is the address Docker publishes. `0.0.0.0` is every interface. Without an API key, a browser name such as `slim.local` must be listed in `STRATA_ALLOWED_HOSTS` (comma-separated). Localhost and IP addresses are already allowed.

Stop without deleting weights:

```bash
docker compose down
```

`docker compose down -v` deletes the pack and the cached engine. Weights stay in `../models/`.

## Settings that matter

| Variable | Role |
|---|---|
| `CONTEXT` | 262144. Lower it if the card runs out of memory. |
| `KV` | `int8`. |
| `VISION` | `cpu`. Pictures are read on the CPU so the 8 GB card keeps its expert cache. |
| `DRAFTING` | `dflash2`. One request at a time. |
| `LOOP` | `off`. `on` runs the block twice per token. |
| `EFFORT` | `high`. `xhigh` uses more tokens, not fewer tok/s. |
| `STRATA_SET` | Expert cache, KV resident window, draft length, VRAM reserve. Do not set `--pool-cores` or `--pcie-frac`. |

Changing `STRATA_SET` does not drop keys already saved in the preset. Change `PRESET`, or edit the preset under the `strata-data` volume, when a removed flag keeps coming back.
