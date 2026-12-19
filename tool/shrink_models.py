"""Makes the two MobileCLIP models smaller (weights stored as 8-bit, see
int8_weights.py) and checks on real photos that search still finds the same
pictures. A model is swapped into the APK only if it passes every check;
otherwise the current one stays. Writes models-report.md."""
import io, os, shutil, sys, time
import numpy as np, onnxruntime as ort, requests
from PIL import Image
from tokenizers import Tokenizer

sys.path.insert(0, os.path.dirname(__file__))
from int8_weights import convert, convert_fp16

M = "android/app/src/main/assets/models"
VISION, TEXT, TEXT32 = f"{M}/vision.onnx", f"{M}/text.onnx", "tool/text_fp32.onnx"
tok = Tokenizer.from_file("tool/tokenizer.json")
o = ort.SessionOptions(); o.intra_op_num_threads = 2
sess = lambda p: ort.InferenceSession(p, o, providers=["CPUExecutionProvider"])
n = lambda x: (x.reshape(-1) / np.linalg.norm(x.reshape(-1))).astype(np.float32)


def prep(im):
    w, h = im.size; s = 256 / min(w, h)
    im = im.resize((max(256, round(w * s)), max(256, round(h * s))), Image.BILINEAR)
    w, h = im.size; l, t = (w - 256) // 2, (h - 256) // 2
    return (np.asarray(im.crop((l, t, l + 256, t + 256)), dtype=np.float32) / 255.0).transpose(2, 0, 1)[None]


def img_vecs(s, xs):
    name = s.get_inputs()[0].name
    out, t0 = [], time.time()
    for x in xs:
        out.append(n(s.run(None, {name: x})[0].astype(np.float32)))
    return np.stack(out), (time.time() - t0) / len(xs) * 1000


def txt_vecs(s, qs):
    name, out = s.get_inputs()[0].name, []
    for q in qs:
        e = tok.encode(q).ids[:77]; e = e + [0] * (77 - len(e))
        out.append(n(s.run(None, {name: np.array([e], dtype=np.int64)})[0].astype(np.float32)))
    return np.stack(out)


# COCO val2017 photos: everyday scenes like a phone gallery.
ids = [139, 285, 632, 724, 776, 785, 802, 872, 885, 1000, 1268, 1296, 1353, 1425, 1490, 1503, 1532, 1584,
       1675, 1761, 1818, 1993, 2006, 2149, 2153, 2157, 2261, 2299, 2431, 2473, 2532, 2587, 2592, 2685, 2923,
       3156, 3255, 3501, 3553, 3661, 3845, 3934, 4134, 4395, 4495, 4765, 4795, 5001, 5037, 5060, 5193, 5477,
       5503, 5529, 5586, 5600, 5992, 6012, 6040, 6213, 6460, 6471, 6614, 6723, 6763, 6771, 6818, 6894, 6954,
       7088, 7108, 7278, 7281, 7386, 7511, 7574, 7784, 7795, 7816, 7818, 7888, 7977, 7991, 8021, 8211, 8277,
       39769]
xs = []
for i in ids:
    try:
        r = requests.get(f"http://images.cocodataset.org/val2017/{i:012d}.jpg", timeout=60)
        if r.ok:
            xs.append(prep(Image.open(io.BytesIO(r.content)).convert("RGB")))
    except Exception:
        pass
print(len(xs), "photos")
assert len(xs) >= 40, "too few test photos"

# What people search for, as the app sends it after translating from Hebrew.
qs = ["the sea", "a beach", "birthday cake", "a dog", "a cat", "children playing", "food on a table",
      "a car on the street", "a person riding a bike", "snow", "a bedroom", "a kitchen", "flowers", "a train",
      "an airplane", "people playing sports", "pizza", "a party", "a bus", "a city street", "a giraffe",
      "an elephant", "a clock", "a laptop", "a baby", "a horse", "a boat", "an umbrella", "a teddy bear",
      "a sandwich"]


def overlap(T1, I1, T2, I2, k=5):
    a, b = np.argsort(-(T1 @ I1.T), 1)[:, :k], np.argsort(-(T2 @ I2.T), 1)[:, :k]
    return float(np.mean([len(set(x) & set(y)) / k for x, y in zip(a, b)]))


mb = lambda p: os.path.getsize(p) / 2**20
rep = ["## Smaller models", ""]

v32, t32, t16 = sess(VISION), sess(TEXT32), sess(TEXT)
I32, ms32 = img_vecs(v32, xs)
T32, T16 = txt_vecs(t32, qs), txt_vecs(t16, qs)
made = set()
for src, dst in ((VISION, "/tmp/vision8.onnx"), (TEXT32, "/tmp/text8.onnx")):
    try:
        print(dst, convert(src, dst), "weights stored as int8")
        made.add(dst)
    except BaseException as e:  # the model can't take 8-bit weights: keep the current one
        print("::warning::", e)
        shutil.copy(src, dst)
I8, ms8 = img_vecs(sess("/tmp/vision8.onnx"), xs)
T8 = txt_vecs(sess("/tmp/text8.onnx"), qs)

ic = np.sum(I32 * I8, 1); tc = np.sum(T32 * T8, 1)
pair = float(np.abs(I32 @ I32.T - I8 @ I8.T).max())
now = overlap(T32, I32, T16, I32)          # what the app does today (fp16 text)
new = overlap(T32, I32, T8, I8)            # both new models
mixed = overlap(T32, I32, T8, I32)         # new text with old photo vectors, while re-scanning
rep += [
    f"- Photos: {len(xs)} COCO photos, {len(qs)} searches, top 5 compared with the float32 models",
    f"- Image model: {mb(VISION):.1f} MB -> {mb('/tmp/vision8.onnx'):.1f} MB, vector similarity mean {ic.mean():.4f}, min {ic.min():.4f}",
    f"- Text model: {mb(TEXT):.1f} MB (fp16) -> {mb('/tmp/text8.onnx'):.1f} MB, similarity to float32 mean {tc.mean():.4f}, min {tc.min():.4f}",
    f"- Same top 5 photos: today's app {now:.3f}, new models {new:.3f}, during the re-scan {mixed:.3f}",
    f"- Photo-to-photo similarity (duplicates) largest change: {pair:.4f}",
    f"- Image model time on the CI computer: {ms32:.0f} ms -> {ms8:.0f} ms per photo",
]
text_ok = "/tmp/text8.onnx" in made and tc.min() >= 0.98 and mixed >= 0.9
vision_ok = text_ok and "/tmp/vision8.onnx" in made and ic.min() >= 0.98 and ic.mean() >= 0.995 and new >= 0.9 and pair <= 0.02 and ms8 <= ms32 * 1.6
vision_kind = "8-bit" if vision_ok else "float32 (kept)"
if text_ok:
    shutil.copy("/tmp/text8.onnx", TEXT)
if not vision_ok:
    # Second try: 16-bit weights, turned back into float32 when the app loads the model.
    try:
        print("/tmp/vision16.onnx", convert_fp16(VISION, "/tmp/vision16.onnx"), "weights stored as fp16")
        I16, ms16 = img_vecs(sess("/tmp/vision16.onnx"), xs)
        hc = np.sum(I32 * I16, 1); pair16 = float(np.abs(I32 @ I32.T - I16 @ I16.T).max())
        new16 = overlap(T32, I32, T8 if text_ok else T16, I16)
        rep += [f"- Image model, 16-bit weights: {mb('/tmp/vision16.onnx'):.1f} MB, similarity mean {hc.mean():.5f}, min {hc.min():.5f}, "
                f"same top 5 {new16:.3f}, duplicates change {pair16:.4f}, {ms16:.0f} ms per photo"]
        if hc.min() >= 0.999 and new16 >= 0.95 and pair16 <= 0.01 and ms16 <= ms32 * 1.3:
            shutil.copy("/tmp/vision16.onnx", VISION); vision_ok = True; vision_kind = "16-bit weights"
    except BaseException as e:
        print("::warning::", e)
if vision_ok and vision_kind == "8-bit":
    shutil.copy("/tmp/vision8.onnx", VISION)
rep += [f"- Shipped: text {'8-bit' if text_ok else 'fp16 (kept)'}, image {vision_kind}"]
# Photo vectors stay valid unless the image model really gives different numbers;
# the app re-scans only when this name changes.
open(f"{M}/vision-space.txt", "w").write("mobileclip-s0-int8\n" if vision_kind == "8-bit" else "mobileclip-s0\n")
open("models-report.md", "w").write("\n".join(rep) + "\n")
print("\n".join(rep))
