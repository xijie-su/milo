"""用跟程序里一样的算法把头画出来核对。render(权重, 转头角度…) → BGR 图。"""
import sys, os, numpy as np, cv2, torch
import mtldiffrast.torch as dr
import align
from contours import EXPR, pick
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))


class Head:
    def __init__(s, who, root=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))):
        b = f"{root}/build/{who}"; s.z = dict(np.load(b + "/head.npz")); im = lambda n: cv2.imread(f"{b}/{n}.png", -1).astype(np.float32); s.face, s.wr, s.atlas = im("face"), im("wrinkle"), im("atlas")

    def render(s, w={}, yaw=0, pitch=0, roll=0, gaze=(0, 0), size=800, box=(0, 0, 1254), only=None, clay=False, bg=(196, 222, 236)):
        z = s.z; V = z["pos"].copy(); n = z["n"].copy(); mode = z["mode"]
        for k, a in w.items(): V += a * z["m_" + k]
        for md, c, in ((3, z["eyeL"]), (4, z["eyeR"])):
            k = mode == md; a, e = np.radians(gaze); Rg = np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]]) @ np.array([[1, 0, 0], [0, np.cos(e), np.sin(e)], [0, -np.sin(e), np.cos(e)]]); V[k] = (V[k] - c) @ Rg.T + c - [0, 0, 4 * w.get('blink', 0) + 12 * w.get('blink', 0) * (1 - w.get('blink', 0))]; n[k] = n[k] @ Rg.T
        y, p, r = np.radians([yaw, pitch, roll]); R = np.array([[np.cos(r), -np.sin(r), 0], [np.sin(r), np.cos(r), 0], [0, 0, 1]]) @ np.array([[1, 0, 0], [0, np.cos(p), np.sin(p)], [0, -np.sin(p), np.cos(p)]]) @ np.array([[np.cos(y), 0, np.sin(y)], [0, 1, 0], [-np.sin(y), 0, np.cos(y)]])
        hw = z["hw"][:, None]; pv = z["pivot"]; V = V * (1 - hw) + ((V - pv) @ R.T + pv) * hw; nr = n * (1 - hw) + (n @ R.T) * hw
        T = z["tri"]; T = T[np.isin(mode[T[:, 0]], only)] if only else T; fr = mode[T[:, 0]] == 5; bx, by, bs = box; SS = 2; sz = size * SS; P = np.c_[(V[:, :2] - [bx, by]) * sz / bs, V[:, 2] * sz / bs]
        P[:, 2] = np.clip(P[:, 2], -3 * sz, 3 * sz); attr = np.c_[z["uv0"], z["uv1"], z["tint"], z["mask"], z["front"], mode, z["col"], n, nr]
        def shade(T):
            t, d, a = align.raster(P, T, sz, attr); hit = t > 0; q = a[hit]; uv0, uv1, tint, mask, front, md = q[:, :2], q[:, 2:4], q[:, 4:5], q[:, 5:6], q[:, 6:7], q[:, 7].round(); H = 1254
            base = pick(s.face, uv0[:, 0] * H - .5, uv0[:, 1] * H - .5); al = base[:, 3:] / 255; c = base[:, :3]; rx, ry, rw, rh = z["wrinkle"]; u, v = uv0[:, 0] * H - .5 - rx, uv0[:, 1] * H - .5 - ry; inn = (u > .5) & (v > .5) & (u < rw - 1.5) & (v < rh - 1.5)
            for i, k in enumerate(EXPR):
                if w.get(k, 0): c = c + w[k] * ((pick(s.wr, np.clip(u, 0, rw - 1) + (i % 4) * rw, np.clip(v, 0, rh - 1) + (i // 4) * rh) - 128) * 2) * inn[:, None]
            at = pick(s.atlas, uv1[:, 0] * s.atlas.shape[1] - .5, uv1[:, 1] * s.atlas.shape[0] - .5); c = c * (1 - mask * w.get("blink", 0)) + at * mask * w.get("blink", 0); c = c * tint
            stat = md == 0; c[stat] = c[stat] * front[stat] + q[stat][:, 8:11] * (1 - front[stat]); mo = md == 2; op = ss(.0, .5, w.get("A", 0) + .6 * w.get("E", 0) + .3 * w.get("O", 0)); c[mo] = at[mo] * tint[mo] * (.3 + .7 * op); ey = md >= 3; ey &= md <= 4; c[ey] = at[ey]
            nn, n0 = q[:, 14:17], q[:, 11:14]; nn = nn / (np.linalg.norm(nn, axis=1, keepdims=True) + 1e-6); n0 = n0 / (np.linalg.norm(n0, axis=1, keepdims=True) + 1e-6); L = np.array([-.35, -.45, .82]); lit = lambda m: .62 + .38 * np.clip(m @ L * .5 + .5, 0, 1) ** 1.2; k = np.clip(lit(nn) / lit(n0), .75, 1.25); k[mo] = 1; c = c * k[:, None]
            if clay: c = np.repeat((60 + 175 * np.clip(nn @ L * .5 + .5, 0, 1) ** 1.5)[:, None], 3, 1)
            if ey.any():
                for md_, cc in ((3, z["eyeL"]), (4, z["eyeR"])):
                    k = md == md_; yy, xx = np.nonzero(hit); px, py = xx[k] * bs / sz + bx, yy[k] * bs / sz + by; o = V[mode == md_].mean(0); cen = V[mode == md_][0]; ir = z["irisRad"][0]
                    for dx, dy, r_, g in ((.12, -.42, .2, 235), (-.33, -.36, .1, 150)): e = np.hypot(px - cen[0] - dx * ir, py - cen[1] - dy * ir) / ir; f = (1 - ss(r_ * .55, r_, e))[:, None]; c[k] = c[k] * (1 - f) + 255 * f * g / 255 + c[k] * f * (1 - g / 255)
                    up = z["uv0"]; c[k] *= 1
            im = np.zeros((sz, sz, 3), np.float32); im[hit] = np.clip(c, 0, 255); A = np.zeros((sz, sz), np.float32); A[hit] = np.where(md == 5, al[:, 0] * tint[:, 0], 1); return im, A, np.where(hit, d, -1e9)
        yy = np.linspace(0, 1, sz)[:, None, None]; out = np.full((sz, sz, 3), bg, np.float32); im, A, d = shade(T[~fr])
        if fr.any() and not clay: i2, A2, d2 = shade(T[fr]); out = out * (1 - A2[..., None]) + i2 * A2[..., None]; front = d2 > d; A2 = A2 * front; im = im * (1 - A2[..., None]) + i2 * A2[..., None]
        out = out * (1 - A[..., None]) + im * A[..., None]; return cv2.resize(out, (size, size), interpolation=cv2.INTER_AREA).clip(0, 255).astype(np.uint8)


if __name__ == "__main__":
    h = Head(sys.argv[1]); out = sys.argv[2]; X = (240, 60, 840); S = 520
    g = [[({}, {}), ({"A": 1}, {}), ({"O": 1}, {}), ({"E": 1}, {})], [({"smile": 1}, {}), ({"surprise": 1}, {}), ({"worry": 1}, {}), ({"blink": 1}, {})], [({"A": .5, "smile": .3}, dict(yaw=22)), ({}, dict(yaw=-28)), ({"smile": 1}, dict(pitch=-12, yaw=10)), ({"blink": .5}, dict(gaze=(18, 0)))]]
    cv2.imwrite(out, np.vstack([np.hstack([h.render(w, size=S, box=X, **k) for w, k in r]) for r in g]))
