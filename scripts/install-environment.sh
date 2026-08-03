#!/usr/bin/env bash
set -Eeuo pipefail

backend="${1:-}"
profile="${2:-${UNSTRUCTURED_PROFILE:-advanced}}"
source_dir="${UNSTRUCTURED_SOURCE_DIR:-/workspace/unstructured}"

if [[ "${backend}" != "cpu" && "${backend}" != "cuda" ]]; then
  echo "Usage: unstructured-sync <cpu|cuda> [slim|basic|advanced]" >&2
  exit 2
fi

if [[ "${profile}" != "slim" && "${profile}" != "basic" && "${profile}" != "advanced" ]]; then
  echo "Unknown installation profile: ${profile}. Choose slim, basic, or advanced." >&2
  exit 2
fi

if [[ ! -f "${source_dir}/pyproject.toml" || ! -f "${source_dir}/uv.lock" ]]; then
  echo "Unstructured source is missing from ${source_dir}." >&2
  exit 1
fi

cd "${source_dir}"
architecture="$(uname -m)"
easyocr_version="${EASYOCR_VERSION:-1.7.2}"
doclayout_yolo_version="${DOCLAYOUT_YOLO_VERSION:-0.0.4}"
enable_agpl_models="${UNSTRUCTURED_ENABLE_AGPL_MODELS:-false}"

case "${enable_agpl_models,,}" in
  1 | true | yes | on)
    agpl_models_enabled=true
    ;;
  0 | false | no | off | "")
    agpl_models_enabled=false
    ;;
  *)
    echo "UNSTRUCTURED_ENABLE_AGPL_MODELS must be true or false." >&2
    exit 2
    ;;
esac

if [[ "${agpl_models_enabled}" == "true" && "${profile}" != "advanced" ]]; then
  echo "AGPL model extensions require the advanced profile." >&2
  exit 2
fi

case "${profile}" in
  slim)
    profile_arguments=(--locked --no-default-groups)
    requires_torch=false
    ;;
  basic)
    profile_arguments=(
      --locked
      --no-default-groups
      --extra csv
      --extra docx
      --extra md
      --extra pdf
      --extra pptx
      --extra xlsx
      --group dev
      --group lint
      --group test
    )
    requires_torch=true
    ;;
  advanced)
    profile_arguments=(--locked --all-extras --all-groups)
    requires_torch=true
    ;;
esac

sync_selected_profile() {
  env -u UV_NO_SYNC uv sync "${profile_arguments[@]}"
}

install_profile_extensions() {
  if [[ "${profile}" == "advanced" ]]; then
    # EasyOCR is not part of the pinned upstream project. Keep this container
    # extension exact and install it only after the selected Torch backend.
    extension_packages=("easyocr==${easyocr_version}")
    if [[ "${agpl_models_enabled}" == "true" ]]; then
      extension_packages+=("doclayout-yolo==${doclayout_yolo_version}")
    fi
    env -u UV_NO_SYNC uv pip install \
      --python "${UV_PROJECT_ENVIRONMENT:-/opt/venv}/bin/python" \
      "${extension_packages[@]}"
  fi
}

if [[ "${backend}" == "cuda" ]]; then
  if [[ "${profile}" == "slim" ]]; then
    echo "The slim profile has no local ML dependencies; use the CPU backend." >&2
    exit 2
  fi
  if [[ "${architecture}" != "x86_64" ]]; then
    echo "CUDA 12.8 dependencies support x86_64 only; received ${architecture}." >&2
    exit 1
  fi
  sync_selected_profile
  install_profile_extensions
  exit 0
fi

if [[ "${architecture}" == "aarch64" || "${architecture}" == "arm64" ]]; then
  # The upstream Linux ARM64 lock resolves PyTorch's native CPU wheels and has
  # no NVIDIA runtime dependencies.
  sync_selected_profile
  install_profile_extensions
  exit 0
fi

if [[ "${architecture}" != "x86_64" ]]; then
  echo "CPU dependencies support x86_64 and aarch64; received ${architecture}." >&2
  exit 1
fi

readarray -t lock_details < <(
  python3.12 - <<'PY'
import tomllib

with open("uv.lock", "rb") as lock_file:
    lock = tomllib.load(lock_file)

for package_name in ("torch", "torchvision"):
    versions = sorted(
        {package["version"] for package in lock["package"] if package["name"] == package_name}
    )
    if len(versions) != 1:
        raise SystemExit(f"Expected one locked {package_name} version, found {versions}")
    print(versions[0].split("+", 1)[0])

for package in lock["package"]:
    name = package["name"]
    if name.startswith("nvidia-") or name == "triton" or "cuda" in name:
        print(f"skip:{name}")
PY
)

torch_version="${lock_details[0]}"
torchvision_version="${lock_details[1]}"
# openai-whisper declares triton as a mandatory dependency on Linux x86_64.
# Omitting both packages is required for a genuinely CPU-only environment.
skip_packages=(openai-whisper)
if [[ "${requires_torch}" == "true" ]]; then
  skip_packages+=(torch torchvision)
fi
for detail in "${lock_details[@]:2}"; do
  skip_packages+=("${detail#skip:}")
done

sync_arguments=("${profile_arguments[@]}")
for package in "${skip_packages[@]}"; do
  sync_arguments+=(--no-install-package "${package}")
done

# Install every selected upstream dependency except the CUDA-backed PyTorch
# distributions and openai-whisper, then add the exact CPU wheels. This leaves
# pyproject.toml and uv.lock untouched while avoiding NVIDIA/CUDA/Triton.
env -u UV_NO_SYNC uv sync "${sync_arguments[@]}"
if [[ "${requires_torch}" == "true" ]]; then
  env -u UV_NO_SYNC uv pip install \
    --python "${UV_PROJECT_ENVIRONMENT:-/opt/venv}/bin/python" \
    --index "pytorch-cpu=https://download.pytorch.org/whl/cpu" \
    "torch==${torch_version}+cpu" \
    "torchvision==${torchvision_version}+cpu"
fi
install_profile_extensions
