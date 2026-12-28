"""平面头像三张：平时、闭眼、说话 → out/<人>_{base,blink,talk}.webp，取景和三维头一样。
后两张只有眼睛、嘴那一块换掉，边上化开，叠着淡入淡出时别处一点不动。"""
import sys, os, numpy as np, cv2
from PIL import Image
from pack import crop
N, OUT = 1254, 480


def main(who, root):
    z = np.load(f"{root}/build/{who}/head.npz"); x0, y0, s = crop(who, z); rd = lambda n: cv2.imread(f"{root}/ref/{who}/{n}.png", -1).astype(np.float32); base = rd("base")
    W = float(z["W"]); eyes = [z["eyeL"][:2], z["eyeR"][:2]]; ex, ey = np.mean(eyes, 0); mouth = np.array([ex, ey + .66 * (z["chin"][1] - ey)]); yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    def spot(c, rx, ry): return np.clip((1.25 - np.hypot((xx - c[0]) / rx, (yy - c[1]) / ry)) / .5, 0, 1)[..., None]
    m = {"blink": np.maximum(spot(eyes[0], .2 * W, .15 * W), spot(eyes[1], .2 * W, .15 * W)), "talk": spot(mouth, .3 * W, .3 * W)}; M = np.float32([[OUT / s, 0, -x0 * OUT / s], [0, OUT / s, -y0 * OUT / s]])
    for n in ("base", "blink", "talk"):
        a = base.copy()
        if n != "base": q = m[n]; q = q * q * (3 - 2 * q); a[..., :3] = a[..., :3] * (1 - q) + rd(n)[..., :3] * q
        a[..., :3] *= a[..., 3:] / 255  # 先乘透明度再缩小，边上才不带底色
        k = 4; b = cv2.warpAffine(a, M * k, (OUT * k, OUT * k), flags=cv2.INTER_CUBIC, borderValue=(0, 0, 0, 0)); b = cv2.resize(b, (OUT, OUT), interpolation=cv2.INTER_AREA).clip(0, 255); al = b[..., 3:]; b[..., :3] = np.where(al > 0, b[..., :3] / np.maximum(al, 1) * 255, 0)
        Image.fromarray(b.clip(0, 255).round().astype(np.uint8)[..., [2, 1, 0, 3]]).save(f"{root}/out/{who}_{n}.webp", quality=88, method=6)
    print(who, "取景", [x0, y0, s])


if __name__ == "__main__": main(sys.argv[1], os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
