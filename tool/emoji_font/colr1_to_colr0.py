"""Convert Noto Color Emoji COLRv1 to COLRv0 (flat layers), for Windows 10.

See README.md next to this file for why and how to update.

Windows 10's DirectWrite draws COLRv0 (layered solid-color glyphs, like
Segoe UI Emoji) but not COLRv1. Each COLRv1 paint tree is flattened:
transforms are baked into new outline glyphs, gradients become bands of
solid color clipped to the shape (--bands N, 1 = average color), SRC_IN
composites are intersected with skia-pathops, SOFT_LIGHT overlays dropped.

usage: python3 -I colr1to0.py <colrv1.ttf> <out.ttf> [--bands N]
"""
import math
import sys

import pathops
from fontTools.colorLib.builder import buildCOLR, buildCPAL
from fontTools.misc.transform import Identity, Transform
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

src, out = sys.argv[1], sys.argv[2]
bands = int(sys.argv[sys.argv.index("--bands") + 1]) if "--bands" in sys.argv else 1

font = TTFont(src)
colr = font["COLR"].table
palette = font["CPAL"].palettes[0]
gs = font.getGlyphSet()
glyf = font["glyf"]
hmtx = font["hmtx"]
order = list(font.getGlyphOrder())
base_paints = {r.BaseGlyph: r.Paint for r in colr.BaseGlyphList.BaseGlyphPaintRecord}
layers = colr.LayerList.Paint


def pal(i, alpha=1.0):
    if i == 0xFFFF:  # foreground
        return (0, 0, 0, alpha)
    c = palette[i]
    return (c.red / 255, c.green / 255, c.blue / 255, c.alpha / 255 * alpha)


def child_transform(p):
    f = p.Format
    if f in (12, 13):
        t = p.Transform
        return Transform(t.xx, t.yx, t.xy, t.yy, t.dx, t.dy)
    if f in (14, 15):
        return Transform(1, 0, 0, 1, p.dx, p.dy)
    if f in (16, 17):
        return Transform(p.scaleX, 0, 0, p.scaleY, 0, 0)
    if f in (18, 19):
        return Identity.translate(p.centerX, p.centerY).scale(p.scaleX, p.scaleY).translate(-p.centerX, -p.centerY)
    if f in (20, 21):
        return Identity.scale(p.scale)
    if f in (22, 23):
        return Identity.translate(p.centerX, p.centerY).scale(p.scale).translate(-p.centerX, -p.centerY)
    if f in (24, 25):
        return Identity.rotate(p.angle * math.pi)
    if f in (26, 27):
        return Identity.translate(p.centerX, p.centerY).rotate(p.angle * math.pi).translate(-p.centerX, -p.centerY)
    if f in (28, 29):
        return Identity.skew(-p.xSkewAngle * math.pi, p.ySkewAngle * math.pi)
    if f in (30, 31):
        return Identity.translate(p.centerX, p.centerY).skew(-p.xSkewAngle * math.pi, p.ySkewAngle * math.pi).translate(-p.centerX, -p.centerY)
    return None


def stops(p):
    cl = p.ColorLine
    return sorted((s.StopOffset, pal(s.PaletteIndex, s.Alpha)) for s in cl.ColorStop)


def lerp(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def color_at(st, t):
    t = min(max(t, st[0][0]), st[-1][0])
    for (o0, c0), (o1, c1) in zip(st, st[1:]):
        if o0 <= t <= o1:
            return c0 if o1 == o0 else lerp(c0, c1, (t - o0) / (o1 - o0))
    return st[-1][1]


def avg(st):
    if len(st) == 1:
        return st[0][1]
    tot, acc = 0, (0, 0, 0, 0)
    for (o0, c0), (o1, c1) in zip(st, st[1:]):
        w = o1 - o0
        acc = tuple(a + (x + y) / 2 * w for a, x, y in zip(acc, c0, c1))
        tot += w
    return tuple(a / tot for a in acc) if tot else st[0][1]


def path_of(gname, m):
    p = pathops.Path()
    gs[gname].draw(TransformPen(p.getPen(), m))
    return p


# A fill is a function (glyph path) -> list of (path, color).
def fill(paint, m, path):
    f = paint.Format
    if f == 2 or f == 3:
        return [(path, pal(paint.PaletteIndex, paint.Alpha))]
    if f in (4, 5, 6, 7, 8, 9):
        st = stops(paint)
        if bands <= 1 or f in (8, 9):
            return [(path, avg(st))]
        if f in (4, 5):
            p0 = m.transformPoint((paint.x0, paint.y0))
            p1 = m.transformPoint((paint.x1, paint.y1))
            dx, dy = p1[0] - p0[0], p1[1] - p0[1]
            L2 = dx * dx + dy * dy
            if L2 < 1e-6:
                return [(path, avg(st))]
            L = math.sqrt(L2)
            ux, uy = dx / L, dy / L
            # Project the shape's bounds onto the gradient axis.
            xmin, ymin, xmax, ymax = path.bounds
            proj = [((x - p0[0]) * ux + (y - p0[1]) * uy) / L for x in (xmin, xmax) for y in (ymin, ymax)]
            t0, t1 = min(proj), max(proj)
            res = []
            big = 1e5
            for i in range(bands):
                a = t0 + (t1 - t0) * i / bands
                b = t0 + (t1 - t0) * (i + 1) / bands
                col = color_at(st, (a + b) / 2)
                # Band polygon perpendicular to the axis.
                pa = (p0[0] + ux * a * L, p0[1] + uy * a * L)
                pb = (p0[0] + ux * b * L, p0[1] + uy * b * L)
                nx, ny = -uy * big, ux * big
                band = pathops.Path()
                pen = band.getPen()
                pen.moveTo((pa[0] + nx, pa[1] + ny))
                pen.lineTo((pb[0] + nx, pb[1] + ny))
                pen.lineTo((pb[0] - nx, pb[1] - ny))
                pen.lineTo((pa[0] - nx, pa[1] - ny))
                pen.closePath()
                piece = pathops.op(path, band, pathops.PathOp.INTERSECTION)
                if len(list(piece.segments)):
                    res.append((piece, col))
            return res or [(path, avg(st))]
        # Radial: concentric rings around the end circle centre.
        c1 = m.transformPoint((paint.x1, paint.y1))
        c0 = m.transformPoint((paint.x0, paint.y0))
        sx = math.hypot(m[0], m[1])
        r0, r1 = paint.r0 * sx, paint.r1 * sx
        if r1 <= r0 + 1e-3:
            return [(path, avg(st))]
        # Simpler correct ordering: shape in outermost colour, then discs inward.
        res = [(path, color_at(st, (bands - 0.5) / bands))]
        for i in range(bands - 1, 0, -1):
            rr = r0 + (r1 - r0) * (i / bands)
            cx = c0[0] + (c1[0] - c0[0]) * (i / bands)
            cy = c0[1] + (c1[1] - c0[1]) * (i / bands)
            disc = pathops.Path()
            pen = disc.getPen()
            k = 0.5522847498
            pen.moveTo((cx + rr, cy))
            pen.curveTo((cx + rr, cy + k * rr), (cx + k * rr, cy + rr), (cx, cy + rr))
            pen.curveTo((cx - k * rr, cy + rr), (cx - rr, cy + k * rr), (cx - rr, cy))
            pen.curveTo((cx - rr, cy - k * rr), (cx - k * rr, cy - rr), (cx, cy - rr))
            pen.curveTo((cx + k * rr, cy - rr), (cx + rr, cy - k * rr), (cx + rr, cy))
            pen.closePath()
            piece = pathops.op(path, disc, pathops.PathOp.INTERSECTION)
            if len(list(piece.segments)):
                res.append((piece, color_at(st, (i - 0.5) / bands)))
        return res
    t = child_transform(paint)
    if t is not None:
        return fill(paint.Paint, m.transform(t), path)
    raise ValueError(f"fill format {f}")


def flatten(paint, m):
    f = paint.Format
    if f == 1:
        out = []
        for i in range(paint.NumLayers):
            out += flatten(layers[paint.FirstLayerIndex + i], m)
        return out
    if f == 10:
        return fill(paint.Paint, m, path_of(paint.Glyph, m))
    if 2 <= f <= 9:  # unbounded fill, only meaningful inside a composite
        r = pathops.Path()
        pen = r.getPen()
        pen.moveTo((-4096, -4096)); pen.lineTo((4096, -4096)); pen.lineTo((4096, 4096)); pen.lineTo((-4096, 4096)); pen.closePath()
        return fill(paint, m, r)
    if f == 11:
        return flatten(base_paints[paint.Glyph], m)
    if f == 32:
        back = flatten(paint.BackdropPaint, m)
        mode = paint.CompositeMode.name if hasattr(paint.CompositeMode, "name") else paint.CompositeMode
        if mode == "SRC_IN":
            # The source, only where the backdrop is, times the backdrop's
            # alpha; the backdrop itself is not drawn. Noto uses an
            # unbounded solid backdrop this way to draw a group of layers at
            # partial opacity (e.g. the laptop's shadow in U+1F4BB). Drawing
            # that backdrop put a +-4096 unit dark square behind the emoji.
            src = flatten(paint.SourcePaint, m)
            clip = pathops.Path()
            for p, _ in back:
                clip = pathops.op(clip, p, pathops.PathOp.UNION)
            alphas = {c[3] for _, c in back}
            alpha = alphas.pop() if len(alphas) == 1 else 1.0
            # Group opacity: keep each layer only where no later opaque
            # layer covers it, so overlaps don't show through.
            res = []
            above = pathops.Path()
            for p, c in reversed(src):
                piece = pathops.op(p, clip, pathops.PathOp.INTERSECTION)
                if alpha < 1.0:
                    piece = pathops.op(piece, above, pathops.PathOp.DIFFERENCE)
                    if c[3] >= 0.999:
                        above = pathops.op(above, p, pathops.PathOp.UNION)
                res.append((piece, c[:3] + (c[3] * alpha,)))
            return res[::-1]
        return back  # SOFT_LIGHT etc: keep the backdrop only
    t = child_transform(paint)
    if t is not None:
        return flatten(paint.Paint, m.transform(t))
    raise ValueError(f"paint format {f}")


colors, color_idx = [], {}
cache = {}
new_glyphs = {}
v0 = {}
n = 0


def key_of(path):
    return tuple((op, tuple((round(pt[0], 1), round(pt[1], 1)) for pt in pts if pt is not None)) for op, pts in path.segments)


def glyph_for(path):
    global n
    k = key_of(path)
    if k in cache:
        return cache[k]
    pen = TTGlyphPen(None)
    path.draw(Cu2QuPen(pen, max_err=0.5, reverse_direction=False))
    name = f"c0_{n}"
    n += 1
    new_glyphs[name] = pen.glyph()
    cache[k] = name
    return name


for base, paint in base_paints.items():
    lay = []
    for path, col in flatten(paint, Identity):
        if col[3] <= 0.004 or not len(list(path.segments)):
            continue
        col = tuple(round(c * 255) for c in col)
        if col not in color_idx:
            color_idx[col] = len(colors)
            colors.append(tuple(c / 255 for c in col))
        ci = color_idx[col]
        bb = path.bounds
        # Merge into the latest earlier layer of the same colour if no layer
        # drawn after that one overlaps this one (by bounding box), since
        # then moving this layer down doesn't change the picture.
        merged = False
        for j in range(len(lay) - 1, -1, -1):
            pj, cj, bj = lay[j]
            if cj == ci:
                u = pathops.op(pj, path, pathops.PathOp.UNION)
                ub = u.bounds
                lay[j] = (u, ci, ub)
                merged = True
                break
            if not (bb[2] <= bj[0] or bj[2] <= bb[0] or bb[3] <= bj[1] or bj[3] <= bb[1]):
                break
        if not merged:
            lay.append((path, ci, bb))
    v0[base] = [(glyph_for(p), c) for p, c, _ in lay]

print("layers", sum(len(l) for l in v0.values()), "layer glyphs", len(new_glyphs), "colors", len(colors), "total glyphs", len(order) + len(new_glyphs))

# Start from the font without COLR, so only cmap/GSUB glyphs stay, then add
# the new layer glyphs.
from fontTools import subset

opts = subset.Options()
opts.layout_features = ["*"]
opts.name_IDs = ["*"]
opts.name_languages = ["*"]
opts.name_legacy = True
opts.notdef_outline = True
opts.glyph_names = True
opts.hinting = False
opts.drop_tables += ["SVG ", "COLR", "CPAL"]
f2 = TTFont(src)
s = subset.Subsetter(opts)
s.populate(unicodes=f2.getBestCmap().keys())
s.subset(f2)
order2 = list(f2.getGlyphOrder())
print("base glyphs", len(order2))
g2, h2 = f2["glyf"], f2["hmtx"]
for name, g in new_glyphs.items():
    order2.append(name)
    g2[name] = g
    g.recalcBounds(g2)
    h2[name] = (0, getattr(g, "xMin", 0))
    if "vmtx" in f2:
        f2["vmtx"][name] = (0, 0)
f2.setGlyphOrder(order2)
keep = set(order2)
v0k = {b: l for b, l in v0.items() if b in keep}
n_layers = sum(len(l) for l in v0k.values())
if n_layers > 0xFFFF:
    sys.exit(f"{n_layers} layers: COLRv0 allows at most 65535")
# A layer much bigger than the em square is a fill that escaped its clip
# and would paint a box behind the text.
upm = f2["head"].unitsPerEm
for b, ls in v0k.items():
    for name, _ in ls:
        g = new_glyphs[name]
        if hasattr(g, "xMin") and max(g.xMax - g.xMin, g.yMax - g.yMin) > 2 * upm:
            sys.exit(f"{b}: layer {name} is {g.xMax - g.xMin}x{g.yMax - g.yMin} units, larger than the emoji")
f2["COLR"] = buildCOLR(v0k, version=0)
f2["CPAL"] = buildCPAL([colors])
f2["post"].formatType = 3.0
f2.save(out)
print("saved", out, "glyphs", len(order2))
