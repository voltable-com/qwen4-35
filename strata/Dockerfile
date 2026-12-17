# Strata 0.2.32 CUDA, pinned. The image already contains the sm_89 engine.
# This layer only adds the Cyber-Frost fetch and the 8 GB launch flags.
FROM ghcr.io/niko1221/strata:0.2.32-cuda13@sha256:fd373ddaab5b4714d2b2b7788bd1f1286a8147ffba366c911df8d128f1dfdc20

COPY download.py /usr/local/bin/cyberfrost-strata-download.py
COPY entrypoint.sh /usr/local/bin/cyberfrost-strata-entrypoint.sh
RUN chmod 755 /usr/local/bin/cyberfrost-strata-entrypoint.sh

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/cyberfrost-strata-entrypoint.sh"]
CMD ["run"]
