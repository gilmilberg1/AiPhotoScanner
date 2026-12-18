#!/usr/bin/env bash
set -euo pipefail
cd assets/models
for m in vision text; do
  if [[ ! -f $m.onnx ]]; then
    curl -fL --retry 3 "https://huggingface.co/Xenova/clip-vit-base-patch32/resolve/6b7c523703ae26e39be4b03774966f8571c7f523/onnx/${m}_model_quantized.onnx" -o "$m.part"
    mv "$m.part" "$m.onnx"
  fi
done
sha256sum -c <<'SUM'
583fd1110a514667812fee7d684952aaf82a99b959760c8d7dca7e0ab9839299  vision.onnx
73baab855d406190da9faa498cfedf65f15cf309f4cc7385b7b032e6d08e5c3a  text.onnx
SUM
