#!/usr/bin/env bash
set -Eeuo pipefail

backend="${1:-${UNSTRUCTURED_ACCELERATOR:-}}"
profile="${2:-${UNSTRUCTURED_PROFILE:-advanced}}"
source_dir="${UNSTRUCTURED_SOURCE_DIR:-/workspace/unstructured}"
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

if [[ "${backend}" != "cpu" && "${backend}" != "cuda" ]]; then
  echo "Usage: unstructured-smoke-test <cpu|cuda> [slim|basic|advanced]" >&2
  exit 2
fi

if [[ "${profile}" != "slim" && "${profile}" != "basic" && "${profile}" != "advanced" ]]; then
  echo "Unknown installation profile: ${profile}." >&2
  exit 2
fi

if [[ "${backend}" == "cuda" && "${profile}" == "slim" ]]; then
  echo "The slim profile supports the CPU backend only." >&2
  exit 2
fi

cd "${source_dir}"

UNSTRUCTURED_PROFILE="${profile}" \
  python3.12 -m unstructured_dev.model_selection >/dev/null
command -v unstructured-model-benchmark >/dev/null
unstructured-model-benchmark --list-models >/dev/null

python3.12 - <<'PY'
import sys

assert sys.version_info[:2] == (3, 12), sys.version
from unstructured.partition.text import partition_text

elements = partition_text(text="Unstructured Docker smoke test")
assert elements and "Docker smoke test" in str(elements[0])
PY

uv pip check

PROFILE="${profile}" BACKEND="${backend}" AGPL_MODELS_ENABLED="${agpl_models_enabled}" \
  EXPECTED_CUDA_VERSION="${EXPECTED_CUDA_VERSION:-12.8}" python3.12 - <<'PY'
import importlib.metadata
import os
import platform
import re

profile = os.environ["PROFILE"]
backend = os.environ["BACKEND"]
agpl_models_enabled = os.environ["AGPL_MODELS_ENABLED"] == "true"
installed = {
    re.sub(r"[-_.]+", "-", distribution.metadata["Name"].lower())
    for distribution in importlib.metadata.distributions()
    if distribution.metadata["Name"]
}
nvidia_packages = sorted(
    name
    for name in installed
    if name.startswith("nvidia-") or name == "triton" or "cuda" in name
)

required = set()
if profile in {"basic", "advanced"}:
    required.update(
        {
            "markdown",
            "openpyxl",
            "pandas",
            "python-docx",
            "python-pptx",
            "unstructured-inference",
            "unstructured-pytesseract",
        }
    )
if profile == "advanced":
    required.update(
        {
            "easyocr",
            "ninja",
            "python-bidi",
            "unstructured-ingest",
            "unstructured-paddleocr",
        }
    )
    if platform.machine() not in {"aarch64", "arm64"}:
        required.add("paddlepaddle")
    if not (backend == "cpu" and platform.machine() == "x86_64"):
        required.add("openai-whisper")
    if agpl_models_enabled:
        required.update({"doclayout-yolo", "seaborn", "thop"})

missing = sorted(required - installed)
assert not missing, missing
if not agpl_models_enabled:
    assert "doclayout-yolo" not in installed, "AGPL package installed without opt-in"

if backend == "cpu":
    assert not nvidia_packages, nvidia_packages
    if profile == "slim":
        assert "torch" not in installed, "slim must not install torch"
        print(f"backend={backend} profile={profile} torch=not-installed cuda=None")
    else:
        import torch

        assert torch.version.cuda is None, torch.version.cuda
        print(
            f"backend={backend} profile={profile} "
            f"torch={torch.__version__} cuda={torch.version.cuda}"
        )
else:
    import torch

    expected = os.environ["EXPECTED_CUDA_VERSION"]
    assert torch.version.cuda == expected, (torch.version.cuda, expected)
    print(
        f"backend={backend} profile={profile} "
        f"torch={torch.__version__} cuda={torch.version.cuda}"
    )
PY

if [[ "${profile}" != "slim" ]]; then
  command -v pdfinfo >/dev/null
  tesseract --list-langs 2>&1 | grep -Fxq "eng"
  tesseract --list-langs 2>&1 | grep -Fxq "kor"

  python3.12 - <<'PY'
from pathlib import Path

from unstructured.partition.pdf import partition_pdf

sample = Path("example-docs/rotated-page-90.pdf")
assert sample.is_file(), sample
elements = partition_pdf(filename=str(sample), strategy="fast", languages=["eng"])
assert elements, "PDF partition returned no elements"
PY
fi

if [[ "${profile}" == "advanced" ]]; then
  command -v ffmpeg >/dev/null
  command -v libreoffice >/dev/null
  libreoffice --headless --version >/dev/null
  python3.12 - <<'PY'
from unstructured.partition.utils.constants import OCR_AGENT_MODULES_WHITELIST
from unstructured.partition.utils.ocr_models.ocr_interface import OCRAgent
from unstructured_dev.ocr_models.easyocr import OCRAgentEasyOCR, easyocr_languages

assert issubclass(OCRAgentEasyOCR, OCRAgent)
assert "unstructured_dev.ocr_models.easyocr" in OCR_AGENT_MODULES_WHITELIST
assert easyocr_languages("kor+eng") == ["ko", "en"]
PY
fi

if [[ "${profile}" == "advanced" && "${agpl_models_enabled}" == "true" ]]; then
  python3.12 - <<'PY'
from unstructured_inference.models import base
from unstructured_dev.layout_models.doclayout_yolo import (
    MODEL_NAME,
    UnstructuredDocLayoutYoloModel,
    register_doclayout_yolo,
)

register_doclayout_yolo()
assert base.model_class_map[MODEL_NAME] is UnstructuredDocLayoutYoloModel
assert base.model_config_map[MODEL_NAME]["revision"]
PY
fi

if [[ -n "${UNSTRUCTURED_SHA:-}" ]]; then
  actual_sha="$(git rev-parse HEAD)"
  if [[ "${actual_sha}" != "${UNSTRUCTURED_SHA}" ]]; then
    echo "Unstructured SHA mismatch: expected ${UNSTRUCTURED_SHA}, got ${actual_sha}" >&2
    exit 1
  fi
fi

if [[ -n "$(git status --porcelain)" ]]; then
  echo "The upstream source tree was modified during installation or smoke testing:" >&2
  git status --short >&2
  exit 1
fi
