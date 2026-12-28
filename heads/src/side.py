"""按程序里真实的转头范围放大看侧面：side.py 人 出.jpg（第一张是原画）"""
import sys, os, cv2, numpy as np
from preview import Head
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); w = sys.argv[1]; h = Head(w); B = (240, 90, 800); S = 700
g = R + f"/ref/{w}/glasses.png"; a = cv2.imread(g if os.path.exists(g) else R + f"/ref/{w}/base.png", -1); al = a[..., 3:] / 255. if a.shape[2] == 4 else 1; a = (a[..., :3] * al + np.array([196, 222, 236]) * (1 - al)).astype(np.uint8); a = cv2.resize(a[B[1]:B[1] + B[2], B[0]:B[0] + B[2]], (S, S), interpolation=cv2.INTER_AREA)
cv2.imwrite(sys.argv[2], np.hstack([a, h.render({}, size=S, box=B, yaw=16), h.render({"smile": .5}, size=S, box=B, yaw=-16)]), [1, 90])
