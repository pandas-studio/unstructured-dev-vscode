# 설치 프로필 가이드

`UNSTRUCTURED_PROFILE`로 Python 의존성, Linux 시스템 패키지와 Docker build target을 함께 선택합니다. 값을 지정하지 않으면 기존 전체 개발 환경과 같은 `advanced`가 사용됩니다.

## 빠른 선택

| 필요한 작업 | 선택 |
|---|---|
| TXT, HTML, XML, Email 중심 처리 | `slim` + CPU |
| 일반 PDF와 Office 문서, OCR, 테스트·lint | `basic` + CPU |
| PDF `hi_res`를 NVIDIA GPU로 실행 | `basic` + CUDA |
| Audio, ingest connector, Hugging Face, EasyOCR/PaddleOCR 또는 전체 upstream 개발 | `advanced` + CPU/CUDA |
| DocLayout-YOLO 평가 | `advanced` + AGPL 명시적 opt-in |

## 프로필별 설치 범위

### slim

- `uv sync --locked --no-default-groups`
- Unstructured core와 필수 의존성만 설치
- PDF/Image, Office, OCR, PyTorch, cloud ingest를 설치하지 않음
- Poppler, Tesseract, LibreOffice, FFmpeg를 설치하지 않음
- CPU backend만 지원

호스트 RAM 8GB 이하이거나 첫 실행과 빌드 시간을 줄여야 할 때 적합합니다.

### basic

- extras: `csv`, `docx`, `md`, `pdf`, `pptx`, `xlsx`
- groups: `dev`, `lint`, `test`
- Poppler, 영문·한글 Tesseract OCR, 이미지 처리 시스템 라이브러리 포함
- CPU와 CUDA 12.8 지원
- Audio, 전체 ingest connector, EasyOCR, PaddleOCR, DocLayout-YOLO와 release group은 제외

일반적인 문서 파티셔닝과 upstream 코드 수정·테스트에 권장합니다. PDF `strategy="fast"`는 8GB 호스트에서도 사용할 수 있지만, `hi_res`와 대형 문서는 더 많은 RAM이 필요합니다.

### advanced

- `uv sync --locked --all-extras --all-groups`
- 모든 문서 형식, Audio, Hugging Face, EasyOCR 1.7.2, PaddleOCR, ingest connector와 release 도구 포함
- AGPL-3.0 코드인 DocLayout-YOLO는 기본 제외하고 명시적 opt-in에서만 0.0.4 설치
- `basic` 시스템 패키지에 LibreOffice와 FFmpeg 추가
- CPU와 CUDA 12.8 지원

Linux x86_64 CPU에서는 NVIDIA/CUDA/Triton을 완전히 제외하기 위해 Triton을 필수로 선언하는 `openai-whisper`도 제외합니다. 이 환경에서 Audio partition이 필요하면 CUDA `advanced`를 선택합니다.

설치 후 OCR/Layout runtime 모델은 별도로 선택할 수 있습니다. 지원 조합과 품질 비교는 [OCR 및 Layout 모델 선택·품질 비교](model-selection-and-quality.md)를 참고하세요.

## 설치 명령

macOS와 Linux:

```bash
UNSTRUCTURED_PROFILE=slim docker compose up -d --build
UNSTRUCTURED_PROFILE=basic docker compose up -d --build
UNSTRUCTURED_PROFILE=advanced docker compose up -d --build
```

Windows PowerShell:

```powershell
$env:UNSTRUCTURED_PROFILE = "basic"
docker compose up -d --build
```

설정을 계속 유지하려면 다음처럼 `.env`를 사용합니다.

```bash
cp .env.example .env
docker compose up -d --build
```

CUDA는 `basic` 또는 `advanced`만 지원합니다.

```bash
UNSTRUCTURED_PROFILE=basic \
  docker compose -f docker-compose.yml -f docker-compose.cuda.yml up -d --build
```

DocLayout-YOLO가 반드시 필요하고 AGPL 소스 공개 의무를 검토한 경우에만 다음처럼 opt-in합니다.

```bash
UNSTRUCTURED_PROFILE=advanced \
UNSTRUCTURED_ENABLE_AGPL_MODELS=true \
docker compose up -d --build
```

Windows PowerShell에서는 두 값을 모두 설정한 뒤 빌드합니다.

```powershell
$env:UNSTRUCTURED_PROFILE = "advanced"
$env:UNSTRUCTURED_ENABLE_AGPL_MODELS = "true"
docker compose up -d --build
```

## 설치 확인

```bash
docker compose exec unstructured-dev printenv UNSTRUCTURED_PROFILE
docker compose exec unstructured-dev unstructured-smoke-test cpu
```

Smoke test는 프로필별로 다음 항목을 검사합니다.

- 모든 프로필: Python 3.12, core text partition, 패키지 호환성, source tree 무결성
- `basic`: PDF fast partition, PDF/OCR 명령, 일반 문서 형식 패키지
- `advanced`: `basic` 검사와 EasyOCR, ingest/PaddleOCR, LibreOffice, FFmpeg
- AGPL opt-in: DocLayout-YOLO 패키지와 registry를 검사하며, 기본 빌드는 해당 패키지가 없음을 검사
- CPU: CUDA/Triton/NVIDIA 패키지가 없고 필요한 경우 CPU PyTorch wheel인지 확인
- CUDA: PyTorch wheel의 CUDA 버전이 12.8인지 확인

## 프로필 변경

가상환경은 이미지의 `/opt/venv`, 작업 소스는 named volume의 `/workspace/unstructured`에 있습니다. 프로필을 바꿀 때 이미지만 다시 빌드하면 source volume은 유지됩니다.

```bash
UNSTRUCTURED_PROFILE=basic \
  docker compose up -d --build --force-recreate
```

프로필 변경을 위해 `docker compose down -v`를 사용하지 마세요. `-v`는 source volume의 커밋되지 않은 변경과 로컬 커밋을 삭제합니다.

## 문제 해결

- 프로필이 바뀌지 않음: `.env`와 현재 shell의 `UNSTRUCTURED_PROFILE`을 확인한 뒤 `--build --force-recreate`로 실행합니다.
- `cuda-slim` 빌드 실패: 정상적인 보호 동작입니다. CPU `slim` 또는 CUDA `basic`을 사용합니다.
- `ModuleNotFoundError`: 필요한 형식이 현재 프로필 표에 포함되는지 확인하고 상위 프로필로 다시 빌드합니다.
- `DocLayout-YOLO ... disabled by default`: `advanced`와 `UNSTRUCTURED_ENABLE_AGPL_MODELS=true`를 함께 지정해 다시 빌드하거나 내장 layout 모델을 선택합니다.
- 8GB 호스트에서 OOM: `slim` 또는 `basic`, `strategy="fast"`, `MEM_LIMIT=3g`, `MEMSWAP_LIMIT=5g`, `CPUS=1`을 사용합니다.
- 디스크 부족: `docker system df`로 사용량을 확인합니다. source volume을 보존해야 하므로 정리 전 volume 대상을 반드시 확인합니다.
