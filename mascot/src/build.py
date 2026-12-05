#!/usr/bin/env python3
"""
Nib the Magpie — mascot generator for Chirp Journal.

Every pose and expression is built from the same shared parts (body, tuft,
wings, tail, eyes, beak, props), so the character always stays on-model.

    python3 mascot/src/build.py            # SVGs + character sheet HTML
    python3 mascot/src/build.py --png      # ...and PNG exports (needs Google Chrome)

To add a pose: write a function in POSES below and re-run.
"""
import itertools
import math
import pathlib
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parent.parent
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

# ── Palette ─────────────────────────────────────────────────────────────────
# Pulled from the app icon / splash (ink outline, olive, cream, paper) plus
# the magpie's own colours (iridescent wing sheen) and a "shiny" gold.
C = dict(
    ink="#1E2010",     # outline — matches the icon's line colour
    plume="#2C301C",   # black plumage, olive-tinted so it sits with the brand
    sheen="#4A7268",   # magpie wing/tail iridescence
    paper="#FDFCFB",   # white belly & eyes — splash background
    cream="#ECE2D2",   # beak, pages — launcher icon background
    olive="#434B24",   # notebook cover — icon disc
    cheek="#C9877C",   # rosy cheek — the icon bird's cheek, warmed up
    gold="#D9A441",    # shinies, sparkles
    rose="#D9645F",    # hearts, ribbon
    sky="#9CC9DA",     # tears, sweat drops
    mouth="#7A3B36",   # inside of beak
    line="#CDBFA6",    # ruled lines on pages
)
SW = 12  # master outline width (in the 512-unit drawing space)

_ids = itertools.count()


def uid(prefix):
    return f"{prefix}{next(_ids)}"


def f(n):
    return f"{n:.1f}".rstrip("0").rstrip(".")


# ── Base geometry (512 × 512 space, bird faces the viewer) ──────────────────
BODY_D = ("M256 100 C335 100 384 160 384 252 C384 346 330 410 256 410 "
          "C182 410 128 346 128 252 C128 160 177 100 256 100 Z")
TUFT_D = "M242 112 C232 84 248 58 284 50 C282 76 276 96 270 110 Z"
WING_D = ("M160 236 C122 250 106 312 122 362 C130 390 160 396 173 372 "
          "C188 342 188 278 160 236 Z")
SCAP_D = "M157 250 C141 262 134 290 141 314 C156 306 169 282 163 255 Z"
TAIL_D = "M202 360 L90 438 Q64 456 80 472 Q95 484 114 468 L228 392 Z"
WING_PIVOT = (160, 248)
WING_TIP = (140, 384)
EYE_L, EYE_R = (212, 206), (300, 206)


def rot(px, py, ang, cx, cy):
    a = math.radians(ang)
    dx, dy = px - cx, py - cy
    return (cx + dx * math.cos(a) - dy * math.sin(a),
            cy + dx * math.sin(a) + dy * math.cos(a))


def wing_tip(side, angle, scale=1.0):
    """Where the wing tip ends up — used to attach props to a wing."""
    px, py = WING_PIVOT
    tx = px + (WING_TIP[0] - px) * scale
    ty = py + (WING_TIP[1] - py) * scale
    x, y = rot(tx, ty, angle, px, py)
    return (512 - x, y) if side == "R" else (x, y)


# ── Parts ───────────────────────────────────────────────────────────────────
def shadow():
    return f'<ellipse cx="256" cy="436" rx="118" ry="13" fill="{C["ink"]}" opacity=".10"/>'


def tail():
    return (f'<path d="{TAIL_D}" fill="{C["plume"]}"/>'
            f'<path d="M186 388 L100 450" stroke="{C["sheen"]}" stroke-width="12" stroke-linecap="round"/>'
            f'<path d="{TAIL_D}" fill="none" stroke="{C["ink"]}" stroke-width="{SW}" stroke-linejoin="round"/>')


def tuft():
    return (f'<path d="{TUFT_D}" fill="{C["plume"]}" stroke="{C["ink"]}" stroke-width="{SW}" stroke-linejoin="round"/>'
            f'<path d="M271 70 L263 96" stroke="{C["cream"]}" stroke-width="5" stroke-linecap="round"/>'
            f'<circle cx="262" cy="100" r="3.5" fill="{C["cream"]}"/>')


def body():
    cid = uid("body")
    return (f'<clipPath id="{cid}"><path d="{BODY_D}"/></clipPath>'
            f'<path d="{BODY_D}" fill="{C["plume"]}"/>'
            f'<g clip-path="url(#{cid})"><ellipse cx="256" cy="356" rx="104" ry="88" fill="{C["paper"]}"/></g>'
            f'<path d="M176 168 Q196 128 236 118" stroke="{C["sheen"]}" stroke-width="9" stroke-linecap="round" fill="none" opacity=".9"/>'
            f'<path d="{BODY_D}" fill="none" stroke="{C["ink"]}" stroke-width="{SW}" stroke-linejoin="round"/>')


def grip(x, y, ang=0, s=1.0):
    """A wing-tip 'hand' that holds props in front of the body."""
    cid = uid("grip")
    d = f"M{f(x-26*s)} {f(y)} C{f(x-26*s)} {f(y-19*s)} {f(x+26*s)} {f(y-19*s)} {f(x+26*s)} {f(y)} C{f(x+26*s)} {f(y+19*s)} {f(x-26*s)} {f(y+19*s)} {f(x-26*s)} {f(y)} Z"
    return (f'<g transform="rotate({f(ang)} {f(x)} {f(y)})"><clipPath id="{cid}"><path d="{d}"/></clipPath>'
            f'<path d="{d}" fill="{C["plume"]}"/>'
            f'<g clip-path="url(#{cid})"><ellipse cx="{f(x+24*s)}" cy="{f(y)}" rx="{f(16*s)}" ry="{f(24*s)}" fill="{C["sheen"]}"/></g>'
            f'<path d="{d}" fill="none" stroke="{C["ink"]}" stroke-width="10" stroke-linejoin="round"/></g>')


def feet():
    out = []
    for x in (226, 286):
        y = 398
        out.append(f'<path d="M{x} {y} L{x} {y+20} M{x-14} {y+30} L{x} {y+20} L{x+14} {y+30} M{x} {y+20} L{x} {y+32}" '
                   f'stroke="{C["ink"]}" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" fill="none"/>')
    return "".join(out)


def wing(side="L", angle=0, scale=1.0):
    px, py = WING_PIVOT
    cid = uid("wing")
    mirror = 'matrix(-1 0 0 1 512 0) ' if side == "R" else ""
    tr = f'{mirror}rotate({f(angle)} {px} {py}) translate({px} {py}) scale({scale}) translate({-px} {-py})'
    return (f'<g transform="{tr}">'
            f'<clipPath id="{cid}"><path d="{WING_D}"/></clipPath>'
            f'<path d="{WING_D}" fill="{C["plume"]}"/>'
            f'<g clip-path="url(#{cid})"><ellipse cx="142" cy="388" rx="48" ry="36" fill="{C["sheen"]}"/>'
            f'<path d="{SCAP_D}" fill="{C["paper"]}"/></g>'
            f'<path d="{WING_D}" fill="none" stroke="{C["ink"]}" stroke-width="{SW}" stroke-linejoin="round"/>'
            f'</g>')


def heart_path(cx, cy, s):
    return (f"M{f(cx)} {f(cy+8*s)} C{f(cx-15*s)} {f(cy-2*s)} {f(cx-9*s)} {f(cy-15*s)} {f(cx)} {f(cy-6*s)} "
            f"C{f(cx+9*s)} {f(cy-15*s)} {f(cx+15*s)} {f(cy-2*s)} {f(cx)} {f(cy+8*s)} Z")


def star_path(cx, cy, r, inner=0.48, pts=5, rot0=-90):
    p = []
    for i in range(pts * 2):
        rr = r if i % 2 == 0 else r * inner
        a = math.radians(rot0 + i * 180 / pts)
        p.append(f"{f(cx + rr*math.cos(a))} {f(cy + rr*math.sin(a))}")
    return "M" + " L".join(p) + " Z"


def eye(center, side, kind="open", look=(0, 0), lid=None):
    """kind: open | wide | happy | sleep | heart | star | wink-open.
    lid = (outer, inner) y-offset of the eyelid edge; covers what's above it."""
    cx, cy = center
    out = []
    if kind in ("open", "wide"):
        rx, ry, pr = (27, 31, 19) if kind == "open" else (31, 37, 11)
        lx, ly = look
        px, py = cx + lx * (rx - pr - 3), cy + ly * (ry - pr - 3)
        cid = uid("eye")
        out.append(f'<clipPath id="{cid}"><ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}"/></clipPath>')
        out.append(f'<ellipse cx="{cx}" cy="{cy}" rx="{rx}" ry="{ry}" fill="{C["paper"]}"/>')
        out.append(f'<g clip-path="url(#{cid})">')
        out.append(f'<circle cx="{f(px)}" cy="{f(py)}" r="{pr}" fill="{C["ink"]}"/>')
        hs = 0.32 if kind == "open" else 0.45
        out.append(f'<circle cx="{f(px-pr*hs-1)}" cy="{f(py-pr*hs-2)}" r="{f(max(4.5, pr*0.32))}" fill="{C["paper"]}"/>')
        out.append(f'<circle cx="{f(px+pr*0.4)}" cy="{f(py+pr*0.4)}" r="2.6" fill="{C["paper"]}"/>')
        if lid:
            o, i = lid
            ox, ix = (cx - rx - 4, cx + rx + 4) if side == "L" else (cx + rx + 4, cx - rx - 4)
            out.append(f'<path d="M{ox} {cy-ry-6} L{ix} {cy-ry-6} L{ix} {cy+i} L{ox} {cy+o} Z" fill="{C["plume"]}"/>')
        out.append('</g>')
    elif kind == "happy":
        out.append(f'<path d="M{cx-21} {cy+8} Q{cx} {cy-22} {cx+21} {cy+8}" stroke="{C["paper"]}" '
                   f'stroke-width="10" stroke-linecap="round" fill="none"/>')
    elif kind == "sleep":
        out.append(f'<path d="M{cx-21} {cy-2} Q{cx} {cy+18} {cx+21} {cy-2}" stroke="{C["paper"]}" '
                   f'stroke-width="9" stroke-linecap="round" fill="none"/>')
    elif kind == "heart":
        out.append(f'<path d="{heart_path(cx, cy+2, 2.5)}" fill="{C["rose"]}" stroke="{C["paper"]}" stroke-width="4" stroke-linejoin="round"/>')
        out.append(f'<circle cx="{cx-12}" cy="{cy-10}" r="5" fill="{C["paper"]}" opacity=".9"/>')
    elif kind == "star":
        out.append(f'<path d="{star_path(cx, cy+2, 30)}" fill="{C["gold"]}" stroke="{C["paper"]}" stroke-width="4" stroke-linejoin="round"/>')
    return "".join(out)


LIDS = {
    "sad": (2, -26),
    "worried": (-6, -28),
    "determined": (-28, -4),
    "sleepy": (4, 4),
    "smug": (-6, -6),
}


def eyes(kind="open", look=(0, 0), lid=None, right=None, right_look=None):
    lidv = LIDS.get(lid) if isinstance(lid, str) else lid
    return (eye(EYE_L, "L", kind, look, lidv) +
            eye(EYE_R, "R", right or kind, right_look or look, lidv))


def cheeks(kind="soft"):
    if kind is None:
        return ""
    if kind == "blush":
        out = []
        for cx in (180, 332):
            out.append(f'<ellipse cx="{cx}" cy="252" rx="22" ry="12" fill="{C["cheek"]}"/>')
            for dx in (-9, 0, 9):
                out.append(f'<path d="M{cx+dx+3} 245 L{cx+dx-3} 259" stroke="{C["mouth"]}" stroke-width="3" stroke-linecap="round" opacity=".6"/>')
        return "".join(out)
    return (f'<ellipse cx="182" cy="250" rx="17" ry="10" fill="{C["cheek"]}"/>'
            f'<ellipse cx="330" cy="250" rx="17" ry="10" fill="{C["cheek"]}"/>')


def beak(kind="closed"):
    st = f'stroke="{C["ink"]}" stroke-width="6" stroke-linejoin="round"'
    if kind == "closed":
        return f'<path d="M236 236 Q256 226 276 236 Q268 256 256 266 Q244 256 236 236 Z" fill="{C["cream"]}" {st}/>'
    if kind == "open":
        return (f'<ellipse cx="256" cy="254" rx="15" ry="15" fill="{C["mouth"]}" {st}/>'
                f'<path d="M243 258 Q256 254 269 258 Q264 276 256 281 Q248 276 243 258 Z" fill="{C["cream"]}" {st}/>'
                f'<path d="M234 234 Q256 224 278 234 Q270 248 256 253 Q242 248 234 234 Z" fill="{C["cream"]}" {st}/>')
    if kind == "o":
        return (f'<ellipse cx="256" cy="256" rx="17" ry="19" fill="{C["mouth"]}" {st}/>'
                f'<path d="M236 232 Q256 222 276 232 Q268 244 256 248 Q244 244 236 232 Z" fill="{C["cream"]}" {st}/>'
                f'<path d="M246 268 Q256 265 266 268 Q262 280 256 283 Q250 280 246 268 Z" fill="{C["cream"]}" {st}/>')
    if kind == "small":  # tiny 'mm' — beak slightly parted
        return (f'<path d="M238 236 Q256 227 274 236 Q266 250 256 256 Q246 250 238 236 Z" fill="{C["cream"]}" {st}/>'
                f'<path d="M248 260 Q256 258 264 260 Q260 268 256 270 Q252 268 248 260 Z" fill="{C["cream"]}" {st}/>')
    return ""


# ── Props & effects ─────────────────────────────────────────────────────────
def sparkle(cx, cy, s, color=None):
    color = color or C["gold"]
    q = 0.2 * s
    return (f'<path d="M{f(cx)} {f(cy-s)} Q{f(cx+q)} {f(cy-q)} {f(cx+s)} {f(cy)} Q{f(cx+q)} {f(cy+q)} {f(cx)} {f(cy+s)} '
            f'Q{f(cx-q)} {f(cy+q)} {f(cx-s)} {f(cy)} Q{f(cx-q)} {f(cy-q)} {f(cx)} {f(cy-s)} Z" fill="{color}" '
            f'stroke="{C["ink"]}" stroke-width="4" stroke-linejoin="round"/>')


def notebook(cx, cy, rot_=0, s=1.0):
    st = f'stroke="{C["ink"]}" stroke-width="8" stroke-linejoin="round"'
    return (f'<g transform="translate({cx} {cy}) rotate({rot_}) scale({s})">'
            f'<path d="M30 40 L30 70 L40 61 L50 70 L50 40 Z" fill="{C["rose"]}" stroke="{C["ink"]}" stroke-width="6" stroke-linejoin="round"/>'
            f'<rect x="-66" y="-50" width="132" height="98" rx="12" fill="{C["cream"]}" {st}/>'
            f'<rect x="-66" y="-50" width="124" height="98" rx="12" fill="{C["olive"]}" {st}/>'
            f'<rect x="-30" y="-26" width="60" height="26" rx="5" fill="{C["cream"]}"/>'
            f'<path d="{heart_path(0, -13, 0.62)}" fill="{C["rose"]}"/>'
            f'<path d="M-50 -50 L-50 48" stroke="{C["ink"]}" stroke-width="5" opacity=".45"/>'
            f'</g>')


def open_book(cx, cy, rot_=0, s=1.0, lines=True, scribble=False):
    st = f'stroke="{C["ink"]}" stroke-width="7" stroke-linejoin="round"'
    pages = ('<path d="M0 -38 C-30 -50 -72 -48 -96 -38 L-96 38 C-72 28 -30 28 0 40 Z" fill="{p}" {st}/>'
             '<path d="M0 -38 C30 -50 72 -48 96 -38 L96 38 C72 28 30 28 0 40 Z" fill="{p}" {st}/>').format(p=C["paper"], st=st)
    ln = ""
    if lines:
        for i, y in enumerate((-20, -4, 12)):
            ln += f'<path d="M-82 {y} C-62 {y-7} -32 {y-7} -12 {y}" stroke="{C["line"]}" stroke-width="4" stroke-linecap="round" fill="none"/>'
            if scribble or i < 2:
                ln += f'<path d="M12 {y} C32 {y-7} 62 {y-7} 82 {y}" stroke="{C["line"]}" stroke-width="4" stroke-linecap="round" fill="none"/>'
    if scribble:
        ln += f'<path d="M-80 -21 C-70 -30 -64 -14 -54 -24 C-46 -32 -40 -18 -30 -25" stroke="{C["olive"]}" stroke-width="4" stroke-linecap="round" fill="none"/>'
        ln += f'<path d="{heart_path(-62, 10, 0.55)}" fill="{C["rose"]}"/>'
    return (f'<g transform="translate({cx} {cy}) rotate({rot_}) scale({s})">'
            f'<rect x="-104" y="-36" width="208" height="86" rx="12" fill="{C["olive"]}" {st}/>'
            f'{pages}{ln}'
            f'<path d="M0 -38 L0 40" stroke="{C["ink"]}" stroke-width="5"/>'
            f'</g>')


def pen(x, y, rot_=0, length=110):
    """Fountain pen whose nib tip sits at (x, y), pointing in direction rot_."""
    L = length
    st = f'stroke="{C["ink"]}" stroke-width="6" stroke-linejoin="round"'
    return (f'<g transform="translate({f(x)} {f(y)}) rotate({f(rot_)})">'
            f'<path d="M0 0 L-30 -11 Q-36 0 -30 11 Z" fill="{C["gold"]}" {st}/>'
            f'<path d="M-4 0 L-24 0" stroke="{C["ink"]}" stroke-width="3" stroke-linecap="round"/>'
            f'<rect x="{-30-L}" y="-12" width="{L}" height="24" rx="10" fill="{C["olive"]}" {st}/>'
            f'<rect x="{-30-L*0.42}" y="-12" width="9" height="24" fill="{C["gold"]}" {st}/>'
            f'</g>')


def coin(cx, cy, r=30):
    return (f'<circle cx="{f(cx)}" cy="{f(cy)}" r="{r}" fill="{C["gold"]}" stroke="{C["ink"]}" stroke-width="7"/>'
            f'<circle cx="{f(cx)}" cy="{f(cy)}" r="{r*0.62}" fill="none" stroke="#B5832B" stroke-width="5"/>'
            f'<path d="{star_path(cx, cy+1, r*0.42)}" fill="#F2CE7A"/>'
            f'<path d="M{f(cx-r*0.62)} {f(cy-r*0.25)} Q{f(cx-r*0.55)} {f(cy-r*0.62)} {f(cx-r*0.2)} {f(cy-r*0.7)}" '
            f'stroke="{C["paper"]}" stroke-width="5" stroke-linecap="round" fill="none"/>')


def big_heart(cx, cy, s=4.6):
    return (f'<path d="{heart_path(cx, cy, s)}" fill="{C["rose"]}" stroke="{C["ink"]}" stroke-width="8" stroke-linejoin="round"/>'
            f'<path d="M{f(cx-9*s)} {f(cy-5*s)} Q{f(cx-8*s)} {f(cy-10*s)} {f(cx-3*s)} {f(cy-9.5*s)}" '
            f'stroke="{C["paper"]}" stroke-width="6" stroke-linecap="round" fill="none" opacity=".85"/>')


def zzz(x, y, s=1.0, color=None):
    color = color or C["olive"]
    out = []
    for i, k in enumerate((1.0, 0.75, 0.55)):
        sz = 34 * s * k
        ox, oy = x + i * 34 * s, y - i * 44 * s
        out.append(f'<path d="M{f(ox)} {f(oy)} L{f(ox+sz)} {f(oy)} L{f(ox)} {f(oy+sz)} L{f(ox+sz)} {f(oy+sz)}" '
                   f'stroke="{color}" stroke-width="{f(8*k*s+1)}" stroke-linecap="round" stroke-linejoin="round" fill="none"/>')
    return "".join(out)


def drop(cx, cy, s=1.0):
    return (f'<path d="M{f(cx)} {f(cy-16*s)} C{f(cx+4*s)} {f(cy-6*s)} {f(cx+11*s)} {f(cy)} {f(cx+11*s)} {f(cy+7*s)} '
            f'C{f(cx+11*s)} {f(cy+14*s)} {f(cx+5*s)} {f(cy+18*s)} {f(cx)} {f(cy+18*s)} C{f(cx-5*s)} {f(cy+18*s)} '
            f'{f(cx-11*s)} {f(cy+14*s)} {f(cx-11*s)} {f(cy+7*s)} C{f(cx-11*s)} {f(cy)} {f(cx-4*s)} {f(cy-6*s)} {f(cx)} {f(cy-16*s)} Z" '
            f'fill="{C["sky"]}" stroke="{C["ink"]}" stroke-width="4" stroke-linejoin="round"/>')


def question(cx, cy, s=1.0, color=None):
    color = color or C["olive"]
    return (f'<path d="M{f(cx-14*s)} {f(cy-14*s)} C{f(cx-14*s)} {f(cy-34*s)} {f(cx+16*s)} {f(cy-34*s)} {f(cx+16*s)} {f(cy-14*s)} '
            f'C{f(cx+16*s)} {f(cy-2*s)} {f(cx)} {f(cy-2*s)} {f(cx)} {f(cy+10*s)}" stroke="{color}" stroke-width="{f(9*s)}" '
            f'stroke-linecap="round" fill="none"/><circle cx="{f(cx)}" cy="{f(cy+26*s)}" r="{f(6*s)}" fill="{color}"/>')


def bang(cx, cy, s=1.0, color=None):
    color = color or C["rose"]
    return (f'<path d="M{f(cx)} {f(cy-22*s)} L{f(cx)} {f(cy+6*s)}" stroke="{color}" stroke-width="{f(10*s)}" stroke-linecap="round"/>'
            f'<circle cx="{f(cx)}" cy="{f(cy+22*s)}" r="{f(6*s)}" fill="{color}"/>')


def confetti():
    bits = [(110, 92, 0, "gold"), (166, 50, 30, "rose"), (360, 48, -20, "sheen"), (412, 86, 15, "gold"),
            (34, 300, 50, "sheen"), (480, 296, -40, "rose"), (214, 26, 70, "olive"), (306, 20, -10, "cheek")]
    out = []
    for x, y, r, c in bits:
        out.append(f'<rect x="{x-9}" y="{y-5}" width="18" height="10" rx="3" fill="{C[c]}" transform="rotate({r} {x} {y})"/>')
    for x, y, c in [(30, 210, "rose"), (484, 214, "gold"), (470, 40, "sheen"), (44, 50, "gold")]:
        out.append(f'<circle cx="{x}" cy="{y}" r="7" fill="{C[c]}"/>')
    return "".join(out)


def thought_dots():
    return "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{C["paper"]}" stroke="{C["ink"]}" stroke-width="5"/>'
                   for x, y, r in [(372, 118, 9), (398, 84, 13), (432, 42, 18)])


def motion_lines():
    return "".join(f'<path d="M{x} {y} L{x-l} {y}" stroke="{C["olive"]}" stroke-width="8" stroke-linecap="round" opacity=".55"/>'
                   for x, y, l in [(92, 210, 50), (74, 260, 60), (96, 310, 40)])


# ── The bird ────────────────────────────────────────────────────────────────
def bird(eye_kind="open", look=(0, 0), lid=None, right_eye=None, right_look=None,
         beak_kind="closed", cheek="soft", wl=(0, 1.0), wr=(0, 1.0),
         behind="", held="", front="", fx="", tilt=0, has_feet=True, has_shadow=True, has_tail=True, shift=(0, 0), over=""):
    parts = [f'<g transform="translate({shift[0]} {shift[1]})">']
    if has_shadow:
        parts.append(shadow())
    parts.append(f'<g transform="rotate({tilt} 256 420)">')
    if has_tail:
        parts.append(tail())
    parts.append(behind)
    if has_feet:
        parts.append(feet())
    parts.append(tuft())
    parts.append(body())
    parts.append(cheeks(cheek))
    parts.append(eyes(eye_kind, look, lid, right_eye, right_look))
    parts.append(beak(beak_kind))
    parts.append(held)
    parts.append(wing("L", *wl))
    parts.append(wing("R", *wr))
    parts.append(over)
    parts.append(front)
    parts.append('</g>')
    parts.append(fx)
    parts.append('</g>')
    return "".join(parts)


# ── Poses ───────────────────────────────────────────────────────────────────
def pose_hello():
    return bird(look=(0.1, 0), beak_kind="open", wr=(138, 1.0),
                fx=sparkle(430, 92, 14) + sparkle(456, 140, 9))


def pose_writing():
    return bird(look=(0.15, 0.8), beak_kind="closed", wl=(-28, 1.0), wr=(-14, 1.0),
                over=open_book(256, 364, 0, 1.0, scribble=True) + grip(162, 372, 70)
                + pen(296, 356, 118, 104) + grip(338, 300, 118))


def pose_proud():
    return bird(eye_kind="happy", beak_kind="open", cheek="blush", wl=(-28, 1.0), wr=(-28, 1.0),
                over=notebook(256, 334, -6, 1.0) + grip(192, 344, 75) + grip(318, 330, -75),
                fx=sparkle(410, 120, 15) + sparkle(100, 150, 10))


def pose_shiny():
    tx, ty = wing_tip("R", 150)
    return bird(eye_kind="star", beak_kind="open", wr=(150, 1.0), wl=(-10, 1.0),
                front=coin(tx + 6, ty - 24, 32),
                fx=sparkle(tx + 58, ty - 64, 15) + sparkle(tx - 46, ty - 70, 10) + sparkle(tx + 52, ty + 18, 8))


def pose_celebrate():
    return bird(eye_kind="happy", beak_kind="open", cheek="blush", wl=(132, 1.0), wr=(132, 1.0),
                fx=confetti())


def pose_thinking():
    return bird(look=(0.55, -0.8), beak_kind="closed", wl=(0, 1.0), wr=(-78, 0.78), tilt=-4,
                fx=thought_dots())


def pose_pointing():
    return bird(look=(0.85, 0), beak_kind="open", wr=(84, 1.0), wl=(-8, 1.0))


def pose_flying():
    return bird(look=(0.7, -0.1), beak_kind="open", wl=(122, 1.04), wr=(100, 1.04),
                tilt=5, shift=(-6, 6), has_feet=False, has_shadow=False, fx=motion_lines())


def pose_love():
    return bird(eye_kind="happy", beak_kind="closed", cheek="blush", wl=(-28, 1.0), wr=(-28, 1.0),
                over=big_heart(256, 352, 4.6) + grip(194, 344, 70) + grip(318, 344, -70),
                fx=f'<path d="{heart_path(410, 120, 1.4)}" fill="{C["rose"]}"/>'
                   f'<path d="{heart_path(98, 170, 1.0)}" fill="{C["rose"]}"/>')


def pose_sleeping():
    return bird(eye_kind="sleep", beak_kind="closed", wl=(-26, 1.0), wr=(-26, 1.0), tilt=-6,
                over=notebook(256, 368, 0, 0.92) + grip(198, 376, 75) + grip(314, 376, -75),
                fx=zzz(352, 120, 1.0))


def pose_oops():
    return bird(look=(0, -0.2), lid="worried", beak_kind="o", wl=(62, 1.0), wr=(62, 1.0),
                fx=drop(372, 128, 1.4))


def pose_peek():
    cid = uid("peek")
    b = bird(look=(0, -0.3), beak_kind="closed", has_feet=False, has_shadow=False, has_tail=False)
    return (f'<clipPath id="{cid}"><rect x="0" y="0" width="512" height="392"/></clipPath>'
            f'<g clip-path="url(#{cid})"><g transform="translate(0 128)">{b}</g></g>'
            f'<rect x="28" y="388" width="456" height="44" rx="14" fill="{C["cream"]}" stroke="{C["ink"]}" stroke-width="{SW}"/>'
            f'{grip(140, 386, 0)}{grip(372, 386, 180)}{sparkle(84, 300, 12)}{sparkle(440, 320, 8)}')

POSES = [
    ("hello", "Hello!", "Onboarding, welcome screens, intro of every video", pose_hello),
    ("writing", "Writing", "Editor tips, “write today” reminders, how-to posts", pose_writing),
    ("proud", "Entry saved", "Save confirmations, “you did it” moments", pose_proud),
    ("shiny", "Found a shiny", "Memories / “on this day”, highlights, new features", pose_shiny),
    ("celebrate", "Celebrate", "Streak milestones, launches, big announcements", pose_celebrate),
    ("thinking", "Thinking", "Writing prompts, loading, “did you know?” posts", pose_thinking),
    ("pointing", "Look here", "Feature callouts, thumbnails pointing at a headline", pose_pointing),
    ("flying", "Off we go", "Backups & sync, updates, transitions", pose_flying),
    ("love", "With love", "Thank-you posts, reviews, community shout-outs", pose_love),
    ("sleeping", "Sleeping", "Night-mode, quiet hours, “see you tomorrow”", pose_sleeping),
    ("oops", "Oops", "Errors, failed sync, offline states", pose_oops),
    ("peek", "Peekaboo", "Empty states, bottom-of-list, sticker corner", pose_peek),
]


# ── Expressions (head & shoulders crop) ─────────────────────────────────────
def head(**kw):
    kw.setdefault("has_feet", False)
    kw.setdefault("has_shadow", False)
    kw.setdefault("has_tail", False)
    return bird(**kw)


EXPRESSIONS = [
    ("happy", "Happy", "Default", lambda: head(look=(0, 0.05))),
    ("joyful", "Joyful", "Big wins", lambda: head(eye_kind="happy", beak_kind="open", cheek="blush")),
    ("curious", "Curious", "Prompts, questions", lambda: head(look=(0.5, -0.4), right_eye="wide", right_look=(0.4, -0.2),
                                                               beak_kind="small", tilt=-9, fx=question(392, 100, 1.2))),
    ("surprised", "Surprised", "New feature, “wait, what?”", lambda: head(eye_kind="wide", beak_kind="o",
                                                                          fx=bang(398, 100, 1.1) + bang(114, 112, 0.8))),
    ("starstruck", "Starstruck", "Shinies, highlights", lambda: head(eye_kind="star", beak_kind="open",
                                                                     fx=sparkle(396, 96, 16) + sparkle(116, 120, 11))),
    ("love", "In love", "Favourites, thank-yous", lambda: head(eye_kind="heart", cheek="blush", beak_kind="small",
                                                               fx=f'<path d="{heart_path(392, 98, 1.5)}" fill="{C["rose"]}"/>')),
    ("wink", "Wink", "Tips & secrets", lambda: head(eye_kind="happy", right_eye="open", right_look=(0, 0), beak_kind="open")),
    ("proud", "Proud", "Saved, completed", lambda: head(eye_kind="happy", beak_kind="closed", tilt=6, cheek="blush", fx=sparkle(392, 104, 14))),
    ("shy", "Shy", "Private entries, lock screen", lambda: head(look=(-0.5, 0.6), cheek="blush", beak_kind="closed", tilt=-7)),
    ("sleepy", "Sleepy", "Late nights, reminders", lambda: head(lid="sleepy", look=(0, 0.4), beak_kind="closed",
                                                                fx=zzz(338, 112, 0.7))),
    ("sad", "Sad", "Errors, lost streak", lambda: head(lid="sad", look=(0, 0.5), beak_kind="closed", cheek=None,
                                                       fx=drop(196, 254, 0.9))),
    ("determined", "Determined", "Streaks, “let’s go”", lambda: head(lid="determined", look=(0, 0.1), beak_kind="closed")),
]


# ── SVG document helpers ────────────────────────────────────────────────────
def sticker_filter(fid, radius=11):
    return (f'<filter id="{fid}" x="-25%" y="-25%" width="150%" height="150%">'
            f'<feMorphology in="SourceAlpha" operator="dilate" radius="{radius}" result="d"/>'
            f'<feFlood flood-color="{C["paper"]}"/><feComposite in2="d" operator="in" result="o"/>'
            f'<feMerge><feMergeNode in="o"/><feMergeNode in="SourceGraphic"/></feMerge></filter>')


def svg_doc(inner, vb="0 0 512 512", size=None, sticker=False, title=None):
    w = f' width="{size}" height="{size}"' if size else ""
    t = f"<title>{title}</title>" if title else ""
    if sticker:
        fid = uid("stk")
        inner = f'<defs>{sticker_filter(fid)}</defs><g filter="url(#{fid})">{inner}</g>'
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{vb}"{w}>{t}{inner}</svg>'


POSE_VB = "-8 -8 528 528"
HEAD_VB = "86 28 340 340"


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def build_svgs():
    files = []
    for slug, title, _, fn in POSES:
        for variant, sticker in (("", False), ("-sticker", True)):
            p = ROOT / "svg" / "poses" / f"nib-{slug}{variant}.svg"
            write(p, svg_doc(fn() if not sticker else _no_shadow(fn), POSE_VB, 1024, sticker, f"Nib — {title}"))
            files.append(p)
    for slug, title, _, fn in EXPRESSIONS:
        for variant, sticker in (("", False), ("-sticker", True)):
            p = ROOT / "svg" / "expressions" / f"nib-face-{slug}{variant}.svg"
            write(p, svg_doc(fn(), HEAD_VB, 1024, sticker, f"Nib — {title}"))
            files.append(p)
    return files


def _no_shadow(fn):
    """Sticker cut-outs look wrong with a floating ground shadow — strip it."""
    s = fn()
    return s.replace(shadow(), "", 1)


# ── PNG export via headless Chrome ──────────────────────────────────────────
def render(svg_path, png_path, w, h):
    png_path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                    "--default-background-color=00000000", f"--window-size={w},{h}",
                    "--virtual-time-budget=5000", "--force-color-profile=srgb",
                    f"--screenshot={png_path}", svg_path.as_uri()],
                   check=True, capture_output=True)


def build_pngs(svgs):
    jobs = []
    for s in svgs:
        rel = s.relative_to(ROOT / "svg")
        jobs.append((s, ROOT / "png" / rel.with_suffix(".png"), 1024, 1024))
    jobs.append((ROOT / "examples" / "youtube-thumbnail.html", ROOT / "examples" / "youtube-thumbnail.png", 1280, 720))
    jobs.append((ROOT / "examples" / "instagram-post.html", ROOT / "examples" / "instagram-post.png", 1080, 1080))
    light = ROOT / "_sheet-light.html"  # beside the real sheet so relative GIF paths resolve
    light.write_text((ROOT / "character-sheet.html").read_text().replace('<html lang="en">', '<html lang="en" data-theme="light">', 1))
    jobs.append((light, ROOT / "character-sheet.png", 1440, 14000))
    with ThreadPoolExecutor(6) as ex:
        list(ex.map(lambda j: render(*j), jobs))
    for p in [*(ROOT / "examples").glob("*.html"), light]:
        p.unlink()  # only needed as render sources
    _trim_bottom(ROOT / "character-sheet.png")


def _trim_bottom(png):
    """The sheet is rendered into a tall window; crop the empty space below the footer."""
    try:
        from PIL import Image
    except ImportError:
        return
    im = Image.open(png).convert("RGB")
    w, h = im.size
    bg = im.getpixel((w - 1, h - 1))
    y = h - 1
    while y > 0 and all(im.getpixel((x, y)) == bg for x in range(0, w, 16)):
        y -= 1
    im.crop((0, 0, w, min(h, y + 2))).save(png, optimize=True)


if __name__ == "__main__":
    svgs = build_svgs()
    print(f"wrote {len(svgs)} SVGs")
    if "--sheet" in sys.argv or "--png" in sys.argv:
        import sheet  # noqa: E402  (mascot/src/sheet.py)
        sheet.build(sys.modules[__name__])
        print("wrote character-sheet.html")
    if "--png" in sys.argv:
        build_pngs(svgs)
        print("wrote PNGs")
