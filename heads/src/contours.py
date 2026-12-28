"""从表情参照图里勾出眼眶、嘴缝、唇形、脸廓。坐标都是原图像素（左上原点）。"""
import json, subprocess, sys, os
import cv2, numpy as np
from scipy.interpolate import PchipInterpolator, splprep, splev
HERE = os.path.dirname(os.path.abspath(__file__))
EXPR = ["A", "O", "E", "smile", "surprise", "worry", "blink"]


def load(path, bg=230):
    x = cv2.imread(path, cv2.IMREAD_UNCHANGED).astype(np.float32)
    a = x[..., 3:] / 255 if x.shape[2] == 4 else np.ones_like(x[..., :1])
    return x[..., :3] * a + bg * (1 - a), a[..., 0]


def pick(img, x, y):
    """在图上任意多个点取值（双线性，出界取边）。"""
    from scipy.ndimage import map_coordinates as mc
    img = img if img.ndim == 3 else img[..., None]; r = np.stack([mc(img[..., k].astype(np.float32), [np.asarray(y, float), np.asarray(x, float)], order=1, mode="nearest") for k in range(img.shape[2])], -1)
    return r


def marks(folder):
    """苹果 Vision 的五官点。"""
    fs = [f"{folder}/{n}.png" for n in ["base"] + EXPR]
    o = subprocess.run([HERE + "/marks2", *fs], capture_output=True, text=True).stdout
    return {os.path.basename(k)[:-4]: {a: np.array(b, float) if isinstance(b, list) else b for a, b in v.items()} for k, v in json.loads(o).items()}


def eye(img, pts, k=4):
    """眼眶：返回 (左右眼角 x, 上缘函数, 下缘函数)。先按颜色找眼白和瞳仁，去掉睫毛，再拟合成光滑曲线。"""
    x0, y0 = pts.min(0); x1, y1 = pts.max(0); w = x1 - x0
    bx0, by0, bx1, by1 = int(x0 - .45 * w), int(y0 - .35 * w), int(x1 + .3 * w), int(y1 + .35 * w)
    c = cv2.resize(img[by0:by1, bx0:bx1], None, fx=k, fy=k, interpolation=cv2.INTER_CUBIC)
    lab = cv2.cvtColor(np.clip(c, 0, 255).astype(np.uint8), cv2.COLOR_BGR2LAB).astype(np.float32)
    L, chroma = lab[..., 0], np.hypot(lab[..., 1] - 128, lab[..., 2] - 128)
    skin = np.median(chroma[-int(.1 * len(c)):])
    m = ((chroma < .62 * skin) | (L < 75)).astype(np.uint8)
    r = max(2, int(.045 * w * k)); m = cv2.morphologyEx(m, cv2.MORPH_OPEN, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * r + 1, 2 * r + 1)))
    n, lb, st, cen = cv2.connectedComponentsWithStats(m)
    mid = np.array([(x0 + x1) / 2 - bx0, (y0 + y1) / 2 - by0]) * k
    if n < 2: return None
    best = min(range(1, n), key=lambda i: np.hypot(*(cen[i] - mid)) - .02 * st[i, 4] ** .5 * k)
    return lb == best, (bx0, by0, k)


if __name__ == "__main__":
    f = sys.argv[1]; M = marks(f); rows = []
    for n in ["base"] + EXPR[:-1]:
        img, _ = load(f"{f}/{n}.png"); r = []
        for side in ("le", "re"):
            m, (bx, by, k) = eye(img, M[n][side])
            c = cv2.resize(img[by:by + m.shape[0] // k, bx:bx + m.shape[1] // k], (m.shape[1], m.shape[0]), interpolation=cv2.INTER_CUBIC).astype(np.uint8).copy()
            cs, _ = cv2.findContours(m.astype(np.uint8), 0, 1); cv2.drawContours(c, cs, -1, (0, 255, 0), 1)
            r.append(cv2.resize(c, (640, 420)))
        rows.append(np.hstack(r))
    cv2.imwrite(sys.argv[2], np.vstack([np.hstack(rows[i:i + 2]) for i in range(0, 6, 2)]))
