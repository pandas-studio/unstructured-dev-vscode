#!/usr/bin/env bash
set -Eeuo pipefail

backend="${1:-${UNSTRUCTURED_ACCELERATOR:-}}"
source_dir="${UNSTRUCTURED_SOURCE_DIR:-/workspace/unstructured}"

if [[ "${backend}" != "cpu" && "${backend}" != "cuda" ]]; then
  echo "Usage: unstructured-smoke-test <cpu|cuda>" >&2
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
command -v pdfinfo >/dev/null
command -v libreoffice >/dev/null
libreoffice --headless --version >/dev/null
tesseract --list-langs 2>&1 | grep -Fxq "eng"
tesseract --list-langs 2>&1 | grep -Fxq "kor"

BACKEND="${backend}" EXPECTED_CUDA_VERSION="${EXPECTED_CUDA_VERSION:-12.8}" python3.12 - <<'PY'
import importlib.metadata
import os

import torch

backend = os.environ["BACKEND"]
installed = {
    distribution.metadata["Name"].lower()
    for distribution in importlib.metadata.distributions()
    if distribution.metadata["Name"]
}
nvidia_packages = sorted(
    name
    for name in installed
    if name.startswith("nvidia-") or name == "triton" or "cuda" in name
)

if backend == "cpu":
    assert torch.version.cuda is None, torch.version.cuda
    assert not nvidia_packages, nvidia_packages
else:
    expected = os.environ["EXPECTED_CUDA_VERSION"]
    assert torch.version.cuda == expected, (torch.version.cuda, expected)

print(f"backend={backend} torch={torch.__version__} cuda={torch.version.cuda}")
PY

python3.12 - <<'PY'
from pathlib import Path

from unstructured.partition.pdf import partition_pdf

sample = Path("example-docs/rotated-page-90.pdf")
assert sample.is_file(), sample
elements = partition_pdf(filename=str(sample), strategy="fast", languages=["eng"])
assert elements, "PDF partition returned no elements"
PY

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
