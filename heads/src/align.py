"""把 TRELLIS 生成的半身像对齐到原画：每个顶点挪到它在原画里该在的像素上。
输出 build/<人>/aligned.npz：V（x 右 y 下 z 朝观众，单位=原画像素）、F、法线、颜色。"""
import sys, os, json, subprocess, numpy as np, cv2, trimesh, torch
import mtldiffrast.torch as dr
from contours import load, marks, pick, HERE
import scipy.sparse as sp
from scipy.sparse.linalg import splu
N = 1254
CTX = None


def raster(V, F, size, attrs=None, flip=True):
    """正交、从正面看：返回 (三角形号, z, 插值属性)。V 用像素坐标。"""
    global CTX
    CTX = CTX or dr.MtlRasterizeContext()
    dev = "mps" if torch.backends.mps.is_available() else "cpu"
    z0, z1 = V[:, 2].min() - 1, V[:, 2].max() + 1
    p = np.c_[V[:, 0] / size * 2 - 1, V[:, 1] / size * 2 - 1, 1 - 2 * (V[:, 2] - z0) / (z1 - z0) if flip else 2 * (V[:, 2] - z0) / (z1 - z0) - 1, np.ones(len(V))].astype(np.float32)
    pos = torch.from_numpy(p[None]).to(dev).contiguous(); tri = torch.from_numpy(F.astype(np.int32)).to(dev).contiguous()
    r, _ = dr.rasterize(CTX, pos, tri, (size, size)); r = r[:, :, :, :].contiguous()
    a = np.c_[V[:, 2], attrs] if attrs is not None else V[:, 2:3]
    o, _ = dr.interpolate(torch.from_numpy(a.astype(np.float32)).to(dev)[None].contiguous(), r, tri)
    r, o = r[0].cpu().numpy(), o[0].cpu().numpy(); return r[..., 3].round().astype(int), o[..., 0], o[..., 1:]


def smooth_field(target, w, stiff, h):
    """按信任度 w 拟合 target，其余地方平滑延展（双调和）。"""
    H, W = w.shape; n = H * W; i = np.arange(n).reshape(H, W); E = np.vstack([np.c_[i[:, :-1].ravel(), i[:, 1:].ravel()], np.c_[i[:-1].ravel(), i[1:].ravel()]])
    A = sp.coo_matrix((np.ones(len(E)), (E[:, 0], E[:, 1])), (n, n)); A = (A + A.T).tocsr(); L = sp.diags(np.asarray(A.sum(1)).ravel()) - A
    lu = splu((stiff * (L.T @ L) + stiff * .02 * L + sp.diags(w.ravel() + 1e-6)).tocsc())
    return np.stack([lu.solve((w * target[..., k]).ravel()) for k in range(target.shape[2])], 1).reshape(H, W, -1)


def main(who, root):
    f, b = f"{root}/ref/{who}", f"{root}/build/{who}"; os.makedirs(b, exist_ok=True)
    g = list(trimesh.load(b + "/raw.glb").geometry.values())[0]; V0, F, uv = np.array(g.vertices, float), np.array(g.faces), np.array(g.visual.uv)
    tex = np.asarray(g.visual.material.baseColorTexture.convert("RGB")).astype(np.float32); T = len(tex)
    col = pick(tex, uv[:, 0] * T - .5, (1 - uv[:, 1]) * T - .5)
    # 贴图展开把点拆开了，先按位置并回去
    q, idx, inv = np.unique(np.round(V0 * 1e5).astype(np.int64), axis=0, return_index=True, return_inverse=True); inv = inv.ravel()
    c = np.zeros((len(idx), 3)); np.add.at(c, inv, col); c /= np.bincount(inv)[:, None]; V0, F = V0[idx], inv[F]; F = F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])]
    E = np.vstack([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]); A = sp.coo_matrix((np.ones(len(E)), (E[:, 0], E[:, 1])), (len(V0),) * 2); A = ((A + A.T) > 0).astype(float).tocsr(); A = sp.diags(1 / np.maximum(np.asarray(A.sum(1)).ravel(), 1)) @ A
    for _ in range(3):  # 贴图接缝处的杂点：跟周围差太多就取周围的颜色
        a_ = A @ (A @ c); bad = np.abs(a_ - c).max(1) > 28; c[bad] = a_[bad]
    img, al = load(f + "/base.png"); V = np.c_[(V0[:, 0] + .5) * N, (.5 - V0[:, 1]) * N, V0[:, 2] * N]

    def shot(V, name):
        t, z, a = raster(V, F, N, c); x = np.where((t > 0)[..., None], a, 230); cv2.imwrite(f"{b}/{name}.png", x[..., ::-1]); return t > 0, z, x[..., ::-1].astype(np.float32)
    def lm(p):
        o = subprocess.run([HERE + "/marks2", p], capture_output=True, text=True).stdout; m = list(json.loads(o).values())[0]
        return np.vstack([m[k] for k in ("le", "re", "nose", "crest", "lips", "contour", "lb", "rb")])
    ref = lm(f + "/base.png")
    for it in range(2):
        shot(V, "a0"); p = lm(b + "/a0.png"); A = np.c_[p, np.ones(len(p))]
        if it == 0:  # 相似变换（缩放 + 平移）
            mp, mr = p.mean(0), ref.mean(0); s = ((p - mp) * (ref - mr)).sum() / ((p - mp) ** 2).sum(); V = np.c_[(V[:, :2] - mp) * s + mr, V[:, 2] * s]
    print("五官对齐误差", np.abs(p - ref).mean().round(2), "像素，缩放", round(s, 4))
    # 余下的差：五官点 + 轮廓 + 光流
    st = 6; gx, gy = np.meshgrid(np.arange(0, N, st), np.arange(0, N, st)); H, W = gx.shape
    for it in range(4):
        m, z, x = shot(V, "a1"); p = lm(b + "/a1.png"); tgt, w = np.zeros((H, W, 2)), np.zeros((H, W))
        for a_, r_ in zip(p, ref):  # tgt 定义在“现在的位置”上
            i, j = int(a_[1] / st), int(a_[0] / st)
            if 0 <= i < H and 0 <= j < W: tgt[i, j] = (tgt[i, j] * w[i, j] + (r_ - a_) * 2) / (w[i, j] + 2); w[i, j] += 2
        if it >= 1:
            sm = lambda q: cv2.GaussianBlur(cv2.cvtColor(np.clip(q, 0, 255).astype(np.uint8), cv2.COLOR_BGR2GRAY), (0, 0), 1.5)
            A_, B_ = sm(x), sm(img); d = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM); fw, bw = d.calc(A_, B_, None), d.calc(B_, A_, None)
            mx, my = np.meshgrid(np.arange(N, dtype=np.float32), np.arange(N, dtype=np.float32)); er = np.hypot(*(fw + cv2.remap(bw, mx + fw[..., 0], my + fw[..., 1], cv2.INTER_LINEAR)).transpose(2, 0, 1))
            cf = np.exp(-(er / 1.5) ** 2) * m * (np.hypot(*fw.transpose(2, 0, 1)) < 30); cf = cv2.GaussianBlur(cf.astype(np.float32), (0, 0), 3)
            k = .15 * cf[::st, ::st]; f_ = np.stack([cv2.medianBlur(fw[..., j], 5) for j in (0, 1)], -1)[::st, ::st]; tgt = (tgt * w[..., None] + f_ * k[..., None]) / (w + k + 1e-9)[..., None]; w = w + k
        # 外轮廓：现在的边缘点 → 原画边缘上最近的点
        op = lambda q: cv2.morphologyEx(q.astype(np.uint8), cv2.MORPH_OPEN, cv2.getStructuringElement(2, (17, 17)))
        Ma, Mb = op(m), op(al > .5); eb = cv2.morphologyEx(Mb, cv2.MORPH_GRADIENT, np.ones((3, 3), np.uint8)); eb[-6:] = 0; eb[:, :3] = eb[:, -3:] = 0
        _, lab = cv2.distanceTransformWithLabels(1 - eb, cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL); ys, xs = np.nonzero(eb); at = np.zeros((lab.max() + 1, 2)); at[lab[ys, xs]] = np.c_[xs, ys]
        ea = cv2.morphologyEx(Ma, cv2.MORPH_GRADIENT, np.ones((3, 3), np.uint8)); ea[-12:] = 0; ea[:, :6] = ea[:, -6:] = 0
        for y_, x_ in list(zip(*np.nonzero(ea)))[::3]:
            d_ = at[lab[y_, x_]] - (x_, y_)
            if np.hypot(*d_) < 45: i, j = int(y_ / st), int(x_ / st); tgt[i, j] = (tgt[i, j] * w[i, j] + d_ * .7) / (w[i, j] + .7); w[i, j] += .7
        fld = smooth_field(tgt, w, 6. if it < 2 else 1.5, st).astype(np.float32)
        V[:, :2] += pick(fld, V[:, 0] / st, V[:, 1] / st)
    m, z, x = shot(V, "a2"); p = lm(b + "/a2.png"); inter = (m & (al > .5)).sum() / (m | (al > .5)).sum()
    print("最后五官误差", np.abs(p - ref).mean().round(2), "像素，外形重合", inter.round(4))
    mesh = trimesh.Trimesh(V * [1, -1, 1], F, process=False); n = np.array(mesh.vertex_normals) * [1, -1, 1]
    np.savez(b + "/aligned.npz", V=V.astype(np.float32), F=F.astype(np.int32), n=n.astype(np.float32), c=c.astype(np.float32))
    d = np.abs(x - img).mean(2) * (al > .5); cv2.imwrite(b + "/check_align.jpg", np.hstack([img, x, cv2.applyColorMap(np.clip(d * 3, 0, 255).astype(np.uint8), 20).astype(np.float32)]).astype(np.uint8)[::2, ::2])


if __name__ == "__main__": main(sys.argv[1], os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
