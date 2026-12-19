#!/usr/bin/env bash
# Downloads the MobileCLIP-S0 ONNX models into the APK assets.
# MODEL_REV pins the Hugging Face commit; SHA256 values are checked when set.
set -euo pipefail
REPO="Xenova/mobileclip_s0"
REV="${MODEL_REV:-main}"
DEST="android/app/src/main/assets/models"
mkdir -p "$DEST"
get() { # remote local sha
  curl -fL --retry 4 --retry-delay 5 -o "$DEST/$2" "https://huggingface.co/$REPO/resolve/$REV/onnx/$1"
  local got; got=$(sha256sum "$DEST/$2" | cut -d' ' -f1)
  echo "$2 $(stat -c%s "$DEST/$2") bytes sha256=$got"
  if [ -n "$3" ] && [ "$3" != "$got" ]; then echo "::error::sha256 mismatch for $2"; exit 1; fi
}
get vision_model.onnx vision.onnx "${VISION_SHA256:-}"
# fp16 text model: half the size; tool/check_model.py compares it with fp32.
get text_model_fp16.onnx text.onnx "${TEXT_SHA256:-}"
if [ "${CHECK_FP32:-1}" = "1" ]; then
  curl -fL --retry 4 -o tool/text_fp32.onnx "https://huggingface.co/$REPO/resolve/$REV/onnx/text_model.onnx"
fi
curl -fL --retry 4 -o tool/tokenizer.json "https://huggingface.co/$REPO/resolve/$REV/tokenizer.json"

# Face model: InsightFace MobileFaceNet (w600k_mbf) from the buffalo_s pack.
# The InsightFace models are released for non-commercial research use.
FACE_SHA256="9cc6e4a75f0e2bf0b1aed94578f144d15175f357bdc05e815e5c4a02b319eb4f"
curl -fL --retry 4 --retry-delay 5 -o /tmp/buffalo_s.zip \
  https://github.com/deepinsight/insightface/releases/download/v0.7/buffalo_s.zip
unzip -o -q -j /tmp/buffalo_s.zip w600k_mbf.onnx -d /tmp/face
got=$(sha256sum /tmp/face/w600k_mbf.onnx | cut -d' ' -f1)
if [ "$got" != "$FACE_SHA256" ]; then echo "::error::sha256 mismatch for face model"; exit 1; fi
cp /tmp/face/w600k_mbf.onnx "$DEST/face.onnx"
echo "face.onnx $(stat -c%s "$DEST/face.onnx") bytes"
