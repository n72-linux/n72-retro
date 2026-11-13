#!/usr/bin/env python3
"""Material You gamepad overlays for RetroArch on the N72 (landscape 480x320).

Writes, for every n72-ui accent in dark and light:
    OUT/n72-<accent>-<dark|light>/retropad.cfg  + its PNGs
in RetroArch's overlay format: one picture per control (so RetroArch
highlights the control pressed), invisible hit boxes for the d-pad's eight
directions. The colours are n72-ui's (ui_m3.c m3_build_palette: HSL tones of
the accent hue), the label font is n72-ui's (Montserrat).

    mkoverlay.py OUT FONT.ttf            (needs Pillow)
"""
import colorsys
import os
import sys

from PIL import Image, ImageDraw, ImageFont

W, H = 480, 320          # the landscape screen the overlay covers
SS = 4                   # supersampling for anti-aliased edges

# n72-ui's accents (ui_m3.c accents[]): name, hue, saturation
ACCENTS = [("violet", 265, 48), ("blue", 215, 60), ("teal", 178, 55),
           ("green", 135, 40), ("amber", 38, 70), ("rose", 340, 55)]


def tone(h, s, l):
    """n72-ui's tone(): HSL with lightness l (0-100), as 0xRRGGBB tuple."""
    r, g, b = colorsys.hls_to_rgb(h / 360.0, l / 100.0, s / 100.0)
    return (int(r * 255 + 0.5), int(g * 255 + 0.5), int(b * 255 + 0.5))


def palette(h, s, dark):
    """The roles the overlay uses, as m3_build_palette makes them."""
    sn, snv = 8, 14
    if dark:
        return dict(primary_c=tone(h, s, 30), on_primary_c=tone(h, s, 90),
                    secondary_c=tone(h, s // 3, 30),
                    on_secondary_c=tone(h, s // 3, 90),
                    surface_hi=tone(h, sn, 22), on_surface=tone(h, sn, 90),
                    outline_v=tone(h, snv, 30))
    return dict(primary_c=tone(h, s, 90), on_primary_c=tone(h, s, 10),
                secondary_c=tone(h, s // 3, 90),
                on_secondary_c=tone(h, s // 3, 10),
                surface_hi=tone(h, sn, 90), on_surface=tone(h, sn, 10),
                outline_v=tone(h, snv, 80))


class Pic:
    """One control's picture, drawn SS times larger and scaled down."""

    def __init__(self, w, h):
        self.w, self.h = w, h
        self.img = Image.new("RGBA", (w * SS, h * SS), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.img)

    def rrect(self, x0, y0, x1, y1, r, fill, outline=None, width=1.0):
        self.d.rounded_rectangle([x0 * SS, y0 * SS, x1 * SS - 1, y1 * SS - 1],
                                 radius=r * SS, fill=fill, outline=outline,
                                 width=int(width * SS))

    def circle(self, cx, cy, r, fill, outline=None, width=1.0):
        self.d.ellipse([(cx - r) * SS, (cy - r) * SS, (cx + r) * SS - 1,
                        (cy + r) * SS - 1], fill=fill, outline=outline,
                       width=int(width * SS))

    def poly(self, pts, fill):
        self.d.polygon([(x * SS, y * SS) for x, y in pts], fill=fill)

    def text(self, cx, cy, s, font, fill):
        self.d.text((cx * SS, cy * SS), s, font=font, fill=fill, anchor="mm")

    def save(self, path):
        self.img.resize((self.w, self.h), Image.LANCZOS).save(path, optimize=True)


def rgba(c, a):
    return (c[0], c[1], c[2], a)


def build(out, font_path, accent, dark):
    name, h, s = accent
    p = palette(h, s, dark)
    d = os.path.join(out, "n72-%s-%s" % (name, "dark" if dark else "light"))
    os.makedirs(d, exist_ok=True)
    big = ImageFont.truetype(font_path, 22 * SS)
    small = ImageFont.truetype(font_path, 12 * SS)
    # The pictures are fairly opaque: input_overlay_opacity sets the whole
    # overlay's (default 0.6 in our config), and a pressed control is drawn
    # at alpha_mod times that.
    edge = rgba(p["outline_v"], 200)
    descs = []

    def place(pic_name, cx, cy, w, h_):
        """A picture's desc: centre and half sizes, normalized."""
        return (cx / W, cy / H, w / 2.0 / W, h_ / 2.0 / H, pic_name)

    # d-pad: one picture (a rounded cross) and nine hit boxes
    dp = 132
    pic = Pic(dp, dp)
    arm = 44
    o = (dp - arm) / 2
    pic.rrect(o, 2, o + arm, dp - 2, 12, rgba(p["surface_hi"], 235), edge, 1.5)
    pic.rrect(2, o, dp - 2, o + arm, 12, rgba(p["surface_hi"], 235), edge, 1.5)
    pic.rrect(o + 1.5, o + 1.5, o + arm - 1.5, o + arm - 1.5, 4,
              rgba(p["surface_hi"], 235))   # the centre, without the seam
    c = dp / 2
    for (ax, ay, bx, by, tx, ty) in ((-7, -40, 7, -40, 0, -50),
                                     (-7, 40, 7, 40, 0, 50),
                                     (-40, -7, -40, 7, -50, 0),
                                     (40, -7, 40, 7, 50, 0)):
        pic.poly([(c + ax, c + ay), (c + bx, c + by), (c + tx, c + ty)],
                 rgba(p["on_surface"], 200))
    pic.save(os.path.join(d, "dpad.png"))
    dcx, dcy = 80, 222
    descs.append(("nul", place("dpad.png", dcx, dcy, dp, dp), "rect", None))
    cell = 44
    for bt, gx, gy in (("up", 0, -1), ("down", 0, 1), ("left", -1, 0),
                       ("right", 1, 0), ("up|left", -1, -1),
                       ("up|right", 1, -1), ("down|left", -1, 1),
                       ("down|right", 1, 1)):
        descs.append((bt, (((dcx + gx * cell) / W), ((dcy + gy * cell) / H),
                           cell / 2.0 / W + 0.004, cell / 2.0 / H + 0.006,
                           None), "rect", None))

    # face buttons: a diamond, as the SNES pad (A right, B bottom, X top,
    # Y left); A in the primary container, the others secondary
    fcx, fcy, off, r = 400, 222, 46, 25
    for bt, dx, dy, role in (("a", 1, 0, "primary"), ("b", 0, 1, "secondary"),
                             ("x", 0, -1, "secondary"), ("y", -1, 0, "secondary")):
        sz = 2 * r + 4
        pic = Pic(sz, sz)
        pic.circle(sz / 2, sz / 2, r, rgba(p[role + "_c"], 235), edge, 1.5)
        pic.text(sz / 2, sz / 2 + 1, bt.upper(), big,
                 rgba(p["on_" + role + "_c"], 255))
        fn = "%s.png" % bt
        pic.save(os.path.join(d, fn))
        descs.append((bt, place(fn, fcx + dx * off, fcy + dy * off, sz, sz),
                      "radial", None))

    # shoulders: pills in the top corners
    for bt, cx in (("l", 56), ("r", W - 56)):
        pic = Pic(96, 38)
        pic.rrect(2, 2, 94, 36, 17, rgba(p["surface_hi"], 235), edge, 1.5)
        pic.text(48, 20, bt.upper(), big, rgba(p["on_surface"], 255))
        fn = "%s.png" % bt
        pic.save(os.path.join(d, fn))
        descs.append((bt, place(fn, cx, 44, 96, 38), "rect", None))

    # select / start: small pills at the bottom centre
    for bt, cx, label in (("select", 200, "SELECT"), ("start", 280, "START")):
        pic = Pic(66, 26)
        pic.rrect(2, 2, 64, 24, 11, rgba(p["surface_hi"], 235), edge, 1.5)
        pic.text(33, 14, label, small, rgba(p["on_surface"], 255))
        fn = "%s.png" % bt
        pic.save(os.path.join(d, fn))
        descs.append((bt, place(fn, cx, 298, 66, 26), "rect", None))

    lines = [
        "# Material You gamepad (n72-retro tools/mkoverlay.py): %s, %s"
        % (name, "dark" if dark else "light"),
        "overlays = 1",
        "overlay0_full_screen = true",
        "overlay0_normalized = true",
        "overlay0_aspect_ratio = 1.5",
        "overlay0_range_mod = 1.5",
        "overlay0_alpha_mod = 1.7",
        "overlay0_descs = %d" % len(descs),
    ]
    for i, (bt, (x, y, rx, ry, pic_name), shape, _) in enumerate(descs):
        lines.append('overlay0_desc%d = "%s,%.4f,%.4f,%s,%.4f,%.4f"'
                     % (i, bt, x, y, shape, rx, ry))
        if pic_name:
            lines.append('overlay0_desc%d_overlay = "%s"' % (i, pic_name))
    with open(os.path.join(d, "retropad.cfg"), "w") as f:
        f.write("\n".join(lines) + "\n")

    # preview.png (not used by RetroArch): the overlay at opacity 0.6 over a
    # mid-grey picture, to look at the layout
    prev = Image.new("RGBA", (W, H), (96, 104, 112, 255))
    for bt, (x, y, rx, ry, pic_name), shape, _ in descs:
        if not pic_name:
            continue
        im = Image.open(os.path.join(d, pic_name)).convert("RGBA")
        a = im.getchannel("A").point(lambda v: int(v * 0.6))
        im.putalpha(a)
        prev.alpha_composite(im, (int(round(x * W - im.width / 2)),
                                  int(round(y * H - im.height / 2))))
    prev.convert("RGB").save(os.path.join(d, "preview.png"))
    return d


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    out, font = sys.argv[1], sys.argv[2]
    for a in ACCENTS:
        for dark in (True, False):
            print(build(out, font, a, dark))


if __name__ == "__main__":
    main()
