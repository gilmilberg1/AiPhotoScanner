"""Checks the face pipeline on LFW (public photos of named adults): face
detection with landmarks (SCRFD from the same InsightFace pack), alignment to
the 112x112 template, MobileFaceNet vectors. Reports same/different accuracy
on the standard LFW pairs and how well the app's grouping keeps people apart.
Run in CI; prints a report and writes faces-report.md."""
import io, os, sys, zipfile
import numpy as np, onnxruntime as ort
from PIL import Image
from sklearn.datasets import fetch_lfw_pairs, fetch_lfw_people

zipfile.ZipFile("/tmp/buffalo_s.zip").extract("det_500m.onnx", "/tmp/face")
det = ort.InferenceSession("/tmp/face/det_500m.onnx", providers=["CPUExecutionProvider"])
rec = ort.InferenceSession("android/app/src/main/assets/models/face.onnx", providers=["CPUExecutionProvider"])
TEMPLATE = np.array([[38.2946, 51.6963], [73.5318, 51.5014], [56.0252, 71.7366], [41.5493, 92.3655], [70.7299, 92.2041]])


def detect(img):
    """SCRFD-500M: best face's 5 points (eyes, nose tip, mouth corners) in image pixels."""
    h, w = img.shape[:2]; s = 640 / max(h, w)
    im = np.asarray(Image.fromarray(img).resize((round(w * s), round(h * s)), Image.BILINEAR))
    canvas = np.zeros((640, 640, 3), np.uint8); canvas[:im.shape[0], :im.shape[1]] = im
    x = ((canvas.astype(np.float32) - 127.5) / 128.0).transpose(2, 0, 1)[None]
    outs = det.run(None, {det.get_inputs()[0].name: x})
    best, best_s = None, 0.5
    for k, stride in enumerate((8, 16, 32)):
        sc = outs[k].reshape(-1); bb = outs[k + 3].reshape(-1, 4) * stride; kp = outs[k + 6].reshape(-1, 10) * stride
        n = 640 // stride
        cy, cx = np.mgrid[:n, :n]
        centers = np.stack([cx, cy], -1).reshape(-1, 2).astype(np.float32) * stride
        centers = np.repeat(centers, 2, axis=0)
        i = int(np.argmax(sc))
        if sc[i] > best_s:
            best_s = sc[i]
            pts = centers[i] + kp[i].reshape(5, 2)
            box = np.concatenate([centers[i] - bb[i, :2], centers[i] + bb[i, 2:]])
            best = (pts / s, box / s)
    return best


def similarity(src, dst):
    sm, dm = src.mean(0), dst.mean(0); x, u = src - sm, dst - dm
    den = (x ** 2).sum()
    a = (x[:, 0] * u[:, 0] + x[:, 1] * u[:, 1]).sum() / den
    b = (x[:, 0] * u[:, 1] - x[:, 1] * u[:, 0]).sum() / den
    return a, b, dm[0] - (a * sm[0] - b * sm[1]), dm[1] - (b * sm[0] + a * sm[1])


def align(img, pts, use):
    a, b, tx, ty = similarity(pts[use], TEMPLATE[use])
    M = np.array([[a, -b, tx], [b, a, ty], [0, 0, 1]]); inv = np.linalg.inv(M)
    return np.asarray(Image.fromarray(img).transform((112, 112), Image.AFFINE, tuple(inv[:2].reshape(-1)), Image.BILINEAR))


def embed(crop):
    x = ((crop.astype(np.float32) - 127.5) / 127.5).transpose(2, 0, 1)[None]
    v = rec.run(None, {rec.get_inputs()[0].name: x})[0][0]
    return v / np.linalg.norm(v)


def as_u8(a):
    a = np.asarray(a, np.float32)
    if a.max() <= 1.01: a = a * 255
    return np.clip(a, 0, 255).astype(np.uint8)


VARIANTS = {"5 points": [0, 1, 2, 3, 4], "eyes and mouth": [0, 1, 3, 4]}


def vectors(img):
    d = detect(img)
    if d is None: return None
    pts = d[0]
    out = {k: embed(align(img, pts, v)) for k, v in VARIANTS.items()}
    # ML Kit gives the base of the nose, a bit below the tip.
    low = pts.copy(); low[2] = pts[2] + 0.3 * ((pts[3] + pts[4]) / 2 - pts[2])
    out["5 points, nose base"] = embed(align(img, low, [0, 1, 2, 3, 4]))
    return out


rep = ["## Face check (LFW)", ""]
pairs = fetch_lfw_pairs(subset="test", color=True, resize=1.0, slice_=None, funneled=False)
sims = {k: [] for k in list(VARIANTS) + ["5 points, nose base"]}; same = []
for (a, b), t in zip(pairs.pairs, pairs.target):
    va, vb = vectors(as_u8(a)), vectors(as_u8(b))
    if va is None or vb is None: continue
    same.append(t == 1)
    for k in sims: sims[k].append(float(va[k] @ vb[k]))
same = np.array(same)
rep.append(f"- LFW test pairs used: {len(same)} of {len(pairs.target)}")
for k, s in sims.items():
    s = np.array(s); ths = np.linspace(0, 0.8, 161)
    acc = [((s >= t) == same).mean() for t in ths]; bt = ths[int(np.argmax(acc))]
    diff = np.sort(s[~same])
    t1 = diff[int(len(diff) * 0.99)]
    rep.append(f"- {k}: accuracy {max(acc):.3f} at {bt:.2f}; same mean {s[same].mean():.3f}, different mean {s[~same].mean():.3f}, "
               f"different 99th pct {t1:.3f}, same found at that line {(s[same] >= t1).mean():.3f}")

# Grouping: many photos of the same people, as in a family gallery.
ppl = fetch_lfw_people(min_faces_per_person=15, color=True, resize=1.0, slice_=None, funneled=False)
rng = np.random.default_rng(1); keep = []
for p in np.unique(ppl.target):
    idx = np.where(ppl.target == p)[0]; keep += list(rng.choice(idx, min(len(idx), 25), replace=False))
V, Y = [], []
for i in keep:
    v = vectors(as_u8(ppl.images[i]))
    if v is not None: V.append(v["eyes and mouth"]); Y.append(ppl.target[i])
V, Y = np.array(V), np.array(Y)
rep.append(f"- Grouping test: {len(V)} photos of {len(np.unique(Y))} people")


def cluster_avg(V, join, merge):
    sums, cnt, lab = [], [], []
    for v in V:
        if sums:
            S = np.array(sums); sc = S @ v / np.array(cnt); g = int(np.argmax(sc))
            if sc[g] >= join:
                sums[g] = sums[g] + v; cnt[g] += 1; lab.append(g); continue
        sums.append(v.copy()); cnt.append(1); lab.append(len(sums) - 1)
    parent = list(range(len(sums)))
    def f(x):
        while parent[x] != x: x = parent[x]
        return x
    changed = True
    while changed:
        changed = False
        roots = sorted({f(i) for i in range(len(sums))})
        for i, a in enumerate(roots):
            for b in roots[i + 1:]:
                if f(a) != a or f(b) != b: continue
                if sums[a] @ sums[b] / (cnt[a] * cnt[b]) >= merge:
                    parent[b] = a; sums[a] = sums[a] + sums[b]; cnt[a] += cnt[b]; changed = True
    return np.array([f(l) for l in lab])


def cluster_old(V, join=0.45, merge=0.5):
    cents, sums, lab = [], [], []
    for v in V:
        if cents:
            sc = np.array(cents) @ v; g = int(np.argmax(sc))
            if sc[g] >= join:
                sums[g] = sums[g] + v; cents[g] = sums[g] / np.linalg.norm(sums[g]); lab.append(g); continue
        sums.append(v.copy()); cents.append(v.copy()); lab.append(len(cents) - 1)
    return np.array(lab)


def score(lab):
    sp = lab[:, None] == lab[None]; sy = Y[:, None] == Y[None]; iu = np.triu_indices(len(Y), 1)
    sp, sy = sp[iu], sy[iu]; tp = (sp & sy).sum()
    prec = tp / max(1, sp.sum()); recall = tp / max(1, sy.sum())
    big = [l for l in np.unique(lab) if (lab == l).sum() >= 3]
    pure = np.mean([np.bincount(Y[lab == l]).max() / (lab == l).sum() for l in big]) if big else 0
    return prec, recall, pure, len(np.unique(lab))


order = np.argsort(rng.random(len(V)))
V, Y = V[order], Y[order]
p, r, pu, n = score(cluster_old(V))
rep.append(f"- Old grouping (1.2.11): same group is the same person {p:.3f}, a person's photos found together {r:.3f}, groups of 3+ pure {pu:.3f}, {n} groups")
for j in (0.30, 0.35, 0.40, 0.45):
    for m in (j, j + 0.05):
        p, r, pu, n = score(cluster_avg(V, j, m))
        rep.append(f"- New grouping join {j:.2f} merge {m:.2f}: same group is the same person {p:.3f}, found together {r:.3f}, pure {pu:.3f}, {n} groups")
open("faces-report.md", "w").write("\n".join(rep) + "\n")
print("\n".join(rep))
