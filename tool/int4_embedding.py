"""Stores the text model's word-piece table (49,408 x 512, the biggest part of
the model) as 4-bit numbers, one scale per block of 32, read with ONNX
Runtime's GatherBlockQuantized so only the rows of the searched words are
turned back into floats. The rest of the model stays as it is."""
import sys
import numpy as np
import onnx
from onnx import helper, numpy_helper, TensorProto

BLOCK = 32


def table_of(g):
    inits = {t.name: t for t in g.initializer}
    for n in g.node:
        if n.op_type == "DequantizeLinear" and n.input[0] in inits:
            q = numpy_helper.to_array(inits[n.input[0]])
            if q.ndim == 2 and q.shape[0] > 10000:
                users = [u for u in g.node if n.output[0] in u.input]
                if len(users) == 1 and users[0].op_type == "Gather":
                    s = numpy_helper.to_array(inits[n.input[1]])
                    return n, users[0], q.astype(np.float32) * s.reshape(-1, 1)
        if n.op_type == "Gather" and n.input[0] in inits:
            w = numpy_helper.to_array(inits[n.input[0]])
            if w.ndim == 2 and w.shape[0] > 10000:
                return None, n, w.astype(np.float32)
    raise SystemExit("no word-piece table found")


def convert(src, dst):
    m = onnx.load(src)
    g = m.graph
    dq, gather, w = table_of(g)
    rows, cols = w.shape
    assert cols % BLOCK == 0
    blocks = w.reshape(rows, cols // BLOCK, BLOCK)
    scale = np.abs(blocks).max(axis=2) / 7.0
    scale = np.where(scale == 0, 1.0, scale).astype(np.float32)
    q = np.clip(np.round(blocks / scale[..., None]), -8, 7).astype(np.int8).reshape(rows, cols)
    # Two 4-bit numbers per byte, the first in the low half.
    u = (q.astype(np.int16) & 0xF).astype(np.uint8).reshape(rows, cols // 2, 2)
    packed = (u[..., 0] | (u[..., 1] << 4)).astype(np.uint8)
    data = helper.make_tensor("wordpieces_q4", TensorProto.INT4, [rows, cols], packed.tobytes(), raw=True)
    sc = numpy_helper.from_array(scale, "wordpieces_q4_scale")
    node = helper.make_node(
        "GatherBlockQuantized", ["wordpieces_q4", gather.input[1], "wordpieces_q4_scale"], list(gather.output),
        name="wordpieces_gather_q4", domain="com.microsoft",
        gather_axis=0, quantize_axis=1, block_size=BLOCK)
    drop = set(gather.input[:1])
    if dq is not None:
        drop |= set(dq.input)
    keep = [t for t in g.initializer if t.name not in drop]
    del g.initializer[:]
    g.initializer.extend(keep + [data, sc])
    nodes = [node if n is gather else n for n in g.node if n is not dq]
    del g.node[:]
    g.node.extend(nodes)
    if not any(o.domain == "com.microsoft" for o in m.opset_import):
        m.opset_import.append(helper.make_opsetid("com.microsoft", 1))
    m.ir_version = max(m.ir_version, 10)
    onnx.save(m, dst)
    return rows, cols


if __name__ == "__main__":
    print(convert(sys.argv[1], sys.argv[2]))
