import json, time, os, io, requests, numpy as np, onnxruntime as ort
from PIL import Image
from tokenizers import Tokenizer
HF="https://huggingface.co"
def get(url, path=None):
    r=requests.get(url, timeout=300); r.raise_for_status()
    if path: open(path,'wb').write(r.content)
    return r.content
for repo in ["Xenova/mobileclip_s0","Xenova/mobileclip_s1","Xenova/mobileclip_s2","Xenova/mobileclip_blt"]:
    try:
        t=requests.get(f"{HF}/api/models/{repo}/tree/main/onnx",timeout=60).json()
        print("##",repo,[(x['path'],round(x.get('size',0)/1e6,1)) for x in t])
        t=requests.get(f"{HF}/api/models/{repo}/tree/main",timeout=60).json()
        print("   root",[x['path'] for x in t])
    except Exception as e: print("ERR",repo,e)
for f in ["preprocessor_config.json","config.json","tokenizer_config.json","special_tokens_map.json"]:
    try: print("==",f,get(f"{HF}/Xenova/mobileclip_s2/resolve/main/{f}").decode()[:3000])
    except Exception as e: print("ERR",f,e)
os.makedirs("m",exist_ok=True)
get(f"{HF}/Xenova/mobileclip_s2/resolve/main/tokenizer.json","m/tokenizer.json")
tok=Tokenizer.from_file("m/tokenizer.json")
print("tokenizer post/pad/trunc:", tok.padding, tok.truncation)
tests=["a photo of chocolate pralines","chocolate pralines bonbons","a cat","A Photo of TWO cats, on a couch!","gift box","red car 2024","ice-cream cone's","hello world"]
for s in tests:
    e=tok.encode(s); print("TOK",json.dumps(s),e.ids)
imgs={"cats":"http://images.cocodataset.org/val2017/000000039769.jpg","livingroom":"http://images.cocodataset.org/val2017/000000000139.jpg","bear":"http://images.cocodataset.org/val2017/000000000285.jpg","bedroom":"http://images.cocodataset.org/val2017/000000000632.jpg","stopsign":"http://images.cocodataset.org/val2017/000000000724.jpg","teddy":"http://images.cocodataset.org/val2017/000000000776.jpg","tennis":"http://images.cocodataset.org/val2017/000000001000.jpg","pizza":"http://images.cocodataset.org/val2017/000000000872.jpg"}
I={k:Image.open(io.BytesIO(get(u))).convert("RGB") for k,u in imgs.items()}
labels=["two cats lying on a couch","a living room","a bear","a bedroom","a stop sign","teddy bears","people playing tennis","a pizza","chocolate pralines","a red car"]
def prep(im,size,norm):
    w,h=im.size; s=size/min(w,h)
    im=im.resize((max(size,round(w*s)),max(size,round(h*s))),Image.BICUBIC)
    w,h=im.size; l=(w-size)//2; t=(h-size)//2
    a=np.asarray(im.crop((l,t,l+size,t+size)),dtype=np.float32)/255.
    if norm: a=(a-np.array([0.48145466,0.4578275,0.40821073]))/np.array([0.26862954,0.26130258,0.27577711])
    return a.transpose(2,0,1)[None].astype(np.float32)
def ids(s,pad):
    e=tok.encode(s).ids[:77]; return np.array([e+[pad]*(77-len(e))],dtype=np.int64)
def n(x): x=x.reshape(-1); return x/np.linalg.norm(x)
def sess(p):
    o=ort.SessionOptions(); o.intra_op_num_threads=1
    s=ort.InferenceSession(p,o,providers=["CPUExecutionProvider"])
    print("  io",p,[(i.name,i.shape,i.type) for i in s.get_inputs()],[(i.name,i.shape) for i in s.get_outputs()]); return s
def run_text(s,t,pad=0):
    feed={s.get_inputs()[0].name:ids(t,pad)}
    if len(s.get_inputs())>1: feed[s.get_inputs()[1].name]=(ids(t,pad)!=pad).astype(np.int64)
    out=s.run(None,feed); return n(out[0] if out[0].ndim==2 else out[0][:, 0])
def run_img(s,x):
    out=s.run(None,{s.get_inputs()[0].name:x}); return n(out[0])
for repo,size in [("Xenova/mobileclip_s0",256),("Xenova/mobileclip_s1",256),("Xenova/mobileclip_s2",256)]:
    name=repo.split('/')[1]; print("#####",name)
    paths={}
    for f in ["vision_model.onnx","vision_model_quantized.onnx","vision_model_fp16.onnx","text_model_quantized.onnx","text_model.onnx"]:
        p=f"m/{name}_{f}"
        try: get(f"{HF}/{repo}/resolve/main/onnx/{f}",p); paths[f]=p
        except Exception as e: print("ERR",f,e)
    ts={k:sess(paths[k]) for k in ["text_model_quantized.onnx","text_model.onnx"] if k in paths}
    T={k:np.stack([run_text(s,l) for l in labels]) for k,s in ts.items()}
    if len(T)==2: print("  text q vs fp32 cos", [round(float(a@b),4) for a,b in zip(*T.values())])
    T49407=np.stack([run_text(ts["text_model_quantized.onnx"],l,49407) for l in labels])
    print("  pad0 vs pad49407 cos",[round(float(a@b),4) for a,b in zip(T["text_model_quantized.onnx"],T49407)])
    for vf in ["vision_model.onnx","vision_model_quantized.onnx","vision_model_fp16.onnx"]:
        if vf not in paths: continue
        try: vs=sess(paths[vf])
        except Exception as e: print("ERR sess",vf,e); continue
        for norm in [False,True]:
            V={k:run_img(vs,prep(im,size,norm)) for k,im in I.items()}
            t0=time.time(); [run_img(vs,prep(I['cats'],size,norm)) for _ in range(5)]; dt=(time.time()-t0)/5
            tq=T["text_model_quantized.onnx"]
            ok=0
            for i,(k,v) in enumerate(V.items()):
                sc=tq@v; top=int(np.argmax(sc)); ok+= top==i
                print(f"   {vf} norm={norm} {k}: top={labels[top]} {sc[top]:.3f} own={sc[i]:.3f} pralines={sc[8]:.3f}")
            print(f"  RESULT {name} {vf} norm={norm} correct={ok}/8 ms={dt*1000:.0f}")
            if not norm: globals()['Vref_'+vf.replace('.','_')]=V
    if 'Vref_vision_model_onnx' in globals() and 'Vref_vision_model_quantized_onnx' in globals():
        print("  vision q vs fp32 cos",[round(float(Vref_vision_model_onnx[k]@Vref_vision_model_quantized_onnx[k]),4) for k in I])
    for k in list(globals()):
        if k.startswith('Vref_'): del globals()[k]
# baseline: current CLIP B/32 quantized
get(f"{HF}/Xenova/clip-vit-base-patch32/resolve/6b7c523703ae26e39be4b03774966f8571c7f523/onnx/vision_model_quantized.onnx","m/b32v.onnx")
vs=sess("m/b32v.onnx"); t0=time.time(); [vs.run(None,{vs.get_inputs()[0].name:prep(I['cats'],224,True)}) for _ in range(5)]; print("RESULT b32 quantized ms",(time.time()-t0)/5*1000)
