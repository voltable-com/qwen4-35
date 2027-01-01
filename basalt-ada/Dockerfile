# Basalt-Ada v0.12.0-ada.3 runtime for the RTX 4070 Laptop (sm_89).
# The engine archive is fetched on first start into the engine volume.
FROM nvidia/cuda:13.0.2-runtime-ubuntu24.04

# Ubuntu 24.04 FFmpeg 6 shared libraries. Basalt loads these at start for video.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl python3 python3-venv tar xz-utils \
      libavcodec60 libavformat60 libavutil58 libswscale7 \
 && rm -rf /var/lib/apt/lists/* \
 && curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin sh

COPY download.py /usr/local/bin/cyberfrost-basalt-download.py
COPY entrypoint.sh /usr/local/bin/cyberfrost-basalt-entrypoint.sh
RUN chmod 755 /usr/local/bin/cyberfrost-basalt-entrypoint.sh /usr/local/bin/cyberfrost-basalt-download.py

ENTRYPOINT ["/usr/local/bin/cyberfrost-basalt-entrypoint.sh"]
