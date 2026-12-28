# Cyber-Frost 35B on Basalt-Ada

Basalt-Ada server for this laptop: RTX 4070 Laptop (8 GB, `sm_89`) and Ryzen 7 8845HS. It serves Xylolabs Cyber-Frost Q5_K_M after converting that GGUF into a `.basalt` pack. The llama.cpp stack in the parent directory and the Strata stack in `strata/` are separate. Host port comes from `.env`.

Xylolabs Q4_K_M cannot load on this engine: layer 0 mixes Q5_K gate, Q4_K up, and Q6_K down, and Basalt-Ada has no kernel for that triple. Q5_K_M keeps gate and up on the same type in every layer, and those pairs are covered.

On an RTX 4070 Laptop 8 GB, Basalt-Ada with stock Qwen4-35B-A3B Q4_K_M measured **74.8 tok/s** prose and **127.4 tok/s** code ([issue 73](https://github.com/KurrynDev13/Basalt-Ada/issues/73), v0.8.0-ada.1, `spec 4`, `--ple-io direct`, thinking off, one run each). Cyber-Frost is the same `qwen4exp` architecture. Q5_K_M is a step up in quality and a larger file. This machine has not been timed on this recipe yet.

Xylolabs Q5_K_M mean KL is **0.0279** and top-1 **93.86%** against Cyber-Frost BF16. Xylolabs Q4_K_M is **0.0496** / **91.73%**. The parent llama.cpp compose uses freakyskittle Q4_K_M, mean KL **0.119**. Current Strata serve is Cyber-Frost UD-Q4_K_XL, about 70 tok/s on this laptop.

## Why this recipe

| Candidate | Quality | 8 GB laptop decode | Fit on this machine |
|---|---|---|---|
| Basalt-Ada + Q5_K_M | Q5_K_M, better KL than Q4_K_M | same engine class as the 74.8 tok/s Q4_K_M report | Yes, after conversion |
| Current Strata Cyber-Frost UD-Q4_K_XL | UD-Q4_K_XL | about 70 tok/s here | Already running in `strata/` |
| Mistral 5 Nano / NemoChonk 95B MXFP4 | Quality weights fit in 89 GB RAM | about 30–37 tok/s ordinary decode on 8 GB | Fits, misses 60 tok/s |
| DeepSeek-V4.1-Flash-1214 IQ1_S / IQ1_M | ISTA 98.9% / 100.2% recovery | about 1–17 tok/s on nearby cards | Backbone 104–121 GB does not fit in 89 GB RAM |

IQ4_XS, IQ3, IQ2, and the 2.5 bpw STQ pack are faster or smaller and a quality step down from Q4.

## Run

```bash
cd /home/toni/Apps/Qwen4-35/basalt-ada
cp -n .env.example .env
docker compose up -d --build
docker compose logs -f
```

The first start downloads the Basalt-Ada v0.10.0-ada.2 Linux archive and converter sources into the engine volume, and the 41.0 GB Q5_K_M GGUF plus the BF16 vision projector into [`../models/`](../models/). The converted `.basalt` pack is written there too, with `--compat-bf16` so the BF16 PLE convolution weights can be stored. Basalt-Ada's GGUF converter drops the next-n block (`blk.40`), so the pack then gets the Cyber-Frost DFlash2 drafter (`Blackfrost-AI/Cyber-Frost-35B-DFlash2`) attached as its `dflash2` section. Later starts reuse any of those files that already match the expected size. An interrupted GGUF download resumes from the `.part` file.

Stop the llama.cpp container first if it is holding the GPU:

```bash
docker stop cyberfrost
```

`HOST` in `.env` is the address Docker publishes. `0.0.0.0` is every interface. Without an API key, a name such as `slim.local` must be listed in `ALLOWED_HOSTS`. Localhost and IP addresses are already allowed.

OpenAI-compatible API:

```bash
curl http://127.0.0.1:8081/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "cyber-frost",
    "messages": [{"role": "user", "content": "Say hello in one sentence."}],
    "reasoning_effort": "none"
  }'
```

Stop without deleting weights:

```bash
docker compose down
```

`docker compose down -v` deletes the engine cache. Weights and the converted pack stay in `../models/`.

## Settings that matter

| Variable | Role |
|---|---|
| `CONTEXT` | 262144. int8 KV with `KV_RESIDENT=20480` streams the cache past VRAM. |
| `KV` | `int8`. |
| `KV_RESIDENT` | 20480. Basalt-Ada's Qwen4 minimum for streamed KV. |
| `SPEC` | `8`. DFlash2 drafting. `0` turns drafting off. |
| `PREFILL` | 4096. Prompt chunk size. |
| `PLE_IO` | `direct`. Keeps the n-gram table on the SSD so idle sleep can free VRAM. |
| `VISION` | `off`, `cpu`, `dynamic`, or a GPU number. `on` is treated as `cpu` so pictures do not take the expert cache. |
| `HOST_PORT` | 8081. |
| `ALLOWED_HOSTS` | Comma-separated Host names Basalt will answer. Localhost and IPs are already allowed. Default `slim.local`, which is the name the Gateway uses. |
