#!/usr/bin/env python3
"""Screenshot checks for the title cases TB1-TB5 (tests/lab/tb.sh). A lab screenshot is 960x540 (lab.sh shot halves 1920x1080).
  tb_img.py classify <shot.png> <art-dir>   -> black | splash | title-art | other   (plus the distances)
  tb_img.py logo     <shot.png> <art-dir>   -> best match of the logo near the top centre, mean colour distance (0 = identical)
art-dir = mod/animations/UI/MistriaTogether (the sprites the game shows)."""
import sys
import numpy as np
from PIL import Image

W, H = 960, 540

def load(path, size=None):
    im = Image.open(path).convert("RGB")
    return np.asarray(im.resize(size, Image.BILINEAR) if size else im, dtype=np.float32)

def dist(a, b):
    return float(np.mean(np.abs(a - b)))

def classify(shot, art):
    s = load(shot, (W, H))
    if float(s.mean()) < 25:
        return "black", {}
    splash = load(f"{art}/spr_mt_title_splash.png", (W, H))
    bg = load(f"{art}/spr_mt_title_bg.png", (W, H))
    d_splash = dist(s, splash)
    # the menu column (centre), the logo, the lock icons (top right) and the version text (bottom left) are left out
    strips = [(0, 330, 0, 450), (650, 900, 110, 450)]
    d_bg = float(np.mean([dist(s[y0:y1, x0:x1], bg[y0:y1, x0:x1]) for x0, x1, y0, y1 in strips]))
    info = {"d_splash": round(d_splash, 1), "d_bg": round(d_bg, 1)}
    if d_splash < 30:
        return "splash", info
    if d_bg < 30:
        return "title-art", info
    return "other", info

def logo_score(shot, art, scale_w=152, scale_h=61, cx=480, cy=68):
    s = load(shot, (W, H))
    lg = Image.open(f"{art}/spr_mt_title_logo.png").convert("RGBA")
    w, h = scale_w * 2, scale_h * 2
    lg = lg.resize((w, h), Image.LANCZOS)
    a = np.asarray(lg, dtype=np.float32)
    mask = a[:, :, 3] > 250
    best = (1e9, 0, 0)
    for dy in range(-8, 9, 2):
        for dx in range(-8, 9, 2):
            x0, y0 = cx - w // 2 + dx, cy - h // 2 + dy
            if x0 < 0 or y0 < 0 or x0 + w > W or y0 + h > H:
                continue
            reg = s[y0:y0 + h, x0:x0 + w]
            d = float(np.mean(np.abs(reg[mask] - a[:, :, :3][mask])))
            if d < best[0]:
                best = (d, dx, dy)
    return best

if __name__ == "__main__":
    cmd, shot, art = sys.argv[1], sys.argv[2], sys.argv[3]
    if cmd == "classify":
        c, i = classify(shot, art)
        print(c, i)
    elif cmd == "logo":
        d, dx, dy = logo_score(shot, art)
        print(f"logo_dist={d:.1f} at {dx},{dy}")
