# 用本机 TRELLIS.2（MLX）把一张透明底人像变成 3D：gen.py 图 出.glb [分辨率 1024|1536] [种子]
import os, sys, time
H = os.environ.get("H3D"); R = H + "/trellis2-apple" if H else os.path.expanduser("~/ai/trellis2-apple"); W = H + "/models/trellis-2-4b" if H else os.path.expanduser("~/ai/models/trellis-2-4b")
os.environ.setdefault("SPARSE_CONV_BACKEND", "flex_gemm"); os.environ.setdefault("ATTN_BACKEND", "sdpa"); os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")
sys.path[:0] = [R + "/o-voxel", R]; os.chdir(R)
from PIL import Image
from mlx_backend.pipeline import create_mlx_pipeline, to_glb
src, out = sys.argv[1:3]; res = sys.argv[3] if len(sys.argv) > 3 else "1024"; seed = int(sys.argv[4]) if len(sys.argv) > 4 else 1
t = time.time(); p = create_mlx_pipeline(weights_path=W); print("载入", round(time.time() - t), "秒", flush=True)
im = Image.open(src).convert("RGBA")
t = time.time(); m = p.run(im, seed=seed, pipeline_type={"512": "512", "1024": "1024_cascade", "1536": "1536_cascade"}[res])[0]
print("生成", round(time.time() - t), "秒，面数", len(m.faces), flush=True)
t = time.time(); to_glb(m, out, decimation_target=600000, texture_size=4096); print("出文件", round(time.time() - t), "秒", os.path.getsize(out) >> 20, "MB")
