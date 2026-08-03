# Unstructured 개발 환경

Docker 안에 [Unstructured](https://github.com/Unstructured-IO/unstructured) 공식 소스와 전체 개발 의존성을 설치하는 VS Code 개발 환경입니다. 기본 이미지는 CPU 전용이며, NVIDIA GPU가 있는 환경에서는 CUDA 12.8 이미지를 선택할 수 있습니다.

## 기본 구성

- Ubuntu 24.04, Python 3.12, uv 0.12.1
- Unstructured 0.25.0 (`c38745b32f5302a38f61245214d77fafff59368f`)
- 공식 `uv.lock`과 `uv sync --locked --all-extras --all-groups` 기반 전체 개발 환경
- 영문·한글 Tesseract OCR, Poppler, LibreOffice, FFmpeg
- `/workspace/unstructured` 소스를 보존하는 Docker named volume
- CPU `linux/amd64`, `linux/arm64` 및 CUDA 12.8 `linux/amd64` 빌드

## 운영체제별 선택

| 운영체제 | CPU | CUDA 12.8 | 준비 사항 |
|---|---:|---:|---|
| macOS Intel/Apple Silicon | 지원 | 미지원 | Docker Desktop, Linux containers |
| Windows 10/11 | 지원 | 조건부 지원 | Docker Desktop와 WSL2. CUDA는 NVIDIA GPU와 최신 드라이버 필요 |
| Linux amd64/arm64 | 지원 | amd64만 지원 | Docker Engine과 Compose plugin. CUDA는 NVIDIA 드라이버와 Container Toolkit 필요 |

Docker와 Docker Compose가 필요합니다. RAM은 최소 8GB, 16GB 이상을 권장합니다. `hi_res` 전략은 ML 모델 로딩에 약 4GB 이상을 사용할 수 있습니다.

CUDA 실행에는 `gpus: all`을 지원하는 Docker Compose 2.30 이상이 필요합니다. macOS Docker Desktop은 컨테이너에 NVIDIA CUDA GPU를 전달하지 않습니다.

전체 개발 의존성이 설치되므로 이미지와 빌드 캐시가 큽니다. 시작 전에 `docker system df`와 운영체제의 남은 디스크 공간을 확인하세요.

## CPU 환경 시작

```bash
git clone https://github.com/tsdata/unstructured-dev-vscode.git
cd unstructured-dev-vscode
docker compose up -d --build
```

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

컨테이너의 기본 메모리 제한은 4GB입니다. 환경에 따라 `.env` 파일로 조정할 수 있습니다:

```bash
# .env 파일 생성 (unstructured-dev-vscode 디렉토리 내)
echo "MEM_LIMIT=3g" > .env
echo "MEMSWAP_LIMIT=5g" >> .env
echo "CPUS=1" >> .env
```

| 호스트 RAM | 권장 MEM_LIMIT | MEMSWAP_LIMIT |
|-----------|---------------|---------------|
| 8GB       | 3g            | 5g            |
| 16GB      | 4g (기본값)    | 6g            |
| 32GB+     | 8g            | 10g           |

메모리가 부족하면 다음 항목을 확인합니다.

1. Docker Desktop → Settings → Resources → Memory를 호스트 RAM의 50~60%로 설정
2. `strategy="fast"` 사용 시 ML 모델을 로딩하지 않아 메모리 사용량이 1/3 수준으로 감소
3. 컨테이너 내에서 사용하지 않는 프로세스 확인: `ps aux --sort=-%mem | head`

## CUDA 12.8 환경 시작

먼저 다음 조건을 확인합니다.

- Linux amd64: NVIDIA 드라이버와 [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)
- Windows: WSL2 backend, NVIDIA GPU 및 최신 Windows용 NVIDIA 드라이버
- `docker run --rm --gpus all nvidia/cuda:12.8.1-base-ubuntu24.04 nvidia-smi` 성공

빌드 및 실행:

```bash
docker compose down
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

## 소스와 volume 관리

공식 소스는 이미지 빌드 중 `/workspace/unstructured`에 clone됩니다. 처음 실행할 때 Docker가 이를 `unstructured-source` named volume에 복사하며, 이후 컨테이너를 삭제하거나 CPU/CUDA 이미지를 전환해도 변경 사항을 보존합니다. 호스트 저장소와 자동 동기화되는 bind mount가 아닙니다.

```bash
# 컨테이너만 중지·삭제: 소스 보존
docker compose down

# volume 확인
docker volume ls --filter name=unstructured-dev
```

`down -v`는 `/workspace/unstructured`의 커밋되지 않은 작업과 volume 안의 로컬 커밋을 모두 삭제합니다. 초기화 전에 변경 사항을 별도 Git remote로 push하거나 patch를 호스트에 저장하세요.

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

CPU x86_64 동기화는 잠금 파일의 PyTorch 버전을 유지하면서 NVIDIA/CUDA/Triton 배포판을 건너뛰고 공식 CPU wheel index를 사용합니다. Linux x86_64에서 Triton을 필수로 선언하는 `openai-whisper`도 CPU 이미지에서는 제외합니다. Whisper가 필요하면 CUDA 구성을 사용해야 합니다. `pyproject.toml`과 `uv.lock`은 수정하지 않습니다. ARM64의 공식 lock은 CUDA 의존성이 없는 ARM용 PyTorch wheel을 사용합니다.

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
