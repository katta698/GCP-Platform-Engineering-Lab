#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Draw numbered callouts and arrows onto a captured screenshot.

    python scripts/screenshots/annotate.py <figure.png> <figure.marks.json>
    python scripts/screenshots/annotate.py --self-test

Ported from the AWS lab unchanged in its placement logic, which is
cloud-neutral: it reads PNG pixels and knows nothing about a provider. See
docs/CONSOLE_FIRST_FIGURES.md for the practice this serves.

A console screenshot shows a reader the end state. It does not show them where
to click to get there. The marks file names the steps in order, so the figure
reads as "1, then 2, then 3" without a paragraph of prose underneath.

The marks file is committed next to the figure, the same discipline the .sh
files introduced: a figure whose annotation source is gone cannot be corrected
or re-rendered when the console moves a button.

Marks file. Either form works -- `legend` is the house format, matched to
marks by position; `say` on a mark overrides it:

    {
      "legend": ["pick the backend service", "then set the policy"],
      "marks": [
        {"n": 1, "at": [360, 405]},
        {"n": 2, "at": [1300, 935], "arrow": "right"}
      ]
    }

`at` is the point being pointed AT, in image pixels, origin top-left. The
badge is placed clear of it and an arrow is drawn back to it. `arrow` names
the side the badge sits on relative to the target: left, right, above, below.
Defaults to left. `say` is optional; it is drawn beside the badge.
"""
from __future__ import annotations

import argparse
import io
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

# AWS console orange reads as "look here" against the console's greys and
# blues without colliding with its own error red.
ACCENT = (255, 153, 0)
INK = (35, 47, 62)
WHITE = (255, 255, 255)

R = 22          # badge radius
GAP = 54        # distance from badge centre to the point it marks
STROKE = 5


def _font(size):
    for name in ("seguibl.ttf", "segoeuib.ttf", "arialbd.ttf", "DejaVuSans-Bold.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def _badge_centre(at, side, gap=GAP):
    x, y = at
    return {"left": (x - gap, y), "right": (x + gap, y),
            "above": (x, y - gap), "below": (x, y + gap)}[side]


def _dark_background(img):
    """True for a figure that is light text on a dark field.

    A terminal capture inverts the assumption below: every pixel in it is
    darker than the console's paper, so the whole frame reads as occupied,
    nothing scores clean, and every badge lands on the text it points at.
    """
    px = sorted(img.convert("L").resize((80, 80)).getdata())
    return px[len(px) // 2] < 128


def _ink(img, box, dark=False):
    """How much of `box` already has something drawn in it, 0.0 to 1.0.

    The console is light grey and near-white; anything a reader needs to read
    is darker. Counting dark pixels is a good enough proxy for "this area is
    occupied" without knowing anything about the page. On a dark figure the
    test is the other way round -- the content is the light pixels.
    """
    x0, y0, x1, y1 = (int(v) for v in box)
    x0, y0 = max(x0, 0), max(y0, 0)
    x1, y1 = min(x1, img.size[0]), min(y1, img.size[1])
    if x1 <= x0 or y1 <= y0:
        return 1.0                      # off-image counts as unusable
    crop = img.crop((x0, y0, x1, y1)).convert("L")
    px = list(crop.getdata())
    hit = (lambda v: v > 110) if dark else (lambda v: v < 205)
    return sum(1 for v in px if hit(v)) / float(len(px))


def _path_ink(img, frm, to, dark=False):
    """How much content the arrow would be drawn across.

    Scoring only the badge let a mark roam far away and then draw a long
    arrow back through three cards of text to reach its target. The line is
    part of the annotation and has to be judged like the rest of it. The
    stretch nearest the target is skipped: an arrow is allowed to touch the
    thing it points at.
    """
    worst = 0.0
    steps = 24
    for i in range(steps):
        t = i / float(steps)
        x = frm[0] + (to[0] - frm[0]) * t
        y = frm[1] + (to[1] - frm[1]) * t
        if ((x - to[0]) ** 2 + (y - to[1]) ** 2) ** 0.5 < 34:
            continue
        worst = max(worst, _ink(img, (x - 5, y - 5, x + 5, y + 5), dark))
    return worst


def _place(img, at, wanted, caption_size, dark=False):
    """Pick a side and distance whose badge and caption land on empty pixels.

    Hand-placed coordinates were covering the text they pointed at, once per
    figure, and every fix moved the problem somewhere else. The placement is
    chosen by looking at the image instead.
    """
    # A named side is an instruction, not a preference. Some targets -- a
    # radio at the left edge of a dense card, a button beside Cancel -- have
    # no placement that scores clean, and quietly trying the other three
    # sides produced an arrow across the label it was pointing at.
    order = ["right", "left", "below", "above"]
    if wanted in order:
        # Try every distance on the named side before considering another
        # side, so a deliberate choice wins whenever it can be honoured --
        # but never at the cost of drawing over the thing being pointed at.
        sides = [wanted] + [x for x in order if x != wanted]
    else:
        sides = order
    best, best_score = None, None
    for side in sides:
        # The search reaches a long way out on purpose. A control at the edge
        # of a dense card has nothing clear beside it, and the least-bad spot
        # nearby is on top of the words it points at; a longer arrow into real
        # whitespace reads better than a badge over text.
        for gap in (GAP, GAP + 26, GAP + 54, GAP + 86, GAP + 140,
                    GAP + 200, GAP + 280, GAP + 380):
            cx, cy = _badge_centre(at, side, gap)
            # A badge half off the page is never an improvement.
            if not (R + 6 <= cx <= img.size[0] - R - 6
                    and R + 6 <= cy <= img.size[1] - R - 6):
                continue
            boxes = [(cx - R - 4, cy - R - 4, cx + R + 4, cy + R + 4)]
            if caption_size:
                boxes.append(_caption_box((cx, cy), side, caption_size,
                                          img.size))
            score = max([_ink(img, b, dark) for b in boxes]
                        + [_path_ink(img, (cx, cy), at, dark)])
            # Strict on purpose. A caption box is wide, so a whole word of
            # someone else's text sitting inside it is only a few percent of
            # its area; at a 2% threshold that read as "clear" and the caption
            # was drawn straight over the word.
            if score < 0.002:
                return (cx, cy), side
            if best_score is None or score < best_score:
                best, best_score = ((cx, cy), side), score
    return best


def annotate(img, marks, captions=True):
    """Return a new image with every mark drawn on it.

    `captions=False` draws the numbered badges and their arrows and leaves the
    text to the post. Two reasons, both learned on the first console-first
    figure:

      * A console sidebar is dense enough that no caption placement scores
        clean, and `_place` then returns its least-bad option - which drew a
        caption across the menu item below the one it pointed at.
      * A 19px caption baked into a 2800px screenshot is unreadable on a phone,
        which is where these get reviewed.

    The legend is still committed in the marks file, so the text and the figure
    cannot drift; it is rendered next to the figure rather than inside it.
    """
    out = img.convert("RGB").copy()
    d = ImageDraw.Draw(out)
    dark = _dark_background(img)
    num_font = _font(26)
    say_font = _font(19)

    for m in marks:
        at = tuple(m["at"])
        say = m.get("say") if captions else None
        tb = d.textbbox((0, 0), say, font=say_font) if say else None
        cap_wh = (tb[2] - tb[0], tb[3] - tb[1]) if tb else None
        (cx, cy), side = _place(img.convert("RGB"), at, m.get("arrow"),
                                cap_wh, dark)

        # The arrow stops short of both the badge and the target so neither is
        # covered by the line that connects them.
        d.line([_shrink((cx, cy), at, R + 2), _shrink(at, (cx, cy), 10)],
               fill=ACCENT, width=STROKE)
        _arrowhead(d, (cx, cy), at)

        d.ellipse([cx - R, cy - R, cx + R, cy + R], fill=ACCENT, outline=WHITE,
                  width=3)
        n = str(m["n"])
        tb = d.textbbox((0, 0), n, font=num_font)
        d.text((cx - (tb[2] - tb[0]) / 2, cy - (tb[3] - tb[1]) / 2 - tb[1]),
               n, font=num_font, fill=WHITE)

        if say:
            _caption(d, say, (cx, cy), side, say_font, out.size)
    return out


def _shrink(frm, to, by):
    """Move `frm` toward `to` by `by` pixels."""
    dx, dy = to[0] - frm[0], to[1] - frm[1]
    dist = max((dx * dx + dy * dy) ** 0.5, 1)
    return (frm[0] + dx * by / dist, frm[1] + dy * by / dist)


def _arrowhead(d, frm, to):
    tip = _shrink(to, frm, 9)
    dx, dy = tip[0] - frm[0], tip[1] - frm[1]
    dist = max((dx * dx + dy * dy) ** 0.5, 1)
    ux, uy = dx / dist, dy / dist
    px, py = -uy, ux
    back = (tip[0] - ux * 16, tip[1] - uy * 16)
    d.polygon([tip, (back[0] + px * 9, back[1] + py * 9),
               (back[0] - px * 9, back[1] - py * 9)], fill=ACCENT)


PAD = 7


def _caption_box(centre, side, wh, size):
    """Where the caption would sit. Used before drawing, to test it is clear."""
    cx, cy = centre
    w, h = wh
    # Keep the caption on the same side the badge sits, so it never crosses
    # back over the thing it is pointing at.
    x = cx - R - 12 - w - PAD * 2 if side == "left" else cx + R + 12
    y = cy - h / 2 - PAD
    if side in ("above", "below"):
        x = cx - w / 2 - PAD
        y = cy - R - 14 - h - PAD * 2 if side == "above" else cy + R + 14
    x = max(4, min(x, size[0] - w - PAD * 2 - 4))
    y = max(4, min(y, size[1] - h - PAD * 2 - 4))
    return (x, y, x + w + PAD * 2, y + h + PAD * 2)


def _caption(d, text, centre, side, font, size):
    """Draw the caption. Measures its own text: passing a bounding box in from
    the caller silently produced 30px-wide boxes containing two letters."""
    tb = d.textbbox((0, 0), text, font=font)
    w, h = tb[2] - tb[0], tb[3] - tb[1]
    x0, y0, x1, y1 = _caption_box(centre, side, (w, h), size)
    d.rounded_rectangle([x0, y0, x1, y1], radius=6, fill=INK)
    d.text((x0 + PAD, y0 + PAD - tb[1]), text, font=font, fill=WHITE)


def apply_legend(spec):
    """Marks with their caption text resolved.

    The practice doc writes the caption text once, in a `legend` array, so the
    marks stay pure coordinates and the legend reads as prose in review. A
    `say` on an individual mark wins, so the older per-mark form still works.
    A legend longer than the marks list is a mistake worth refusing: it means
    a mark was deleted and its text left behind.
    """
    marks = [dict(m) for m in spec["marks"]]
    legend = spec.get("legend") or []
    if len(legend) > len(marks):
        raise SystemExit(
            "legend has %d entries but there are %d mark(s). Remove the "
            "leftover text, or add the mark it belongs to."
            % (len(legend), len(marks)))
    for i, m in enumerate(marks):
        if not m.get("say") and i < len(legend):
            m["say"] = legend[i]
    return marks


def main():
    if "--self-test" in sys.argv:
        return self_test()
    if len(sys.argv) < 3:
        return print(__doc__) or 2
    ap = argparse.ArgumentParser()
    ap.add_argument("png")
    ap.add_argument("marks")
    ap.add_argument("--no-captions", action="store_true",
                    help="Badges and arrows only; the legend goes in the post.")
    args = ap.parse_args()
    png, marks_path = args.png, args.marks
    spec = json.load(io.open(marks_path, encoding="utf-8"))
    marks = apply_legend(spec)

    # Annotation is destructive, and after teardown the console page cannot be
    # photographed again. The unannotated capture is kept beside the figure so
    # a badge can be moved later without re-running the lab.
    raw = png[:-4] + ".raw.png" if png.endswith(".png") else png + ".raw"
    if not os.path.exists(raw):
        Image.open(png).save(raw)
        print("kept the unannotated capture at %s" % os.path.basename(raw))

    out = annotate(Image.open(raw), marks, captions=not args.no_captions)
    out.save(png)
    print("annotated %s with %d mark(s)" % (png, len(marks)))
    return 0


def _accent_in(img, box):
    """Count annotation pixels that landed inside `box`.

    `_ink` cannot answer this. It scores "is something drawn here", and the
    accent orange converts to luminance 166 -- dark enough to count as ink on
    a light figure and light enough to count as content on a dark one. So an
    arrow drawn straight across black text still scores a region as fully
    occupied, and a test comparing that score to 1.0 passes either way. Two
    self-tests were DEAD on exactly this before it was checked.
    """
    x0, y0, x1, y1 = (int(v) for v in box)
    crop = img.convert("RGB").crop((x0, y0, x1, y1))
    return sum(1 for px in crop.getdata() if px == ACCENT)


def self_test():
    base = Image.new("RGB", (400, 300), (245, 246, 247))
    marks = [{"n": 1, "at": [200, 150], "arrow": "left", "say": "here"},
             {"n": 2, "at": [320, 60], "arrow": "below"}]
    out = annotate(base, marks)

    # A target with dense text immediately to its left: the badge must not be
    # put there just because the mark asked for "left". This is the failure
    # Jay reported -- badges drawn on top of the words they point at.
    busy = Image.new("RGB", (400, 300), (255, 255, 255))
    ImageDraw.Draw(busy).rectangle([40, 120, 190, 180], fill=(20, 20, 20))
    moved = annotate(busy, [{"n": 1, "at": [200, 150], "arrow": "left"}])
    covered_hit = _accent_in(moved, (40, 120, 190, 180))

    # A terminal figure: light text on a dark field. The emptiness test has to
    # invert or every badge lands on the text. Dark band across the middle is
    # the "content"; the badge must avoid the LIGHT pixels, not the dark ones.
    term = Image.new("RGB", (400, 300), (24, 24, 24))
    ImageDraw.Draw(term).rectangle([40, 120, 190, 180], fill=(230, 230, 230))
    t_out = annotate(term, [{"n": 1, "at": [200, 150], "arrow": "left"}])
    term_text_hit = _accent_in(t_out, (40, 120, 190, 180))

    # The arrow is part of the annotation: a badge sitting in clean space that
    # drags its line back through a block of text must be rejected.
    #
    # The geometry matters, and a first attempt at this test was DEAD. Text
    # merely beside the target is caught by the badge-box check alone, so the
    # path code never runs and the case passes even with path scoring deleted.
    # Here the text abuts the target, which pushes the badge past it: every
    # placement far enough left to seat the badge cleanly must cross the text
    # to get back. Only path scoring can reject those, leaving the right side.
    cross = Image.new("RGB", (800, 300), (255, 255, 255))
    ImageDraw.Draw(cross).rectangle([380, 130, 540, 170], fill=(20, 20, 20))
    c_out = annotate(cross, [{"n": 1, "at": [560, 150], "arrow": "left"}])
    crossed_hit = _accent_in(c_out, (380, 130, 540, 170))

    # The documented legend form must reach the same place as per-mark "say".
    leg = apply_legend({"legend": ["first thing", "second thing"],
                        "marks": [{"n": 1, "at": [10, 10]},
                                  {"n": 2, "at": [20, 20], "say": "kept"}]})

    checks = [
        ("the image keeps its size", out.size == (400, 300)),
        ("pixels actually changed", list(out.getdata()) != list(base.getdata())),
        ("the accent colour is present", ACCENT in out.getdata()),
        ("the target point is left clear",
         out.getpixel((200, 150)) == (245, 246, 247)),
        ("a badge moves off text rather than covering it",
         covered_hit == 0),
        ("something was still drawn", ACCENT in moved.getdata()),
        # On a dark figure the content is the LIGHT pixels. If the inversion
        # is dropped the whole frame scores as occupied, nothing is clean, and
        # the badge is dumped straight onto the text it points at.
        ("a dark figure inverts the emptiness test", term_text_hit == 0),
        ("the dark figure was still annotated", ACCENT in t_out.getdata()),
        # Scoring only the badge let a mark sit in whitespace and draw its
        # arrow back across a block of text to reach the target.
        ("an arrow is not dragged across text", crossed_hit == 0),
        ("captions can be suppressed entirely",
         _accent_in(annotate(busy, [{"n": 1, "at": [200, 150], "arrow": "left",
                                     "say": "x" * 60}], captions=False),
                    (40, 120, 190, 180)) == 0),
        ("legend text reaches the mark", leg[0].get("say") == "first thing"),
        ("a per-mark say overrides the legend", leg[1].get("say") == "kept"),
    ]
    for label, ok in checks:
        print("  [%s] %s" % ("ok" if ok else "FAIL", label))
    bad = [c for c in checks if not c[1]]
    print("\nself-test %s." % ("passed" if not bad else "FAILED"))
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main())
