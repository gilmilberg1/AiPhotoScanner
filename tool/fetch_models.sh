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
get text_model.onnx text.onnx "${TEXT_SHA256:-}"
curl -fL --retry 4 -o tool/tokenizer.json "https://huggingface.co/$REPO/resolve/$REV/tokenizer.json"
