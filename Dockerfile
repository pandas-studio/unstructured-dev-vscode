###############################################################################
# Stage 1: Builder — install build dependencies and Python packages
###############################################################################
FROM ubuntu:22.04 AS builder

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHON=python3.10 \
    VENV_PATH=/home/notebook-user/venv
ENV PATH="$VENV_PATH/bin:$PATH"

RUN useradd -ms /bin/bash notebook-user

# Build-time dependencies (not included in final image)
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    python3.10 \
    python3.10-dev \
    python3-pip \
    python3.10-venv \
    git \
    build-essential \
    libtesseract-dev \
    libmagic-dev \
    libgl1-mesa-dev \
    libglib2.0-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /workspace
USER notebook-user

RUN python3.10 -m venv $VENV_PATH

# Install only the document format extras actually used in the course
RUN pip install --no-cache-dir \
    "unstructured[pdf,docx,pptx,xlsx,md,txt,html]" \
    unstructured-inference

# Download NLTK data
RUN mkdir -p /home/notebook-user/nltk_data && \
    python3 -m nltk.downloader -d /home/notebook-user/nltk_data \
    punkt averaged_perceptron_tagger

###############################################################################
# Stage 2: Runtime — minimal image with only runtime dependencies
###############################################################################
FROM ubuntu:22.04 AS runtime

ENV DEBIAN_FRONTEND=noninteractive \
    NLTK_DATA=/home/notebook-user/nltk_data \
    PYTHON=python3.10 \
    VENV_PATH=/home/notebook-user/venv \
    TESSDATA_PREFIX=/usr/local/share/tessdata \
    OMP_NUM_THREADS=2 \
    MALLOC_TRIM_THRESHOLD_=100000
ENV PATH="$VENV_PATH/bin:$PATH"

RUN useradd -ms /bin/bash notebook-user && \
    mkdir -p /workspace && \
    chown -R notebook-user:notebook-user /workspace

# Runtime-only system packages (no build-essential, no *-dev)
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    python3.10 \
    python3.10-venv \
    wget \
    libmagic1 \
    poppler-utils \
    tesseract-ocr \
    tesseract-ocr-eng \
    tesseract-ocr-kor \
    pandoc \
    libgl1-mesa-glx \
    libglib2.0-0 \
    fonts-ubuntu \
    fontconfig \
    libheif1 \
    && rm -rf /var/lib/apt/lists/*

RUN fc-cache -fv

# Copy tessdata to expected location
RUN if [ ! -f /usr/local/share/tessdata/eng.traineddata ]; then \
        if [ -f /usr/share/tesseract-ocr/4.00/tessdata/eng.traineddata ]; then \
            mkdir -p /usr/local/share/tessdata && \
            cp /usr/share/tesseract-ocr/4.00/tessdata/eng.traineddata /usr/local/share/tessdata/; \
        fi; \
    fi; \
    if [ ! -f /usr/local/share/tessdata/kor.traineddata ]; then \
        if [ -f /usr/share/tesseract-ocr/4.00/tessdata/kor.traineddata ]; then \
            mkdir -p /usr/local/share/tessdata && \
            cp /usr/share/tesseract-ocr/4.00/tessdata/kor.traineddata /usr/local/share/tessdata/; \
        fi; \
    fi

# Copy venv and NLTK data from builder
COPY --from=builder /home/notebook-user/venv /home/notebook-user/venv
COPY --from=builder /home/notebook-user/nltk_data /home/notebook-user/nltk_data

WORKDIR /workspace
USER notebook-user

CMD ["/bin/bash"]