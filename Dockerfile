# syntax=docker/dockerfile:1.7

ARG UBUNTU_VERSION=24.04
ARG UV_VERSION=0.12.1

FROM ghcr.io/astral-sh/uv:${UV_VERSION} AS uv
FROM ubuntu:${UBUNTU_VERSION} AS base

ARG TARGETARCH
ARG NB_UID=1000
ARG NB_GID=1000
ARG UNSTRUCTURED_REF=0.25.0
ARG UNSTRUCTURED_SHA=c38745b32f5302a38f61245214d77fafff59368f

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
    PATH=/opt/venv/bin:/usr/local/bin:/usr/bin:/bin

# System build and document-processing dependencies
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        bash \
        adduser \
        build-essential \
        ca-certificates \
        cmake \
        curl \
        ffmpeg \
        fontconfig \
        fonts-ubuntu \
        git \
        libgl1 \
        libglib2.0-0t64 \
        libheif1 \
        libmagic-dev \
        libopenjp2-7 \
        libreoffice \
        libxml2 \
        make \
        pkg-config \
        poppler-utils \
        python3.12 \
        python3.12-dev \
        python3.12-venv \
        tesseract-ocr \
        tesseract-ocr-eng \
        tesseract-ocr-kor \
        wget && \
    rm -rf /var/lib/apt/lists/* && \
    fc-cache -f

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
        /home/notebook-user/.cache/uv \
        /home/notebook-user/nltk_data \
        /opt/venv \
        /workspace

ENV HOME=/home/notebook-user \
    USER=notebook-user \
    PATH=/opt/venv/bin:/usr/local/bin:/usr/local/sbin:/usr/bin:/usr/sbin:/bin:/sbin

COPY --chmod=0755 scripts/install-environment.sh /usr/local/bin/unstructured-sync
COPY --chmod=0755 scripts/smoke-test.sh /usr/local/bin/unstructured-smoke-test

USER notebook-user
WORKDIR /workspace

RUN git clone --depth 1 --branch "${UNSTRUCTURED_REF}" \
        https://github.com/Unstructured-IO/unstructured.git "${UNSTRUCTURED_SOURCE_DIR}" && \
    actual_sha="$(git -C "${UNSTRUCTURED_SOURCE_DIR}" rev-parse HEAD)" && \
    if [ -n "${UNSTRUCTURED_SHA}" ] && [ "${actual_sha}" != "${UNSTRUCTURED_SHA}" ]; then \
        echo "Unstructured SHA mismatch: expected ${UNSTRUCTURED_SHA}, got ${actual_sha}" >&2; \
        exit 1; \
    fi

# A finite conversion creates LibreOffice's per-user profile. Calling only
# `soffice --headless` stays resident on Ubuntu and would stall the build.
RUN cp /etc/issue /tmp/libreoffice-init.txt && \
    timeout 30s libreoffice --headless --convert-to pdf \
        --outdir /tmp /tmp/libreoffice-init.txt >/dev/null && \
    test -f /tmp/libreoffice-init.pdf && \
    rm /tmp/libreoffice-init.txt /tmp/libreoffice-init.pdf

WORKDIR /workspace/unstructured

FROM base AS cpu
ENV UNSTRUCTURED_ACCELERATOR=cpu
RUN --mount=type=cache,target=/home/notebook-user/.cache/uv,uid=1000,gid=1000 \
    unstructured-sync cpu && unstructured-smoke-test cpu
CMD ["sleep", "infinity"]

FROM base AS cuda
ARG TARGETARCH
ENV UNSTRUCTURED_ACCELERATOR=cuda \
    EXPECTED_CUDA_VERSION=12.8
RUN if [ "${TARGETARCH}" != "amd64" ]; then \
        echo "CUDA 12.8 image supports linux/amd64 only; received ${TARGETARCH}." >&2; \
        exit 1; \
    fi
RUN --mount=type=cache,target=/home/notebook-user/.cache/uv,uid=1000,gid=1000 \
    unstructured-sync cuda && unstructured-smoke-test cuda
CMD ["sleep", "infinity"]
