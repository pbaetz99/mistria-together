#!/usr/bin/env python3
"""Fits the finished title art (art/title-final) to the game and writes the mod's sprite files. No repainting: only resampling.

Output: mod/animations/UI/MistriaTogether/spr_mt_title_{bg,bg_blur,splash,logo}.png plus the .meta.toml MOMI needs (the `atlas` line is
mandatory, docs/ext-poc/FIGUREN-FORMAT.md). The game's UI canvas is 270 rows high at 1080p (240 at 720p and 1440p), so a
1920x1080 picture is shown 1:1 at 1080p (canvas 480x270, 4x). Backgrounds are scaled to 16:9 (the source is 1672x941, 0.06 % off).
The logo keeps its aspect and its transparent edge; it is resampled on premultiplied colours so no dark halo appears.
Aufruf: make_title_art.py <art-dir> <mod-dir>   (Python 3 with Pillow)
"""
import hashlib, pathlib, sys
from PIL import Image, ImageEnhance, ImageFilter

SCREEN = (1920, 1080)
BLUR = (960, 540)  # side fill for screens wider or narrower than 16:9: soft, so half size is enough
LOGO_W = 1200  # 480 canvas columns x 2.5: room for the biggest logo (cap 30 % of the canvas height) at 6x

def meta(name, w, h):
    # id: 16 hex digits, any value that is unique per file (MOMI assigns its own on install)
    ident = hashlib.sha256(name.encode()).hexdigest()[:16]
    return ('[meta_properties]\nid = "%s"\nasset_kind = "Animation"\n\n[asset_properties]\n'
            'frame_size = [%d, %d]\natlas = "UI"\n\n[asset_properties.offset]\nhorizontal = 0.0\nvertical = 0.0\n' % (ident, w, h))

def premultiplied_resize(im, size):
    rgba = im.convert("RGBA")
    px = rgba.load()
    pre = Image.new("RGBA", rgba.size)
    pp = pre.load()
    for y in range(rgba.height):
        for x in range(rgba.width):
            cr, cg, cb, ca = px[x, y]
            pp[x, y] = (cr * ca // 255, cg * ca // 255, cb * ca // 255, ca)
    out = pre.resize(size, Image.LANCZOS)
    op = out.load()
    for y in range(out.height):
        for x in range(out.width):
            cr, cg, cb, ca = op[x, y]
            op[x, y] = ((min(255, cr * 255 // ca), min(255, cg * 255 // ca), min(255, cb * 255 // ca), ca) if ca else (0, 0, 0, 0))
    return out

def main():
    src, mod = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    dst = mod / "animations" / "UI" / "MistriaTogether"
    dst.mkdir(parents=True, exist_ok=True)
    jobs = {
        "spr_mt_title_bg":     Image.open(src / "title-bg.png").convert("RGB").resize(SCREEN, Image.LANCZOS),
        "spr_mt_title_splash": Image.open(src / "splash.png").convert("RGB").resize(SCREEN, Image.LANCZOS),
    }
    # behind the whole background on wide screens (32:9 shows it on both sides): blurred and darkened, so the sharp picture leads
    blur = Image.open(src / "title-bg.png").convert("RGB").resize(BLUR, Image.LANCZOS).filter(ImageFilter.GaussianBlur(14))
    jobs["spr_mt_title_bg_blur"] = ImageEnhance.Brightness(blur).enhance(0.55)
    logo = Image.open(src / "logo.png")
    logo = logo.crop(logo.getchannel("A").getbbox())
    jobs["spr_mt_title_logo"] = premultiplied_resize(logo, (LOGO_W, round(LOGO_W * logo.height / logo.width)))
    for name, im in jobs.items():
        im.save(dst / (name + ".png"), optimize=True)
        (dst / (name + ".meta.toml")).write_text(meta(name, *im.size))
        print(name, im.size)

main()
