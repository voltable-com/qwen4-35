# Qwen4-35B-A3B STQ 4.0 bpw on Basalt-Ada

Basalt-Ada `v0.12.0-ada.3` server for this laptop: RTX 4070 Laptop (8 GB, `sm_89`), Ryzen 7 8845HS (`AVX-512 VNNI`), and 89 GiB RAM. It serves the prebuilt `florian862-art/Qwen4-35B-A3B-STQ-Basalt` (`Qwen4-35B-A3B-STQ-4.000bpw-24GB-v4.basalt`) pack directly without GGUF conversion.

The parent `docker-compose.yml` is llama.cpp and `strata/` is the Strata server. Run one GPU stack at a time so they do not contend for the 8 GB card.

## Why this recipe

- **Direct-from-BF16 STQ-Trellis v4 pack (`30.29 GiB`):** `15.15 GiB` STQ experts, `dense_i8`, `head_i8`, `hc_fp8`, `IQ4_NL` PLE (`10.73 GiB`), `DFlash 2` drafter, `MTP`, and `BF16` vision in one self-contained `.basalt` file.
- **Basalt-Ada `v0.12.0-ada.3`:** Adds Ada (`sm_89`) STQ/W18 kernel optimizations, `v0.11.0+` CUDA Graphs / fused sampling / AVX-512 VNNI CPU pool, and `--no-ui` headless API mode.
- **`--ple-io ram` + `--kv int8` + `--vision dynamic`:** Keeps the `10.73 GiB` PLE table in RAM (ample headroom in 89 GiB) for faster decode while preserving 256K context (`kv-resident=20480` in VRAM + RAM streaming) and zero idle VRAM vision overhead.

## Run

```bash
cd /home/toni/Apps/Qwen4-35/basalt-ada
cp -n .env.example .env
docker compose up -d --build
docker compose logs -f
```

The first start downloads `Basalt-Ada v0.12.0-ada.3` into the `basalt-ada-engine` volume and `Qwen4-35B-A3B-STQ-4.000bpw-24GB-v4.basalt` into `../models/`, verifying SHA-256 checksums for both. Subsequent starts reuse the existing files.

If `/data/api_key` exists in the `basalt-ada-data` volume, Basalt requires `Authorization: Bearer <key>` on `/v1/*`.

OpenAI-compatible API:

```bash
curl http://127.0.0.1:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "qwen4-35b-a3b",
    "messages": [{"role": "user", "content": "Say hello in one sentence."}],
    "reasoning_effort": "none"
  }'
```

Stop without deleting weights:

```bash
docker compose down
```

`docker compose down -v` deletes the engine cache and `/data` volume (including `/data/api_key`). Model weights stay in `../models/`.

## Settings

| Variable | Default | Role |
|---|---|---|
| `MODEL_ALIAS` | `qwen4-35b-a3b` | OpenAI model ID exposed at `/v1/models`. |
| `CONTEXT` | `262144` | 256K context with streamed `int8` KV cache. |
| `KV` | `int8` | KV cache quantization. |
| `KV_RESIDENT` | `20480` | Resident KV cells in VRAM (Basalt-Ada's Qwen4 minimum for streamed KV). |
| `SPEC` | `8` | DFlash 2 speculative drafting (`0` disables drafting). |
| `PREFILL` | `4096` | Prompt chunk size (or `auto`). |
| `PLE_IO` | `ram` | Locks the `10.73 GiB` PLE table in RAM (`direct` reads from SSD if RAM is tight). |
| `VISION` | `dynamic` | Loads vision projector on demand (`off`, `cpu`, `dynamic`, or GPU index). |
| `VRAM_RESERVE_MIB` | `512` | Headroom left for display/desktop so the expert cache never overshoots 8 GB. |
| `NO_UI` | `true` | Passes `--no-ui` to run headless API-only. |
| `HOST_PORT` | `8080` (`.env`) / `8081` (`.env.example`) | Published host port. |
| `ALLOWED_HOSTS` | `slim.local` | Comma-separated Host names allowed in addition to localhost and IPs. |
