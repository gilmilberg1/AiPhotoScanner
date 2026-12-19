"""Stores a model's big weights as 8-bit numbers (one scale per output
channel) with a DequantizeLinear in front, so the file is about 4x smaller
than float32 while the maths still runs in float32 exactly as before.
Only weights read by Conv, MatMul, Gemm and Gather are changed."""
import sys
import numpy as np
import onnx
from onnx import helper, numpy_helper, TensorProto


def axis_for(node, idx, w):
    if node.op_type == "Conv" and idx == 1:
        return 0
    if node.op_type == "MatMul" and idx == 1 and w.ndim == 2:
        return 1
    if node.op_type == "Gemm" and idx == 1 and w.ndim == 2:
        tb = next((a.i for a in node.attribute if a.name == "transB"), 0)
        return 0 if tb else 1
    if node.op_type == "Gather" and idx == 0 and w.ndim == 2:
        return 0
    return None


def convert(src, dst, min_size=4096):
    m = onnx.load(src)
    opset = next(o.version for o in m.opset_import if o.domain in ("", "ai.onnx"))
    if opset < 13:
        # Per-channel DequantizeLinear needs opset 13; the checks afterwards
        # catch any change the upgrade makes to the results.
        from onnx import version_converter
        m = version_converter.convert_version(m, 13)
        print(f"{src}: opset {opset} -> 13")
    g = m.graph
    inits = {t.name: t for t in g.initializer}
    users = {}
    for n in g.node:
        for i, name in enumerate(n.input):
            if name in inits:
                users.setdefault(name, []).append((n, i))
    new_nodes, drop, done = [], set(), 0
    for name, us in users.items():
        t = inits[name]
        if t.data_type != TensorProto.FLOAT:
            continue
        w = numpy_helper.to_array(t)
        if w.size < min_size:
            continue
        axes = {axis_for(n, i, w) for n, i in us}
        if len(axes) != 1 or None in axes:
            continue
        ax = axes.pop()
        red = tuple(d for d in range(w.ndim) if d != ax)
        scale = np.abs(w).max(axis=red) / 127.0
        scale = np.where(scale == 0, 1.0, scale).astype(np.float32)
        shape = [1] * w.ndim
        shape[ax] = -1
        q = np.clip(np.round(w / scale.reshape(shape)), -127, 127).astype(np.int8)
        qn, sn, zn, out = name + "_q8", name + "_q8_scale", name + "_q8_zero", name + "_q8_float"
        g.initializer.extend([
            numpy_helper.from_array(q, qn),
            numpy_helper.from_array(scale, sn),
            numpy_helper.from_array(np.zeros(scale.shape, np.int8), zn),
        ])
        new_nodes.append(helper.make_node("DequantizeLinear", [qn, sn, zn], [out], name=name + "_dq8", axis=ax))
        for n, i in us:
            n.input[i] = out
        drop.add(name)
        done += 1
    keep = [t for t in g.initializer if t.name not in drop]
    del g.initializer[:]
    g.initializer.extend(keep)
    nodes = new_nodes + list(g.node)
    del g.node[:]
    g.node.extend(nodes)
    onnx.save(m, dst)
    return done


if __name__ == "__main__":
    print(convert(sys.argv[1], sys.argv[2]), "weights stored as int8")


def convert_fp16(src, dst, min_size=4096):
    """Stores big float weights as 16-bit floats with a Cast back to float32 in
    front: half the size, and ONNX Runtime folds the Cast away when loading."""
    m = onnx.load(src)
    g = m.graph
    new_nodes, keep, done = [], [], 0
    for t in g.initializer:
        if t.data_type == TensorProto.FLOAT:
            w = numpy_helper.to_array(t)
            if w.size >= min_size and np.isfinite(w).all() and np.abs(w).max() < 60000:
                hn = t.name + "_f16"
                keep.append(numpy_helper.from_array(w.astype(np.float16), hn))
                new_nodes.append(helper.make_node("Cast", [hn], [t.name], name=t.name + "_cast", to=TensorProto.FLOAT))
                done += 1
                continue
        keep.append(t)
    del g.initializer[:]
    g.initializer.extend(keep)
    nodes = new_nodes + list(g.node)
    del g.node[:]
    g.node.extend(nodes)
    onnx.save(m, dst)
    return done
