"""Two more savings after shrink_models.py, each kept only if it passes:
- the text model's word-piece table as 4-bit numbers (int4_embedding.py),
  checked on every English phrase of the Hebrew dictionary;
- the face model's weights stored as 16-bit, checked so saved face vectors
  stay valid (no need to find faces again).
Appends to models-report.md."""
import os, re, shutil, sys
import numpy as np, onnxruntime as ort
from tokenizers import Tokenizer

sys.path.insert(0, os.path.dirname(__file__))
from int4_embedding import convert as to_int4
from int8_weights import convert_fp16

M = "android/app/src/main/assets/models"
TEXT, TEXT32, FACE = f"{M}/text.onnx", "tool/text_fp32.onnx", f"{M}/face.onnx"
tok = Tokenizer.from_file("tool/tokenizer.json")
o = ort.SessionOptions(); o.intra_op_num_threads = 2
sess = lambda p: ort.InferenceSession(p, o, providers=["CPUExecutionProvider"])
mb = lambda p: os.path.getsize(p) / 2**20
rep = ["", "## Smaller word table and face model", ""]

src = open("lib/src/hebrew_dictionary.dart", encoding="utf-8").read()
phrases = sorted(set(re.findall(r"'[^']*'\s*:\s*'([^']*)'", src)))
phrases = [f"a photo of {p}" for p in phrases]
assert len(phrases) > 1000, "dictionary not found"


def text_vecs(path):
    s = sess(path); name = s.get_inputs()[0].name; out = []
    for i in range(0, len(phrases), 64):
        b = np.zeros((len(phrases[i:i + 64]), 77), np.int64)
        for j, p in enumerate(phrases[i:i + 64]):
            e = tok.encode(p).ids[:77]; b[j, :len(e)] = e
        out.append(s.run(None, {name: b})[0])
    v = np.concatenate(out).astype(np.float32)
    return v / np.linalg.norm(v, axis=1, keepdims=True)


try:
    to_int4(TEXT, "/tmp/text4.onnx")
    ref = text_vecs(TEXT32 if os.path.exists(TEXT32) else TEXT)
    now, new = text_vecs(TEXT), text_vecs("/tmp/text4.onnx")
    c_now, c_new = (ref * now).sum(1), (ref * new).sum(1)
    same = float(((new @ now.T).argmax(1) == np.arange(len(now))).mean())
    rep += [f"- Word table: {mb(TEXT):.1f} MB -> {mb('/tmp/text4.onnx'):.1f} MB on {len(phrases)} dictionary phrases; "
            f"similarity to float32 now mean {c_now.mean():.4f} min {c_now.min():.4f}, 4-bit mean {c_new.mean():.4f} "
            f"min {c_new.min():.4f}; same nearest phrase {same:.4f}"]
    if c_new.mean() >= c_now.mean() - 0.004 and c_new.min() >= 0.97 and same >= 0.99:
        shutil.copy("/tmp/text4.onnx", TEXT); rep.append("- Shipped: 4-bit word table")
    else:
        rep.append("- Kept the 8-bit word table")
except BaseException as e:
    print("::warning::", e); rep.append(f"- Word table unchanged ({type(e).__name__})")

try:
    convert_fp16(FACE, "/tmp/face16.onnx")
    rng = np.random.default_rng(0)
    xs = [rng.uniform(-1, 1, (1, 3, 112, 112)).astype(np.float32) for _ in range(64)]
    def face_vecs(p):
        s = sess(p); n = s.get_inputs()[0].name
        v = np.concatenate([s.run(None, {n: x})[0] for x in xs]).astype(np.float32)
        return v / np.linalg.norm(v, axis=1, keepdims=True)
    a, b = face_vecs(FACE), face_vecs("/tmp/face16.onnx")
    c = (a * b).sum(1)
    rep.append(f"- Face model: {mb(FACE):.1f} MB -> {mb('/tmp/face16.onnx'):.1f} MB, similarity mean {c.mean():.6f} min {c.min():.6f}")
    if c.min() >= 0.9999:
        shutil.copy("/tmp/face16.onnx", FACE); rep.append("- Shipped: face model with 16-bit weights")
    else:
        rep.append("- Kept the face model as it was")
except BaseException as e:
    print("::warning::", e); rep.append(f"- Face model unchanged ({type(e).__name__})")

open("models-report.md", "a").write("\n".join(rep) + "\n")
print("\n".join(rep))
