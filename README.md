# Cyber-Frost 35B — Local inference on a laptop (RTX 4070 Mobile)

Run [Cyber-Frost-35B](https://huggingface.co/freakyskittle/Cyber-Frost-35B-GGUF) locally with Docker + llama.cpp, tuned for an **NVIDIA RTX 4070 Laptop GPU (8 GB VRAM)** with CPU offloading for the parts that don't fit.

The `docker-compose.yml` in this directory is the llama.cpp server. It downloads the GGUF weights once into [`models/`](models/), then serves them on port 8080. If those files are already there at the expected size, the download step reuses them.

The faster server for this laptop is [strata/](strata/README.md): Strata, the Cyber-Frost 4-bit pack, and DFlash2. [basalt-ada/](basalt-ada/README.md) is the Basalt-Ada recipe. All three read and write the same [`models/`](models/) directory. llama.cpp and Strata both publish port 8080, so run one GPU stack at a time.

## Hardware notes (RTX 4070 Mobile)

- The Q4_K_M model is ~20 GB — far larger than the 8 GB VRAM of a laptop 4070.
- The compose file therefore keeps attention layers on the GPU and runs the MoE experts from CPU RAM:
  - `--cpu-moe` + `--moe-cache-cpu-share 0.95` + `--moe-cache-mib 1536` — experts live in system RAM with a small GPU cache.
  - `-ngl 99` offloads everything else possible to the GPU.
  - `-fa on -ctk q4_0 -ctv q4_0` — flash attention with quantized KV cache to squeeze a huge context (256k) into 8 GB VRAM.
- A laptop 4070 will not match a desktop card; expect modest token throughput, but it runs comfortably as long as you have ~24+ GB of system RAM.

## Prerequisites

1. **NVIDIA driver** on the host (`nvidia-smi` should show your GPU).
2. **Docker** with the NVIDIA Container Toolkit:

   ```bash
   # check the toolkit can see the GPU
   docker run --rm --gpus all nvidia/cuda:12.4.1-base-ubuntu22.04 nvidia-smi
   ```

   If that fails, install it first (Debian/Ubuntu example):

   ```bash
   sudo apt-get install -y nvidia-container-toolkit
   sudo nvidia-container-toolkit configure
   sudo systemctl restart docker
   ```

3. Disk for the model weights, stored in [`models/`](models/).

## Usage

### 1. Start everything

```bash
cd /home/toni/Apps/Qwen4-35
docker compose up -d
```

The first run downloads the model (both the standard Q4_K_M and the DFlash2 speculative-decoding variant) into `models/`. Later runs reuse those files when the sizes match. Watch progress with:

```bash
docker compose logs -f model-download
docker compose logs -f cyberfrost
```

### 2. Use the API

The server exposes an OpenAI-compatible API on `http://localhost:8080`:

```bash
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "messages": [{"role": "user", "content": "Say hello in one sentence."}]
  }'
```

There is also a built-in web chat UI at `http://localhost:8080`.

### 3. Stop

```bash
docker compose down          # stops containers, keeps weights in ./models
```

## Tuning for your laptop

The compose file is already tuned for an 8 GB mobile GPU. If you want to adjust:

| Flag | Effect |
|------|--------|
| `-c 262144` | context length (lower it to save VRAM/RAM) |
| `-ngl 99` | layers offloaded to GPU |
| `--moe-cache-mib 1536` | VRAM used to cache hot MoE experts — raise for speed, lower if OOM |
| `-b 2048 -ub 512` | batch sizes; lower if you hit VRAM limits under load |
| `-t 8` | CPU threads; set to your physical core count |

If the container crashes with a CUDA out-of-memory error, reduce `-c` or `--moe-cache-mib` first.

## Verify GPU usage

```bash
watch -n1 nvidia-smi
```

You should see the `cyberfrost` container using your 4070's VRAM while generating.