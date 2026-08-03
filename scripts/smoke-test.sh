#!/usr/bin/env bash
set -Eeuo pipefail

backend="${1:-${UNSTRUCTURED_ACCELERATOR:-}}"
profile="${2:-${UNSTRUCTURED_PROFILE:-advanced}}"
source_dir="${UNSTRUCTURED_SOURCE_DIR:-/workspace/unstructured}"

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

python3.12 - <<'PY'
import sys

assert sys.version_info[:2] == (3, 12), sys.version
from unstructured.partition.text import partition_text

elements = partition_text(text="Unstructured Docker smoke test")
assert elements and "Docker smoke test" in str(elements[0])
PY

uv pip check

PROFILE="${profile}" BACKEND="${backend}" \
  EXPECTED_CUDA_VERSION="${EXPECTED_CUDA_VERSION:-12.8}" python3.12 - <<'PY'
import importlib.metadata
import os
import platform
import re

profile = os.environ["PROFILE"]
backend = os.environ["BACKEND"]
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
    required.update({"unstructured-ingest", "unstructured-paddleocr"})
    if not (backend == "cpu" and platform.machine() == "x86_64"):
        required.add("openai-whisper")

missing = sorted(required - installed)
assert not missing, missing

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
