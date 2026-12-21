#!/usr/bin/env python3
"""Own pictures (AP-37): builds the pictures mod MistriaTogetherBilder from the sprites folder, before MOMI sees it.

  art_build.py <sprites> <out> --game <game folder> [--katalog <art_katalog.json>]

The folder layout and the sizes are in art/katalog.toml (here as art_katalog.json, next to this file). Every picture is checked
strictly (a PNG this reader can read, exact size and frame count, at most max_farben colours, names a-z 0-9 _); a picture that fails
leaves out its part only and says why. Free colours become the game's key format: the red channel is the palette row, the part gets
its own palette (E1); her body is keyed through the game's skin palette so the skin tone slider keeps working (E2). Every picture
name holds "mtb_" (AP-36: one name in two mods stops the game). Without one usable picture there is no mod: <out> is removed.
Wardrobe parts: game 1.0.8 gets MOMI's cosmetics file (MOMI writes the outfit tables); game 1.0.9 has no tables any more (a part names its
outfit and slot in a tag of its own .meta.toml), so there the parts are raw pictures with tags and a fiddle/player_assets.toml entry.
Standard library only (Python 3.11+): it runs from the setup scripts on Linux and, with Python installed, on Windows.
"""
import json
import re
import secrets
import shutil
import struct
import sys
import tomllib
import zipfile
import zlib
from pathlib import Path

MOD = "MistriaTogetherBilder"
SIG = b"\x89PNG\r\n\x1a\n"
CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}
NAME = re.compile(r"[a-z0-9_]{1,20}")
KINDS = ("teile", "koerper", "kinder", "portraets")
MAX_SET_BYTES = 32 << 20  # a packed set at most (the host's pack, what a joiner takes; native/net MP_MAX_ART_BYTES says the same)
MAX_FILES = 2000  # pictures one build writes at most (her folder is sent to the partner in AP-38)
MAX_RX_PIXELS = 16 << 20  # pictures of a received set together (IHDR), so a partner's set cannot keep the start busy for minutes
MAX_RX_PLAYERS = 2        # player folders a received set may have under koerper/ and under portraets/ each
NOISE = {"desktop.ini", "thumbs.db", ".ds_store"}  # what file browsers leave in a folder


class PngError(Exception):
    pass


class Skip(Exception):
    pass


# ---------------------------------------------------------------- PNG (8 bit, not interlaced: what painting programs save)

def png_size(data):
    """(w, h) from the IHDR chunk, which must come first (the PNG standard): the size every check and the decoder use."""
    if data[:8] != SIG:
        raise PngError("this is not a PNG file")
    if len(data) < 33 or data[8:16] != b"\x00\x00\x00\x0dIHDR":
        raise PngError("the PNG header is missing")
    return struct.unpack(">II", data[16:24])


def read_png(data, exact=None, most=None):
    """-> (w, h, [(r, g, b, a), ...] row by row). exact/most: (w, h) it must have / may have at most, checked before unpacking."""
    png_size(data)
    i, ihdr, plte, trns, idat = 8, None, b"", b"", []
    while True:
        if i + 12 > len(data):
            raise PngError("the PNG file is cut off")
        n, t = struct.unpack(">I4s", data[i:i + 8])
        body = data[i + 8:i + 8 + n]
        if len(body) != n:
            raise PngError("the PNG file is cut off")
        if t == b"IHDR":
            if ihdr is not None:
                raise PngError("the PNG file has two headers")
            ihdr = body
        elif t == b"PLTE":
            plte = body
        elif t == b"tRNS":
            trns = body
        elif t == b"IDAT":
            idat.append(body)
        elif t == b"IEND":
            break
        i += 12 + n
    if ihdr is None or len(ihdr) < 13:
        raise PngError("the PNG header is missing")
    w, h, bd, ct, _, _, il = struct.unpack(">IIBBBBB", ihdr[:13])
    if exact and (w, h) != tuple(exact):
        raise PngError(f"it is {w} x {h} pixels, it must be {exact[0]} x {exact[1]}")
    if most and (w > most[0] or h > most[1] or w < 1 or h < 1):
        raise PngError(f"it is {w} x {h} pixels, at most {most[0]} x {most[1]} fit")
    if not exact and not most:
        raise PngError("no size given")  # never unpack a size nobody checked (a decompression bomb)
    if bd != 8 or ct not in CHANNELS:
        raise PngError("save it as an 8-bit PNG (RGBA)")
    if il:
        raise PngError("save it without interlacing")
    ch = CHANNELS[ct]
    stride = w * ch
    want = (stride + 1) * h
    try:
        raw = zlib.decompressobj().decompress(b"".join(idat), want + 1)
    except zlib.error:
        raise PngError("the picture data is damaged") from None
    if len(raw) != want:
        raise PngError("the picture data is damaged")
    rows, prev = [], bytearray(stride)
    for y in range(h):
        f, line = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        if f > 4:
            raise PngError("the picture data is damaged")
        for x in range(stride):
            a = line[x - ch] if x >= ch else 0
            b = prev[x]
            c = prev[x - ch] if x >= ch else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + ((a + b) >> 1)) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(line)
        prev = line
    px = []
    for line in rows:
        for x in range(w):
            v = line[x * ch:(x + 1) * ch]
            if ct == 6:
                px.append(tuple(v))
            elif ct == 2:
                px.append((v[0], v[1], v[2], 0 if len(trns) == 6 and trns[1::2] == bytes(v) else 255))
            elif ct == 0:
                px.append((v[0], v[0], v[0], 0 if len(trns) == 2 and trns[1] == v[0] else 255))
            elif ct == 4:
                px.append((v[0], v[0], v[0], v[1]))
            else:
                k = v[0]
                if 3 * k + 3 > len(plte):
                    raise PngError("the picture uses a colour its palette does not have")
                px.append((plte[3 * k], plte[3 * k + 1], plte[3 * k + 2], trns[k] if k < len(trns) else 255))
    return w, h, px


def write_png(w, h, px):
    raw = b"".join(b"\0" + bytes(c for p in px[y * w:(y + 1) * w] for c in p) for y in range(h))
    chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    return SIG + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


# ---------------------------------------------------------------- helpers

def tq(s):
    """A TOML basic string (JSON's escapes are TOML's)."""
    return json.dumps(s, ensure_ascii=False)  # an escaped surrogate pair is no valid TOML


def meta(w, h, atlas, n=1, off=None, tag=None, ident=None):
    s = f'[meta_properties]\nid = "{ident or secrets.token_hex(8)}"\nasset_kind = "Animation"\n\n[asset_properties]\nframe_size = [{w}, {h}]\n'
    if n > 1:
        s += f"frame_len = {n}\nduration = 0.025\n"
    s += f'atlas = "{atlas}"\n'
    if tag:
        s += f"tags = [{tq(tag)}]\n"   # game 1.0.9: outfit=<id>,<slot> / outline=<meta id of the outline picture>
    if off:
        s += f"\n[asset_properties.offset]\nhorizontal = {off[0]}\nvertical = {off[1]}\n"
    return s


def is_link(p):
    """A symlink, or on Windows a junction (Path.is_symlink does not see those before Python 3.12)."""
    try:
        return p.is_symlink() or bool(getattr(p.lstat(), "st_file_attributes", 0) & 0x400)
    except OSError:
        return True


def entries(d):
    """The entries of a real folder (a link is never followed: AP-38 sends this folder on, it must hold only its own files)."""
    return sorted(d.iterdir()) if d.is_dir() and not is_link(d) else []


WIN_DEVICES = {"con", "prn", "aux", "nul"} | {f"{d}{i}" for d in ("com", "lpt") for i in "0123456789\u00b9\u00b2\u00b3"}


def player_ok(n):
    return (1 <= len(n) <= 32 and n == n.strip() and all(c.isalnum() or c in " -_" for c in n)
            and n.split(".")[0].lower() not in WIN_DEVICES)  # a folder of that name breaks Windows


def solid(px):
    """Pixel art: a pixel is there (opaque) or not."""
    return [(0, 0, 0, 0) if p[3] == 0 else p[:3] + (255,) for p in px]


class Game:
    """The game's pictures, read only when needed. assets.zip is the vanilla game when it has no root manifest.toml (a game update puts it
    there and leaves assets.bak.zip stale); with MOMI's marker it is modded and the original is assets.bak.zip. Entries sit under assets/
    (game 1.0.8) or at the root (1.0.9): a picture is found by its file name."""

    def __init__(self, folder):
        self.folder, self.z, self.names, self.tables = Path(folder), None, None, True

    def archives(self):
        """The archive file names to try, best first."""
        live, bak = self.folder / "assets.zip", self.folder / "assets.bak.zip"
        try:
            with zipfile.ZipFile(live) as z:
                modded = "manifest.toml" in z.NameToInfo
        except (zipfile.BadZipFile, OSError):
            modded = True   # unreadable: let the backup answer, or report this one when there is none
        return [f for f in (("assets.bak.zip", "assets.zip") if modded else ("assets.zip", "assets.bak.zip")) if (self.folder / f).is_file()]

    def open(self):
        """Opens the first usable archive once (names of its pictures, and whether it still has the outfit tables)."""
        if self.names is None:
            for f in self.archives():
                try:
                    self.z = zipfile.ZipFile(self.folder / f)
                    all_names = self.z.namelist()
                    names = {n.rsplit("/", 1)[-1]: n for n in all_names if n.endswith(".png")}
                except (zipfile.BadZipFile, OSError) as e:
                    raise Skip(f"the game's archive {f} cannot be read ({e})") from None
                if not names:
                    raise Skip(f"the game's archive {f} holds no pictures (a game update changed its layout?)")
                self.names = names
                self.tables = any(n.endswith("data_files/animation/player_asset_parts.json") for n in all_names)
                return
            raise Skip(f"the game's pictures are not in {self.folder}")

    def tags(self):
        """True for game 1.0.9: the outfit tables are gone and a part names its outfit and slot in a tag of its own .meta.toml."""
        self.open()
        return not self.tables

    def get(self, base):
        """The bytes of the game's picture <base> (file name), or None. A missing or damaged game archive is a Skip with its reason."""
        self.open()
        n = self.names.get(base)
        if not n or self.z is None:
            return None
        try:
            return self.z.read(n)
        except (zipfile.BadZipFile, OSError, zlib.error) as e:
            raise Skip(f"the game's picture {base} cannot be read ({e})") from None

    def png(self, base, most=(4096, 4096)):
        b = self.get(base + ".png")
        if b is None:
            raise Skip(f"the game has no picture {base}")
        try:
            return read_png(b, most=most)
        except PngError as e:
            raise Skip(f"the game's picture {base}: {e}") from None


# ---------------------------------------------------------------- the four kinds

class Build:
    def __init__(self, sprites, stage, game, k):
        self.sp, self.st, self.game, self.k = Path(sprites), Path(stage), Game(game), k
        self.msgs, self.cos, self.assets, self.own, self.kids, self.ports = [], [], [], [], [], []
        self.body_rows = None
        self.count = 0
        self.own_dir = None  # her own sprites folder when a received set is built in with it (AP-38)
        self.src = []  # (path in the sprites folder, normalized bytes) of every picture that was built: the host's pack (AP-38)

    def rel(self, p):
        return p.relative_to(self.sp).as_posix()

    def load(self, p, exact=None, most=None):
        if is_link(p) or not p.is_file():
            raise Skip(f"{self.rel(p)} is not a file")
        if p.stat().st_size > self.k["max_datei_kb"] * 1024:
            raise Skip(f"{self.rel(p)} is larger than {self.k['max_datei_kb']} KB")
        try:
            return read_png(p.read_bytes(), exact, most)
        except PngError as e:
            raise Skip(f"{self.rel(p)}: {e}") from None
        except OSError as e:
            raise Skip(f"{self.rel(p)} cannot be read ({e.strerror or e})") from None

    def put(self, rel, data):
        self.count += 1
        if self.count > MAX_FILES:
            raise Skip(f"more than {MAX_FILES} pictures in all")
        p = self.st / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(data) if isinstance(data, bytes) else p.write_text(data, encoding="utf-8")

    def files(self, d, allowed):
        """{stem: path} of the PNGs in d; any other file stops the item (a typo must not vanish silently)."""
        out, other = {}, []
        for p in entries(d):
            if p.suffix == ".png" and p.stem in allowed and not is_link(p):
                out[p.stem] = p
            elif p.name != "teil.toml" and p.name.lower() not in NOISE:
                other.append(p.name)
        if other:
            raise Skip(f"unknown files {', '.join(other)}; allowed: " + ", ".join(f"{a}.png" for a in allowed))
        return out

    def each(self, kind, fn):
        for p in entries(self.sp / kind):
            self.guard(p, fn)

    def guard(self, p, fn):
        """One item: built, or left out with its reason. Nothing in her folder may stop the others (or the install)."""
        try:
            fn(p)
        except Skip as e:
            self.msgs.append(f"LEFT OUT {self.rel(p)}: {e}")
        except (OSError, ValueError, RecursionError, zipfile.BadZipFile, zlib.error) as e:  # ValueError: tomllib, unicode
            self.msgs.append(f"LEFT OUT {self.rel(p)}: cannot be read ({type(e).__name__}: {e})")

    # wardrobe parts: teile/<art>/<name>/<bild>.png
    def teile(self, art_dir):
        t = self.k["teile"].get(art_dir.name)
        if t is None or is_link(art_dir):
            raise Skip(f"unknown kind of part; allowed: {', '.join(self.k['teile'])}")
        for d in entries(art_dir):
            self.guard(d, lambda d_: self.part(d_, t))

    def part(self, d, t):
        if is_link(d) or not d.is_dir():
            raise Skip("a part is a folder")
        if not NAME.fullmatch(d.name):
            raise Skip("folder name: only a-z, 0-9 and _, at most 20 characters")
        cid = f"{self.k['prefix']}{t['slot']}_{d.name}"
        fs = self.files(d, t["bilder"])
        if not fs:
            raise Skip("no picture")
        info = {}
        if (d / "teil.toml").is_file() and not is_link(d / "teil.toml"):
            if (d / "teil.toml").stat().st_size > 4096:
                raise Skip("teil.toml is larger than 4 KB")
            try:
                info = tomllib.loads((d / "teil.toml").read_text(encoding="utf-8")[:4096])
            except (tomllib.TOMLDecodeError, UnicodeDecodeError) as e:
                raise Skip(f"teil.toml: {e}") from None
        name = info.get("name", d.name)
        cat = info.get("kategorie", t["kategorien"][0])
        if not isinstance(name, str) or not 0 < len(name) <= 40 or not name.isprintable():
            raise Skip("teil.toml: name must be text, at most 40 characters")
        if cat not in t["kategorien"]:
            raise Skip(f"teil.toml: kategorie must be one of {', '.join(t['kategorien'])}")
        imgs = {}
        for b, p in fs.items():
            w, h, n = t["bilder"][b]
            imgs[b] = solid(self.load(p, exact=(w * n, h))[2])
        cols = sorted({p[:3] for px in imgs.values() for p in px if p[3]} - {(0, 0, 0)})
        if len(cols) > self.k["max_farben"]:
            raise Skip(f"{len(cols)} colours, at most {self.k['max_farben']} (black aside)")
        src = [(f"teile/{d.parent.name}/{d.name}/{b}.png", write_png(t["bilder"][b][0] * t["bilder"][b][2], t["bilder"][b][1], px))
               for b, px in imgs.items()]
        if info:
            src.append((f"teile/{d.parent.name}/{d.name}/teil.toml", f"name = {tq(name)}\nkategorie = {tq(cat)}\n".encode()))
        key = {c: i + 1 for i, c in enumerate(cols)}
        key[(0, 0, 0)] = 0
        icons = self.icons(t["symbol"])
        keyed = {b_: write_png(t["bilder"][b_][0] * t["bilder"][b_][2], t["bilder"][b_][1], [(key[p[:3]], 0, 0, 255) if p[3] else p for p in px])
                 for b_, px in imgs.items()}
        lut = [(0, 0, 0, 255)] * (2 * 256)  # column 0 is never offered (CustomizationMenu.gml create_color_popup), column 1 is hers
        for c, r in key.items():
            lut[2 * r] = lut[2 * r + 1] = c + (255,)
        lut = write_png(2, 256, lut)
        if self.game.tags():
            self.raw_part(cid, name, cat, t, keyed, lut, icons)
        else:
            self.cosmetic(cid, name, cat, t, keyed, lut, icons)
        self.own.append(f'[own.{cid}]\nkind = "look"\n')
        self.src += src
        self.msgs.append(f"ok {self.rel(d)} -> {cid} ({', '.join(imgs)}, {len(cols)} colours)")

    def cosmetic(self, cid, name, cat, t, keyed, lut, icons):
        """Game 1.0.8: MOMI's cosmetics file; MOMI writes the outfit tables (player_asset_parts.json, outlines.json) itself."""
        base = f"images/{cid}"
        for b, data in keyed.items():
            self.put(f"{base}/{b}.png", data)
        self.put(f"{base}/lut.png", lut)
        for k_, data in icons.items():
            self.put(f"{base}/icon_{k_}.png", data)
        sprites = ", ".join(f"{b} = {tq(base + '/' + b + '.png')}" for b in keyed)
        ui = ", ".join(f"{k_} = {tq(base + '/icon_' + k_ + '.png')}" for k_ in icons)
        self.cos.append(f"[{cid}]\nname = {tq(name)}\nui_slot = {tq(t['slot'])}\nui_sub_category = {tq(cat)}\ndefault_unlocked = true\n"
                        f"lut = {tq(base + '/lut.png')}\ncosmetic_sprites = {{ {sprites} }}\nui_sprites = {{ {ui} }}\n")

    def raw_part(self, cid, name, cat, t, keyed, lut, icons):
        """Game 1.0.9: the tables are gone, so the part is raw pictures with .meta.toml tags (outfit=<id>,<slot>; outline=<meta id>) and
        its fiddle/player_assets.toml entry, the same names and metas MOMI's cosmetics file would give (CosmeticGenerator.cs)."""
        P, U = f"animations/Player/{MOD}", f"animations/UI/{MOD}"
        for b, data in keyed.items():
            w, h, n = t["bilder"][b]
            self.put(f"{P}/spr_{cid}_{b}.png", data)
            self.put(f"{P}/spr_{cid}_{b}.meta.toml", meta(w, h, "Player", n, ('"Left"', '"Top"'), tag=f"outfit={cid},{b}"))
        self.put(f"{P}/spr_{cid}_lut.png", lut)
        self.put(f"{P}/spr_{cid}_lut.meta.toml", meta(2, 256, "Player", 1, ('"Middle"', '"Middle"')))
        one = set(icons) == {"ui", "outline"}
        # picture -> (name, the picture whose meta id its outline tag names)
        names = ({"ui": (f"ui_item_wearable_{cid}", "outline"), "outline": (f"{cid}_outline", None)} if one else
                 {"asset": (f"ui_item_wearable_{cid}_asset", None), "body": (f"ui_item_wearable_{cid}_body", None),
                  "merged": (f"ui_item_wearable_{cid}_merged", "merged_outline"), "merged_outline": (f"ui_item_wearable_{cid}_merged_outline", None)})
        ids = {k_: secrets.token_hex(8) for k_ in icons}
        for k_, data in icons.items():
            n_, out_ = names[k_]
            self.put(f"{U}/spr_{n_}.png", data)
            self.put(f"{U}/spr_{n_}.meta.toml", meta(18, 18, "UI", 1, ("9.0", "9.0"), tag=out_ and f"outline={ids[out_]}", ident=ids[k_]))
        self.assets.append(f"[{cid}]\nname = {tq(name)}\nlut = {tq(f'spr_{cid}_lut')}\nui_slot = {tq(t['slot'])}\n"
                           f"ui_sub_category = {tq(cat)}\ndefault_unlocked = true\n")

    def icons(self, sym):
        one = self.game.get(f"spr_ui_item_wearable_{sym}.png"), self.game.get(f"spr_ui_item_wearable_{sym}_outline.png")
        if all(one):
            return {"ui": one[0], "outline": one[1]}
        four = {k_: self.game.get(f"spr_ui_item_wearable_{sym}_{k_}.png") for k_ in ("asset", "body", "merged", "merged_outline")}
        if all(four.values()):
            return four
        raise Skip(f"the game has no wardrobe icon of {sym}")

    # her body: koerper/<Spielername>/<bild>.png, all five
    def from_rx(self, d):
        """A body or portrait folder that came from the partner's set, not from her own folder."""
        return self.own_dir is not None and not (self.own_dir / d.parent.name / d.name).is_dir()

    def koerper(self, d):
        kb = self.k["koerper"]["bilder"]
        if is_link(d) or not d.is_dir() or not player_ok(d.name):
            raise Skip("a body is a folder named like the player (letters, digits, space, - and _)")
        fs = self.files(d, kb)
        miss = [b for b in kb if b not in fs]
        if miss:
            raise Skip(f"{', '.join(b + '.png' for b in miss)} missing: no half body")
        imgs = {b: solid(self.load(fs[b], exact=(w * n, h))[2]) for b, (w, h, n) in kb.items()}
        src = [(f"koerper/{d.name}/{b}.png", write_png(w * n, h, imgs[b])) for b, (w, h, n) in kb.items()]
        opaque = [p for px in imgs.values() for p in px if p[3]]
        note = ""
        if all(p[1] == 0 and p[2] == 0 for p in opaque):
            row = {p[:3]: p[0] for p in opaque}  # drawn in the key format already
        else:
            lw, lh, lut = self.game.png(self.k["koerper"]["lut"])
            rows = self.skin_rows(lh)
            cols = {p[:3] for p in opaque}
            if len(cols) > self.k["max_farben"]:
                raise Skip(f"{len(cols)} colours, at most {self.k['max_farben']}")
            col = max(range(lw), key=lambda c: len(cols & {lut[r * lw + c][:3] for r in rows}))
            ref = {r: lut[r * lw + col][:3] for r in rows}
            row = {c: min(ref, key=lambda r: sum((a - b) ** 2 for a, b in zip(ref[r], c))) for c in cols}
            near = sum(1 for c in cols if ref[row[c]] != c)
            note = f", {near} of {len(cols)} colours matched to the nearest skin colour" if near else ""
        i = 1 + sum(1 for o in self.own if '"body"' in o)
        pre = f"spr_mtb_body_{i}"
        for b, px in imgs.items():
            w, h, n = kb[b]
            self.put(f"animations/Player/{MOD}/{pre}_{b}.png", write_png(w * n, h, [(row[p[:3]], 0, 0, 255) if p[3] else p for p in px]))
            self.put(f"animations/Player/{MOD}/{pre}_{b}.meta.toml", meta(w, h, "Player", n))
        rx = "rx = true\n" if self.from_rx(d) else ""   # the partner's: only ever on the partner's figure (MpLooks.gml)
        self.own.append(f'[own.body_{i}]\nkind = "body"\nplayer = {tq(d.name)}\nprefix = "{pre}"\n{rx}')
        self.src += src
        self.msgs.append(f"ok {self.rel(d)} -> body of {d.name}{note}")

    def skin_rows(self, lh):
        """The palette rows the game's own body uses (a free colour is matched only to one of these)."""
        if self.body_rows is None:
            rows = set()
            for b, (w, h, n) in self.k["koerper"]["bilder"].items():
                rows |= {p[0] for p in self.game.png(f"spr_player_base_{b}")[2] if p[3] and p[0] < lh}
            if not rows:
                raise Skip("the game's body uses no skin colour")
            self.body_rows = sorted(rows)
        return self.body_rows

    # the farm's children: kinder/<look>.png
    def kinder(self, p):
        kk = self.k["kinder"]
        if p.suffix != ".png" or p.stem not in kk["looks"]:
            raise Skip(f"a child picture is <look>.png, look one of {', '.join(kk['looks'])}")
        w, h, px = self.load(p, exact=kk["bild"])
        name = f"spr_mtb_kid_{p.stem}"
        self.put(f"animations/UI/{MOD}/{name}.png", write_png(w, h, px))
        self.put(f"animations/UI/{MOD}/{name}.meta.toml", meta(w, h, "UI", off=('"Middle"', "54.0")))
        self.kids.append(f"[own.{p.stem}]\nsprite = \"{name}\"\n")
        self.src.append((f"kinder/{p.name}", write_png(w, h, px)))
        self.msgs.append(f"ok {self.rel(p)} -> child {p.stem}")

    # the players' wedding: portraets/<Spielername>/portraet.png [foto.png]
    def portraets(self, d):
        if is_link(d) or not d.is_dir() or not player_ok(d.name):
            raise Skip("a portrait is a folder named like the player (letters, digits, space, - and _)")
        fs = self.files(d, ("portraet", "foto"))
        if "portraet" not in fs:
            raise Skip("portraet.png missing")
        i = len(self.ports) + 1
        row, src = f"[own.{tq(d.name)}]\n" + ("rx = true\n" if self.from_rx(d) else ""), []
        for f, kind, most in (("portraet", "portrait", self.k["portraets"]["portraet"]), ("foto", "photo", self.k["portraets"]["foto"])):
            if f in fs:
                w, h, px = self.load(fs[f], most=most)
                name = f"spr_mtb_{kind}_{i}"
                self.put(f"animations/UI/{MOD}/{name}.png", write_png(w, h, px))
                self.put(f"animations/UI/{MOD}/{name}.meta.toml", meta(w, h, "UI", off=("0.0", "0.0")))
                row += f'{kind} = "{name}"\n'
                src.append((f"portraets/{d.name}/{f}.png", write_png(w, h, px)))
        self.ports.append(row)
        self.src += src
        self.msgs.append(f"ok {self.rel(d)} -> portrait of {d.name}")


def sprite_names(out):
    """Every picture name the mod gives the game (MOMI's names for the cosmetics, CosmeticGenerator.cs)."""
    out, names = Path(out), []
    cos = out / "momi/cosmetics/mt_bilder.toml"
    for cid, c in (tomllib.loads(cos.read_text(encoding="utf-8")) if cos.is_file() else {}).items():
        names += [f"spr_{cid}_{b}" for b in c["cosmetic_sprites"]] + [f"spr_{cid}_lut"]
        names += [f"spr_ui_item_wearable_{cid}", f"spr_{cid}_outline"] if "ui" in c["ui_sprites"] else \
            [f"spr_ui_item_wearable_{cid}_{k}" for k in c["ui_sprites"]]
    names += [p.stem for p in (out / "animations").rglob("*.png")]
    return names


def rx_name_ok(n, k):
    """A path a received set may hold: the sprites folder's own layout, nothing else (no folder entry, no .., no other file)."""
    p = n.split("/")
    if p[0] == "teile" and len(p) == 4 and p[1] in k["teile"] and NAME.fullmatch(p[2]):
        return p[3] == "teil.toml" or (p[3].endswith(".png") and p[3][:-4] in k["teile"][p[1]]["bilder"])
    if p[0] == "koerper" and len(p) == 3 and player_ok(p[1]):
        return p[2].endswith(".png") and p[2][:-4] in k["koerper"]["bilder"]
    if p[0] == "kinder" and len(p) == 2:
        return p[1].endswith(".png") and p[1][:-4] in k["kinder"]["looks"]
    if p[0] == "portraets" and len(p) == 3 and player_ok(p[1]):
        return p[2] in ("portraet.png", "foto.png")
    return False


def unpack_received(z, dest, k):
    """The partner's set (a zip from the network, AP-38) into dest, all or nothing: every entry a known path, at most MAX_FILES
    entries, max_datei_kb each, MAX_SET_BYTES in all, stored or deflated, read with a limit (a size the zip lies about is caught)."""
    z = Path(z)
    if is_link(z) or not z.is_file() or z.stat().st_size > MAX_SET_BYTES:
        raise Skip("not a file, or larger than the set may be")
    each, total = k["max_datei_kb"] * 1024, 0
    try:
        with zipfile.ZipFile(z) as zf:
            infos = zf.infolist()
            if len(infos) > MAX_FILES or len({i.filename for i in infos}) != len(infos):
                raise Skip(f"more than {MAX_FILES} entries, or one twice")
            players = {}
            for i in infos:
                if not rx_name_ok(i.filename, k) or i.flag_bits & 1 or i.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED):
                    raise Skip(f"entry {i.filename!r} is not part of a pictures set")
                total += i.file_size
                if i.file_size > each or total > MAX_SET_BYTES:
                    raise Skip(f"entry {i.filename!r} is too large")
                p = i.filename.split("/")
                if p[0] in ("koerper", "portraets"):
                    players.setdefault(p[0], set()).add(p[1])
                    if len(players[p[0]]) > MAX_RX_PLAYERS or not p[1].isascii():
                        raise Skip(f"more than {MAX_RX_PLAYERS} players under {p[0]}/, or a name that is not plain ASCII")
            pixels = 0
            for i in infos:
                with zf.open(i) as f:
                    data = f.read(i.file_size + 1)
                if len(data) != i.file_size:
                    raise Skip(f"entry {i.filename!r} is not the size it says")
                if i.filename.endswith(".png"):
                    try:
                        w, h = png_size(data)
                    except PngError as e:
                        raise Skip(f"entry {i.filename!r}: {e}") from None
                    pixels += w * h
                    if pixels > MAX_RX_PIXELS:
                        raise Skip(f"more than {MAX_RX_PIXELS >> 20} megapixels in all")
                p = dest / i.filename
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(data)
    except (zipfile.BadZipFile, zipfile.LargeZipFile, OSError, ValueError, EOFError, zlib.error, NotImplementedError) as e:
        raise Skip(f"not a whole zip ({type(e).__name__})") from None


def overlay(src, dest):
    """Her own folder over the received one: a part folder, a player's body or portrait, a child picture of hers replaces theirs whole."""
    for kind in KINDS:
        for p in entries(src / kind):
            if is_link(p):
                continue   # like the builder: a link is never read
            if kind == "teile":
                for d in entries(p):
                    if is_link(d):
                        continue
                    shutil.rmtree(dest / kind / p.name / d.name, ignore_errors=True)
                    if d.is_dir():
                        shutil.copytree(d, dest / kind / p.name / d.name, symlinks=True)
            elif p.is_dir():
                shutil.rmtree(dest / kind / p.name, ignore_errors=True)
                shutil.copytree(p, dest / kind / p.name, symlinks=True)
            elif p.is_file():
                (dest / kind).mkdir(parents=True, exist_ok=True)
                shutil.copy2(p, dest / kind / p.name)


def own_unit(rel):
    """The folder or file a set entry came from: a part folder, a player's folder, a child picture."""
    p = rel.split("/")
    return "/".join(p[:3] if p[0] == "teile" else p[:2])


def pack_problem(src):
    """Why a partner would refuse this set (unpack_received's rules), or None."""
    players, pixels = {}, 0
    for rel, data in src:
        p = rel.split("/")
        if p[0] in ("koerper", "portraets"):
            players.setdefault(p[0], set()).add(p[1])
            if len(players[p[0]]) > MAX_RX_PLAYERS or not p[1].isascii():
                return f"more than {MAX_RX_PLAYERS} players under {p[0]}/, or a name that is not plain ASCII"
        if rel.endswith(".png"):
            w, h = png_size(data)
            pixels += w * h
    return f"more than {MAX_RX_PIXELS >> 20} megapixels in all" if pixels > MAX_RX_PIXELS else None


def write_pack(pack, src):
    """The checked set as one zip, the same bytes for the same set (sorted, one date, stored): its SHA-256 names the set."""
    import hashlib, io
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_STORED) as zf:
        for rel, data in sorted(src):
            zi = zipfile.ZipInfo(rel, date_time=(1980, 1, 1, 0, 0, 0))
            zi.external_attr = 0o644 << 16
            zf.writestr(zi, data)
    data = buf.getvalue()
    if len(data) > MAX_SET_BYTES:
        return None
    tmp = Path(str(pack) + ".tmp")
    tmp.write_bytes(data)
    tmp.replace(pack)
    return hashlib.sha256(data).hexdigest()


def build(sprites, out, game, k, pack=None, received=None):
    """Builds <out> from <sprites> (and the partner's set <received>, hers winning); returns the report lines. <out> is replaced
    whole or removed, never left half. pack: the checked set is written there as one zip (removed when there is none)."""
    import hashlib
    out = Path(out)
    stage, old, rx, both = (out.with_name(out.name + s) for s in (".new", ".old", ".rx", ".src"))
    for p in (stage, old, rx, both):
        shutil.rmtree(p, ignore_errors=True)
    pre, rx_hash, src = [], "", Path(sprites)
    try:
        if received and Path(received).exists():
            try:
                rx.mkdir(parents=True)
                unpack_received(received, rx, k)
                rx_hash = hashlib.sha256(Path(received).read_bytes()).hexdigest()
                rx.rename(both)
                if src.is_dir() and not is_link(src):
                    overlay(src, both)
                src = both
                pre.append(f"ok received set {rx_hash[:12]}")
            except (Skip, OSError) as e:
                pre.append(f"LEFT OUT received set refused: {e}")
                src = Path(sprites)
        b = Build(src, stage, game, k)
        b.rx_hash = rx_hash
        b.own_dir = Path(sprites) if rx_hash else None
        b.pack = pack
        return pre + _build(b, out, stage, old)
    except BaseException:
        shutil.rmtree(stage, ignore_errors=True)  # never a half folder next to the mods (MOMI could take it)
        raise
    finally:
        shutil.rmtree(rx, ignore_errors=True)
        shutil.rmtree(both, ignore_errors=True)


def _build(b, out, stage, old):
    for p in entries(b.sp):
        if p.name not in KINDS or is_link(p) or not p.is_dir():
            b.msgs.append(f"ignored {p.name}: only the folders {', '.join(KINDS)} are read")
    for kind in KINDS:
        b.each(kind, getattr(b, kind))
    pack_hash = ""
    if b.pack:
        src = [e for e in b.src if b.own_dir is None or (b.own_dir / own_unit(e[0])).exists()]  # only her own pictures go out
        why = pack_problem(src) if src else None
        pack_hash = (write_pack(b.pack, src) if src and not why else None) or ""
        if not pack_hash:
            Path(b.pack).unlink(missing_ok=True)
            if src:
                b.msgs.append(f"not packed for the partner: {why or f'the set is larger than {MAX_SET_BYTES >> 20} MB'}")
    if not (b.cos or b.assets or b.own or b.kids or b.ports):
        shutil.rmtree(stage, ignore_errors=True)
        shutil.rmtree(out, ignore_errors=True)
        return b.msgs + ["No picture to build: the game's own pictures stay."]
    b.count = 0  # the mod's own files do not count against her pictures
    b.put("manifest.json", json.dumps({"name": MOD, "author": "Mistria Together", "version": "1.0.0",
                                       "minInstallerVersion": "0.18.0", "manifestVersion": 1}, indent=4) + "\n")
    head = "# Built by tools/art_build.py from the sprites folder (AP-37). Built again by every setup run; do not edit.\n"
    if b.cos:
        b.put("momi/cosmetics/mt_bilder.toml", head + "\n".join(b.cos))
    if b.assets:
        b.put("fiddle/player_assets.toml", head + "\n".join(b.assets))  # merged into the game's wardrobe table
    sets = f'[set]\nhash = "{pack_hash}"\nrx = "{b.rx_hash}"\n'  # this set as packed for the partner, the partner's set it was built with
    b.put("fiddle/mt_art.toml", head + sets + "\n".join(b.own))  # merged into the main mod's mt_art.toml (own, set)
    if b.kids:
        b.put("fiddle/mt_kids.toml", head + "\n".join(b.kids))
    if b.ports:
        b.put("fiddle/mt_portraits.toml", head + "\n".join(b.ports))
    names = sprite_names(stage)
    if len(names) != len(set(names)) or not all("mtb_" in n for n in names):
        shutil.rmtree(stage, ignore_errors=True)
        raise SystemExit("art_build: a picture name is not ours or not unique")  # cannot happen from the code above; never hand it to MOMI
    if out.exists():
        out.rename(old)
    stage.rename(out)
    shutil.rmtree(old, ignore_errors=True)
    return b.msgs


def main(argv):
    import argparse
    ap = argparse.ArgumentParser(description="Builds the pictures mod MistriaTogetherBilder from the sprites folder.")
    ap.add_argument("sprites")
    ap.add_argument("out")
    ap.add_argument("--game", required=True)
    ap.add_argument("--katalog", default=str(Path(__file__).with_name("art_katalog.json")))
    ap.add_argument("--pack", help="write the checked set here as one zip for the partner (AP-38)")
    ap.add_argument("--received", help="the partner's set (a zip): built in, her own pictures win (AP-38)")
    a = ap.parse_args(argv)
    sys.stdout.reconfigure(errors="replace")  # a Windows console cannot show every name; the build is done either way
    k = json.loads(Path(a.katalog).read_text(encoding="utf-8"))
    have_rx = bool(a.received) and Path(a.received).is_file()
    if (not Path(a.sprites).is_dir() or is_link(Path(a.sprites))) and not have_rx:
        shutil.rmtree(a.out, ignore_errors=True)
        if a.pack:
            Path(a.pack).unlink(missing_ok=True)
        print(f"No sprites folder ({a.sprites}): the game's own pictures stay.")
        return 0
    for line in build(a.sprites, a.out, a.game, k, a.pack, a.received if have_rx else None):
        print("".join(c if c.isprintable() else "?" for c in line))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
