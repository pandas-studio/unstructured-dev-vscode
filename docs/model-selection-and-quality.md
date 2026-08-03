# OCR 및 Layout 모델 선택·품질 비교

이 환경은 설치 범위를 정하는 `UNSTRUCTURED_PROFILE`과 별도로 실행 시 사용할 OCR agent와 layout detection 모델을 선택할 수 있습니다. 모델 선택은 필요한 패키지를 자동 설치하지 않으므로 먼저 지원 프로필을 선택해야 합니다.

## 모델 선택

| 설정 | 값 | 지원 프로필 |
|---|---|---|
| `UNSTRUCTURED_OCR_MODEL` | `auto`, `none`, `tesseract`, `google` | `basic`, `advanced` |
| `UNSTRUCTURED_OCR_MODEL` | `easyocr` | `advanced` CPU/CUDA |
| `UNSTRUCTURED_OCR_MODEL` | `paddle` | `advanced` Linux amd64 |
| `UNSTRUCTURED_LAYOUT_MODEL` | `auto`, `none`, `yolox`, `yolox_tiny`, `yolox_quantized`, `detectron2_onnx`, `detectron2_quantized`, `detectron2_mask_rcnn` | `basic`, `advanced` |

`auto`는 `slim`에서 `none`, 나머지 프로필에서 Tesseract와 YOLOX로 해석됩니다. `slim`은 PDF/Image, OCR 및 local inference 패키지를 설치하지 않으므로 모델을 직접 지정할 수 없습니다.

8GB 호스트에서 가벼운 후보를 비교하려면 `.env`를 다음처럼 설정합니다.

```dotenv
UNSTRUCTURED_PROFILE=basic
UNSTRUCTURED_OCR_MODEL=tesseract
UNSTRUCTURED_LAYOUT_MODEL=yolox_tiny
```

설정을 바꾼 뒤 컨테이너만 다시 만듭니다. 모델 선택만 바꿀 때는 이미지를 다시 빌드할 필요가 없습니다.

```bash
docker compose up -d --force-recreate
docker compose exec unstructured-dev python -m unstructured_dev.model_selection
```

## Python에서 사용

upstream 0.25.0은 OCR-only의 환경변수와 hi-res의 숨은 keyword가 달라 같은 설정이 두 전략에 일관되게 적용되지 않습니다. 제공하는 wrapper는 friendly selector를 검증하고 두 경로를 모두 설정합니다.

```python
from unstructured_dev.model_selection import partition_pdf

elements = partition_pdf(
    filename="sample.pdf",
    strategy="hi_res",
    languages=["kor", "eng"],
)
```

호출별로 override할 수도 있습니다.

```python
elements = partition_pdf(
    filename="sample.pdf",
    strategy="hi_res",
    profile="advanced",
    ocr_model="paddle",
    layout_model="detectron2_quantized",
    languages=["kor"],
)
```

EasyOCR를 선택하려면 `advanced` 이미지를 사용합니다. EasyOCR는 upstream 내장 agent가 아니므로 이 저장소가 고정 버전 1.7.2와 `OCRAgentEasyOCR` 어댑터를 제공합니다. `languages=["kor", "eng"]`처럼 전달된 Tesseract 언어 코드는 어댑터가 `ko`, `en`으로 변환합니다.

```dotenv
UNSTRUCTURED_PROFILE=advanced
UNSTRUCTURED_OCR_MODEL=easyocr
```

Google Vision은 `google-cloud-vision` 인증과 네트워크가 필요합니다. 자격증명을 source volume에 복사하지 말고 Docker secret 또는 읽기 전용 외부 mount로 전달하세요.

고정 upstream lock은 `paddlepaddle>=3.3,<4` runtime에 Linux aarch64 wheel이 없어 ARM64에서 이를 의도적으로 제외합니다. ARM64 `advanced`에는 Paddle wrapper만 존재하므로 selector와 benchmark는 Paddle 실행을 지원 불가로 기록합니다. 구버전 runtime을 강제하면 NumPy 및 wrapper 호환성이 깨질 수 있어 자동 fallback하지 않습니다.

## 품질 비교 실행

Tesseract만 비교하는 검사는 외부 모델 다운로드가 없습니다.

```bash
docker compose exec unstructured-dev \
  unstructured-model-benchmark \
  --suite ocr \
  --ocr-agents tesseract \
  --runs 3 \
  --min-ocr-character-accuracy 0.80
```

현재 프로필에서 지원하는 로컬 OCR agent와 모든 layout 모델을 비교합니다. `advanced`에서는 EasyOCR와 PaddleOCR도 포함합니다.

```bash
docker compose exec unstructured-dev \
  unstructured-model-benchmark \
  --all-models \
  --allow-downloads \
  --runs 3 \
  --continue-on-error
```

전체 OCR 비교는 Linux amd64 또는 CUDA 환경을 권장합니다. macOS Apple Silicon의 Linux ARM64 CPU에서는 EasyOCR가 단일 영문 crop도 30분 내 완료하지 못한 측정 사례가 있으므로, layout 전체 비교와 Tesseract OCR를 분리해 실행하세요.

```bash
docker compose exec unstructured-dev \
  unstructured-model-benchmark \
  --suite layout \
  --all-models \
  --allow-downloads \
  --runs 3
```

최초 실행은 Hugging Face, EasyOCR와 Paddle model weight를 다운로드하므로 충분한 디스크와 네트워크가 필요합니다. 다운로드를 허용하지 않으면 EasyOCR/Paddle은 실행 전에 실패로 기록됩니다. Hugging Face와 EasyOCR weight는 `unstructured-model-cache` named volume에 보존되어 컨테이너를 다시 만들어도 재사용됩니다. 결과는 기본적으로 source tree를 오염시키지 않는 `/tmp/unstructured-model-quality/report.json`과 `report.md`에 기록됩니다.

```bash
docker compose cp \
  unstructured-dev:/tmp/unstructured-model-quality/report.md \
  ./model-quality-report.md
```

Google Vision까지 비교하려면 명시적으로 외부 서비스 호출을 허용해야 합니다.

```bash
docker compose exec unstructured-dev \
  unstructured-model-benchmark \
  --suite ocr \
  --ocr-agents google \
  --include-external-services
```

## 지표

- OCR: 수동 전사한 영문·한글 crop에 대한 정규화 CER/WER, 문자·단어 정확도와 median inference time
- Layout: 합성 보고서의 정답 class/bounding box와 예측을 같은 class + IoU 기준으로 greedy matching한 precision, recall, F1, mean matched IoU
- Setup time: weight 다운로드와 runtime 초기화를 포함할 수 있는 최초 model load 시간

Layout fixture는 표, 제목, 본문, section header, caption과 footer를 포함하며 동일한 manifest에서 매번 생성됩니다. 이 점수는 회귀와 상대 비교에 적합하지만 실제 문서 모음의 COCO mAP가 아닙니다. 운영 문서에 대한 최종 선택은 개인정보를 제거한 대표 샘플과 별도 정답 annotation으로 다시 평가하세요.

Linux ARM64에서 실제 측정한 Tesseract와 6개 layout 모델 결과 및 EasyOCR CPU 장시간 실행 제한은 [ARM64 품질 reference](../benchmarks/model-quality/reference-linux-arm64.md)를 참고하세요.

## 자동 테스트 범위

CI 단위 테스트는 다운로드 없이 다음을 검사합니다.

- 프로필별 `auto` 해석과 잘못된 조합 거부
- wrapper가 OCR-only 환경변수, hi-res OCR agent와 layout model을 함께 전달하는지 확인
- Unicode 정규화, Levenshtein CER/WER, IoU 및 class-aware F1 계산
- benchmark manifest JSON과 CLI model registry

실제 weight 다운로드, EasyOCR/PaddleOCR, Google Vision과 GPU 검사는 실행 시간·외부 상태·자격증명 때문에 opt-in integration benchmark로 유지합니다.

## 다른 OCR 엔진 확장

고정 upstream 0.25.0의 내장 agent는 Tesseract, PaddleOCR와 Google Vision뿐입니다. EasyOCR처럼 다른 엔진도 `OCRAgent`의 `get_text_from_image`, `get_layout_from_image`, `get_layout_elements_from_image`, `is_text_sorted`를 구현한 뒤 모듈명을 `OCR_AGENT_MODULES_WHITELIST`에 추가하면 연결할 수 있습니다.

현재 컨테이너는 내장 세 모듈과 `unstructured_dev.ocr_models.easyocr`를 허용합니다. docTR, Surya 등은 dependency와 반환 좌표 형식이 달라 이름만 지정해서 사용할 수 없으며, 별도 어댑터와 프로필 설치 규칙 및 동일 benchmark fixture 검증을 추가해야 합니다.
