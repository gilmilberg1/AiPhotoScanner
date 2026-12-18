"""CI sanity check: the committed tokenizer data matches the model's tokenizer,
and the models in the APK assets still find the right COCO photos (no normalize,
shortest edge 256, centre crop, pad token 0), the same way the app does."""
import io, json, sys, numpy as np, onnxruntime as ort, requests
from PIL import Image
from tokenizers import Tokenizer

tj = json.load(open("tool/tokenizer.json", encoding="utf-8"))
vocab = json.load(open("assets/models/clip-vocab.json", encoding="utf-8"))
assert tj["model"]["vocab"] == vocab, "vocab differs from the model tokenizer"
merges = [l for l in open("assets/models/clip-merges.txt", encoding="utf-8").read().split("\n")
          if l and not l.startswith("#version")]
ref = [m if isinstance(m, str) else " ".join(m) for m in tj["model"]["merges"]]
assert ref == merges, f"merges differ ({len(ref)} vs {len(merges)})"
print("tokenizer data OK:", len(vocab), "tokens,", len(merges), "merges")

tok = Tokenizer.from_file("tool/tokenizer.json")
M = "android/app/src/main/assets/models"
o = ort.SessionOptions(); o.intra_op_num_threads = 2
vs = ort.InferenceSession(f"{M}/vision.onnx", o, providers=["CPUExecutionProvider"])
ts = ort.InferenceSession(f"{M}/text.onnx", o, providers=["CPUExecutionProvider"])
print("vision io", [(i.name, i.shape) for i in vs.get_inputs()], [(i.name, i.shape) for i in vs.get_outputs()])
print("text out type", [o.type for o in ts.get_outputs()])
print("text io", [(i.name, i.shape) for i in ts.get_inputs()], [(i.name, i.shape) for i in ts.get_outputs()])

def n(x): x = x.reshape(-1); return x / np.linalg.norm(x)
def img(im):
    w, h = im.size; s = 256 / min(w, h)
    im = im.resize((max(256, round(w * s)), max(256, round(h * s))), Image.BILINEAR)
    w, h = im.size; l, t = (w - 256) // 2, (h - 256) // 2
    a = np.asarray(im.crop((l, t, l + 256, t + 256)), dtype=np.float32) / 255.0
    return n(vs.run(None, {vs.get_inputs()[0].name: a.transpose(2, 0, 1)[None]})[0])
def txt(s):
    e = tok.encode(s).ids[:77]; e = e + [0] * (77 - len(e))
    return n(ts.run(None, {ts.get_inputs()[0].name: np.array([e], dtype=np.int64)})[0].astype(np.float32))

# fp16 text model must match the fp32 one closely.
ref = ort.InferenceSession("tool/text_fp32.onnx", o, providers=["CPUExecutionProvider"])
def txt32(s):
    e = tok.encode(s).ids[:77]; e = e + [0] * (77 - len(e))
    return n(ref.run(None, {ref.get_inputs()[0].name: np.array([e], dtype=np.int64)})[0].astype(np.float32))
qs = ["chocolate pralines", "a photo of chocolate pralines", "truffles", "gift box", "the sea",
      "a dog on the beach", "birthday cake", "receipt", "a red car", "hazelnut spread jar"]
cos = [float(txt(q) @ txt32(q)) for q in qs]
print("fp16 vs fp32 text cos:", [round(c, 4) for c in cos])
assert min(cos) > 0.995, "fp16 text model drifts from fp32"

coco = "http://images.cocodataset.org/val2017/"
cases = [("000000039769.jpg", "two cats lying on a couch"), ("000000000285.jpg", "a bear"),
         ("000000000632.jpg", "a bedroom"), ("000000000724.jpg", "a stop sign"),
         ("000000000776.jpg", "teddy bears"), ("000000001000.jpg", "people playing tennis")]
labels = [c[1] for c in cases] + ["chocolate pralines", "a red car", "the sea"]
T = np.stack([txt("a photo of " + l) for l in labels])
ok = 0
for i, (f, want) in enumerate(cases):
    v = img(Image.open(io.BytesIO(requests.get(coco + f, timeout=120).content)).convert("RGB"))
    sc = T @ v; top = int(np.argmax(sc)); ok += top == i
    print(f"{f}: top='{labels[top]}' {sc[top]:.3f} want='{want}' {sc[i]:.3f}")
print(f"zero-shot {ok}/{len(cases)}")
sys.exit(0 if ok >= len(cases) - 1 else 1)
