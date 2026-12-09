#!/usr/bin/env python3
"""make_figure_sprites.py <out_dir> [name] [hex_hair] [hex_robe]
Writes a placeholder figure in the format of the game's villager sprites (see docs/ext-poc/FIGUREN-FORMAT.md):
  spr_npc_<name>_{idle,walk}_{south,north,east}.png + .meta.toml   80x80 frames, offset (40,54), walk = 4 frames of 0.15 s
  spr_portrait_<name>_neutral.png + .meta.toml                      2 frames of 296x180 (mouth shut, mouth open)
Pixel art only: alpha is 0 or 255, one dark outline, no antialiasing. Needs Pillow."""
import hashlib, sys
from pathlib import Path
from PIL import Image, ImageDraw

W = H = 80
OUT = (34, 24, 40, 255)
SKIN = (240, 200, 160, 255)
SKIN_SH = (214, 166, 128, 255)
EYE = (40, 30, 50, 255)


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c[:3]) + (255,)


def hexcol(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4)) + (255,)


def outline(im):
    """Dark 1 px outline around every opaque pixel (4-neighbourhood), like the game's sprites."""
    src, out = im.load(), im.copy()
    o = out.load()
    for y in range(im.height):
        for x in range(im.width):
            if src[x, y][3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < im.width and 0 <= ny < im.height and src[nx, ny][3] == 255:
                        o[x, y] = OUT
                        break
    return out


def frame(direction, step, hair, robe):
    """One 80x80 frame. step 0..3 = walk cycle (bob and alternating feet), idle uses step 0."""
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    bob = -1 if step in (1, 3) else 0
    cx, feet = 40, 54
    robe_sh = shade(robe, 0.78)
    lf = 1 if step == 1 else 0  # left foot forward / up
    rf = 1 if step == 3 else 0
    # feet
    d.rectangle([cx - 5, feet - 2 - lf, cx - 2, feet - lf], fill=shade(robe, 0.55))
    d.rectangle([cx + 2, feet - 2 - rf, cx + 5, feet - rf], fill=shade(robe, 0.55))
    # robe (trapezoid) and arms
    for i, y in enumerate(range(feet - 3, feet - 14 + bob, -1)):
        half = 7 - i // 3
        d.line([cx - half, y, cx + half, y], fill=robe if i % 5 else robe_sh)
    arm_y = feet - 12 + bob
    if direction == "east":
        d.rectangle([cx - 1, arm_y, cx + 2, arm_y + 6], fill=robe_sh)
    else:
        d.rectangle([cx - 9, arm_y, cx - 7, arm_y + 6], fill=robe_sh)
        d.rectangle([cx + 7, arm_y, cx + 9, arm_y + 6], fill=robe_sh)
    # head
    hy = feet - 21 + bob                                  # the figure is 30 px high, like the game's villagers (28 to 30)
    d.rectangle([cx - 6, hy + 2, cx + 6, hy + 12], fill=SKIN)
    d.rectangle([cx - 6, hy + 11, cx + 6, hy + 12], fill=SKIN_SH)
    if direction == "south":
        d.rectangle([cx - 4, hy + 6, cx - 3, hy + 7], fill=EYE)
        d.rectangle([cx + 3, hy + 6, cx + 4, hy + 7], fill=EYE)
    elif direction == "east":
        d.rectangle([cx + 3, hy + 6, cx + 4, hy + 7], fill=EYE)
    # hair / pointed hat
    if direction == "north":
        d.rectangle([cx - 7, hy, cx + 7, hy + 12], fill=hair)
    else:
        d.rectangle([cx - 7, hy, cx + 7, hy + 4], fill=hair)
        d.rectangle([cx - 7, hy + 4, cx - 5, hy + 10], fill=hair)
        d.rectangle([cx + 5, hy + 4, cx + 7, hy + 10], fill=hair if direction == "south" else SKIN)
        if direction == "east":
            d.rectangle([cx - 7, hy + 4, cx - 1, hy + 11], fill=hair)
    d.polygon([(cx - 8, hy + 1), (cx + 8, hy + 1), (cx + 2, hy - 7), (cx - 2, hy - 7)], fill=shade(hair, 0.85))
    d.rectangle([cx - 9, hy, cx + 9, hy + 1], fill=shade(hair, 0.7))
    return outline(im)


def strip(frames):
    im = Image.new("RGBA", (W * len(frames), H), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        im.paste(f, (i * W, 0))
    return im


def portrait(hair, robe, mouth_open):
    im = Image.new("RGBA", (296, 180), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.polygon([(40, 180), (256, 180), (230, 130), (66, 130)], fill=robe)          # shoulders
    d.rectangle([128, 112, 168, 140], fill=SKIN_SH)                                 # neck
    d.ellipse([88, 20, 208, 140], fill=SKIN)                                        # face
    d.ellipse([78, 12, 218, 78], fill=hair)                                         # hair top
    d.rectangle([78, 46, 100, 112], fill=hair)
    d.rectangle([196, 46, 218, 112], fill=hair)
    d.polygon([(70, 34), (226, 34), (170, -20), (126, -20)], fill=shade(hair, 0.85))  # hat tip
    d.rectangle([66, 28, 230, 42], fill=shade(hair, 0.7))                           # brim
    for ex in (124, 164):
        d.rectangle([ex, 84, ex + 12, 100], fill=EYE)
        d.rectangle([ex + 2, 86, ex + 5, 89], fill=(255, 255, 255, 255))
    if mouth_open:
        d.ellipse([138, 112, 158, 128], fill=(150, 50, 60, 255))
    else:
        d.rectangle([138, 118, 158, 120], fill=(150, 50, 60, 255))
    return outline(im)


def meta(path, name, frame_size, frames=None, duration=None, offset=None, atlas=None):
    # id: 16 hex digits, any value that is unique per asset (game assets use random ones)
    ident = hashlib.sha1(f"{name}".encode()).hexdigest()[:16]
    s = f'[meta_properties]\nid = "{ident}"\nasset_kind = "Animation"\n\n[asset_properties]\nframe_size = [{frame_size[0]}, {frame_size[1]}]\n'
    if frames:
        s += f"frame_len = {frames}\n"
    if duration:
        s += f"duration = {duration}\n"
    if atlas:
        s += f'atlas = "{atlas}"\n'
    if offset:
        s += f"\n[asset_properties.offset]\nhorizontal = {offset[0]:.1f}\nvertical = {offset[1]:.1f}\n"
    path.write_text(s)


def main():
    out = Path(sys.argv[1])
    name = sys.argv[2] if len(sys.argv) > 2 else "mt_wanderer"
    hair = hexcol(sys.argv[3]) if len(sys.argv) > 3 else hexcol("e8761c")
    robe = hexcol(sys.argv[4]) if len(sys.argv) > 4 else hexcol("1ea896")
    out.mkdir(parents=True, exist_ok=True)
    for dr in ("south", "north", "east"):
        idle = frame(dr, 0, hair, robe)
        n = f"spr_npc_{name}_idle_{dr}"
        idle.save(out / f"{n}.png")
        meta(out / f"{n}.meta.toml", n, (W, H), offset=(40, 54), atlas="Default")
        n = f"spr_npc_{name}_walk_{dr}"
        strip([frame(dr, s, hair, robe) for s in range(4)]).save(out / f"{n}.png")
        meta(out / f"{n}.meta.toml", n, (W, H), frames=4, duration=0.15, offset=(40, 54), atlas="Default")
    n = f"spr_portrait_{name}_neutral"
    strip_p = Image.new("RGBA", (592, 180), (0, 0, 0, 0))
    strip_p.paste(portrait(hair, robe, False), (0, 0))
    strip_p.paste(portrait(hair, robe, True), (296, 0))
    strip_p.save(out / f"{n}.png")
    meta(out / f"{n}.meta.toml", n, (296, 180), frames=2, duration=0.2, atlas="PortraitsMisc")


if __name__ == "__main__":
    main()
