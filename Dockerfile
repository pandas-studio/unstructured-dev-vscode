# syntax=docker/dockerfile:1.7

ARG UBUNTU_VERSION=24.04
ARG UV_VERSION=0.12.1

FROM ghcr.io/astral-sh/uv:${UV_VERSION} AS uv
FROM scratch AS repository-licenses
COPY LICENSE THIRD_PARTY_NOTICES.md /

FROM ubuntu:${UBUNTU_VERSION} AS common
ARG TARGETARCH
ARG NB_UID=1000
ARG NB_GID=1000
ARG UNSTRUCTURED_REF=0.25.0
ARG UNSTRUCTURED_SHA=c38745b32f5302a38f61245214d77fafff59368f
ARG EASYOCR_VERSION=1.7.2

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    UV_CACHE_DIR=/home/notebook-user/.cache/uv \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_NO_SYNC=1 \
    UV_PROJECT_ENVIRONMENT=/opt/venv \
    UV_PYTHON_DOWNLOADS=never \
    NLTK_DATA=/home/notebook-user/nltk_data \
    OMP_NUM_THREADS=2 \
    MALLOC_TRIM_THRESHOLD_=100000 \
    UNSTRUCTURED_SOURCE_DIR=/workspace/unstructured \
    UNSTRUCTURED_REF=${UNSTRUCTURED_REF} \
    UNSTRUCTURED_SHA=${UNSTRUCTURED_SHA} \
    EASYOCR_VERSION=${EASYOCR_VERSION} \
    HF_HOME=/home/notebook-user/.cache/models/huggingface \
    EASYOCR_MODULE_PATH=/home/notebook-user/.cache/models/easyocr \
    OCR_AGENT_MODULES_WHITELIST=unstructured.partition.utils.ocr_models.tesseract_ocr,unstructured.partition.utils.ocr_models.paddle_ocr,unstructured.partition.utils.ocr_models.google_vision_ocr,unstructured_dev.ocr_models.easyocr \
    PYTHONPATH=/opt/unstructured-dev/python \
    PATH=/opt/venv/bin:/usr/local/bin:/usr/bin:/bin

# Common build and editor dependencies shared by every profile
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        bash \
        adduser \
        build-essential \
        ca-certificates \
        cmake \
        curl \
        git \
        libgl1 \
        libglib2.0-0t64 \
        libmagic-dev \
        libxml2 \
        make \
        pkg-config \
        python3.12 \
        python3.12-dev \
        python3.12-venv \
        wget && \
    rm -rf /var/lib/apt/lists/*

COPY --from=uv /uv /uvx /usr/local/bin/

RUN existing_group="$(getent group "${NB_GID}" | cut -d: -f1 || true)" && \
    if [ -n "${existing_group}" ]; then \
        /usr/sbin/groupmod --new-name notebook-user "${existing_group}"; \
    else \
        /usr/sbin/groupadd --gid "${NB_GID}" notebook-user; \
    fi && \
    existing_user="$(getent passwd "${NB_UID}" | cut -d: -f1 || true)" && \
    if [ -n "${existing_user}" ]; then \
        /usr/sbin/usermod --login notebook-user --home /home/notebook-user \
            --move-home --shell /bin/bash "${existing_user}"; \
    else \
        /usr/sbin/useradd --uid "${NB_UID}" --gid "${NB_GID}" \
            --create-home --shell /bin/bash notebook-user; \
    fi && \
    /usr/sbin/usermod --gid "${NB_GID}" notebook-user && \
    chown -R notebook-user:notebook-user /home/notebook-user && \
    install -d -o notebook-user -g notebook-user \
        /home/notebook-user/.cache \
        /home/notebook-user/.cache/models \
        /home/notebook-user/.cache/uv \
        /home/notebook-user/nltk_data \
        /opt/venv \
        /workspace

ENV HOME=/home/notebook-user \
    USER=notebook-user \
    PATH=/opt/venv/bin:/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin:/bin:/sbin

COPY --chmod=0755 scripts/install-environment.sh /usr/local/bin/unstructured-sync
COPY --chmod=0755 scripts/smoke-test.sh /usr/local/bin/unstructured-smoke-test
COPY --chmod=0755 scripts/model_quality_benchmark.py /usr/local/bin/unstructured-model-benchmark
COPY python/ /opt/unstructured-dev/python/
COPY benchmarks/model-quality/ /opt/unstructured-dev/benchmarks/model-quality/

USER notebook-user
WORKDIR /workspace

RUN git clone --depth 1 --branch "${UNSTRUCTURED_REF}" \
        https://github.com/Unstructured-IO/unstructured.git "${UNSTRUCTURED_SOURCE_DIR}" && \
    actual_sha="$(git -C "${UNSTRUCTURED_SOURCE_DIR}" rev-parse HEAD)" && \
    if [ -n "${UNSTRUCTURED_SHA}" ] && [ "${actual_sha}" != "${UNSTRUCTURED_SHA}" ]; then \
        echo "Unstructured SHA mismatch: expected ${UNSTRUCTURED_SHA}, got ${actual_sha}" >&2; \
        exit 1; \
    fi

WORKDIR /workspace/unstructured

FROM common AS system-slim

FROM common AS system-basic
USER root
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        fontconfig \
        fonts-ubuntu \
        libheif1 \
        libopenjp2-7 \
        poppler-utils \
        tesseract-ocr \
        tesseract-ocr-eng \
        tesseract-ocr-kor && \
    rm -rf /var/lib/apt/lists/* && \
    fc-cache -f
USER notebook-user

FROM system-basic AS system-advanced
USER root
RUN apt-get update && \
    apt-get install -y --no-install-recommends ffmpeg libreoffice && \
    rm -rf /var/lib/apt/lists/*
USER notebook-user

# A finite conversion creates LibreOffice's per-user profile. Calling only
# `soffice --headless` stays resident on Ubuntu and would stall the build.
RUN cp /etc/issue /tmp/libreoffice-init.txt && \
    timeout 30s libreoffice --headless --convert-to pdf \
        --outdir /tmp /tmp/libreoffice-init.txt >/dev/null && \
    test -f /tmp/libreoffice-init.pdf && \
    rm /tmp/libreoffice-init.txt /tmp/libreoffice-init.pdf

FROM system-slim AS cpu-slim
ARG UNSTRUCTURED_ENABLE_AGPL_MODELS=false
ENV UNSTRUCTURED_ACCELERATOR=cpu \
    UNSTRUCTURED_PROFILE=slim \
    UNSTRUCTURED_ENABLE_AGPL_MODELS=${UNSTRUCTURED_ENABLE_AGPL_MODELS}
RUN --mount=type=cache,target=/home/notebook-user/.cache/uv,uid=1000,gid=1000 \
    unstructured-sync cpu slim && unstructured-smoke-test cpu slim
COPY --from=repository-licenses /LICENSE /THIRD_PARTY_NOTICES.md /usr/share/doc/unstructured-dev/
LABEL org.opencontainers.image.title="Unstructured development environment" \
    org.opencontainers.image.source="https://github.com/pandas-studio/unstructured-dev-vscode" \
    org.opencontainers.image.licenses="Apache-2.0"
CMD ["sleep", "infinity"]

FROM system-basic AS cpu-basic
ARG UNSTRUCTURED_ENABLE_AGPL_MODELS=false
ENV UNSTRUCTURED_ACCELERATOR=cpu \
    UNSTRUCTURED_PROFILE=basic \
    UNSTRUCTURED_ENABLE_AGPL_MODELS=${UNSTRUCTURED_ENABLE_AGPL_MODELS}
RUN --mount=type=cache,target=/home/notebook-user/.cache/uv,uid=1000,gid=1000 \
    unstructured-sync cpu basic && unstructured-smoke-test cpu basic
COPY --from=repository-licenses /LICENSE /THIRD_PARTY_NOTICES.md /usr/share/doc/unstructured-dev/
LABEL org.opencontainers.image.title="Unstructured development environment" \
    org.opencontainers.image.source="https://github.com/pandas-studio/unstructured-dev-vscode" \
    org.opencontainers.image.licenses="Apache-2.0"
CMD ["sleep", "infinity"]

FROM system-advanced AS cpu-advanced
ARG DOCLAYOUT_YOLO_VERSION=0.0.4
ARG UNSTRUCTURED_ENABLE_AGPL_MODELS=false
ENV UNSTRUCTURED_ACCELERATOR=cpu \
    UNSTRUCTURED_PROFILE=advanced \
    DOCLAYOUT_YOLO_VERSION=${DOCLAYOUT_YOLO_VERSION} \
    UNSTRUCTURED_ENABLE_AGPL_MODELS=${UNSTRUCTURED_ENABLE_AGPL_MODELS}
RUN --mount=type=cache,target=/home/notebook-user/.cache/uv,uid=1000,gid=1000 \
    unstructured-sync cpu advanced && unstructured-smoke-test cpu advanced
COPY --from=repository-licenses /LICENSE /THIRD_PARTY_NOTICES.md /usr/share/doc/unstructured-dev/
LABEL org.opencontainers.image.title="Unstructured development environment" \
    org.opencontainers.image.source="https://github.com/pandas-studio/unstructured-dev-vscode" \
    org.opencontainers.image.licenses="Apache-2.0"
CMD ["sleep", "infinity"]

FROM system-slim AS cuda-slim
ARG UNSTRUCTURED_ENABLE_AGPL_MODELS=false
ENV UNSTRUCTURED_ENABLE_AGPL_MODELS=${UNSTRUCTURED_ENABLE_AGPL_MODELS}
RUN echo "The slim profile supports the CPU backend only." >&2; exit 2

FROM system-basic AS cuda-basic
ARG TARGETARCH
ARG UNSTRUCTURED_ENABLE_AGPL_MODELS=false
ENV UNSTRUCTURED_ACCELERATOR=cuda \
    UNSTRUCTURED_PROFILE=basic \
    UNSTRUCTURED_ENABLE_AGPL_MODELS=${UNSTRUCTURED_ENABLE_AGPL_MODELS} \
    EXPECTED_CUDA_VERSION=12.8
RUN if [ "${TARGETARCH}" != "amd64" ]; then \
        echo "CUDA 12.8 image supports linux/amd64 only; received ${TARGETARCH}." >&2; \
        exit 1; \
    fi
RUN --mount=type=cache,target=/home/notebook-user/.cache/uv,uid=1000,gid=1000 \
    unstructured-sync cuda basic && unstructured-smoke-test cuda basic
COPY --from=repository-licenses /LICENSE /THIRD_PARTY_NOTICES.md /usr/share/doc/unstructured-dev/
LABEL org.opencontainers.image.title="Unstructured development environment" \
    org.opencontainers.image.source="https://github.com/pandas-studio/unstructured-dev-vscode" \
    org.opencontainers.image.licenses="Apache-2.0"
CMD ["sleep", "infinity"]

FROM system-advanced AS cuda-advanced
ARG TARGETARCH
ARG DOCLAYOUT_YOLO_VERSION=0.0.4
ARG UNSTRUCTURED_ENABLE_AGPL_MODELS=false
ENV UNSTRUCTURED_ACCELERATOR=cuda \
    UNSTRUCTURED_PROFILE=advanced \
    DOCLAYOUT_YOLO_VERSION=${DOCLAYOUT_YOLO_VERSION} \
    UNSTRUCTURED_ENABLE_AGPL_MODELS=${UNSTRUCTURED_ENABLE_AGPL_MODELS} \
    EXPECTED_CUDA_VERSION=12.8
RUN if [ "${TARGETARCH}" != "amd64" ]; then \
        echo "CUDA 12.8 image supports linux/amd64 only; received ${TARGETARCH}." >&2; \
        exit 1; \
    fi
RUN --mount=type=cache,target=/home/notebook-user/.cache/uv,uid=1000,gid=1000 \
    unstructured-sync cuda advanced && unstructured-smoke-test cuda advanced
COPY --from=repository-licenses /LICENSE /THIRD_PARTY_NOTICES.md /usr/share/doc/unstructured-dev/
LABEL org.opencontainers.image.title="Unstructured development environment" \
    org.opencontainers.image.source="https://github.com/pandas-studio/unstructured-dev-vscode" \
    org.opencontainers.image.licenses="Apache-2.0"
CMD ["sleep", "infinity"]

# Preserve the original public build-target names for existing automation.
FROM cpu-advanced AS cpu
FROM cuda-advanced AS cuda
