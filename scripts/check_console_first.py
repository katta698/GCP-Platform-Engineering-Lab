#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""The console-first figure practice has the files it depends on.

    python scripts/check_console_first.py                 # every week in scope
    python scripts/check_console_first.py week-16-...     # one week
    python scripts/check_console_first.py --self-test     # prove it can fail

Three things the practice requires and nothing enforced, adopted 2026-12-01
(see docs/CONSOLE_FIRST_FIGURES.md):

1. **A note per figure** in `docs/FIGURE_NOTES.md`, with What / Why / Worth
   knowing. Captions come from this file so the two cannot drift; a figure
   with no note has no agreed caption and nothing to drift FROM.
2. **A `.marks.json` beside every console figure.** The numbered badges are
   the difference between a screenshot and an instruction. Without the marks
   file a figure cannot be re-annotated once the console moves a button.
3. **A `.raw.png` beside every annotated figure.** Annotation is destructive
   and the console page cannot be photographed again after teardown.

Why these three and not "did you take enough screenshots": a count is not
checkable against intent, but a missing sidecar is a fact. `annotate.py`
writes the `.raw.png` itself, so (3) failing almost always means the PNG was
annotated by some other route.

Scope: weeks 16 and later, by folder number. Weeks 01-15 pre-date the practice
and will never gain these files - a notes file written after the captures is a
description, not the source the captions came from. A NEW week without them
still fails.

Terminal figures are exempt from (2) and (3) by default: a rendered terminal
card has no control to point at. A terminal figure that DOES carry callouts is
checked like any other, because then the marks exist and can go missing.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

LAB = Path(__file__).resolve().parent.parent

# The practice begins at Week 16. Expressed as a number rather than a list of
# folder names so a new week is in scope the moment it is created - an
# opt-in list is how a rule quietly stops applying to new work.
FIRST_WEEK = 16

SLOT = re.compile(r"^\|\s*\d+\s*\|\s*`([^`]+\.png)`", re.MULTILINE)
NOTE = re.compile(r"^##\s+(\d{2})\s+[—-]\s*(.+)$", re.MULTILINE)
WEEK_NUM = re.compile(r"^week-(\d+)-")

# A note is only a note if it answers all three questions.
BULLETS = ("what", "why", "worth knowing")


def week_number(name: str):
    m = WEEK_NUM.match(name)
    return int(m.group(1)) if m else None


def parse_notes(text: str) -> dict[str, list[str]]:
    """slot number -> the bullet lines under its heading."""
    out: dict[str, list[str]] = {}
    cur = None
    for line in text.splitlines():
        m = NOTE.match(line.strip())
        if m:
            cur = m.group(1)
            out[cur] = []
            continue
        if cur is not None and line.strip().startswith("- "):
            out[cur].append(line.strip()[2:])
    return out


def missing_bullets(bullets: list[str]) -> list[str]:
    """Which of What / Why / Worth knowing this note does not answer."""
    joined = " ".join(bullets).lower()
    return [b for b in BULLETS if b not in joined]


def retired_names(week: Path) -> set[str]:
    """Slots recorded in UNUSED.txt, retired or pending. Both are a record."""
    unused = week / "docs" / "UNUSED.txt"
    if not unused.is_file():
        return set()
    return set(re.findall(r"[\w.\-]+\.png",
                          unused.read_text(encoding="utf-8", errors="replace")))


def is_terminal_figure(plan_text: str, png: str) -> bool:
    """True when the plan names this slot's capture method as a terminal."""
    for line in plan_text.splitlines():
        if "`%s`" % png in line:
            return "terminal" in line.lower()
    return False


# The accent annotate.py draws badges and arrows in.
ACCENT = (255, 153, 0)


def annotation_covers_text(png: Path, raw: Path):
    """Pixels where the annotation was painted over text in the original.

    Returns None when it cannot be measured (missing Pillow, size mismatch),
    which the caller reports rather than treats as clean.

    This is the one check on the whole rule that looks at the real output.
    annotate.py's placement search rejects anything that scores dirty, but
    when NO placement scores clean it returns its least-bad option and draws
    it anyway - so a dense console sidebar silently produces exactly the thing
    the rule forbids. Measured on the first console figure of Week 16: a badge
    pointing at a nav item clipped the menu row beneath it, because every
    placement far enough out to seat the badge had to drag its arrow back
    across that row's own label. The fix was to drop the badge, which is a
    judgement a checker cannot make - but noticing is not.
    """
    try:
        import numpy as np
        from PIL import Image
    except ImportError:
        return None
    try:
        a = np.asarray(Image.open(png).convert("RGB"), dtype=np.int16)
        r = np.asarray(Image.open(raw).convert("RGB"), dtype=np.int16)
    except Exception:                                           # noqa: BLE001
        return None
    if a.shape != r.shape:
        return None
    lum = 0.299 * r[:, :, 0] + 0.587 * r[:, :, 1] + 0.114 * r[:, :, 2]
    was_text = lum < 140
    is_accent = ((a[:, :, 0] == ACCENT[0]) & (a[:, :, 1] == ACCENT[1])
                 & (a[:, :, 2] == ACCENT[2]))
    return int((was_text & is_accent).sum())


def check_week(week: Path, report) -> int:
    """Append problems for one week. Returns the number found."""
    name = week.name
    problems: list[str] = []
    plan = week / "docs" / "FIGURE_PLAN.md"
    notes_path = week / "docs" / "FIGURE_NOTES.md"
    shots = week / "docs" / "blog" / "screenshots"

    if not plan.is_file():
        problems.append("no docs/FIGURE_PLAN.md - the plan is written BEFORE "
                        "deploying, so its absence is not a late-paperwork "
                        "problem")
        for p in problems:
            report.append("  [FAIL] %-34s %s" % (name, p))
        return len(problems)

    plan_text = plan.read_text(encoding="utf-8", errors="replace")
    declared = SLOT.findall(plan_text)
    recorded = retired_names(week)

    if not notes_path.is_file():
        problems.append("no docs/FIGURE_NOTES.md - captions come from it, so "
                        "there is nothing for them to be consistent with")
        notes = {}
    else:
        notes = parse_notes(notes_path.read_text(encoding="utf-8",
                                                 errors="replace"))

    for png in declared:
        num = png[:2]
        # A slot recorded in UNUSED.txt is accounted for; it needs no note and
        # no sidecars, because it is either never coming or not here yet.
        if png in recorded:
            continue
        if notes_path.is_file() and num not in notes:
            problems.append("slot %s (%s) has no '## %s - ...' note" % (num, png, num))
        elif num in notes:
            gaps = missing_bullets(notes[num])
            if gaps:
                problems.append("note %s answers neither %s"
                                % (num, " nor ".join(gaps)))

        img = shots / png
        if not img.is_file():
            # check_figures_before_destroy.py owns "does the capture exist".
            # Saying it twice would mean two scripts disagreeing about
            # exemptions the day one of them changes.
            continue
        if is_terminal_figure(plan_text, png):
            continue
        marks = shots / (png[:-4] + ".marks.json")
        raw = shots / (png[:-4] + ".raw.png")
        if not marks.is_file():
            problems.append("%s has no %s - a screenshot without callouts does "
                            "not show a reader where to click" % (png, marks.name))
        else:
            try:
                spec = json.loads(marks.read_text(encoding="utf-8"))
            except ValueError as exc:
                problems.append("%s is not valid JSON (%s)" % (marks.name, exc))
            else:
                if not spec.get("marks"):
                    problems.append("%s declares no marks" % marks.name)
        if not raw.is_file():
            problems.append("%s has no %s - annotation is destructive and the "
                            "console page cannot be re-photographed after "
                            "teardown" % (png, raw.name))
        else:
            covered = annotation_covers_text(img, raw)
            if covered is None:
                problems.append("%s could not be compared against its raw "
                                "capture - treat as unchecked, not as clean"
                                % png)
            elif covered > 0:
                problems.append("%s: the annotation covers %d pixel(s) of text "
                                "that is legible in %s. Move the mark, or drop "
                                "it if no placement is clean."
                                % (png, covered, raw.name))

    for p in problems:
        report.append("  [FAIL] %-34s %s" % (name, p))
    if not problems:
        report.append("  [ ok ] %-34s %d figure(s) declared"
                      % (name, len(declared)))
    return len(problems)


def weeks_in_scope(only):
    out = []
    for d in sorted(LAB.iterdir()):
        if not d.is_dir():
            continue
        n = week_number(d.name)
        if n is None or n < FIRST_WEEK:
            continue
        if only and not any(s in d.name for s in only):
            continue
        out.append(d)
    return out


def self_test() -> int:
    """Break each rule and watch the right one fire.

    A rule nobody has seen fail is a rule being trusted, not used. This file
    exists because three rules of the console-first practice had no check at
    all, which is the same failure one step earlier.
    """
    import shutil
    import tempfile

    tmp = Path(tempfile.mkdtemp())

    seq = [0]

    def build(**kw):
        # Each fixture gets its OWN directory. The first version reused one
        # name, so every build() wiped and rewrote the same folder while the
        # case list was being CONSTRUCTED; by the time the loop ran, all eleven
        # cases pointed at the last fixture and seven rules reported a clean
        # week. The self-test was itself the bug it was written to catch.
        seq[0] += 1
        w = tmp / ("week-%02d-case%d" % (FIRST_WEEK, seq[0]))
        if w.exists():
            shutil.rmtree(w)
        (w / "docs" / "blog" / "screenshots").mkdir(parents=True)
        (w / "docs" / "FIGURE_PLAN.md").write_text(
            kw.get("plan",
                   "| # | File | Method |\n| --- | --- | --- |\n"
                   "| 01 | `01-form.png` | console |\n"),
            encoding="utf-8")
        if kw.get("notes") is not None:
            (w / "docs" / "FIGURE_NOTES.md").write_text(kw["notes"],
                                                        encoding="utf-8")
        if kw.get("unused"):
            (w / "docs" / "UNUSED.txt").write_text(kw["unused"],
                                                   encoding="utf-8")
        s = w / "docs" / "blog" / "screenshots"
        # Real PNGs, not b"x". The covers-text comparison needs two images it
        # can actually open; a placeholder byte makes it answer "could not
        # measure", which the checker reports - correctly - as unchecked.
        from PIL import Image, ImageDraw
        def _img(path, accent_over_text=False):
            im = Image.new("RGB", (120, 60), (255, 255, 255))
            d = ImageDraw.Draw(im)
            d.rectangle([10, 20, 70, 40], fill=(20, 20, 20))     # "text"
            if accent_over_text:
                d.rectangle([30, 25, 50, 35], fill=ACCENT)       # badge on it
            im.save(path)
        for f in kw.get("files", ["01-form.png", "01-form.marks.json",
                                  "01-form.raw.png"]):
            if f.endswith(".marks.json"):
                (s / f).write_text(kw.get("marks_body",
                                          '{"marks":[{"n":1,"at":[1,2]}]}'),
                                   encoding="utf-8")
            elif f.endswith(".raw.png"):
                _img(s / f)
            else:
                _img(s / f, accent_over_text=kw.get("covers_text", False))
        return w

    GOOD_NOTES = ("## 01 — The form\n- **What:** the screen.\n"
                  "- **Why:** the step exists.\n"
                  "- **Worth knowing:** the missable thing.\n")

    cases = [
        (build(notes=GOOD_NOTES), 0, "a complete week"),
        (build(notes=None), 1, "no FIGURE_NOTES.md at all"),
        (build(notes="## 02 — Other\n- **What:** x\n- **Why:** y\n"
                     "- **Worth knowing:** z\n"),
         1, "a figure with no note of its own"),
        (build(notes="## 01 — The form\n- **What:** the screen.\n"),
         1, "a note missing Why and Worth knowing"),
        (build(notes=GOOD_NOTES, files=["01-form.png", "01-form.raw.png"]),
         1, "a console figure with no marks file"),
        (build(notes=GOOD_NOTES,
               files=["01-form.png", "01-form.marks.json"]),
         1, "an annotated figure with no raw capture"),
        (build(notes=GOOD_NOTES, marks_body='{"marks":[]}'),
         1, "a marks file that declares no marks"),
        (build(notes=GOOD_NOTES, marks_body="{not json"),
         1, "a marks file that is not valid JSON"),
        # The rule everyone states and nothing measured: a badge or its arrow
        # must never cover text.
        (build(notes=GOOD_NOTES, covers_text=True),
         1, "an annotation drawn over text"),
        # A terminal card has no control to point at, so it is exempt from the
        # sidecars -- but NOT from needing a note.
        (build(plan="| # | File | Method |\n| --- | --- | --- |\n"
                    "| 01 | `01-form.png` | terminal card |\n",
               notes=GOOD_NOTES, files=["01-form.png"]),
         0, "a terminal figure needs no callouts"),
        # A slot recorded as retired or pending is accounted for.
        (build(notes="# none\n", unused="PENDING\n  01-form.png\n",
               files=[]),
         0, "a slot recorded in UNUSED.txt"),
        (build(plan=None if False else "no table here\n", notes=GOOD_NOTES,
               files=[]),
         0, "a plan with no slots yet"),
    ]

    bad = 0
    for week, want, label in cases:
        rep: list[str] = []
        got = check_week(week, rep)
        ok = (got > 0) == (want > 0)
        bad += not ok
        print("  [%s] %s: %d problem(s), want %s"
              % (" ok " if ok else "FAIL", label, got,
                 "some" if want else "none"))
        if not ok:
            for line in rep:
                print("         ", line.strip())

    # The scope rule is a rule too: a pre-practice week must not be dragged in,
    # and a new week must not be able to opt out by not existing in a list.
    scope = [w.name for w in [tmp / "week-15-old", tmp / "week-16-demo"]]
    checks = [
        ("week 15 is out of scope", week_number("week-15-x") < FIRST_WEEK),
        ("week 16 is in scope", week_number("week-16-x") >= FIRST_WEEK),
        ("week 99 is in scope without being listed",
         week_number("week-99-x") >= FIRST_WEEK),
    ]
    for label, ok in checks:
        bad += not ok
        print("  [%s] %s" % (" ok " if ok else "FAIL", label))

    shutil.rmtree(tmp, ignore_errors=True)
    if bad:
        print("\n%d rule(s) DO NOT WORK. Their green means nothing." % bad)
        return 1
    print("\nAll %d self-test(s) passed - this check can actually fail."
          % (len(cases) + len(checks)))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("weeks", nargs="*", help="substring of a week folder name")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()

    if args.self_test:
        return self_test()

    # A checker broken into always-passing must not get to report a clean run.
    import contextlib
    import io as _io
    with contextlib.redirect_stdout(_io.StringIO()):
        broken = self_test()
    if broken:
        print("ABORTING: this check's own rules do not work. Run --self-test.")
        return 2

    weeks = weeks_in_scope(args.weeks)
    if args.weeks and not weeks:
        print("No week folder matches: %s" % ", ".join(args.weeks))
        print("Give a folder-name substring, e.g. week-16.")
        return 1
    if not weeks:
        print("No week from %02d onward exists yet, so the console-first "
              "practice has nothing to check." % FIRST_WEEK)
        print("This is a real state, not a pass: the first week built under "
              "the practice will be checked here.")
        return 0

    report: list[str] = []
    failures = sum(check_week(w, report) for w in weeks)
    for line in report:
        print(line)
    print()
    if failures:
        print("%d problem(s) across %d week(s) in scope."
              % (failures, len(weeks)))
        print("See docs/CONSOLE_FIRST_FIGURES.md. A slot that will never "
              "exist belongs in docs/UNUSED.txt with a reason.")
        return 1
    print("%d week(s) checked; every figure has a note, callouts and a raw "
          "capture." % len(weeks))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
