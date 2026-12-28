"""生成模型原来的颜色，左右各 16 度：rawside.py 人 出.jpg"""
import sys, os, cv2, numpy as np
import align
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); w = sys.argv[1]; A = np.load(f"{R}/build/{w}/aligned.npz"); V, F, c = A["V"].astype(float), A["F"], A["c"]; o = []; S = 700; B = (240, 90, 800); c = c * 255 if c.max() <= 1.01 else c
for yaw in (0, 16, -16):
    q = np.radians(yaw); M = np.array([[np.cos(q), 0, np.sin(q)], [0, 1, 0], [-np.sin(q), 0, np.cos(q)]]); p = np.array([600, 0, V[:, 2].max() - 250]); P = (V - p) @ M.T + p; P = np.c_[(P[:, :2] - B[:2]) * S / B[2], np.clip(P[:, 2], -900, 900)]; t, d, a = align.raster(P, F, S, c.astype(float)); a[t <= 0] = 220; o.append(a[..., ::-1])
cv2.imwrite(sys.argv[2], np.hstack(o))
