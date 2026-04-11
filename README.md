# Unstructured 개발 환경 설정

이 프로젝트는 Docker를 사용하여 Unstructured 라이브러리 개발을 위한 격리된 환경을 제공합니다.

## 주요 특징

- Ubuntu 22.04 기반 개발 환경
- Python 3.10 및 필수 개발 도구 설치
- VS Code Remote Development 지원
- `venv`를 이용한 가상 환경 자동 생성 및 활성화

## 시스템 요구사항

- Docker
- Docker Compose
- **RAM**: 최소 8GB (권장 16GB)
  - `hi_res` 전략 사용 시 ML 모델 로딩으로 약 4GB 이상 필요

## 설치 및 실행 방법

1.  저장소 클론:

    ```bash
    git clone https://github.com/tsdata/unstructured-dev-vscode.git
    cd unstructured-dev-vscode
    ```

2.  Docker 컨테이너 빌드 및 실행:

    ```bash
    docker-compose up -d --build
    ```

3.  기존 컨테이너 제거 및 재빌드 (필요한 경우, 변경 사항 적용):

    ```bash
    docker-compose down -v  # 볼륨까지 제거
    docker-compose up -d --build --force-recreate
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

**메모리 부족 시 대처 방법:**
1. Docker Desktop → Settings → Resources → Memory를 호스트 RAM의 50~60%로 설정
2. `strategy="fast"` 사용 시 ML 모델을 로딩하지 않아 메모리 사용량이 1/3 수준으로 감소
3. 컨테이너 내에서 사용하지 않는 프로세스 확인: `ps aux --sort=-%mem | head`

## 참고 사항

- 컨테이너 내부의 작업은 `/workspace` 디렉토리에서 이루어집니다. 이 디렉토리는 호스트 머신의 프로젝트 루트 디렉토리와 자동으로 동기화됩니다.

- 컨테이너 접속 문제 발생 시:

  ```bash
  docker-compose logs unstructured-dev
  ```
