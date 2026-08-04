# Unstructured 개발 환경

[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)

Docker 안에 [Unstructured](https://github.com/Unstructured-IO/unstructured) 공식 소스를 설치하는 VS Code 개발 환경입니다. `slim`, `basic`, `advanced` 설치 프로필과 CPU 또는 CUDA 12.8 backend를 선택할 수 있습니다.

## 기본 구성

- Ubuntu 24.04, Python 3.12, uv 0.12.1
- Unstructured 0.25.0 (`c38745b32f5302a38f61245214d77fafff59368f`)
- 공식 `uv.lock` 기반의 재현 가능한 프로필별 개발 환경
- 프로필별 문서 도구: 영문·한글 Tesseract OCR과 Poppler(`basic` 이상), EasyOCR·LibreOffice·FFmpeg(`advanced`)
- AGPL-3.0 DocLayout-YOLO 추론 패키지는 기본 이미지에서 제외되며 명시적 opt-in 시에만 설치
- `/workspace/unstructured` 소스를 보존하는 Docker named volume
- Hugging Face·EasyOCR weight를 재사용하는 별도 model-cache volume
- CPU `linux/amd64`, `linux/arm64` 및 CUDA 12.8 `linux/amd64` 빌드

## 설치 프로필 선택

| 프로필 | 주요 포함 범위 | 제외 범위 | backend | 권장 호스트 RAM |
|---|---|---|---|---:|
| `slim` | Core, TXT, HTML, XML, Email | PDF·Office·OCR·로컬 ML·ingest | CPU만 | 8GB |
| `basic` | CSV, DOCX, Markdown, PDF/Image, PPTX, XLSX, Tesseract OCR, test/dev/lint | Audio, cloud ingest 전체, EasyOCR, PaddleOCR, DocLayout-YOLO | CPU 또는 CUDA | 8GB 이상 |
| `advanced` | 모든 extras와 dependency groups, Audio, ingest, Hugging Face, EasyOCR, PaddleOCR | DocLayout-YOLO 추론 패키지는 AGPL-3.0 opt-in, CPU amd64에서 Whisper 제외 | CPU 또는 CUDA | 16GB 이상 |

기본값은 기존 동작과 호환되는 `advanced`입니다. 대부분의 문서 처리 개발에는 `basic`, 텍스트 중심 작업이나 디스크·메모리가 제한된 환경에는 `slim`을 권장합니다. `hi_res` PDF 처리는 `basic` 이상이 필요합니다.

macOS/Linux에서 일회성으로 선택합니다.

```bash
UNSTRUCTURED_PROFILE=basic docker compose up -d --build
```

Windows PowerShell에서는 다음과 같이 실행합니다.

```powershell
$env:UNSTRUCTURED_PROFILE = "basic"
docker compose up -d --build
```

선택을 유지하려면 예제 설정을 복사한 뒤 `.env`의 값을 변경합니다.

```bash
cp .env.example .env
docker compose up -d --build
```

현재 프로필은 다음 명령으로 확인합니다.

```bash
docker compose exec unstructured-dev printenv UNSTRUCTURED_PROFILE
docker compose exec unstructured-dev unstructured-smoke-test cpu
```

프로필별 세부 패키지, 선택 기준과 복구 방법은 [설치 프로필 가이드](docs/installation-profiles.md)를 참고하세요.

## OCR 및 Layout 모델 선택

`basic` 이상에서는 설치 프로필과 별도로 실행 모델을 선택할 수 있습니다.

```dotenv
UNSTRUCTURED_OCR_MODEL=tesseract
UNSTRUCTURED_LAYOUT_MODEL=yolox_tiny
```

- OCR: `tesseract`, `easyocr`(`advanced`), `paddle`(`advanced` Linux amd64만), `google`(외부 인증 필요)
- Layout: 내장 `yolox`, `yolox_tiny`, `yolox_quantized`, `detectron2_onnx`, `detectron2_quantized`, `detectron2_mask_rcnn`; AGPL-3.0 추론 패키지 opt-in `doclayout_yolo`
- `auto`: `slim`은 모델 없음, `basic`/`advanced`는 Tesseract + YOLOX

DocLayout-YOLO는 `advanced`에도 기본 설치되지 않습니다. 추론 코드와 Python 패키지는 AGPL-3.0이며, 런타임에 다운로드하는 체크포인트는 별도 모델 카드의 조건을 따릅니다. 두 조건을 검토한 경우에만 이미지를 다시 빌드합니다.

```bash
UNSTRUCTURED_PROFILE=advanced \
UNSTRUCTURED_ENABLE_AGPL_MODELS=true \
docker compose up -d --build
```

이후 `.env`에서 `UNSTRUCTURED_LAYOUT_MODEL=doclayout_yolo`를 선택할 수 있습니다. opt-in을 제거해 다시 빌드하면 스모크 테스트가 이미지에 `doclayout-yolo` 패키지가 없음을 확인합니다.

두 값을 일관되게 적용하는 Python wrapper와 CER/WER·IoU/F1 기반 모델별 품질 비교 방법은 [모델 선택 및 품질 비교 가이드](docs/model-selection-and-quality.md)를 참고하세요.

```bash
docker compose exec unstructured-dev \
  unstructured-model-benchmark \
  --ocr-agents tesseract \
  --layout-models yolox,yolox_quantized \
  --allow-downloads \
  --runs 1
```

## 운영체제별 선택

| 운영체제 | CPU | CUDA 12.8 | 준비 사항 |
|---|---:|---:|---|
| macOS Intel/Apple Silicon | 지원 | 미지원 | Docker Desktop, Linux containers |
| Windows 10/11 | 지원 | 조건부 지원 | Docker Desktop와 WSL2. CUDA는 NVIDIA GPU와 최신 드라이버 필요 |
| Linux amd64/arm64 | 지원 | amd64만 지원 | Docker Engine과 Compose plugin. CUDA는 NVIDIA 드라이버와 Container Toolkit 필요 |

Docker와 Docker Compose가 필요합니다. RAM은 최소 8GB, 16GB 이상을 권장합니다. `hi_res` 전략은 ML 모델 로딩에 약 4GB 이상을 사용할 수 있습니다.

CUDA 실행에는 `gpus: all`을 지원하는 Docker Compose 2.30 이상이 필요합니다. macOS Docker Desktop은 컨테이너에 NVIDIA CUDA GPU를 전달하지 않습니다.

`advanced`와 CUDA 이미지는 의존성과 빌드 캐시가 큽니다. 시작 전에 `docker system df`와 운영체제의 남은 디스크 공간을 확인하세요.

## CPU 환경 시작

```bash
git clone https://github.com/pandas-studio/unstructured-dev-vscode.git
cd unstructured-dev-vscode
docker compose up -d --build
```

위 명령은 기본 `advanced` 프로필을 사용합니다. 다른 프로필은 앞 절의 `UNSTRUCTURED_PROFILE` 또는 `.env` 설정으로 선택합니다.

설치 확인:

```bash
docker compose exec unstructured-dev unstructured-smoke-test cpu
docker compose exec unstructured-dev python --version
docker compose exec unstructured-dev git status --short
```

컨테이너 셸에 접속하려면 다음 명령을 사용합니다.

```bash
docker compose exec unstructured-dev bash
```

## 리소스 설정 (메모리 부족 시)

컨테이너의 기본 메모리 제한은 4GB입니다. 프로필과 환경에 따라 `.env`에서 조정할 수 있습니다.

```bash
# .env 파일 생성 (unstructured-dev-vscode 디렉토리 내)
UNSTRUCTURED_PROFILE=slim
MEM_LIMIT=3g
MEMSWAP_LIMIT=5g
CPUS=1
```

| 조건 | 권장 프로필 | MEM_LIMIT | MEMSWAP_LIMIT |
|---|---|---:|---:|
| 호스트 8GB, 텍스트 중심 | `slim` | 3g | 5g |
| 호스트 8~16GB, `fast` 문서 처리 | `basic` | 4g | 6g |
| 호스트 16GB 이상, `hi_res`·전체 개발 | `advanced` | 8g | 10g |

메모리가 부족하면 다음 항목을 확인합니다.

1. Docker Desktop → Settings → Resources → Memory를 호스트 RAM의 50~60%로 설정
2. `strategy="fast"` 사용 시 ML 모델을 로딩하지 않아 메모리 사용량이 1/3 수준으로 감소
3. 컨테이너 내에서 사용하지 않는 프로세스 확인: `ps aux --sort=-%mem | head`

## CUDA 12.8 환경 시작

먼저 다음 조건을 확인합니다.

- Linux amd64: NVIDIA 드라이버와 [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)
- Windows: WSL2 backend, NVIDIA GPU 및 최신 Windows용 NVIDIA 드라이버
- `docker run --rm --gpus all nvidia/cuda:12.8.1-base-ubuntu24.04 nvidia-smi` 성공

`basic` 또는 `advanced`를 선택해 빌드하고 실행합니다. `slim`은 CUDA를 지원하지 않습니다.

```bash
docker compose down
UNSTRUCTURED_PROFILE=basic \
  docker compose -f docker-compose.yml -f docker-compose.cuda.yml up -d --build
```

GPU 확인:

```bash
docker compose -f docker-compose.yml -f docker-compose.cuda.yml \
  exec unstructured-dev python -c \
  "import torch; print('CUDA wheel:', torch.version.cuda); print('GPU:', torch.cuda.is_available())"
```

CUDA 이미지에는 PyTorch wheel의 CUDA 12.8 사용자 공간 라이브러리가 포함됩니다. 호스트에 전체 CUDA Toolkit을 중복 설치할 필요는 없지만, 호환되는 NVIDIA 드라이버와 컨테이너 런타임은 반드시 필요합니다.

CPU 환경으로 돌아갈 때도 소스 volume은 유지됩니다.

```bash
docker compose -f docker-compose.yml -f docker-compose.cuda.yml down
docker compose up -d
```

## VS Code Dev Container

VS Code에서 `Dev Containers: Reopen in Container`를 실행한 뒤 다음 구성 중 하나를 선택합니다.

- `Unstructured CPU`: Windows, macOS, Linux의 기본 선택
- `Unstructured CUDA 12.8`: NVIDIA GPU가 구성된 Linux amd64 또는 Windows WSL2

작업 폴더는 `/workspace/unstructured`, Python 인터프리터는 `/opt/venv/bin/python`입니다.
설치 프로필은 VS Code를 열기 전에 저장소 루트의 `.env`에 설정하고 `Dev Containers: Rebuild Container`를 실행합니다.

## 소스와 volume 관리

공식 소스는 이미지 빌드 중 `/workspace/unstructured`에 clone됩니다. 처음 실행할 때 Docker가 이를 `unstructured-source` named volume에 복사하며, 이후 컨테이너를 삭제하거나 CPU/CUDA 이미지를 전환해도 변경 사항을 보존합니다. 모델 weight는 별도 `unstructured-model-cache` volume에 보존됩니다. 둘 다 호스트 저장소와 자동 동기화되는 bind mount가 아닙니다.

```bash
# 컨테이너만 중지·삭제: 소스 보존
docker compose down

# volume 확인
docker volume ls --filter name=unstructured-dev
```

`down -v`는 `/workspace/unstructured`의 커밋되지 않은 작업과 volume 안의 로컬 커밋 및 다운로드한 모델 cache를 모두 삭제합니다. 초기화 전에 변경 사항을 별도 Git remote로 push하거나 patch를 호스트에 저장하세요.

```bash
docker compose exec -T unstructured-dev git diff > unstructured-work.patch

# 경고: 위 백업을 확인한 뒤에만 실행
docker compose down -v
docker compose up -d
```

Unstructured 버전을 변경하면 기존 volume은 자동 교체되지 않습니다. 새 태그의 커밋 SHA를 확인하고 이미지와 volume을 함께 다시 만듭니다.

```bash
docker compose down -v
UNSTRUCTURED_REF=NEW_TAG UNSTRUCTURED_SHA=NEW_COMMIT_SHA \
  docker compose up -d --build
```

SHA 검증을 명시적으로 생략해야 할 때만 `UNSTRUCTURED_SHA=`를 사용합니다.

## 의존성 다시 동기화

CPU와 CUDA 가상환경은 소스 volume이 아닌 각 이미지의 `/opt/venv`에 있습니다. 소스의 `pyproject.toml` 또는 `uv.lock`을 변경한 뒤 현재 backend에 맞춰 동기화할 수 있습니다.

```bash
# CPU 컨테이너
docker compose exec unstructured-dev unstructured-sync cpu

# CUDA 컨테이너
docker compose -f docker-compose.yml -f docker-compose.cuda.yml \
  exec unstructured-dev unstructured-sync cuda
```

스크립트는 이미지의 `UNSTRUCTURED_PROFILE`을 자동 사용합니다. 프로필을 명시하려면 `unstructured-sync cpu basic`처럼 두 번째 인자를 전달합니다.

프로필을 변경할 때 source volume을 삭제할 필요는 없습니다.

```bash
UNSTRUCTURED_PROFILE=slim \
  docker compose up -d --build --force-recreate
```

새 프로필은 이미지의 `/opt/venv`에 반영되고 `/workspace/unstructured` named volume은 유지됩니다. 프로필 변경을 위해 `down -v`를 실행하지 마세요.

CPU x86_64 동기화는 잠금 파일의 PyTorch 버전을 유지하면서 NVIDIA/CUDA/Triton 배포판을 건너뛰고 공식 CPU wheel index를 사용합니다. Linux x86_64에서 Triton을 필수로 선언하는 `openai-whisper`도 CPU 이미지에서는 제외합니다. Whisper가 필요하면 CUDA 구성을 사용해야 합니다. `pyproject.toml`과 `uv.lock`은 수정하지 않습니다. ARM64의 공식 lock은 CUDA 의존성이 없는 ARM용 PyTorch wheel을 사용합니다.

## 라이선스

이 저장소가 작성한 Docker·Dev Container 구성, 설치/검증 스크립트, Python 어댑터, 테스트와 문서는 [Apache License 2.0](LICENSE)으로 제공됩니다.

이 라이선스는 이 환경이 설치하는 Unstructured, OCR/Layout 패키지, Ubuntu 시스템 패키지 및 런타임에 다운로드하는 모델 weight에 적용되지 않습니다. Unstructured 0.25.0 소스는 Apache-2.0이고, DocLayout-YOLO 추론 패키지는 명시적 opt-in으로만 설치되는 AGPL-3.0 코드입니다. 구성요소별 버전·적용 범위·모델 체크포인트 주의사항은 [제3자 라이선스 고지](THIRD_PARTY_NOTICES.md)를 확인하세요.

Docker 이미지는 `/usr/share/doc/unstructured-dev/`에 저장소 라이선스와 제3자 고지를 포함합니다. CI는 테스트한 Linux amd64 CPU 이미지별 SPDX JSON SBOM artifact를 생성합니다. 향후 이미지를 registry에 배포할 때는 모든 배포 변형에 SBOM attestation 또는 동등한 release asset을 함께 제공해야 합니다. 런타임에 추가로 다운로드한 weight는 이미지 빌드 SBOM에 포함되지 않으므로 별도로 검토합니다.

## 문제 해결

Compose 해석부터 확인합니다.

```bash
docker compose config --quiet
docker compose -f docker-compose.yml -f docker-compose.cuda.yml config --quiet
```

로그와 상태 확인:

```bash
docker compose ps
docker compose logs --no-color unstructured-dev
docker system df
```

주요 오류별 점검:

- `docker-compose: command not found`: legacy 명령 대신 `docker compose`를 사용합니다.
- CUDA에서 `could not select device driver`: NVIDIA 드라이버와 Container Toolkit/WSL2 설정을 확인합니다.
- macOS에서 CUDA 실행 실패: 정상적인 제한입니다. CPU 구성을 사용합니다.
- 변경한 Dockerfile이 반영되지 않음: `docker compose build --no-cache` 후 다시 실행합니다. 소스 자체를 초기화해야 하는 경우에만 백업 후 `down -v`를 사용합니다.
- 포트 8000 충돌: `UNSTRUCTURED_PORT=18000 docker compose up -d`처럼 호스트 포트를 변경합니다.
- 잘못된 프로필 또는 `cuda-slim` 오류: `UNSTRUCTURED_PROFILE`을 `slim`, `basic`, `advanced` 중 하나로 설정합니다. CUDA는 `basic`과 `advanced`만 지원합니다.

### Windows에서 shell script CRLF 오류

Windows에서 `scripts/install-environment.sh`와 `scripts/smoke-test.sh`가 CRLF로 checkout되면 Docker 빌드 중 `bash\r` 또는 `$'\r'` 관련 오류가 발생할 수 있습니다. 기존 checkout에서는 PowerShell로 다음을 실행하여 Git 설정과 두 파일의 줄바꿈을 복구합니다.

```powershell
git config core.autocrlf false

git -c core.autocrlf=false checkout-index --force -- `
  scripts/install-environment.sh `
  scripts/smoke-test.sh
```

줄바꿈 상태를 확인합니다.

```powershell
git ls-files --eol -- "scripts/*.sh"
```

두 파일이 모두 `w/lf`로 표시되어야 합니다.

```text
i/lf    w/lf    scripts/install-environment.sh
i/lf    w/lf    scripts/smoke-test.sh
```

이제 `basic` 이미지를 다시 빌드합니다.

```powershell
$env:UNSTRUCTURED_PROFILE = "basic"
docker compose up -d --build
```

VS Code Dev Containers로 빌드했다면 명령 팔레트에서 **Dev Containers: Rebuild Container**를 실행합니다. 저장소의 [`.gitattributes`](.gitattributes)가 `*.sh`와 `scripts/model_quality_benchmark.py`를 `eol=lf`로 강제하므로 새 checkout에서는 `core.autocrlf=true`여도 Linux 컨테이너에서 직접 실행되는 파일의 LF 줄바꿈이 유지됩니다.
