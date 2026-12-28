"""组装会说话的头：干净的脸皮（切好眼眶、嘴缝）+ TRELLIS 的头发耳朵衣服 + 眼球 + 牙齿舌头 + 七种表情。
输出 build/<人>/head.npz（给预览和打包用）和三张贴图。单位=原画像素，x 右 y 下 z 朝观众。"""
import sys, os, json, numpy as np, cv2
from scipy.ndimage import median_filter, gaussian_filter1d
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter, distance_transform_edt
from contours import load, marks, pick, EXPR
from align import raster, N
H = 1.5
STATIC, FACE, MOUTH, EYEL, EYER, FRINGE, GLASS = range(7)
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


def cut(P, F, phi):
    """沿 phi=0 把三角形切开。返回新的点、面、每点的 phi；切出来的点 phi 恰为 0。"""
    s = np.sign(phi); a, b, c = F.T; cross = (s[F].min(1) < 0) & (s[F].max(1) > 0); keep = F[~cross]; out = [keep]; new, key = [], {}
    def mid(i, j):
        k = (i, j) if i < j else (j, i)
        if k not in key: t = phi[k[0]] / (phi[k[0]] - phi[k[1]]); key[k] = len(P) + len(new); new.append(P[k[0]] * (1 - t) + P[k[1]] * t)
        return key[k]
    add = []
    for f in F[cross]:
        g = s[f]; z = np.nonzero(g == 0)[0]
        if len(z) == 1: i = z[0]; v0, v1, v2 = f[i], f[(i + 1) % 3], f[(i + 2) % 3]; m = mid(v1, v2); add += [(v0, v1, m), (v0, m, v2)]
        else:
            i = [k for k in range(3) if (g == g[k]).sum() == 1][0]; v0, v1, v2 = f[i], f[(i + 1) % 3], f[(i + 2) % 3]; m1, m2 = mid(v0, v1), mid(v0, v2); add += [(v0, m1, m2), (m1, v1, v2), (m1, v2, m2)]
    if add: out.append(np.array(add)); P = np.vstack([P, np.array(new)]); phi = np.r_[phi, np.zeros(len(new))]
    return P, np.vstack(out), phi


def main(who, root):
    f, b = f"{root}/ref/{who}", f"{root}/build/{who}"; Z = np.load(b + "/fields.npz"); A = np.load(b + "/aligned.npz"); M = marks(f)["base"]
    V, F, nrm, col = A["V"].astype(float), A["F"], A["n"].astype(float), A["c"].astype(float); img, alpha = load(f + "/base.png"); I = {n: load(f"{f}/{n}.png")[0] for n in EXPR}
    tri, zmap, _ = raster(V, F, N); zmap = np.where(tri > 0, zmap, np.nan)
    C = M["contour"]; W = C[:, 0].max() - C[:, 0].min(); chin = C[C[:, 1].argmax()]; cx = (C[:, 0].max() + C[:, 0].min()) / 2
    slit, eyes = Z["base_mouth0"], {"le": (Z["base_le0"], Z["base_le1"]), "re": (Z["base_re0"], Z["base_re1"])}
    x0, y0, x1, y1 = Z["box"]; st, (gh, gw) = int(Z["step"]), Z["shape"]; above = Z["above"].reshape(gh, gw); inx = Z["inx"].reshape(gh, gw)

    # ---------- 脸皮范围
    cen = np.array([cx, (chin[1] + M["lb"][:, 1].min()) / 2]); C2 = C[C[:, 1].argsort()] if False else C; q = cen + (C2 - cen) * np.where(C2[:, 1:] > chin[1] - .12 * W, .9, .84)
    br = np.vstack([M["lb"], M["rb"]]); top = br[:, 1].min() - .12 * W; q = np.vstack([q, [[q[-1, 0], top], [q[0, 0], top]]]) if q[0, 0] > q[-1, 0] else np.vstack([q, [[q[-1, 0], top], [q[0, 0], top]]])
    D = np.zeros((N, N), np.uint8); cv2.fillPoly(D, [np.int32(q)], 1); D = cv2.GaussianBlur(D.astype(np.float32), (0, 0), 8) > .5
    zf = np.where(np.isnan(zmap), np.nanmin(zmap), zmap).astype(np.float32); med = cv2.medianBlur(zf, 5); eyetop = min(e[0][:, 1].min() for e in eyes.values()); upz = 1 - ss(eyetop - .05 * W, eyetop - .02 * W, np.arange(N))[:, None]; med = (med * (1 - upz) + cv2.GaussianBlur(cv2.morphologyEx(med, cv2.MORPH_CLOSE, cv2.getStructuringElement(2, (int(.07 * W) | 1,) * 2)), (0, 0), 4) * upz).astype(np.float32); g = np.hypot(cv2.Sobel(cv2.GaussianBlur(med, (0, 0), 2), 5, 1, 0) / 8, cv2.Sobel(cv2.GaussianBlur(med, (0, 0), 2), 5, 0, 1) / 8)
    lum = cv2.GaussianBlur(cv2.cvtColor(np.clip(img, 0, 255).astype(np.uint8), 6), (0, 0), 2); feat = np.zeros((N, N), np.uint8)
    for k in ("lb", "rb", "lips", "nose"): cv2.fillConvexPoly(feat, cv2.convexHull(np.int32(M[k])), 1)
    for u, l in eyes.values(): cv2.fillConvexPoly(feat, cv2.convexHull(np.int32(np.vstack([u, l]))), 1)
    feat = cv2.dilate(feat, cv2.getStructuringElement(2, (int(.09 * W) | 1,) * 2)); skinL = np.median(lum[D]); bad = ((lum < .55 * skinL) & (feat == 0)) | (g > 2.6)
    bad = cv2.dilate(cv2.morphologyEx(bad.astype(np.uint8), cv2.MORPH_OPEN, np.ones((3, 3), np.uint8)), np.ones((7, 7), np.uint8)) > 0; low = np.zeros_like(D); low[int(br[:, 1].min()):] = 1; bad &= ~((feat > 0) & (g < 3.5))
    D &= ~bad; n_, lb, sta, _ = cv2.connectedComponentsWithStats(D.astype(np.uint8)); D = lb == 1 + sta[1:, 4].argmax(); D = cv2.morphologyEx(D.astype(np.uint8), cv2.MORPH_CLOSE, cv2.getStructuringElement(2, (9, 9))) > 0; D = cv2.GaussianBlur(D.astype(np.float32), (0, 0), 3) > .5
    bh = np.zeros((N, N), np.uint8)
    for k in ('lb', 'rb'): cv2.fillConvexPoly(bh, cv2.convexHull(np.int32(M[k])), 1)
    D |= cv2.dilate(bh, cv2.getStructuringElement(2, (int(.075 * W) | 1,) * 2)) > 0; D = cv2.GaussianBlur(D.astype(np.float32), (0, 0), 3) > .5
    inv = (~D).astype(np.uint8); n_, lb, sta, _ = cv2.connectedComponentsWithStats(inv); D |= np.isin(lb, [k for k in range(1, n_) if sta[k, 0] > 0 and sta[k, 1] > 0 and sta[k, 0] + sta[k, 2] < N and sta[k, 1] + sta[k, 3] < N])
    # 深度：在脸皮范围里抹平小疙瘩
    w_ = cv2.GaussianBlur(D.astype(np.float32), (0, 0), 2.2); zs = np.where(D, cv2.GaussianBlur(np.where(D, med, 0), (0, 0), 2.2) / np.maximum(w_, 1e-3), zf)

    rim = 1 - ss(2, 12, distance_transform_edt(D)); zs = np.where(D, zs * (1 - rim) + cv2.GaussianBlur(med, (0, 0), 1.2) * rim, zs).astype(np.float32)

    # ---------- 眼球
    sur, _ = load(f + "/surprise.png"); ball = {}
    for s in ("le", "re"):
        su, sl = Z[f"surprise_{s}0"], Z[f"surprise_{s}1"]; pm = np.zeros((N, N), np.uint8); cv2.fillPoly(pm, [np.int32(np.vstack([su, sl[::-1]]))], 1); gl = cv2.cvtColor(np.clip(sur, 0, 255).astype(np.uint8), 6)
        blue = (sur[..., 0] - sur[..., 2] > 14) & (gl < 205)  # 浅色眼睛的虹膜不暗，但偏蓝；眼白几乎没颜色，眼角发红
        dk = cv2.morphologyEx((((gl < 110) | blue) & (pm > 0)).astype(np.uint8), cv2.MORPH_CLOSE, cv2.getStructuringElement(2, (9, 9))) if (blue & (pm > 0)).sum() > 150 else (gl < 110) & (pm > 0)
        dk = cv2.morphologyEx((np.asarray(dk, bool) & (pm > 0)).astype(np.uint8), cv2.MORPH_OPEN, cv2.getStructuringElement(2, (7, 7))); n_, lb, sta, cen_ = cv2.connectedComponentsWithStats(dk); k = 1 + sta[1:, 4].argmax(); hull = cv2.convexHull(np.argwhere(lb == k)[:, ::-1].astype(np.int32)); (ix, iy), r = cv2.minEnclosingCircle(hull); r = (cv2.contourArea(hull) / np.pi) ** .5
        bu, bl = eyes[s]; pm0 = np.zeros((N, N), np.uint8); cv2.fillPoly(pm0, [np.int32(np.vstack([bu, bl[::-1]]))], 1); gb = cv2.cvtColor(np.clip(img, 0, 255).astype(np.uint8), 6).astype(float); yy, xx = np.nonzero(pm0); vv = gb[yy, xx]; best = tone = None
        if (blue & (pm > 0)).sum() > 150:  # 浅色眼睛：按“蓝的一圈连同中间的瞳孔”找，不然睫毛的影子会把它往上拽
            iris = cv2.morphologyEx(((img[..., 0] - img[..., 2] > 14) & (gb < 205) & (pm0 > 0)).astype(np.uint8), cv2.MORPH_CLOSE, cv2.getStructuringElement(2, (int(r) | 1,) * 2)); tone = np.where(iris[yy, xx] > 0, 1., np.where(vv < 105, 0., -1.))  # 睫毛影子里看不清的不算数
        for px in np.arange(xx.min() + r * .7, xx.max() - r * .7, .5):
            for py in np.arange(yy.max() - 1.5 * r, yy.max() - .3 * r, .5):
                k = np.hypot(xx - px, yy - py) < r
                if k.sum() < 50 or (~k).sum() < 50: continue
                sc = vv[~k].mean() - vv[k].mean() + .02 * k.sum() ** .5 if tone is None else tone[k].sum() - np.maximum(tone[~k], 0).sum()
                if best is None or sc > best[0]: best = (sc, px, py)
        ex, ey = best[1:]; R = 2.05 * r; ps = np.vstack([bu, bl]); lz = pick(zs, ps[:, 0], ps[:, 1])[:, 0]; rho2 = (ps[:, 0] - ex) ** 2 + (ps[:, 1] - ey) ** 2; cz = np.median(lz - np.sqrt(np.maximum(R * R - rho2, 0))) - 1.2
        ball[s] = dict(c=np.array([ex, ey, cz]), R=R, r=r, src=(ix, iy), lum=float(np.median(gl[lb == 1 + sta[1:, 4].argmax()]))); print(s, "瞳仁", round(ex, 1), round(ey, 1), "半径", round(r, 1), "惊讶图里", round(ix, 1), round(iy, 1))
    def ballz(B, x, y):
        rho = np.hypot(x - B["c"][0], y - B["c"][1]); k = 1 + .055 * np.exp(-(rho / (B["r"] * .95)) ** 4); return rho, B["c"][2] + np.sqrt(np.maximum((B["R"] * k) ** 2 - rho ** 2, 0))
    def on_ball(x, y, z, lift=1.5):
        """眼皮贴着眼球，不许陷进去。"""
        for s, B in ball.items():
            rho, sz = ballz(B, x, y); z = np.where(rho < .995 * B["R"], np.maximum(z, sz + lift), z)
        return z
    # 眼眶边上的皮贴到眼球上
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32); hole = np.zeros((N, N), np.uint8)
    for s, (u, l) in eyes.items(): cv2.fillPoly(hole, [np.int32(np.vstack([u, l[::-1]]))], 1)
    dist = distance_transform_edt(hole == 0); near = 1 - ss(2, 13, dist); balls = np.full((N, N), -1e9)
    for B in ball.values(): rho, bz = ballz(B, xx, yy); balls = np.maximum(balls, np.where(rho < .97 * B["R"], np.maximum(bz + 1.6, zs - 4), -1e9))
    zs = np.where((balls > -1e8) & (near > 0), zs * (1 - near) + balls * near, zs).astype(np.float32); zs = np.where(dist < 20, cv2.GaussianBlur(zs, (0, 0), 1.2), zs)
    zs = on_ball(xx, yy, zs).astype(np.float32)

    # ---------- 脸皮网格：眼睛和嘴附近的横行加密
    bx = np.nonzero(D.any(0))[0]; by = np.nonzero(D.any(1))[0]; xs = np.arange(bx[0], bx[-1], H); ys, y = [], float(by[0])
    ye = np.vstack([np.vstack(e) for e in eyes.values()])[:, 1]; ym = slit[:, 1]
    while y < by[-1]: ys.append(y); y += .6 if ye.min() - 9 < y < ye.max() + 5 else .8 if ym.min() - 5 < y < ym.max() + 5 else H
    ys = np.array(ys); X, Y = np.meshgrid(xs, ys); P = np.c_[X.ravel(), Y.ravel()]; i = np.arange(len(P)).reshape(X.shape); a, b_, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel()
    odd = ((np.arange(len(ys) - 1)[:, None] + np.arange(len(xs) - 1)) % 2 == 0).ravel(); T = np.vstack([np.c_[a, b_, d][odd], np.c_[a, d, c][odd], np.c_[a, b_, c][~odd], np.c_[b_, d, c][~odd]])
    T = T[D[np.clip(P[T].mean(1)[:, 1].round().astype(int), 0, N - 1), np.clip(P[T].mean(1)[:, 0].round().astype(int), 0, N - 1)]]
    def trace(P, T, cv, lo_pad=0):
        o = np.argsort(cv[:, 0]); cxs, cys = cv[o, 0], cv[o, 1]; line = lambda x: np.interp(x, cxs, cys); ph = P[:, 1] - line(P[:, 0]); k = np.abs(ph) < .22; P = P.copy(); P[k, 1] = line(P[k, 0]); ph[k] = 0
        P, T, ph = cut(P, T, ph); k = (ph == 0) & (P[:, 0] >= cxs[0]) & (P[:, 0] <= cxs[-1]); P[k, 1] = line(P[k, 0]); return P, T
    for u, l in eyes.values(): P, T = trace(P, T, u); P, T = trace(P, T, l)
    P, T = trace(P, T, slit); ctr = P[T].mean(1)
    for u, l in eyes.values():
        o = np.argsort(u[:, 0]); kill = (ctr[:, 0] > u[:, 0].min()) & (ctr[:, 0] < u[:, 0].max()) & (ctr[:, 1] > np.interp(ctr[:, 0], u[o, 0], u[o, 1])) & (ctr[:, 1] < np.interp(ctr[:, 0], l[o, 0], l[o, 1])); T = T[~kill]; ctr = ctr[~kill]
    # 嘴缝：缝上的点一分为二
    sy = lambda x: np.interp(x, slit[:, 0], slit[:, 1]); on = (np.abs(P[:, 1] - sy(P[:, 0])) < 1e-6) & (P[:, 0] > slit[0, 0]) & (P[:, 0] < slit[-1, 0]); dup = np.full(len(P), -1); dup[on] = len(P) + np.arange(on.sum()); below = ctr[:, 1] > sy(ctr[:, 0]); T2 = T.copy(); m_ = below[:, None] & on[T]; T2[m_] = dup[T[m_]]; T = T2
    side = np.r_[on | (P[:, 1] <= sy(P[:, 0])), np.zeros(on.sum(), bool)]; P = np.vstack([P, P[on]]); lip = np.r_[np.where(on, 1, 0), np.full(on.sum(), 2)]
    used = np.unique(T); re = np.full(len(P), -1); re[used] = np.arange(len(used)); P, side, lip, T = P[used], side[used], lip[used], re[T]
    z = pick(zs, P[:, 0], P[:, 1])[:, 0]; print("脸皮", len(P), "点", len(T), "面")

    # ---------- 每种表情的位移
    def field(n):
        d = Z["d_" + n].reshape(gh, gw, 2).astype(float); U, L = d.copy(), d.copy(); hl = Z["hole"].reshape(gh, gw)
        for x in range(gw):
            r = np.nonzero(inx[:, x] & ~above[:, x])[0]; t = np.nonzero(inx[:, x] & above[:, x])[0]
            if len(r) and len(t): U[r, x] = d[t[-1], x]; L[t, x] = d[r[0], x]
            h_ = np.nonzero(hl[:, x])[0]
            if len(h_): m = len(h_) // 2; U[h_[:m + 1], x] = L[h_[:m + 1], x] = d[h_[0] - 1, x]; U[h_[m + 1:], x] = L[h_[m + 1:], x] = d[h_[-1] + 1, x]
        return U, L
    def at(UL, x, y, up): gx, gy = (x - x0) / st, (y - y0) / st; ins = (gx >= 0) & (gx <= gw - 1) & (gy >= 0) & (gy <= gh - 1); return np.where(up[:, None], pick(UL[0], gx, gy), pick(UL[1], gx, gy)) * ins[:, None]
    zsoft = cv2.GaussianBlur(zs, (0, 0), .018 * W)
    fl = {n: field(n) for n in EXPR}; one = np.array([False]); drop = {n: at(fl[n], chin[None, 0], chin[None, 1] - .05 * W, one)[0, 1] for n in EXPR}; al_ = {n: float(np.clip(drop[n] / drop["A"], 0, 1)) for n in EXPR}; al_["A"] = 1.
    print("下巴张开", round(drop["A"], 1), "像素；各表情张嘴比例", {k: round(v, 2) for k, v in al_.items()})
    nose = M["nose"][:, 1].max(); hy = nose - .06 * W; zc = float(pick(zs, chin[:1], chin[1:] - .05 * W)[0, 0]); hz = zc - .72 * W; th = drop["A"] / (zc - hz)
    jaw = lambda y, z: np.stack([np.zeros_like(y), th * (z - hz), -th * (y - hy)], -1)  # 下颌绕耳前的轴转
    mw = slit[-1, 0] - slit[0, 0]; mc = np.array([(slit[-1, 0] + slit[0, 0]) / 2, sy((slit[-1, 0] + slit[0, 0]) / 2)])
    def exact(n, x, y, up, d):
        """眼眶边、嘴缝上的点直接用勾出来的线，保证合得拢。"""
        for s, (u, l) in eyes.items():
            for j, cv in enumerate((u, l)):
                k = (np.abs(y - np.interp(x, *cv[np.argsort(cv[:, 0])].T)) < 1e-4) & (x >= cv[:, 0].min()) & (x <= cv[:, 0].max())
                if n in ("A", "O", "E"): d[k] = 0; continue
                K = Z[f"{n}_{s}{j}"]; o = np.argsort(cv[:, 0]); e = K - cv
                if n == "surprise": e = e - (np.array(ball[s]["src"]) - ball[s]["c"][:2])
                for c_ in (0, 1): d[k, c_] = np.interp(x[k], cv[o, 0], e[o, c_])
                if n == "blink" and j == 0: d[k, 1] += .8
        return d
    def ease(n):
        """每条边线上：勾边给的位移 − 位移场给的位移。"""
        out = []
        for s, (u, l) in eyes.items():
            for j, cv in enumerate((u, l)):
                e = np.zeros_like(cv) if n in ("A", "O", "E") else Z[f"{n}_{s}{j}"] - cv - ((np.array(ball[s]["src"]) - ball[s]["c"][:2]) if n == "surprise" else 0)
                out.append((cv, e - at(fl[n], cv[:, 0], cv[:, 1] + (-1.2 if j == 0 else 1.2), np.ones(len(cv), bool)), (.17 if n == "blink" else .13) * W, None))
        for j in (0, 1): out.append((slit, Z[f"{n}_mouth{j}"] - slit - at(fl[n], slit[:, 0], slit[:, 1] + (-1.2 if j == 0 else 1.2), np.full(len(slit), j == 0)), .06 * W, j == 0))
        return out
    ez = {n: ease(n) for n in EXPR}
    def morph(n, x, y, z, up, skin=1.):
        d = at(fl[n], x, y, up); num, den = np.zeros_like(d), np.full((len(x), 1), 1e-9)
        for cv, e, rad, sd in ez[n]:
            dd, ii = cKDTree(cv).query(np.c_[x, y], distance_upper_bound=rad); k = np.isfinite(dd)
            if sd is not None: k &= up == sd
            w_ = (1 - ss(0, 1, dd[k] / rad))[:, None]; q_ = w_ / (dd[k][:, None] + .5); num[k] += e[ii[k]] * w_ * q_; den[k] += q_
        d = (d + num / den) * np.reshape(skin, (-1, 1)); d = exact(n, x, y, up, d) if np.isscalar(skin) else d
        a = al_[n]; dj = at(fl["A"], x, y, up) * np.reshape(skin, (-1, 1)); lowr = ss(mc[1] - .02 * W, mc[1] + .06 * W, y) if n != "A" else 1.; lowr = np.where(up, lowr * 0 + (n == "A") * 1., 1.) if n == "A" else np.where(up, 0., 1.)
        jy = a * dj[:, 1] * np.where(up, .15, 1.); dz = -jy * np.clip((y - hy) / (zc - hz), 0, .9)
        rest = d - np.c_[a * dj[:, 0] * 0, jy]; sl = pick(zsoft, x + rest[:, 0], y + rest[:, 1])[:, 0] - pick(zsoft, x, y)[:, 0]; dz = dz + np.clip(sl, -14, 14) * np.reshape(skin, -1)
        r = np.hypot((x - mc[0]) / (.62 * mw), (y - mc[1]) / (.5 * mw))
        if n == "O": dz = dz + .13 * mw * np.exp(-(r * 1.35) ** 2)
        if n in ("E", "smile"): dz = dz - .035 * mw * np.exp(-(r * 1.2) ** 2)
        z2 = z + dz
        if n in ("blink", "smile", "surprise", "worry") and np.isscalar(skin): z2 = on_ball(x + d[:, 0], y + d[:, 1], z2)
        return np.c_[d, z2 - z]
    fx, fy = P.T; Dm = {n: morph(n, fx, fy, z, side) for n in EXPR}
    # 噘嘴时牙和口腔往里收，不从嘴角露出来
    tuck = lambda p, n: (np.c_[-.42 * (p[:, 0] - mc[0]), np.zeros(len(p)), np.full(len(p), -.03 * mw)] if n == 'O' else np.array([0, 0, -.08 * mw]) if n in ('smile', 'worry', 'surprise') else 0)
    parts = []
    def add(pos, tri, mode, morphs=None, uv0=None, uv1=None, tint=None, mask=None, front=None, n=None): parts.append(dict(pos=np.asarray(pos, float), tri=np.asarray(tri), mode=mode, morphs=morphs, uv0=uv0, uv1=uv1, tint=tint, mask=mask, front=front, n=n))

    # ---------- 小图集：闭眼、张嘴、咧嘴三块原图 + 两只眼球
    eb = [int(min(e[0][:, 0].min() for e in eyes.values()) - .1 * W), int(ye.min() - .09 * W), int(max(e[0][:, 0].max() for e in eyes.values()) + .1 * W), int(ye.max() + .1 * W)]
    mA = np.vstack([Z["A_mouth0"], Z["A_mouth1"]]); mb = [int(mA[:, 0].min() - 14), int(mA[:, 1].min() - 14), int(mA[:, 0].max() + 14), int(mA[:, 1].max() + 14)]; mE = np.vstack([Z["E_mouth0"], Z["E_mouth1"]]); me = [int(mE[:, 0].min() - 10), int(mE[:, 1].min() - 10), int(mE[:, 0].max() + 10), int(mE[:, 1].max() + 10)]
    k = 2; crop = lambda im, b: cv2.resize(im[b[1]:b[3], b[0]:b[2]], None, fx=k, fy=k, interpolation=cv2.INTER_CUBIC)
    Eu, El = Z["E_mouth0"], Z["E_mouth1"]; lab = cv2.cvtColor(np.clip(I["E"], 0, 255).astype(np.uint8), cv2.COLOR_BGR2LAB).astype(np.float32); gE = cv2.GaussianBlur(lab[..., 0], (0, 0), .8)
    ex_ = np.arange(np.ceil(Eu[0, 0]) + 2, np.floor(Eu[-1, 0]) - 2); eu, el_ = np.interp(ex_, Eu[:, 0], Eu[:, 1]), np.interp(ex_, El[:, 0], El[:, 1]); h_ = el_ - eu
    # 上下牙的分界：中间一带最暗的一条线，用动态规划连起来
    fr = np.linspace(.3, .85, 40); yy2 = eu[:, None] + fr * h_[:, None]; cost = pick(gE, np.repeat(ex_[:, None], 40, 1).ravel(), yy2.ravel())[:, 0].reshape(len(ex_), 40) + 18 * np.abs(fr - .56); acc = cost.copy(); bk = np.zeros_like(acc, int)
    for i in range(1, len(ex_)):
        for j in range(40): lo_, hi_ = max(0, j - 2), min(40, j + 3); jj = lo_ + acc[i - 1, lo_:hi_].argmin(); bk[i, j] = jj; acc[i, j] += acc[i - 1, jj]
    j = acc[-1].argmin(); path = [j]
    for i in range(len(ex_) - 1, 0, -1): j = bk[i, j]; path.append(j)
    occ = yy2[np.arange(len(ex_)), path[::-1]]
    Aim = I["A"].copy(); Au, Al = Z["A_mouth0"], Z["A_mouth1"]; pm = np.zeros((N, N), np.uint8); cv2.fillPoly(pm, [np.int32(np.vstack([Au, Al[::-1]]))], 1); la = cv2.cvtColor(np.clip(Aim, 0, 255).astype(np.uint8), cv2.COLOR_BGR2LAB).astype(float); chroma = np.hypot(la[..., 1] - 128, la[..., 2] - 128)
    midA = (Au[:, 1].min() + Al[:, 1].max()) / 2; teeth = (pm > 0) & (la[..., 0] > 95) & (chroma < 26) & (yy < midA); teeth = cv2.dilate(teeth.astype(np.uint8), np.ones((9, 9), np.uint8)); lipA = (pm == 0) & (yy < midA + 10) & (yy > mb[1] - 5) & (xx > mb[0] - 5) & (xx < mb[2] + 5)
    keepm = (pm > 0) & (teeth == 0) & (distance_transform_edt(pm) > 2.5); idx = distance_transform_edt(~keepm, return_distances=False, return_indices=True); fill = Aim[idx[0], idx[1]]; Aim = np.where(keepm[..., None], Aim, cv2.GaussianBlur(fill.astype(np.float32), (0, 0), 3))
    eyet = {}
    for s, B in ball.items():
        S = 160; t = (np.arange(S) + .5) / S * 2 - 1; tx, ty = np.meshgrid(t * B["R"], t * B["R"]); ix, iy = B["src"]; su, sl = Z[f"surprise_{s}0"], Z[f"surprise_{s}1"]; px, py = ix + tx, iy + ty; e_ = pick(sur, px.ravel(), py.ravel()).reshape(S, S, 3); o = np.argsort(su[:, 0])
        ins = (py > np.interp(px, su[o, 0], su[o, 1], left=9e9, right=9e9) + 2.5) & (py < np.interp(px, sl[o, 0], sl[o, 1], left=-9e9, right=-9e9) - 1.) ; rr = np.hypot(tx, ty); ir = rr < B["r"] * 1.06
        gl = cv2.cvtColor(np.clip(e_, 0, 255).astype(np.uint8), 6); hi = cv2.dilate(((gl > max(92, B["lum"] + 62)) & (rr < B["r"] * .86)).astype(np.uint8), np.ones((7, 7), np.uint8)); e2 = cv2.inpaint(np.clip(e_, 0, 255).astype(np.uint8), (hi | (ir & ~ins).astype(np.uint8)), 5, cv2.INPAINT_TELEA).astype(np.float32)
        lb_ = cv2.cvtColor(np.clip(e_, 0, 255).astype(np.uint8), cv2.COLOR_BGR2LAB).astype(float); wh = ins & (rr > B["r"] * 1.1) & (np.hypot(lb_[..., 1] - 128, lb_[..., 2] - 128) < 14) & (lb_[..., 0] > 150); wc = np.median(e_[wh], 0) if wh.sum() > 50 else np.array([205, 208, 214.]); ew = cv2.erode(wh.astype(np.uint8), np.ones((5, 5), np.uint8)) > 0
        wt = cv2.GaussianBlur(ew.astype(np.float32), (0, 0), 4)[..., None]; white = (cv2.GaussianBlur(e_.astype(np.float32) * ew[..., None], (0, 0), 4) + wc * .05) / (wt + .05); white = white * (1 - .22 * ss(B["r"] * 1.3, B["R"], rr))[..., None]
        k_ = ss(B["r"] * 1.0, B["r"] * 1.12, rr)[..., None]; eyet[s] = np.clip(e2 * (1 - k_) + white * k_, 0, 255)
    tiles = {"blink": crop(I["blink"], eb), "A": crop(Aim, mb), "E": crop(I["E"], me), "le": cv2.resize(eyet["le"].astype(np.float32), (256, 256), interpolation=3), "re": cv2.resize(eyet["re"].astype(np.float32), (256, 256), interpolation=3)}
    AW = 1024; px = py = rowh = 0; rect = {}
    for n, t in tiles.items():
        if px + t.shape[1] > AW: px, py, rowh = 0, py + rowh + 4, 0
        rect[n] = (px, py); px += t.shape[1] + 4; rowh = max(rowh, t.shape[0])
    AH = py + rowh; atlas = np.zeros((AH, AW, 3), np.float32)
    for n, t in tiles.items(): x_, y_ = rect[n]; atlas[y_:y_ + t.shape[0], x_:x_ + t.shape[1]] = t
    cv2.imwrite(b + "/atlas.png", np.clip(atlas, 0, 255).astype(np.uint8)); au = lambda n, x, y, b: np.c_[(rect[n][0] + (np.asarray(x) - b[0] + .5) * 2) / AW, (rect[n][1] + (np.asarray(y) - b[1] + .5) * 2) / AH]

    # ---------- 脸皮 + 眼皮厚度 + 嘴唇内侧
    tgt = P + Dm["blink"][:, :2]; bm = np.zeros(len(P))
    for s, B in ball.items(): u = eyes[s][0]; ew = np.ptp(u[:, 0]); mx_, my_ = u[:, 0].mean(), eyes[s][1][:, 1].max(); bm = np.maximum(bm, 1 - ss(.62, 1, np.hypot((fx - mx_) / (.92 * ew), (fy - my_) / (.42 * ew))))
    add(np.c_[P, z], T, FACE, Dm, uv0=P, uv1=au("blink", tgt[:, 0], tgt[:, 1], eb), mask=bm)
    E = np.sort(np.vstack([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]]), 1); uq, cn = np.unique(E, axis=0, return_counts=True); bd = uq[cn == 1]
    for s, (u, l) in eyes.items():
        k = ((P[bd] > [u[:, 0].min() - 1, ye.min() - 3]) & (P[bd] < [u[:, 0].max() + 1, ye.max() + 3])).all((1, 2)); e = bd[k]; vs = np.unique(e); r_ = {v: i for i, v in enumerate(vs)}; m = len(vs); rows = [np.c_[P[vs], z[vs] - dz_] for dz_ in (0, 1.6, 5.)]; tr = []
        for a, c in e:
            i, j = r_[a], r_[c]
            for q_ in (0, 1): tr += [(q_ * m + i, q_ * m + j, (q_ + 1) * m + i), (q_ * m + j, (q_ + 1) * m + j, (q_ + 1) * m + i)]
        up_ = np.abs(P[vs, 1] - np.interp(P[vs, 0], *u[np.argsort(u[:, 0])].T)) < .01; tint = np.where(up_, .55, .92); add(np.vstack(rows), tr, FACE, {n: np.tile(Dm[n][vs], (3, 1)) for n in EXPR}, uv0=np.tile(P[vs], (3, 1)), uv1=np.tile(au("blink", tgt[vs, 0], tgt[vs, 1], eb), (3, 1)), mask=np.tile(bm[vs], 3), tint=np.r_[np.ones(m), tint, tint * .8])
    for w_l, sg in ((1, -1), (2, 1)):
        vs = np.nonzero(lip == w_l)[0]; vs = vs[P[vs, 0].argsort()]; m = len(vs); t_ = np.clip(np.minimum(P[vs, 0] - slit[0, 0], slit[-1, 0] - P[vs, 0]) / (.18 * mw), 0, 1) ** .5; rows = []; prof = [(0, 0), (-1.2, 3), (0, 8), (4, 14), (10, 19)]
        for dy_, dz_ in prof: rows.append(np.c_[P[vs, 0], P[vs, 1] + sg * dy_ * t_ * mw / 150, z[vs] - dz_ * t_ * mw / 150])
        tr = [t for q_ in range(4) for i in range(m - 1) for t in ((q_ * m + i, q_ * m + i + 1, (q_ + 1) * m + i), (q_ * m + i + 1, (q_ + 1) * m + i + 1, (q_ + 1) * m + i))]
        add(np.vstack(rows), tr, FACE, {n: np.tile(Dm[n][vs], (5, 1)) for n in EXPR}, uv0=np.tile(P[vs], (5, 1)) + np.repeat([[0, sg * q_] for q_ in (0, 1.5, 3, 4, 5)], m, 0), tint=np.repeat([1, .92, .72, .5, .35], m), mask=np.zeros(5 * m), uv1=np.zeros((5 * m, 2)))

    # ---------- 嘴里：上牙、下牙、舌头和口腔（贴图取自张嘴、咧嘴两张）
    lz = lambda x: np.interp(x, slit[:, 0], gaussian_filter(pick(zs, slit[:, 0], slit[:, 1])[:, 0], 8)); st_ = slice(None, None, 2); tx = ex_[st_]; oc, tu, tl = occ[st_], eu[st_], el_[st_]; m = len(tx); tz = lz(mc[:1]) - .075 * mw - 1.15 * (tx - mc[0]) ** 2 / mw
    def strip(ya, yb, R_=14): v = np.linspace(0, 1, R_)[:, None]; yv = ya * (1 - v) + yb * v; tr = [t for r in range(R_ - 1) for i in range(m - 1) for t in ((r * m + i, r * m + i + 1, (r + 1) * m + i), (r * m + i + 1, (r + 1) * m + i + 1, (r + 1) * m + i))]; return v, yv, tr
    v, yv, tr = strip(tu - .09 * mw, oc); pos = np.c_[np.tile(tx, 14), yv.ravel(), (tz + 2.2 * np.sin(np.pi * np.clip(v, .3, 1))).ravel()]; pos[:, 2] = np.minimum(pos[:, 2], pick(zs, pos[:, 0], pos[:, 1])[:, 0] - .06 * mw); uvy = np.maximum(yv, tu + 2.); add(pos, tr, MOUTH, {n: np.zeros((len(pos), 3)) + tuck(pos, n) for n in EXPR}, uv1=au("E", pos[:, 0], uvy.ravel(), me), tint=1 - .8 * ss(.27, .44, np.abs(pos[:, 0] - mc[0]) / mw))
    v, yv, tr = strip(oc, tl + .12 * mw); pos = np.c_[np.tile(tx, 14), yv.ravel(), np.tile(tz - .02 * mw, 14)]; pos[:, 2] = np.minimum(pos[:, 2], pick(zs, pos[:, 0], pos[:, 1])[:, 0] - .06 * mw); J = jaw(pos[:, 1], pos[:, 2]); uvy = np.minimum(yv, tl - 1.5); rest = pos - al_["E"] * J; sink = float((tl - oc).max()) + 3; mo = {n: al_[n] * J + tuck(pos, n) for n in EXPR}; mo["A"] = mo["A"] + [0, sink, -4]; rest = rest + [0, -1.5, 0]; add(rest, tr, MOUTH, mo, uv1=au("E", pos[:, 0], uvy.ravel(), me), tint=1 - .8 * ss(.27, .44, np.abs(pos[:, 0] - mc[0]) / mw))
    G = 72; s_ = np.linspace(0, 1, G); r_ = np.linspace(0, 1, G); cxs = mc[0] + (2 * s_ - 1) * .74 * mw; ua, da = np.interp(cxs, Au[:, 0], Au[:, 1]) - .2 * mw, np.interp(cxs, Al[:, 0], Al[:, 1]) + 12; X, R_ = np.meshgrid(cxs, r_); Ycav = ua + (da - ua) * R_; bow = np.sqrt(np.clip(1 - (2 * s_ - 1) ** 2, 0, 1)) * (.35 + .65 * np.sin(np.pi * np.clip(R_, 0, 1)) ** .7)
    zz = lz(mc[:1]) - .13 * mw - 1.2 * (X - mc[0]) ** 2 / mw - .5 * mw * bow * (1 - .62 * R_); pos = np.c_[X.ravel(), Ycav.ravel(), zz.ravel()]; i = np.arange(G * G).reshape(G, G); a, b_, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel()
    kj = ss(.1, .85, R_).ravel(); ry = np.minimum(pos[:, 1], sy(np.clip(pos[:, 0], slit[0, 0], slit[-1, 0])) + 5 * R_.ravel()); J = np.c_[np.zeros(len(pos)), pos[:, 1] - ry, -th * (pos[:, 1] - hy) * kj]; pos = pos + [0, 0, 1] * J
    add(pos - J, np.vstack([np.c_[a, b_, d], np.c_[a, d, c]]), MOUTH, {n: al_[n] * J + tuck(pos, n) for n in EXPR}, uv1=au("A", pos[:, 0], pos[:, 1], mb), tint=np.ones(len(pos)))

    for s, (u, l) in eyes.items():
        t_ = np.linspace(0, 1, 64); par = lambda c: np.c_[np.interp(t_, np.linspace(0, 1, len(c)), c[:, 0]), np.interp(t_, np.linspace(0, 1, len(c)), c[:, 1])]; U_, L_ = par(u), par(l); v = np.linspace(0, 1, 9)[:, None, None]; g2 = (U_ * (1 - v) + L_ * v).reshape(-1, 2); v1 = np.repeat(np.linspace(0, 1, 9), 64)[:, None]; mo = {}
        for n in EXPR:
            if n in ("A", "O", "E"): mo[n] = np.zeros((len(g2), 3)); continue
            e_ = (np.array(ball[s]["src"]) - ball[s]["c"][:2]) if n == "surprise" else 0; q_ = (par(Z[f"{n}_{s}0"]) - U_ - e_, par(Z[f"{n}_{s}1"]) - L_ - e_); mo[n] = np.c_[(np.tile(q_[0], (9, 1)) * (1 - v1) + np.tile(q_[1], (9, 1)) * v1), np.full(len(g2), {'blink': -9., 'surprise': -16.}.get(n, -1.))]
        zl = pick(zs, U_[:, 0], U_[:, 1])[:, 0], pick(zs, L_[:, 0], L_[:, 1])[:, 0]; zp = (np.tile(zl[0], 9) * (1 - v1[:, 0]) + np.tile(zl[1], 9) * v1[:, 0]); rho, bz = ballz(ball[s], g2[:, 0], g2[:, 1]); zp = np.where(rho < ball[s]["R"] * .8, np.minimum(zp, bz) - 3, zp - 2.2)
        add(np.c_[g2, zp], [t for r_ in range(8) for i in range(63) for t in ((r_ * 64 + i, r_ * 64 + i + 1, (r_ + 1) * 64 + i), (r_ * 64 + i + 1, (r_ + 1) * 64 + i + 1, (r_ + 1) * 64 + i))], FACE, mo, uv0=g2, uv1=np.zeros((len(g2), 2)))

    # ---------- 眼球（前半球）
    for s, md in (("le", EYEL), ("re", EYER)):
        B = ball[s]; nr, na = 40, 72; ph = np.linspace(0, np.pi * .52, nr); an = np.linspace(0, 2 * np.pi, na, endpoint=False); PH, AN = np.meshgrid(ph, an, indexing="ij"); n3 = np.c_[(np.sin(PH) * np.cos(AN)).ravel(), (np.sin(PH) * np.sin(AN)).ravel(), np.cos(PH).ravel()]
        bul = .055 * np.exp(-(np.sin(ph) * B["R"] / (B["r"] * .95)) ** 4); pos = B["c"] + n3 * B["R"] * (1 + np.repeat(bul, na))[:, None]; i = np.arange(nr * na).reshape(nr, na); j = np.roll(i, -1, 1); t = np.vstack([np.c_[i[:-1].ravel(), j[:-1].ravel(), i[1:].ravel()], np.c_[j[:-1].ravel(), j[1:].ravel(), i[1:].ravel()]])
        add(pos, t, md, None, uv1=np.c_[(rect[s][0] + (n3[:, 0] * .5 + .5) * 256) / AW, (rect[s][1] + (n3[:, 1] * .5 + .5) * 256) / AH], tint=np.ones(len(pos)), n=n3)

    # ---------- 头发、耳朵、脖子、衣服：TRELLIS 的面，去掉被脸皮换掉的那层
    # 生成的下颌有时会鼓出原画的轮廓（本该看到后面的头发）：把鼓出去的皮肤往里、往后收
    rgb_ = col[:, ::-1] if False else col; skinish = (rgb_[:, 0] > rgb_[:, 2] + 18) & (rgb_ @ [.3, .59, .11] > 60); t_, z_, _ = raster(V, F, N); pulled = np.zeros(len(V), bool); insx = np.zeros(len(V)); vf = pick(np.where(t_ > 0, z_, -3000).astype(np.float32), V[:, 0] - .5, V[:, 1] - .5)[:, 0] - V[:, 2] < 2; pull = 0
    ry_ = np.arange(int(nose - .16 * W), int(chin[1] + .02 * W)); okp = (lum > .5 * skinL) & (alpha > .5)
    for sg in (-1, 1) if who == 'tianxuan' else ():  # 只有她的下颌鼓出来了
        edge_ = np.full(len(ry_), np.nan); mis = np.zeros(len(ry_))
        for i, y in enumerate(ry_):
            row = okp[y] | D[y]; x = int(cx)
            while 0 < x < N - 1 and row[x:x + 3 * sg:sg].any(): x += sg
            edge_[i] = x; k_ = vf & skinish & (np.abs(V[:, 1] - y) < 1.5); mis[i] = max(0, (sg * (V[k_, 0] - x)).max()) if k_.any() else 0
        edge_ = median_filter(edge_, 9); on = gaussian_filter1d((median_filter(mis, 15) > .17 * W).astype(float), 14)
        if on.max() < .5: continue
        yv = V[:, 1]; xe = np.interp(yv, ry_, edge_); w__ = np.interp(yv, ry_, on, left=0, right=0); t = np.maximum(sg * (V[:, 0] - xe) + 3, 0) * skinish * (w__ > 0); f_ = 3 * (1 - np.exp(-t / 3)); V[:, 0] -= sg * (t - f_) * w__; ze_ = np.interp(yv, ry_, median_filter(np.array([z_[y, int(np.clip(x - 6 * sg, 0, N - 1))] for y, x in zip(ry_, edge_)]), 9)); k_ = t > 1; V[k_, 2] = np.maximum(V[k_, 2] - ((t - f_) * .6 * w__)[k_], (ze_ - .22 * W)[k_]) * w__[k_] + V[k_, 2] * (1 - w__[k_]); pulled |= k_; insx[k_] = xe[k_] - 14 * sg; pull += k_.sum()
    if pull:  # 一头收回、一头没收回的面被拉长了，不要
        ln = np.linalg.norm(V[F] - V[F[:, [1, 2, 0]]], axis=2).max(1); F = F[~(pulled[F].any(1) & (ln > .02 * W) & (~skinish[F]).any(1))]
    if pull: print("收回鼓出来的下颌", pull, "点"); t_, zf_, _ = raster(V, F, N); zf = np.where(t_ > 0, zf_, -3000).astype(np.float32) if zf.min() < -2000 else np.where(t_ > 0, zf_, zf).astype(np.float32)
    vis = (pick(zf, V[:, 0] - .5, V[:, 1] - .5)[:, 0] - V[:, 2]); inD = cv2.erode(D.astype(np.uint8), np.ones((5, 5), np.uint8)); vi = lambda a: a[np.clip(V[:, 1].round().astype(int), 0, N - 1), np.clip(V[:, 0].round().astype(int), 0, N - 1)]
    behind = pick(zs, V[:, 0], V[:, 1])[:, 0] - V[:, 2]; gone = (vi(cv2.erode(D.astype(np.uint8), np.ones((15, 15), np.uint8))) > 0) & (behind < .2 * W) & (behind > -40); sil = (alpha > .55).astype(np.uint8); FF = F[~(gone[F].any(1) & (vi(D) > 0)[F].all(1)) & (vi(sil) > 0)[F].any(1)]; V = V.copy(); V[:, 2] -= 1.6 * ((vi(D) > 0) & (np.abs(behind) < 20))
    ins_eye = (dist < 3)[np.clip(V[:, 1].round().astype(int), 0, N - 1), np.clip(V[:, 0].round().astype(int), 0, N - 1)] & (V[:, 2] > cz - 40); FF = FF[~ins_eye[FF].any(1)]
    # 脸边上飘着的细发丝：原画的贴图里已经有了，生成的那几根位置对不准，压平贴到底下的皮肤上（不删面，不会漏洞）
    zone = (np.abs(V[:, 0] - cx) < .62 * W) & (V[:, 1] > ye.min() - .22 * W) & (V[:, 1] < chin[1] + .02 * W) & (V[:, 2] > hz - .1 * W); flat = np.zeros(len(V), bool); pc = np.array([cx, 0, hz]); kn = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (int(.036 * W) | 1,) * 2)
    near_ = distance_transform_edt(~D) + distance_transform_edt(D)
    for yaw in (0, 34, -34) if who in ('yaoguang', 'tianxuan') else ():
        q_ = np.radians(yaw); Ry = np.array([[np.cos(q_), 0, np.sin(q_)], [0, 1, 0], [-np.sin(q_), 0, np.cos(q_)]]); Q_ = (V - pc) @ Ry.T + [N / 2, 0, 0]; t_, dz, _ = raster(Q_, F, N); dz = np.where(t_ > 0, dz, -3000).astype(np.float32); op_ = cv2.morphologyEx(dz, cv2.MORPH_OPEN, kn); hi = (dz - op_ > 2) & (dz - op_ < .1 * W); hi = cv2.dilate(hi.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0
        xi, yi = np.clip(Q_[:, 0].round().astype(int), 0, N - 1), np.clip(Q_[:, 1].round().astype(int), 0, N - 1); base_ = op_[yi, xi]; k_ = zone & hi[yi, xi] & (Q_[:, 2] > base_ + .5) & (Q_[:, 2] < base_ + .11 * W) & (vi(near_) > 5); Q_[k_, 2] = base_[k_] - .6; V[k_] = (Q_[k_] - [N / 2, 0, 0]) @ Ry + pc; flat |= k_
    print("压平细发丝", flat.sum(), "点")
    # 嘴后面也要掏空，不然牙齿舌头会撞上原来的面
    inm = (np.abs(V[:, 0] - mc[0]) < .7 * mw) & (V[:, 1] > mc[1] - .5 * mw) & (vi(cv2.erode(D.astype(np.uint8), cv2.getStructuringElement(2, (25, 25)))) > 0) & (V[:, 2] > zc - .6 * W); FF = FF[~inm[FF].any(1)]
    us = np.unique(FF); re = np.full(len(V), -1); re[us] = np.arange(len(us)); FF = re[FF]; Vs, ns, cs, vs_, fl_, pl_, ix_ = V[us], nrm[us].copy(), col[us].astype(float), vis[us], flat[us], pulled[us], insx[us]; print("头发衣服", len(Vs), "点", len(FF), "面")
    fl2 = (vs_ < 3) & (ns[:, 2] < 0); ns[fl2] *= -1  # 有几块面朝向反了
    ea = cv2.erode((alpha > .97).astype(np.uint8), np.ones((5, 5), np.uint8)).astype(np.float32)
    lv = cs @ [.3, .59, .11]; zn = (np.abs(Vs[:, 0] - cx) < .62 * W) & (Vs[:, 1] > ye.min() - .1 * W) & (Vs[:, 1] < chin[1] + .1 * W) & (Vs[:, 2] > hz - .1 * W); skv = np.median(lv[(ns[:, 2] > .6) & (vs_ < 2) & (np.abs(Vs[:, 0] - cx) < .5 * W) & (Vs[:, 1] > chin[1] - .6 * W) & (Vs[:, 1] < chin[1])]); good = np.nonzero(zn & ~fl_ & (lv > .55 * skv))[0]; dg, ig = cKDTree(Vs[good]).query(Vs, k=12, workers=-1); isl = zn & (lv < .55 * skv) & ~fl_
    iz = np.nonzero(zn & ~fl_)[0]; cnt = lambda R_: np.array([lv[iz[j]].size and (lv[iz[j]] > .55 * skv).mean() for j in cKDTree(Vs[iz]).query_ball_point(Vs[isl], R_, workers=-1)]); isl[np.nonzero(isl)[0]] = cnt(.09 * W) > .45; fix_ = (fl_ | isl) & (dg[:, 0] < .09 * W); cs[fix_] = cs[good][ig[fix_]].mean(1); ns[fl_ & fix_] = ns[good][ig[fl_ & fix_]].mean(1); print("改成肤色", fix_.sum(), "点")
    kt = cKDTree(Vs); _, nb = kt.query(Vs, k=48, workers=-1); md_ = np.median(cs[nb], 1); ly = cs @ [.3, .59, .11]; bad_ = (np.abs(cs - md_).max(1) > 24) & (md_ @ [.3, .59, .11] > 95); cs[bad_] = md_[bad_]
    sk_ = md_ @ [.3, .59, .11] > .55 * np.median((cs @ [.3, .59, .11])[(ns[:, 2] > .6) & (vs_ < 2) & (np.abs(Vs[:, 0] - cx) < .5 * W) & (Vs[:, 1] > chin[1] - .6 * W) & (Vs[:, 1] < chin[1])])
    fw = np.maximum(ss(.08, .3, ns[:, 2]), 1 - ss(.02 * W, .1 * W, pick(distance_transform_edt(~D).astype(np.float32), Vs[:, 0], Vs[:, 1])[:, 0])) * (1 - ss(2., 5., vs_)) * pick(cv2.GaussianBlur(ea, (0, 0), 1.2), Vs[:, 0], Vs[:, 1])[:, 0]; fw = np.where(Vs[:, 1] > N - 3, 0, fw)
    fs = ss(.08, .3, np.abs(ns[:, 2])) * (1 - ss(7, 15, vs_)) * ss(.5 * skinL, .62 * skinL, pick(cv2.erode(lum.astype(np.float32), np.ones((5, 5), np.uint8)), Vs[:, 0], Vs[:, 1])[:, 0]) * pick(cv2.GaussianBlur(ea, (0, 0), 1.2), Vs[:, 0], Vs[:, 1])[:, 0]
    hf = ss(-.05, .08, ns[:, 2]) * (1 - ss(4, 10, vs_)) * ss(.3, .6, pick(alpha.astype(np.float32), Vs[:, 0], Vs[:, 1])[:, 0])
    nw = np.exp(-((vs_[nb[:, :16]] - vs_[:, None]) / 2.) ** 2)  # 只跟同一层的邻居取平均，里层的不算
    for _ in range(3): fw = np.minimum((fw[nb[:, :16]] * nw).sum(1) / nw.sum(1), 1 - ss(3, 9, vs_))
    for _ in range(2): fs = fs[nb[:, :12]].mean(1)
    fw = np.where(sk_, np.maximum(fw, fs), np.maximum(fw, hf)); fw = np.where(Vs[:, 1] > N - 3, 0, fw)
    for _ in range(3):
        df = Vs[nb[:, :20]].mean(1) - Vs; k_ = (np.linalg.norm(df, axis=1) > .9) & sk_ & (cv2.dilate(D.astype(np.uint8), np.ones((25, 25), np.uint8))[np.clip(Vs[:, 1].astype(int), 0, N - 1), np.clip(Vs[:, 0].astype(int), 0, N - 1)] == 0); Vs[k_] += df[k_] * .8
    # 颜色：按材质分几类，各自调到跟原画一致
    src = pick(cv2.GaussianBlur(img.astype(np.float32), (0, 0), 1.5), Vs[:, 0], Vs[:, 1]); g_ = fw > .8; crit = (cv2.TERM_CRITERIA_EPS + cv2.TERM_CRITERIA_MAX_ITER, 40, .5); cb = cs[:, ::-1].astype(np.float32); _, _, ctrs = cv2.kmeans(cb[np.random.RandomState(0).choice(len(cb), 40000)], 7, None, crit, 3, cv2.KMEANS_PP_CENTERS); dd = ((cb[:, None] - ctrs[None]) ** 2).sum(2); wk = np.exp(-dd / (2 * 22 ** 2)) + 1e-9; wk /= wk.sum(1, keepdims=True); cc = np.zeros_like(cb)
    for k in range(7):
        q_ = g_ & (dd.argmin(1) == k)
        if q_.sum() < 200: cc += wk[:, k:k + 1] * cb; continue
        ga = np.clip(src[q_].std(0) / (cb[q_].std(0) + 1), .5, 1.3); cc += wk[:, k:k + 1] * ((cb - cb[q_].mean(0)) * ga + np.median(src[q_], 0))
    ok_ = np.nonzero((fw > .9) & (ns[:, 2] > .35))[0]; ok_ = ok_[:: max(1, len(ok_) // 40000)]; ft = lambda i, c: np.c_[Vs[i] / (.03 * W), c[i] / 14]; dk_, ik = cKDTree(ft(ok_, cc)).query(ft(slice(None), cc), k=24, workers=-1); w_ = 1 / (dk_ + .3) ** 2; df = ((src[ok_] - cc[ok_])[ik] * w_[..., None]).sum(1) / w_.sum(1, keepdims=True); far = np.linalg.norm(Vs - Vs[ok_][ik[:, 0]], axis=1); df *= np.exp(-(far / (.4 * W)) ** 2)[:, None]; df = np.where(sk_[:, None], df, np.clip(df * .7, -30, 30))
    for _ in range(4): df = df[nb[:, :24]].mean(1)
    cc = cc + df
    for _ in range(5):
        dc = cc[nb] - cc[:, None]; w_ = np.exp(-(dc ** 2).sum(2) / (2 * 20 ** 2))[..., None]; cc = np.where(sk_[:, None], cc + (dc * w_).sum(1) / w_.sum(1), cc)
    # 原画这个位置也是皮肤的，直接用原画的颜色；肤色不许偏红，发色不许发紫发绿
    pw = ss(.5 * skinL, .62 * skinL, pick(cv2.erode(lum.astype(np.float32), np.ones((7, 7), np.uint8)), Vs[:, 0], Vs[:, 1])[:, 0]) * ss(0, .3, np.abs(ns[:, 2])) * (vs_ < .16 * W) * (Vs[:, 1] < chin[1]) * sk_; cc = cc * (1 - pw[:, None]) + pick(cv2.GaussianBlur(img.astype(np.float32), (0, 0), 3), Vs[:, 0], Vs[:, 1]) * pw[:, None]
    cc = np.where(pl_[:, None], pick(cv2.GaussianBlur(img.astype(np.float32), (0, 0), 6), ix_, Vs[:, 1]) * .93, cc); fw = np.where(pl_, 0, fw)
    L_ = lambda c: cv2.cvtColor(np.clip(c, 0, 255).astype(np.float32)[None] / 255, cv2.COLOR_BGR2LAB)[0]; lb = L_(cc); rs_ = np.median(L_(img[D & (feat == 0)]), 0); hm_ = (alpha > .97) & (lum < .4 * skinL) & (yy < chin[1] - .2 * W); rh_ = np.median(L_(img[hm_]), 0); warm = sk_ | ((lb[:, 1] > rs_[1] + 8) & (lb[:, 0] > 25)); dark_ = ~warm & (Vs[:, 1] < chin[1] + .2 * W) & (lb[:, 0] < 45)
    lh = L_(img[hm_]); kb = np.clip((lh[:, 0] / 6).astype(int), 0, 9); tone = np.array([np.median(lh[kb == i][:, 1:], 0) if (kb == i).sum() > 300 else [np.nan] * 2 for i in range(10)]); g_ok = np.nonzero(np.isfinite(tone[:, 0]))[0]; want = np.stack([np.interp(lb[:, 0] / 6 - .5, g_ok, tone[g_ok, i]) for i in (0, 1)], 1) * ss(4, 34, lb[:, 0])[:, None]  # 原画里头发在这个亮度该是什么色调，越暗越接近黑
    for i in (0, 1): lb[:, 1 + i] = np.where(warm, np.clip(lb[:, 1 + i], rs_[1 + i] - 6, rs_[1 + i] + (6, 9)[i]), np.where(dark_, want[:, i] + np.clip(lb[:, 1 + i] - want[:, i], -2, 2), lb[:, 1 + i]))
    cc = cv2.cvtColor(lb[None].astype(np.float32), cv2.COLOR_LAB2BGR)[0] * 255
    cc = cc * (1 - .22 * ss(.15, .8, ns[:, 1]) * (np.abs(Vs[:, 1] - chin[1]) < .35 * W))[:, None]
    skin = np.exp(-(np.maximum(pick(np.where(D | (lum > .5 * skinL), zs, zf), Vs[:, 0], Vs[:, 1])[:, 0] - Vs[:, 2], 0) / (.13 * W)) ** 2) * ss(.4 * skinL, .6 * skinL, pick(lum.astype(np.float32), Vs[:, 0], Vs[:, 1])[:, 0]) ; upS = np.where((Vs[:, 0] > slit[0, 0]) & (Vs[:, 0] < slit[-1, 0]), Vs[:, 1] <= sy(Vs[:, 0]), True)
    dS = {n: morph(n, Vs[:, 0], Vs[:, 1], Vs[:, 2], upS, skin) for n in EXPR}
    for n in EXPR: dS[n][:, 2] = np.clip(dS[n][:, 2], -30, 30)
    add(Vs, FF, STATIC, dS, uv0=Vs[:, :2], tint=None, front=fw, n=ns); parts[-1]["col"] = np.clip(cc, 0, 255)

    # ---------- 碎发：轮廓外那一圈，贴原画带透明的边
    hb = cv2.GaussianBlur(((lum < .5 * skinL) & (alpha > .8)).astype(np.float32), (0, 0), 7); sb = cv2.GaussianBlur(((lum >= .5 * skinL) & (alpha > .8)).astype(np.float32), (0, 0), 7); hairy = ss(.55, .85, hb / (hb + sb + 1e-3)) 
    ms = (raster(np.vstack([Vs, np.c_[P, z]]), np.vstack([FF, T + len(Vs)]), N)[0] > 0) | (dist < 4) | ((yy > mc[1] - 12) & (yy < mc[1] + 12) & (np.abs(xx - mc[0]) < mw)); do, di = distance_transform_edt(~ms), distance_transform_edt(ms); q_ = 4; wide = cv2.dilate((ss(-7, -2, do - di) * hairy).astype(np.float32), np.ones((9, 9), np.uint8)); gx, gy = np.meshgrid(np.arange(0, N, q_), np.arange(0, N, q_)); X, Y = np.minimum(gx, N - 1), np.minimum(gy, N - 1); w_ = wide[Y, X]; i = np.arange(X.size).reshape(X.shape); a, b_, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel(); wf = w_.ravel(); amax = cv2.dilate((alpha > .02).astype(np.uint8), np.ones((17, 17), np.uint8))[Y, X].ravel(); ok = (wf[np.c_[a, b_, c, d]].max(1) > 0) & (amax[np.c_[a, b_, c, d]].max(1) > 0)
    edge = np.nanpercentile(np.where((yy < chin[1]) & ms & (di < 12), zmap, np.nan), 50); t = np.vstack([np.c_[a, b_, d][ok], np.c_[a, d, c][ok]]); u_ = np.unique(t); re = np.full(X.size, -1); re[u_] = np.arange(len(u_)); add(np.c_[X.ravel(), Y.ravel(), np.full(X.size, edge)][u_], re[t], FRINGE, None, uv0=np.c_[X.ravel(), Y.ravel()][u_], tint=wf[u_])

    # ---------- 眼镜
    if os.path.exists(f + "/glasses.png"):
        import glasses; g_ = cv2.imread(f + "/glasses.png")[..., :3]; bg_ = cv2.imread(f + "/base.png")[..., :3]; hz_ = hz; Fz = np.where(np.isfinite(zmap), zmap, np.nanmin(zmap))
        def side(k_, y, zz):  # 贴着头的侧面走；头发盖得住就在头发底下
            v = V[(np.abs(V[:, 1] - y) < 5) & (np.abs(V[:, 2] - zz) < 8) & (vis < 1 if who == "yuheng" else np.ones(len(V), bool))]; lim = cx + (-1, 1)[k_] * .505 * W; return lim if len(v) < 3 or who != "yuheng" else ((min, max)[k_](lim, np.percentile(v[:, 0], (4, 96)[k_])) + (-2, 2)[k_])
        gp, gt, gc, gn = glasses.build(g_, bg_, [np.vstack(eyes[s]) for s in ("le", "re")], Fz, side); add(gp, gt, STATIC, None, uv0=gp[:, :2], front=np.zeros(len(gp)), n=gn); parts[-1]["col"] = np.clip(gc, 0, 255); print("眼镜", len(gt), "面")

    # ---------- 皱纹明暗：表情图拉回原位后跟原脸的差
    pad = 10; rb = [max(0, bx[0] - 26), max(0, by[0] - pad), min(N, bx[-1] + 26), min(N, int(chin[1] + .16 * W))]; RW, RH = rb[2] - rb[0], rb[3] - rb[1]; X, Y = np.meshgrid(np.arange(rb[0], rb[2]), np.arange(rb[1], rb[3])); xr, yr = X.ravel().astype(float), Y.ravel().astype(float); up = np.where((xr > slit[0, 0]) & (xr < slit[-1, 0]), yr <= sy(xr), True); hm = cv2.dilate(hole, np.ones((3, 3), np.uint8))[Y, X] > 0; win = np.minimum(np.minimum(ss(0, 14, X - rb[0]), ss(0, 14, rb[2] - 1 - X)), np.minimum(ss(0, 10, Y - rb[1]), ss(0, 14, rb[3] - 1 - Y)))
    res = np.zeros((RH * 2, RW * 4, 3), np.float32); names = [n for n in EXPR]
    for k, n in enumerate(names):
        d = at(fl[n], xr, yr, up); r = (pick(I[n], xr + d[:, 0], yr + d[:, 1]) - pick(img, xr, yr)).reshape(RH, RW, 3); idx = distance_transform_edt(hm, return_distances=False, return_indices=True); r = r[idx[0], idx[1]]
        if n in ("A", "O", "E"): r *= ss(ye.max() + 4, ye.max() + 26, Y)[..., None]  # 说话只动下半张脸
        res[(k // 4) * RH:(k // 4 + 1) * RH, (k % 4) * RW:(k % 4 + 1) * RW] = r * win[..., None]
    cv2.imwrite(b + "/wrinkle.png", np.clip(res / 2 + 128, 0, 255).round().astype(np.uint8)); src_ = cv2.imread(f + "/base.png", -1)
    # 透明边的颜色往外扩，缩小时不会露白边
    solid = src_[..., 3] > 200; idx = distance_transform_edt(~solid, return_distances=False, return_indices=True); rgb = np.where(src_[..., 3:] > 0, src_[..., :3], src_[idx[0], idx[1], :3]); cv2.imwrite(b + "/face.png", np.dstack([rgb, src_[..., 3]]))

    # ---------- 合并
    off, out = 0, {k: [] for k in ("pos", "uv0", "uv1", "tint", "mask", "front", "mode", "n", "tri", "col")}; mor = {n: [] for n in EXPR}
    for p in parts:
        m = len(p["pos"]); t = p["tri"]; out["pos"].append(p["pos"]); out["uv0"].append(p["uv0"] if p["uv0"] is not None else np.zeros((m, 2))); out["uv1"].append(p["uv1"] if p["uv1"] is not None else np.zeros((m, 2))); out["tint"].append(p["tint"] if p["tint"] is not None else np.ones(m)); out["mask"].append(p["mask"] if p["mask"] is not None else np.zeros(m)); out["front"].append(p["front"] if p["front"] is not None else np.ones(m)); out["mode"].append(np.full(m, p["mode"])); out["col"].append(p.get("col", np.zeros((m, 3))))
        if p["n"] is None:
            q_ = p["pos"][t]; fn = np.cross(q_[:, 1] - q_[:, 0], q_[:, 2] - q_[:, 0]); fn *= np.sign(fn[:, 2:3]) + (fn[:, 2:3] == 0); vn = np.zeros((m, 3))
            for k in range(3): np.add.at(vn, t[:, k], fn)
            p["n"] = vn / (np.linalg.norm(vn, axis=1, keepdims=True) + 1e-9)
        out["n"].append(p["n"]); out["tri"].append(t + off); off += m
        for n in EXPR: mor[n].append(p["morphs"][n] if p["morphs"] is not None else np.zeros((m, 3)))
    out = {k: np.concatenate(v) for k, v in out.items()}; y_ = out["pos"][:, 1]; hw = 1 - ss(chin[1] + .03 * W, chin[1] + .42 * W, y_)
    out["uv0"] = (out["uv0"] + .5) / N
    np.savez(b + "/head.npz", **out, hw=hw, **{"m_" + n: np.concatenate(mor[n]) for n in EXPR}, eyeL=ball["le"]["c"], eyeR=ball["re"]["c"], eyeRad=np.array([ball["le"]["R"], ball["re"]["R"]]), irisRad=np.array([ball["le"]["r"], ball["re"]["r"]]), pivot=np.array([cx, chin[1] - .05 * W, hz - .05 * W]), wrinkle=np.array([rb[0], rb[1], RW, RH]), W=W, chin=chin, D=D)
    print("合计", off, "点", len(out["tri"]), "个三角面")


if __name__ == "__main__": main(sys.argv[1], os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
