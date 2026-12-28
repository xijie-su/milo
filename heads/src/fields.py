"""每种表情相对原脸的位移场（逐像素，嘴缝处上下断开），以及表情自带的皱纹、明暗差。
结果存 build/<人>/fields.npz，坐标系：ROI 内的原图像素。"""
import sys, os, numpy as np, cv2
import scipy.sparse as sp
from scipy.sparse.linalg import spsolve, cg, splu
from scipy.interpolate import PchipInterpolator, CubicSpline
from contours import load, marks, eye, EXPR


def curve(p, n=200):
    """过点的光滑曲线，按弧长均匀取 n 点。"""
    p = np.asarray(p, float); t = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
    t, i = np.unique(t, return_index=True); p = p[i]
    f = CubicSpline(t, p) if len(t) > 2 else (lambda s: np.c_[np.interp(s, t, p[:, 0]), np.interp(s, t, p[:, 1])])
    q = f(np.linspace(0, t[-1], 800)); a = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]
    s = np.linspace(0, a[-1], n); return np.c_[np.interp(s, a, q[:, 0]), np.interp(s, a, q[:, 1])]


def sample(img, p):
    return cv2.remap(img, p[:, 0].astype(np.float32)[None], p[:, 1].astype(np.float32)[None], cv2.INTER_LINEAR)[0]


def eye_curves(img, m, side, blink=False, n=60):
    """上眼睑边、下眼睑边，都从外眼角到内眼角。"""
    p = m[side]; out, inn = (p[p[:, 0].argmin()], p[p[:, 0].argmax()]) if side == "le" else (p[p[:, 0].argmax()], p[p[:, 0].argmin()])
    W = abs(inn[0] - out[0])
    if blink:
        q = p[np.argsort(p[:, 0])]; q = q if side == "le" else q[::-1]
        x = np.linspace(out[0], inn[0], n); c = np.polyfit(q[:, 0], q[:, 1], 2); c = np.c_[x, np.polyval(c, x)]
        return c, c.copy()
    r = eye(img, p); ms, (bx, by, k) = r
    xs = np.linspace(out[0], inn[0], n); up, lo = [], []
    for i, x in enumerate(xs[1:-1]):
        f = (i + 1) / (n - 1); col = np.nonzero(ms[:, int(np.clip((x - bx) * k, 0, ms.shape[1] - 1))])[0]
        if .22 < f < .8 and len(col): up.append((x, col[0] / k + by + .022 * W)); lo.append((x, col[-1] / k + by))
    res = []
    for q in (up, lo):
        q = np.array(q)
        # 两头钉住眼角的四次曲线
        t = (q[:, 0] - out[0]) / (inn[0] - out[0]); base = out[1] + t * (inn[1] - out[1]); B = np.c_[t * (1 - t), t * (1 - t) * (t - .5), t * (1 - t) * (t - .5) ** 2]
        c = np.linalg.lstsq(B, q[:, 1] - base, rcond=None)[0]
        t = (xs - out[0]) / (inn[0] - out[0]); res.append(np.c_[xs, out[1] + t * (inn[1] - out[1]) + np.c_[t * (1 - t), t * (1 - t) * (t - .5), t * (1 - t) * (t - .5) ** 2] @ c])
    res[1][:, 1] = np.maximum(res[1][:, 1], res[0][:, 1] + .5)
    return res[0], res[1]


def mouth_curves(img, m, closed):
    """上唇内缘、下唇内缘（闭着时两条重合），外唇上缘、外唇下缘；都从图左到图右。"""
    L, I = m["lips"], m["inner"]
    # Vision 的外唇点：13 是左嘴角，0–6 上唇，7 是右嘴角，8–12 下唇（从右往左）
    l, r, top, bot = L[13], L[7], L[:7], L[8:13][::-1]; w = r[0] - l[0]
    cl, cr = l + [.035 * w, 0], r - [.035 * w, 0]
    u, d = I[:3][I[:3, 0].argsort()], I[3:][I[3:, 0].argsort()]
    if closed:
        mid = curve(np.vstack([cl, (u + d) / 2, cr]))
        g = cv2.GaussianBlur(cv2.cvtColor(np.clip(img, 0, 255).astype(np.uint8), cv2.COLOR_BGR2GRAY).astype(np.float32), (0, 0), .8)
        off = np.arange(-7, 7.1, .5); prof = np.stack([sample(g, mid + [0, o]) for o in off], 1) + .25 * off ** 2 / 4
        o = off[prof.argmin(1)]; s = np.linspace(0, 1, len(mid)); k = (s > .04) & (s < .96)
        o = np.polyval(np.polyfit(s[k], o[k], 6), s) * np.clip(np.minimum(s, 1 - s) / .02, 0, 1); mid[:, 1] += o; u2 = d2 = mid
    else:
        u2, d2 = curve(np.vstack([cl, u, cr])), curve(np.vstack([cl, d, cr]))
        lab = cv2.GaussianBlur(cv2.cvtColor(np.clip(img, 0, 255).astype(np.uint8), cv2.COLOR_BGR2LAB).astype(np.float32), (0, 0), 1.); lip = np.hypot(lab[..., 1] - 128, lab[..., 2] - 128) + .25 * lab[..., 0] * 0
        off = np.arange(-12, 12.1, .5); s = np.linspace(0, 1, 200)
        for c, sign in ((u2, -1), (d2, 1)):  # 贴到“嘴里 → 嘴唇”颜色变化最大的那条线上
            pr = np.stack([sample(lip, c + [0, o]) for o in off], 1); g = sign * np.gradient(pr, axis=1) * 2 - .012 * off ** 2 * (1 + 6 * (np.minimum(s, 1 - s) < .1))[:, None]
            o = off[g.argmax(1)]; k = (s > .06) & (s < .94); o = np.polyval(np.polyfit(s[k], cv2.medianBlur(o[k].astype(np.float32)[None], 5)[0], 6), s) * np.clip(np.minimum(s, 1 - s) / .1, 0, 1); c[:, 1] += o
        d2[:, 1] = np.maximum(d2[:, 1], u2[:, 1] + .3)
    return u2, d2, curve(np.vstack([l, top, r])), curve(np.vstack([l, bot, r]))


class Grid:
    """ROI 上的解算网格：嘴缝断开，眼眶里不算。"""
    def __init__(s, box, step, slit, holes):
        s.x0, s.y0, x1, y1 = box; s.step = step; s.w, s.h = int((x1 - s.x0) / step) + 1, int((y1 - s.y0) / step) + 1
        X, Y = np.meshgrid(np.arange(s.w), np.arange(s.h)); s.P = np.c_[X.ravel(), Y.ravel()] * step + [s.x0, s.y0]
        s.slit = slit; ys = np.interp(s.P[:, 0], slit[:, 0], slit[:, 1]); s.inx = (s.P[:, 0] > slit[0, 0]) & (s.P[:, 0] < slit[-1, 0]); s.above = s.P[:, 1] < ys
        s.hole = np.zeros(len(s.P), bool)
        for up, lo in holes:
            a = np.argsort(up[:, 0]); s.hole |= (s.P[:, 0] > up[:, 0].min()) & (s.P[:, 0] < up[:, 0].max()) & (s.P[:, 1] > np.interp(s.P[:, 0], up[a, 0], up[a, 1])) & (s.P[:, 1] < np.interp(s.P[:, 0], lo[a, 0], lo[a, 1]))
        idx = np.arange(s.w * s.h).reshape(s.h, s.w); E = np.vstack([np.c_[idx[:, :-1].ravel(), idx[:, 1:].ravel()], np.c_[idx[:-1].ravel(), idx[1:].ravel()]])
        cut = (s.inx[E[:, 0]] & s.inx[E[:, 1]] & (s.above[E[:, 0]] != s.above[E[:, 1]])) | s.hole[E[:, 0]] | s.hole[E[:, 1]]; E = E[~cut]
        n = len(s.P); A = sp.coo_matrix((np.ones(len(E)), (E[:, 0], E[:, 1])), (n, n)); A = (A + A.T).tocsr(); s.L = sp.diags(np.asarray(A.sum(1)).ravel()) - A

    def near(s, p, side=None):
        """曲线上的点 → 所在一侧最近的格点。"""
        c = np.round((p - [s.x0, s.y0]) / s.step).astype(int); out = []
        for (x, y), q in zip(c, p):
            best = None
            for dy in range(-3, 4):
                for dx in (0, -1, 1):
                    X, Y = x + dx, y + dy
                    if not (0 <= X < s.w and 0 <= Y < s.h): continue
                    i = Y * s.w + X
                    if s.hole[i] or (side is not None and s.inx[i] and s.above[i] != side): continue
                    d = np.hypot(*(s.P[i] - q))
                    if best is None or d < best[0]: best = (d, i)
            out.append(best[1] if best else -1)
        return np.array(out)

    def solve(s, cons, dense=None, stiff=(.02, 1.)):
        """cons: [(格点, 位移, 权重)]；dense: (位移场, 权重场)。"""
        n = len(s.P); W = np.zeros(n); B = np.zeros((n, 2))
        for i, d, w in cons:
            k = i >= 0; np.add.at(W, i[k], w); np.add.at(B, i[k], w * d[k])
        if dense is not None: W += dense[1]; B += dense[1][:, None] * dense[0]
        M = (stiff[1] * (s.L.T @ s.L) + stiff[0] * s.L + sp.diags(W + 1e-7)).tocsc(); lu = splu(M); return np.c_[lu.solve(B[:, 0]), lu.solve(B[:, 1])]


def build(who, root, step=2):
    f = f"{root}/ref/{who}"; M = marks(f); img, alpha = load(f + "/base.png"); I = {n: load(f"{f}/{n}.png")[0] for n in EXPR}
    b = M["base"]; C = b["contour"]; cx0, cx1, cy1 = C[:, 0].min(), C[:, 0].max(), C[:, 1].max(); W = cx1 - cx0
    box = (int(cx0 - .12 * W), int(b["lb"][:, 1].min() - .42 * W), int(cx1 + .12 * W), int(cy1 + .42 * W))
    B = dict(mouth=mouth_curves(img, b, True), le=eye_curves(img, b, "le"), re=eye_curves(img, b, "re"))
    g = Grid(box, step, B["mouth"][0], [B["le"], B["re"]]); out = dict(box=np.array(box), step=step, P=g.P, shape=np.array([g.h, g.w]), hole=g.hole, inx=g.inx, above=g.above)
    for k, v in B.items():
        for i, c in enumerate(v): out[f"base_{k}{i}"] = c
    edge = np.zeros((g.h, g.w)); edge[:4] = edge[:, :3] = edge[:, -3:] = edge[-4:] = 1; edge = np.nonzero(edge.ravel())[0]
    MX, MY = g.P[:, 0].reshape(g.h, g.w).astype(np.float32), g.P[:, 1].reshape(g.h, g.w).astype(np.float32)
    lite = lambda x: cv2.cvtColor(np.clip(x, 0, 255).astype(np.uint8), cv2.COLOR_BGR2GRAY)
    base_s = cv2.remap(img.astype(np.float32), MX, MY, cv2.INTER_AREA)
    mouthy = cv2.GaussianBlur((g.inx.reshape(g.h, g.w) & (np.abs(MY - np.interp(MX, B["mouth"][0][:, 0], B["mouth"][0][:, 1])) < .03 * W)).astype(np.float32), (0, 0), 1.5)
    for n in EXPR:
        m, x = M[n], I[n]; opened = n in ("A", "O", "E")
        K = dict(mouth=mouth_curves(x, m, not opened), le=eye_curves(x, m, "le", n == "blink"), re=eye_curves(x, m, "re", n == "blink"))
        cons = [(edge, np.zeros((len(edge), 2)), 10.)]
        for j, side in enumerate((True, False)): cons.append((g.near(B["mouth"][j], side), K["mouth"][j] - B["mouth"][j], 4.))
        for j in (2, 3): cons.append((g.near(B["mouth"][j]), K["mouth"][j] - B["mouth"][j], 1.))
        eyes = n in ("smile", "surprise", "worry", "blink")
        for s_ in ("le", "re"):
            for j in (0, 1): cons.append((g.near(B[s_][j]), (K[s_][j] - B[s_][j]) * (1. if eyes else 0.), 4.))
        for q in ("nose", "crest", "contour"):
            if q == "contour" and not opened: continue
            cons.append((g.near(b[q]), m[q] - b[q], .3 if q != "contour" else .15))
        brow = [(g.near(curve(b[q][j], 40)), curve(m[q][j], 40) - curve(b[q][j], 40), 1.) for q in ("lb", "rb") for j in (slice(0, 3), slice(3, 6))] if n in ("surprise", "worry") else []
        d = g.solve(cons + brow)
        for it in range(4):  # 用光流把肌肤的细小移动补上
            wx = cv2.remap(x.astype(np.float32), MX + d[:, 0].reshape(g.h, g.w).astype(np.float32), MY + d[:, 1].reshape(g.h, g.w).astype(np.float32), cv2.INTER_LINEAR)
            dis = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM); a_, b_ = lite(base_s), lite(wx)
            fw, bw = dis.calc(a_, b_, None), dis.calc(b_, a_, None)
            back = cv2.remap(bw, np.arange(g.w)[None].repeat(g.h, 0).astype(np.float32) + fw[..., 0], np.arange(g.h)[:, None].repeat(g.w, 1).astype(np.float32) + fw[..., 1], cv2.INTER_LINEAR)
            err = np.hypot(*(fw + back).transpose(2, 0, 1)); tex = cv2.GaussianBlur(np.abs(cv2.Laplacian(base_s.mean(2), cv2.CV_32F)), (0, 0), 3)
            conf = np.exp(-(err / .6) ** 2) * np.exp(-(cv2.GaussianBlur(np.abs(a_.astype(np.float32) - b_), (0, 0), 2) / 14) ** 2) * np.clip(tex / 6, .05, 1) * (np.hypot(*fw.transpose(2, 0, 1)) < 12) * (1 - np.clip(mouthy * 2, 0, 1)) * ~g.hole.reshape(g.h, g.w)
            d = g.solve(cons, (d + fw.reshape(-1, 2) * step, .05 * conf.ravel()))
        out["d_" + n] = d.astype(np.float32)
        for k_, v in K.items():
            for i, c in enumerate(v): out[f"{n}_{k_}{i}"] = c
    os.makedirs(f"{root}/build/{who}", exist_ok=True); np.savez(f"{root}/build/{who}/fields.npz", **out)
    # 核对图：把每张表情拉回原脸的位置，对得上就该跟原脸重合
    rows = []
    for n in EXPR:
        d = out["d_" + n].reshape(g.h, g.w, 2); r = cv2.remap(I[n].astype(np.float32), MX + d[..., 0], MY + d[..., 1], cv2.INTER_LINEAR); rows.append(r)
    v = np.hypot(*out["d_A"].T).reshape(g.h, g.w); rows.append(cv2.applyColorMap(np.clip(v * 3, 0, 255).astype(np.uint8), cv2.COLORMAP_TURBO).astype(np.float32))
    cv2.imwrite(f"{root}/build/{who}/check_fields.jpg", np.vstack([np.hstack(rows[:4]), np.hstack(rows[4:])]).astype(np.uint8))


if __name__ == "__main__":
    build(sys.argv[1], os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
