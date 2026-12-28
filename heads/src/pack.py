"""head.npz + 贴图 → out/<人>.head（电脑、手机共用）。
格式：b"TSH1" + u32 头长 + JSON 头 + 若干段。网格段是逐列差分、拆字节后的 raw deflate；贴图段是 webp。"""
import sys, os, json, zlib, struct, io, numpy as np, cv2
from PIL import Image
import align
from contours import EXPR
Q = 24  # 每像素 24 格
# 程序里平面头像取的是原画哪一块（左、上、边长），三维头照这个取景，两样切换时对得上
CROP = dict(kaiyang=[102.3, -51.1, 1136.4], yaoguang=[74.7, -34.5, 1149.4], tianxuan=[86.2, -28.7, 1149.4], yuheng=[60.2, -72.3, 1204.8])


def crop(who, z):
    """新人照那四位的取景：两眼正中在 (0.4975, 0.4278)，眼睛到下巴占 0.2845。"""
    if who in CROP: return CROP[who]
    ex, ey = (z["eyeL"][:2] + z["eyeR"][:2]) / 2; s = (z["chin"][1] - ey) / .2845; return [round(float(v), 1) for v in (ex - .4975 * s, ey - .4278 * s, s)]


def turned(z, yaw, pitch):
    y, p = np.radians([yaw, pitch]); R = np.array([[1, 0, 0], [0, np.cos(p), np.sin(p)], [0, -np.sin(p), np.cos(p)]]) @ np.array([[np.cos(y), 0, np.sin(y)], [0, 1, 0], [-np.sin(y), 0, np.cos(y)]]); hw = z["hw"][:, None]; pv = z["pivot"]
    P = (z["pos"] * (1 - hw) + ((z["pos"] - pv) @ R.T + pv) * hw + [250, 250, 0]) * S / 1754; P[:, 2] = np.clip(P[:, 2], -6000, 6000); return P


S = 2048


def seen(z):
    """只留从正面左右 42 度、上下 26 度内看得到的头发衣服面；再换一批角度，跟没剔过的比，缺哪块补哪块。"""
    T = z["tri"]; keep = z["mode"][T[:, 0]] != 0; ids = lambda t: np.unique(t[t > 0]).astype(int) - 1
    for yaw in range(-42, 43, 7):
        for pitch in (-26, -13, 0, 13, 26): keep[ids(align.raster(turned(z, yaw, pitch), T, S)[0])] = True
    hot = np.zeros(len(z["pos"]), bool); hot[T[keep]] = True; keep |= hot[T].any(1)
    for k in range(4):
        rs = np.random.RandomState(k); miss = 0
        for _ in range(16):
            P = turned(z, rs.uniform(-40, 40), rs.uniform(-24, 24)); t, d, _ = align.raster(P, T, S); t2, d2, _ = align.raster(P, T[keep], S); bad = (t > 0) & ((t2 == 0) | (d - d2 > 3)); miss += bad.sum(); keep[ids(np.where(bad, t, 0))] = True
        hot[T[keep]] = True; keep |= hot[T].any(1); print("第", k + 1, "轮补洞，每张缺", round(miss / 16, 1), "个像素")
        if miss < 16: break
    return keep


def main(who, root):
    b = f"{root}/build/{who}"; z = dict(np.load(b + "/head.npz")); keep = seen(z); T = z["tri"][keep]; print("看得到的面", len(T), "/", len(keep))
    M = np.stack([z["m_" + n] for n in EXPR], 1); M = np.round(M * Q).astype(int); live = np.abs(M).max((1, 2)) > 3
    fr = z["mode"][T[:, 0]] == 5; g1 = live[T].any(1) & ~fr; g2 = ~g1 & ~fr
    # 先放会动的点，再放不动的，最后碎发；按第一次用到的顺序排，压得小、画得快
    def order(t):  # 按空间走 Z 字
        c = z["pos"][t].mean(1); q = np.clip(((c - c.min(0)) / (np.ptp(c, 0) + 1e-6) * 255).astype(np.uint32), 0, 255); k = np.zeros(len(t), np.uint32)
        for i in range(8): k |= ((q[:, 0] >> i & 1) << (3 * i)) | ((q[:, 1] >> i & 1) << (3 * i + 1)) | ((q[:, 2] >> i & 1) << (3 * i + 2))
        return t[np.argsort(k, kind="stable")]
    G = [order(T[g]) for g in (g1, g2, fr)]; I = np.concatenate(G).ravel(); u, first = np.unique(I, return_index=True); perm = u[np.argsort(first)]; inv = np.full(len(z["pos"]), -1); inv[perm] = np.arange(len(perm)); I = inv[I]; m = int(I[: 3 * len(G[0])].max()) + 1; V = len(perm)
    p = np.round(z["pos"][perm] * Q); assert np.abs(p).max() < 32767, np.abs(p).max(); f8 = lambda a: np.clip(np.round(a[perm] * 255), 0, 255).astype(np.uint8); nrm = z["n"] / (np.linalg.norm(z["n"], axis=1, keepdims=True) + 1e-9)
    cols = [p[:, i].astype(np.int16) for i in range(3)] + [np.round(z["uv0"][perm, i].clip(0, 1) * 65535).astype(np.uint16) for i in (0, 1)] + [np.round(z["uv1"][perm, i].clip(0, 1) * 65535).astype(np.uint16) for i in (0, 1)]
    cols += [np.round(nrm[perm, i] * 127).astype(np.int8) for i in range(3)] + [f8(z["hw"] * 127 / 255)] + [np.clip(z["col"][perm, i], 0, 255).astype(np.uint8) for i in (2, 1, 0)] + [f8(z["tint"]), z["mode"][perm].astype(np.uint8), f8(z["mask"]), f8(z["front"])]
    # 口径：7 列两字节 + 4+4+3 列一字节；然后 21 列位移（只有前 m 个点）；最后索引
    def enc(a):
        a = np.ascontiguousarray(a)
        if a.dtype.itemsize == 1: a = a.view(np.uint8); return np.diff(a, prepend=a.dtype.type(0)).tobytes()
        w = {2: np.uint16, 4: np.uint32}[a.dtype.itemsize]; d = np.diff(a.view(w), prepend=w(0)); s = d.view({2: np.int16, 4: np.int32}[a.dtype.itemsize]).astype(np.int64); zz = ((s << 1) ^ (s >> 63)).astype(w); return zz.view(np.uint8).reshape(-1, a.dtype.itemsize).T.tobytes()
    raw = b"".join(enc(c) for c in cols) + b"".join(enc(np.clip(M[perm[:m], k, i], -32767, 32767).astype(np.int16)) for k in range(7) for i in range(3)) + enc(I.astype(np.uint32)); c = zlib.compressobj(9, zlib.DEFLATED, -15); mesh = c.compress(raw) + c.flush()
    def webp(a, q): o = io.BytesIO(); Image.fromarray(a[..., ::-1] if a.ndim == 3 else a).save(o, "WEBP", quality=q, method=6); return o.getvalue()
    face = cv2.imread(b + "/face.png", -1); secs = {"mesh": mesh, "face": webp(np.ascontiguousarray(face[..., :3]), 93), "alpha": webp(face[..., 3], 90), "wrinkle": webp(cv2.imread(b + "/wrinkle.png"), 88), "atlas": webp(cv2.imread(b + "/atlas.png"), 95)}
    r = lambda a: [round(float(x), 3) for x in np.ravel(a)]; H = dict(name=who, crop=crop(who, z), size=1254, q=Q, verts=V, live=m, tris=[len(g) for g in G], raw=len(raw), shapes=EXPR, eyeL=r(z["eyeL"]), eyeR=r(z["eyeR"]), eyeRad=r(z["eyeRad"]), irisRad=r(z["irisRad"]), pivot=r(z["pivot"]), wrinkle=r(z["wrinkle"]), chin=r(z["chin"]), w=round(float(z["W"]), 2)); off = 0; H["sections"] = {}
    for k, v in secs.items(): H["sections"][k] = [off, len(v)]; off += len(v)
    h = json.dumps(H, ensure_ascii=False).encode(); h += b" " * (-len(h) % 4); os.makedirs(root + "/out", exist_ok=True); o = f"{root}/out/{who}.head"; open(o, "wb").write(b"TSH1" + struct.pack("<I", len(h)) + h + b"".join(secs.values()))
    print(who, "点", V, "会动的点", m, "面", H["tris"], "=", sum(H["tris"]), "文件", round(os.path.getsize(o) / 1e6, 1), "MB", {k: round(len(v) / 1e6, 2) for k, v in secs.items()})


if __name__ == "__main__": main(sys.argv[1], os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
