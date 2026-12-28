"""眼镜：从戴镜和摘镜两张原画的差里描出镜框，长成有厚度的 3D 镜框，再接两条镜腿到耳朵。"""
import cv2, numpy as np
from scipy.ndimage import distance_transform_edt, map_coordinates, gaussian_filter1d

K = 3  # 每个原画像素描 3×3 格
pick = lambda im, x, y: np.stack([map_coordinates(im[..., i], [y, x], order=1, mode="nearest") for i in range(im.shape[2])], -1)


def ridge(g, b):
    d = np.abs(g.astype(np.float32) - b.astype(np.float32)).max(2); return np.maximum(d - cv2.GaussianBlur(d, (0, 0), 7) * .8, 0)


def rim(d, eye, n=540):
    """一只镜圈：以镜片中心为圆心，每个角度找差得最明显的半径，首尾相接、前后连贯。返回 n×2 曲线。"""
    w = np.ptp(eye[:, 0]); c = np.array([eye[:, 0].mean(), eye[:, 1].mean() + .16 * w]); th = np.arange(n) * 2 * np.pi / n; R = np.arange(.28 * w, 1.15 * w, .5)
    X, Y = c[0] + R[None] * np.cos(th)[:, None], c[1] + R[None] * np.sin(th)[:, None]; C = map_coordinates(cv2.GaussianBlur(d, (0, 0), 1.), [Y, X], order=1)
    q = np.zeros(d.shape, np.uint8); cv2.fillConvexPoly(q, cv2.convexHull(eye.astype(np.int32)), 1); inn = distance_transform_edt(q == 0); C = np.minimum(C, 70) * (np.clip((map_coordinates(inn, [Y, X], order=1) - .06 * w) / (.05 * w), 0, 1))
    S = np.vstack([C, C, C]); best = S[0].copy(); back = np.zeros(S.shape, int); k = 5; pen = np.array([4. * abs(j) for j in range(-k, k + 1)])
    for i in range(1, len(S)):
        cand = np.stack([np.pad(best, k, constant_values=-1e9)[j:j + len(R)] - pen[j] for j in range(2 * k + 1)]); a = cand.argmax(0); back[i] = np.arange(len(R)) + a - k; best = cand[a, np.arange(len(R))] + S[i]
    j = int(best.argmax()); path = np.zeros(len(S), int)
    for i in range(len(S) - 1, -1, -1): path[i] = j; j = back[i][j]
    r = gaussian_filter1d(R[path[n:2 * n]], 2.2, mode="wrap"); p = np.c_[c[0] + r * np.cos(th), c[1] + r * np.sin(th)]
    # 换成等距的点
    q = np.vstack([p, p[:1]]); s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))]; t = np.linspace(0, s[-1], n, endpoint=False); return np.c_[np.interp(t, s, q[:, 0]), np.interp(t, s, q[:, 1])]


def tube(c, z, ru, rz, g, d=None, closed=False, sides=12, sm=4, up=None):
    """沿曲线 c（原画坐标）长一根管子：正面看宽 2·ru，前后厚 2·rz，颜色照原画取。d 是差值图，皮肤的颜色不混进来。"""
    n = len(c); t = (np.roll(c, -1, 0) - np.roll(c, 1, 0)) if closed else np.gradient(c, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True) + 1e-9; nn = np.c_[-t[:, 1], t[:, 0]] if up is None else np.tile(up, (n, 1)); ru, rz, z = (np.broadcast_to(np.asarray(v, float), n) for v in (ru, rz, z)); ph = np.arange(sides) * 2 * np.pi / sides + np.pi / sides; u, h = np.cos(ph), np.sin(ph)
    P = np.stack([c[:, 0:1] + nn[:, :1] * ru[:, None] * u, c[:, 1:2] + nn[:, 1:] * ru[:, None] * u, z[:, None] + rz[:, None] * h], -1); X, Y = P[..., 0], P[..., 1]
    C = pick(g.astype(np.float32), X, Y)
    if d is not None:
        w = np.maximum(map_coordinates(d, [Y, X], order=1) - 12, .5)[..., None]; m = "wrap" if closed else "nearest"; C = gaussian_filter1d(C * w, sm, axis=0, mode=m) / gaussian_filter1d(w, sm, axis=0, mode=m)
    N = np.stack([nn[:, :1] * u, nn[:, 1:] * u, np.broadcast_to(h, X.shape)], -1); i = np.arange(n * sides).reshape(n, sides); j, i2 = np.roll(i, -1, 1), (np.roll(i, -1, 0) if closed else i[1:]); i1, j1 = (i, j) if closed else (i[:-1], j[:-1]); j2 = np.roll(i, -1, 1); j2 = np.roll(j2, -1, 0) if closed else j2[1:]
    T = np.vstack([np.stack([i1, i2, j2], -1).reshape(-1, 3), np.stack([i1, j2, j1], -1).reshape(-1, 3)]); P, C, N = P.reshape(-1, 3), C.reshape(-1, 3), N.reshape(-1, 3)
    if not closed:  # 两头封口
        for e, q in ((0, i[0]), (-1, i[-1])): k = len(P); P = np.vstack([P, [c[e, 0], c[e, 1], z[e]]]); C = np.vstack([C, C[q].mean(0)]); N = np.vstack([N, [0, 0, 1]]); T = np.vstack([T, np.c_[q, np.roll(q, -1), np.full(sides, k)]])
    return P, T, C, N


def build(g, b, eyes, depth, side):
    """depth：脸的深度图（越大越靠前）。side(k, y, z)：第 k 边（0 画面左、1 右）镜腿在深度 z 处该走的 x。返回 (点, 面, 颜色 BGR, 法线)。"""
    d = ridge(g, b); rims = [rim(d, e) for e in eyes]; L, R = rims; w = np.mean([np.ptp(e[:, 0]) for e in eyes]); r = max(1.9, .02 * w); out = []
    top, mid = min(L[:, 1].min(), R[:, 1].min()), (L[:, 1].mean() + R[:, 1].mean()) / 2; N = d.shape[0]
    def path(x0, x1, y0, y1, deg):  # 横着走的零件：每一列找差得最明显的行，拟合成一条线，再量粗细
        xs = np.arange(x0, x1, .5); ys = np.arange(y0, y1, .5); C = map_coordinates(cv2.GaussianBlur(d, (0, 0), 2), np.meshgrid(ys, xs, indexing="ij"), order=1); a = ys[C.argmax(0)]; m = np.median(a); ok = np.abs(a - m) < .08 * w; f = np.polyfit(xs[ok], a[ok], deg, w=C.max(0)[ok]); c = np.c_[xs, np.polyval(f, xs)]; u = np.arange(-9, 9.1, .25); D = map_coordinates(d, [c[:, 1:] + u, c[:, :1] + 0 * u], order=1); return c, np.clip((D > 24).sum(1).astype(float) * .125, 1.6, .06 * w)
    br, bw = path(L[:, 0].max() - .015 * w, R[:, 0].min() + .015 * w, top, mid, 2)
    # 镜面：中间贴着鼻梁，往两边顺着脸往后弯，处处离脸有一点空
    allp = np.vstack([L, R, br]); face = map_coordinates(cv2.dilate(depth.astype(np.float32), np.ones((9, 9), np.uint8)), [allp[:, 1], allp[:, 0]], order=1); ok = face > np.percentile(face, 2) - 40; x_ = allp[:, 0] - br[:, 0].mean(); best = None
    for k in np.linspace(0, 1.2, 25):
        z0 = (face + k * x_ ** 2 / (4 * w))[ok].max() + .05 * w; s = (z0 - k * x_ ** 2 / (4 * w) - face)[ok].mean(); best = min(best or (9e9,), (s, z0, k))
    _, z0, k = best; zg = lambda x: z0 - k * (x - br[:, 0].mean()) ** 2 / (4 * w)
    for p in rims: out.append(tube(p, zg(p[:, 0]), r, r * 1.25, g, d, closed=True))
    out.append(tube(br, zg(br[:, 0]) + .3 * r, gaussian_filter1d(np.minimum(bw, .035 * w), 8), r * 1.3, g, d, up=[0, 1.]))
    for e, (x0, x1) in enumerate(((L[:, 0].min() - .36 * w, L[:, 0].min() + .02 * w), (R[:, 0].max() - .02 * w, R[:, 0].max() + .36 * w))):
        c, h = path(x0, x1, top - .02 * w, mid, 1); c, h = (c[::-1], h[::-1]) if e == 0 else (c, h); D = map_coordinates(cv2.GaussianBlur(d, (0, 0), 1.5), [c[:, 1], c[:, 0]], order=1); far = np.nonzero(D > 22)[0]; far = min(int(far.max()) + 1, len(c)) if len(far) else len(c); c, h = c[:max(far, 24)], gaussian_filter1d(np.minimum(h, .05 * w), 6)[:max(far, 24)]
        t = np.linspace(0, 1, len(c)); z = zg(c[0, 0]) - (t ** 2) * .22 * w; P = tube(c, z, h, r * 1.3, g, d, up=[0, 1.]); out.append(P)
        # 镜腿：从桩头往后到耳朵，尾巴往下弯
        ze = np.linspace(0, 1, 60); z1 = z[-1] - ze * 2.1 * w; col = np.median(np.vstack([o_[2] for o_ in out[:2]]), 0); yl = c[-1, 1] + 0 * ze + .12 * w * np.clip((ze - .85) / .15, 0, 1) ** 2; xl = np.array([side(e, y, zz) for y, zz in zip(yl, z1)]); s = np.clip(ze / .25, 0, 1); s = s * s * (3 - 2 * s); xl = gaussian_filter1d(c[-1, 0] * (1 - s) + np.clip(xl, c[-1, 0] - (.04 if e == 0 else .5) * w, c[-1, 0] + (.04 if e else .5) * w) * s, 2, mode="nearest"); ph = np.arange(10) * 2 * np.pi / 10; hh = h[-12:].mean() * (1 - .25 * ze)
        P = np.stack([xl[:, None] + .7 * r * np.cos(ph), yl[:, None] + hh[:, None] * np.sin(ph), np.repeat(z1[:, None], 10, 1)], -1); n_ = np.stack([np.broadcast_to(np.cos(ph), P.shape[:2]), np.broadcast_to(np.sin(ph), P.shape[:2]), 0 * P[..., 0]], -1); i = np.arange(600).reshape(60, 10); j = np.roll(i, -1, 1); T = np.vstack([np.stack([i[:-1], i[1:], j[1:]], -1).reshape(-1, 3), np.stack([i[:-1], j[1:], j[:-1]], -1).reshape(-1, 3)]); out.append((P.reshape(-1, 3), T, np.clip(col * (1 + .25 * -np.sin(ph))[None, :, None], 0, 255).repeat(60, 0).reshape(-1, 3), n_.reshape(-1, 3)))
    for x, sg in ((L, 1), (R, -1)):  # 鼻托：两粒小扁珠，贴向鼻梁
        y = br[:, 1].mean() + .24 * w; q = x[np.abs(x[:, 1] - y) < 2]; xe = (q[:, 0].max() if sg > 0 else q[:, 0].min()) + sg * .012 * w; a, bb = np.meshgrid(np.linspace(0, 2 * np.pi, 20, endpoint=False), np.linspace(0, np.pi, 11)); S_ = np.stack([np.cos(a) * np.sin(bb), np.cos(bb), np.sin(a) * np.sin(bb)], -1); P = S_ * [.034 * w, .075 * w, .03 * w]; fz = map_coordinates(depth.astype(np.float32), [[y], [xe + sg * 3]], order=1)[0]; P = P + [xe, y, min(zg(xe) - .02 * w, fz + .06 * w)]; i = np.arange(220).reshape(11, 20); j = np.roll(i, -1, 1); T = np.vstack([np.stack([i[:-1], i[1:], j[1:]], -1).reshape(-1, 3), np.stack([i[:-1], j[1:], j[:-1]], -1).reshape(-1, 3)]); out.append((P.reshape(-1, 3), T, pick(g.astype(np.float32), P[..., 0], P[..., 1]).reshape(-1, 3), S_.reshape(-1, 3)))
    off, V, F, C, M = 0, [], [], [], []
    for P, T, c, n in out: V.append(P); F.append(T + off); C.append(c); M.append(n); off += len(P)
    return np.vstack(V), np.vstack(F), np.vstack(C), np.vstack(M)
