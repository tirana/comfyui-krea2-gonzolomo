# syntax=docker/dockerfile:1

# torch for every variant (step 3) and for the SageAttention build below, one
# version for both so the compiled wheel matches the torch it runs with.
# torchvision 0.29.1 needs torch 2.14 or newer; torchaudio 2.11 pins no torch.
ARG TORCH_VERSION=2.14.1
ARG TORCHVISION_VERSION=0.29.1
ARG TORCHAUDIO_VERSION=2.11.0
# OPTIMIZED=1 (the RTX 3090/4090 variants) builds SageAttention 2 from source,
# for the GPUs TARGET_ARCH names (8.9 the RTX 4090; "8.6;8.9" the 3090 and
# 4090). Only the stage it names is built: sage-0 is the runtime image every
# build already pulls, so the other variants never pull the multi-GB CUDA devel
# image.
ARG OPTIMIZED=0
ARG TARGET_ARCH=8.9

FROM nvidia/cuda:13.0.3-runtime-ubuntu22.04 AS sage-0
RUN mkdir -p /wheels

# SageAttention 2 needs nvcc. Its setup.py takes the target from
# TORCH_CUDA_ARCH_LIST, so it builds on a runner with no GPU: TARGET_ARCH 8.9
# is the RTX 4090 (Ada, sm_89), 8.6 the RTX 3090 (Ampere, sm_86); a list builds
# the kernels for each. A wheel runs only on the GPUs it was built for.
# MAX_JOBS=2 keeps nvcc inside the runner's RAM.
FROM nvidia/cuda:13.0.3-devel-ubuntu22.04 AS sage-1
ARG TORCH_VERSION
ARG TARGET_ARCH
ARG SAGEATTENTION_REF=v2.2.0
ENV DEBIAN_FRONTEND=noninteractive \
    PIP_PREFER_BINARY=1 \
    TORCH_CUDA_ARCH_LIST="${TARGET_ARCH}" \
    MAX_JOBS=2 \
    EXT_PARALLEL=2 \
    NVCC_APPEND_FLAGS="--threads 2"
RUN apt-get update && apt-get install -y --no-install-recommends \
    git \
    python3 \
    python3-pip \
    python3-dev \
    build-essential \
    ninja-build \
    && rm -rf /var/lib/apt/lists/*
RUN pip install --no-cache-dir --upgrade pip && \
    pip install --no-cache-dir setuptools wheel ninja packaging && \
    pip install --no-cache-dir "torch==${TORCH_VERSION}" --index-url https://download.pytorch.org/whl/cu130
# setup.py passes -std=c++17 to nvcc and the host compiler, but the ATen headers
# of PyTorch 2.13 and later need C++20 ("C++20 or later compatible compiler is
# required to use ATen"); SageAttention fixed this only for SageAttention 3
# (PR #405), so the build raises the standard here.
RUN git clone --depth 1 --branch "$SAGEATTENTION_REF" https://github.com/thu-ml/SageAttention.git /tmp/SageAttention && \
    cd /tmp/SageAttention && \
    grep -q -- '-std=c++17' setup.py && \
    sed -i 's/-std=c++17/-std=c++20/g' setup.py && \
    python3 setup.py bdist_wheel --dist-dir /wheels

FROM sage-${OPTIMIZED} AS sage

FROM nvidia/cuda:13.0.3-runtime-ubuntu22.04

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    PIP_PREFER_BINARY=1 \
    TORCH_CUDA_ARCH_LIST="8.0;8.6;8.9;9.0;10.0;12.0"

# 1. System packages & Python. build-essential is for Triton: newer torch
# (some eager CUDA ops, e.g. the Qwen3-VL text encoder's RoPE, see
# pytorch/pytorch#196977) and comfy_kitchen's Triton backend (enabled since
# cu130) compile a C launcher on first use, and without a compiler that fails
# with "Failed to find C compiler".
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    git \
    curl \
    python3 \
    python3-pip \
    python3-dev \
    libgl1 \
    libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /workspace

# 2. Clone ComfyUI at a pinned release. Keep this on the latest published
# release (https://github.com/Comfy-Org/ComfyUI/releases/latest — a release,
# not just a newer tag) and bump it when a new one ships: an unpinned clone is
# a cached build layer, so builds could silently keep an old ComfyUI or pick up
# an unreleased change. Qwen Image 2.1 needs v0.37.0 or newer, MOSS Image
# v0.42.0 or newer, MiniMax H3 Image v0.45.0 or newer. Override for a one-off
# build with --build-arg COMFYUI_VERSION=vX.Y.Z.
ARG COMFYUI_VERSION=v0.46.0
RUN git clone --depth 1 --branch "$COMFYUI_VERSION" https://github.com/Comfy-Org/ComfyUI.git /workspace/ComfyUI

# 3. Install PyTorch from official index + ComfyUI dependencies
ARG TORCH_VERSION
ARG TORCHVISION_VERSION
ARG TORCHAUDIO_VERSION
RUN pip install --no-cache-dir --upgrade pip && \
    pip install --no-cache-dir "torch==${TORCH_VERSION}" "torchvision==${TORCHVISION_VERSION}" "torchaudio==${TORCHAUDIO_VERSION}" --index-url https://download.pytorch.org/whl/cu130 && \
    pip install --no-cache-dir -r /workspace/ComfyUI/requirements.txt && \
    pip install --no-cache-dir runpod websocket-client

# 3a. SageAttention 2 (OPTIMIZED=1): the wheel from the sage stage. No separate
# triton install: torch brings the one it needs.
# Mounted, not copied, so the other variants get no extra layer.
ARG OPTIMIZED
RUN --mount=type=bind,from=sage,source=/wheels,target=/tmp/wheels \
    if [ "$OPTIMIZED" = "1" ]; then \
        pip install --no-cache-dir /tmp/wheels/sageattention-*.whl && \
        python3 -c "import importlib.metadata as m; v = m.version('sageattention'); print('sageattention', v); assert v.startswith('2.'), v"; \
    fi

# 3b. Bytecode (OPTIMIZED=1), so a cold start skips compiling ComfyUI's Python.
RUN if [ "$OPTIMIZED" = "1" ]; then python3 -m compileall -q /workspace/ComfyUI; fi

# 4. Download the variant's models. The workflow's build matrix passes the
# URLs and file names (UNETS is space-separated "file|url" pairs, so one image
# can carry several UNETs; LORAS is the same, optional); the layers above are
# shared by every variant. Civitai downloads (civitai.com / civitai.red) need
# the CIVITAI_TOKEN secret; gated
# Hugging Face repos (e.g. black-forest-labs) need HF_TOKEN from an account
# that accepted the model's license. Public Hugging Face files work without it.
# get() retries and resumes: Civitai drops long transfers mid-file (curl exit 18),
# which otherwise fails the whole build.
ARG UNETS CLIP_URL CLIP_FILE VAE_URL VAE_FILE LORAS
RUN --mount=type=secret,id=CIVITAI_TOKEN,required=false \
    --mount=type=secret,id=HF_TOKEN,required=false \
    set -e; \
    for v in UNETS CLIP_URL CLIP_FILE VAE_URL VAE_FILE; do \
        eval "[ -n \"\$$v\" ]" || { echo "build arg $v is not set" >&2; exit 1; }; \
    done; \
    get() { curl -L -f --retry 5 --retry-all-errors --retry-delay 10 -C - "$@"; }; \
    dl() { \
        mkdir -p "$(dirname "$2")"; \
        case "$1" in \
            *civitai.*) get -H "Authorization: Bearer $(cat /run/secrets/CIVITAI_TOKEN)" "$1" -o "$2" ;; \
            *huggingface.co*) \
                if [ -s /run/secrets/HF_TOKEN ]; then \
                    get -H "Authorization: Bearer $(cat /run/secrets/HF_TOKEN)" "$1" -o "$2"; \
                else \
                    get "$1" -o "$2"; \
                fi ;; \
            *) get "$1" -o "$2" ;; \
        esac; \
    }; \
    for u in $UNETS; do \
        dl "${u#*|}" "/workspace/ComfyUI/models/unet/${u%%|*}"; \
    done; \
    dl "$CLIP_URL" "/workspace/ComfyUI/models/clip/$CLIP_FILE"; \
    dl "$VAE_URL" "/workspace/ComfyUI/models/vae/$VAE_FILE"; \
    for l in $LORAS; do \
        dl "${l#*|}" "/workspace/ComfyUI/models/loras/${l%%|*}"; \
    done

# 5. Copy Serverless Handler. COMFYUI_ARGS are ComfyUI's launch flags beyond
# --listen/--port/--disable-auto-launch (rpc_handler.py); an endpoint's own
# COMFYUI_ARGS environment variable replaces them without a rebuild.
ARG COMFYUI_ARGS="--reserve-vram 2"
ENV COMFYUI_ARGS="${COMFYUI_ARGS}"
COPY rpc_handler.py /workspace/rpc_handler.py

WORKDIR /workspace
CMD ["python3", "-u", "rpc_handler.py"]
