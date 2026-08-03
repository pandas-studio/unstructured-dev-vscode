# Linux ARM64 model-quality reference

2026-08-03에 macOS Docker Desktop의 Linux ARM64 컨테이너에서 측정한 참고값입니다. 환경은 Python 3.12.3, Unstructured 0.25.0, `unstructured-inference` 1.6.12와 CPU Torch 2.10.0이며, 다른 CPU/GPU의 결과와 직접 동일시하지 않습니다.

## OCR

| Agent | 영문 문자/단어 정확도 | 한글 문자/단어 정확도 | 평균 문자/단어 정확도 | Median inference | 상태 |
|---|---:|---:|---:|---:|---|
| `tesseract` | 99.7% / 96.6% | 77.9% / 61.3% | 88.8% / 79.0% | 0.237s | 완료, 각 case 1회 |
| `easyocr` | - | - | - | 30분 초과 | 1회 benchmark가 완료되지 않아 수동 종료 |
| `paddle` | - | - | - | - | 고정 Paddle 3.3 runtime의 Linux ARM64 wheel 없음 |
| `google` | - | - | - | - | 외부 자격증명/서비스라 미실행 |

EasyOCR 설치, import, `OCRAgent` adapter와 model weight 다운로드는 통과했습니다. 장시간 실행 중 Python은 CPU 약 94~105%, 메모리 약 1.0GB를 사용했지만 영문 case 결과를 쓰기 전에 30분을 넘겨 종료했습니다. 따라서 이 ARM64 CPU 환경의 기본 OCR로는 Tesseract를 권장하며 EasyOCR 품질 비교는 Linux amd64 또는 CUDA에서 동일 fixture로 다시 실행해야 합니다.

## Layout detection

동일한 6-block 합성 fixture, confidence 0.25, IoU 0.5와 persistent model cache에서 7개 모델을 한 프로세스로 각각 3회 실행했습니다. F1은 strict same-class matching 기준입니다. DocLayout-YOLO는 현재 기본 설치에서 제외된 AGPL opt-in 모델입니다. checkpoint는 40.7MB이며 별도 최초 실행에서 download와 model load를 포함한 setup은 5.836초였습니다.

| Model | F1 | Precision | Recall | Mean matched IoU | Median inference |
|---|---:|---:|---:|---:|---:|
| `yolox` | 66.7% | 66.7% | 66.7% | 81.1% | 0.847s |
| `yolox_quantized` | 66.7% | 66.7% | 66.7% | 79.0% | 0.563s |
| `doclayout_yolo` | 66.7% | 66.7% | 66.7% | 88.5% | 1.862s |
| `detectron2_onnx` | 20.0% | 25.0% | 16.7% | 75.6% | 0.925s |
| `yolox_tiny` | 13.3% | 11.1% | 16.7% | 65.4% | 0.102s |
| `detectron2_quantized` | 0.0% | 0.0% | 0.0% | 0.0% | 0.384s |
| `detectron2_mask_rcnn` | 0.0% | 0.0% | 0.0% | 0.0% | 2.253s |

DocLayout-YOLO, YOLOX와 quantized YOLOX는 이 fixture에서 동일한 4/6 class를 맞혔습니다. DocLayout-YOLO의 matched box IoU는 가장 높았지만 YOLOX보다 약 2.2배 느렸습니다. Tiny는 가장 빨랐지만 class 정확도가 크게 낮았습니다. Detectron 계열의 낮은 점수는 표를 Figure로 분류하는 등 fixture 정답과 semantic class가 달랐기 때문이며 실제 문서 전체 품질을 뜻하지 않습니다.
