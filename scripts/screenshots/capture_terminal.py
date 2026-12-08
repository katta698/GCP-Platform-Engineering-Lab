#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Run a terminal figure's commands twice: scan the text, then render.

    python scripts/screenshots/capture_terminal.py <week> <slot.card>
    python scripts/screenshots/capture_terminal.py --self-test

The console-first practice (docs/CONSOLE_FIRST_FIGURES.md) requires terminal
figures to run **twice**: once with the output captured as text and scanned for
identifiers, and only if that scan is clean does a window open.

**Text can be searched; pixels cannot.** A redaction bug in a console capture
shows up as a visible string someone might notice. The same bug in a terminal
capture is a PNG nobody can grep, published next to a claim about handling
account data carefully.

So the order here is not a convenience:

    run -> capture text -> scan -> (clean?) -> write .card -> render PNG
                                 \\-> (dirty) -> refuse, no PNG, exit 1

Nothing downstream can render a figure this script refused, because the .card
it renders from is only written after the scan passes.

The commands are echoed from the SAME string that is executed, so what the
reader sees cannot differ from what ran. The .card is committed next to the
figure, so the figure's source survives teardown.

The source file is a `.cmds` file - one command per line, `#` for comments:

    # title: PGA and PSC answer differently
    # subtitle: one route deleted, two results
    gcloud compute routes list --project="$PROJECT" --format='value(name)'
    curl -s -o /dev/null -w '%{http_code}' https://storage.googleapis.com/

Identifiers to mask come from the environment, exactly as capture_gcp.py reads
them - GCP_ORG_ID, GCP_BILLING_ACCOUNT, GCP_PROJECT_NUMBERS - so the two
capture paths cannot disagree about what counts as a secret.
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

REPO = Path(__file__).resolve().parent.parent.parent

# Kept identical to capture_gcp.py on purpose. Two copies of a redaction rule
# is how one path quietly stops masking something the other still does.
PUBLISHABLE_EMAIL_DOMAINS = (
    ".gserviceaccount.com",
    ".iam.gserviceaccount.com",
    "@system.gserviceaccount.com",
    ".googleapis.com",
)
EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")

# A bare 12-digit run is a project number; Google's are 12 digits. Organization
# IDs are the same shape, which is why both are also masked by exact value from
# the environment - this pattern is the backstop for the one nobody exported.
LONG_DIGITS_RE = re.compile(r"\b\d{12}\b")
# Billing account IDs: XXXXXX-XXXXXX-XXXXXX, hex-ish uppercase.
BILLING_RE = re.compile(r"\b[0-9A-F]{6}-[0-9A-F]{6}-[0-9A-F]{6}\b")


def is_publishable_email(addr: str) -> bool:
    low = addr.lower()
    return any(low.endswith(d) or d in low for d in PUBLISHABLE_EMAIL_DOMAINS)


def secrets_from_env() -> list[tuple[str, str]]:
    """Identifier -> label pairs to mask. Missing ones are simply skipped."""
    out = []
    if org := os.environ.get("GCP_ORG_ID", "").strip():
        out.append((org, "organization ID"))
    if bill := os.environ.get("GCP_BILLING_ACCOUNT", "").strip():
        out.append((bill, "billing account ID"))
    for num in os.environ.get("GCP_PROJECT_NUMBERS", "").split(","):
        if num := num.strip():
            out.append((num, "project number"))
    return out


def redact(text: str, secrets: list[tuple[str, str]]) -> str:
    """Replace known identifiers with a label naming what was removed."""
    for value, label in secrets:
        if value:
            text = text.replace(value, "<%s redacted>" % label)
    return text


def scan(text: str, secrets: list[tuple[str, str]]) -> list[str]:
    """Identifiers still present AFTER redaction. Empty means safe to render.

    Checked after redacting rather than before, and reported as findings rather
    than trusted to have been fixed: the question is not "did the redaction
    run" but "is anything left".
    """
    found = []
    for value, label in secrets:
        if value and value in text:
            found.append("%s still present (%s)" % (label, value[:4] + "..."))
    for m in sorted(set(EMAIL_RE.findall(text))):
        if not is_publishable_email(m):
            found.append("human email address: %s" % m)
    for m in sorted(set(LONG_DIGITS_RE.findall(text))):
        found.append("12-digit number, project/org shaped: %s..." % m[:4])
    for m in sorted(set(BILLING_RE.findall(text))):
        found.append("billing-account shaped: %s..." % m[:4])
    return found


def parse_cmds(path: Path) -> tuple[dict, list[str]]:
    """Return (meta, commands). `# key: value` lines are metadata."""
    meta, cmds = {}, []
    for line in path.read_text(encoding="utf-8").splitlines():
        s = line.strip()
        if not s:
            continue
        if s.startswith("#"):
            inner = s.lstrip("#").strip()
            if ":" in inner:
                k, v = inner.split(":", 1)
                meta[k.strip().lower()] = v.strip()
            continue
        cmds.append(s)
    return meta, cmds


def run_commands(cmds: list[str], cwd: Path, runner=None) -> str:
    """Echo each command from the string that is about to run it, then run it.

    One variable is both echoed and executed. A version that took the display
    text and the command separately is a figure that can lie: the caption says
    one thing and the output came from another.
    """
    runner = runner or _shell
    out = []
    for cmd in cmds:
        out.append("$ " + cmd)
        body = runner(cmd, cwd)
        out.append(body.rstrip("\n"))
        out.append("")
    return "\n".join(out).rstrip("\n") + "\n"


# Signatures of a command the shell could not run at all, as opposed to a
# command that ran and reported a failure. The difference matters: a curl
# returning 000 is evidence, and "the system cannot find the path specified"
# is a broken capture that would otherwise be rendered as a figure and
# published as a measurement.
SHELL_FAILURE = (
    "the system cannot find the path specified",
    "is not recognized as an internal or external command",
    "command not found",
    "no such file or directory",
    "syntax error near unexpected token",
)


def _shell(cmd: str, cwd: Path) -> str:
    """Run through bash, not through whatever shell=True picks.

    On Windows shell=True is cmd.exe, which cannot parse the single-quoted
    loops these figures use - it answers "The system cannot find the path
    specified" and the capture records that as the command's output. The lab's
    own scripts are bash, so the figures should run in the same shell a reader
    would use.
    """
    bash = shutil.which("bash")
    if bash:
        p = subprocess.run([bash, "-c", cmd], cwd=str(cwd), capture_output=True,
                           text=True, errors="replace")
    else:
        p = subprocess.run(cmd, shell=True, cwd=str(cwd), capture_output=True,
                           text=True, errors="replace")
    return (p.stdout or "") + (p.stderr or "")


def write_card(card: Path, meta: dict, body: str) -> None:
    card.write_text(
        "title: %s\nsubtitle: %s\n---\n%s"
        % (meta.get("title", "untitled"),
           meta.get("subtitle", ""), body),
        encoding="utf-8", newline="\n")


def capture(week: str, cmds_path: Path, runner=None, render=True) -> int:
    week_dir = REPO / week
    if not week_dir.is_dir():
        print("No such week directory: %s" % week_dir)
        return 2
    meta, cmds = parse_cmds(cmds_path)
    if not cmds:
        print("%s lists no commands." % cmds_path.name)
        return 2

    secrets = secrets_from_env()
    if not secrets:
        # Not fatal: the pattern backstops still run. But say so, because a
        # clean scan with nothing exported is a weaker statement than it looks.
        print("NOTE: no GCP_ORG_ID / GCP_BILLING_ACCOUNT / GCP_PROJECT_NUMBERS "
              "in the environment.")
        print("      Exact-value masking is therefore off; only the shape "
              "patterns apply.")

    # ---- pass 1: text ----
    raw = run_commands(cmds, week_dir, runner=runner)
    body = redact(raw, secrets)
    findings = scan(body, secrets)

    # A command the shell could not run is not a measurement. Without this the
    # first terminal figure of Week 16 rendered "The system cannot find the
    # path specified" into a PNG, scanned clean, and would have been published
    # as the week's before picture.
    low = raw.lower()
    broke = [sig for sig in SHELL_FAILURE if sig in low]
    if broke:
        print("REFUSED - a command did not run:")
        for sig in broke:
            print("   output contains %r" % sig)
        print()
        print("That is a broken capture, not a result. Nothing was written.")
        return 1

    slot = cmds_path.stem
    evidence = week_dir / "docs" / "evidence" / ("%s.txt" % slot)
    evidence.parent.mkdir(parents=True, exist_ok=True)

    if findings:
        print("REFUSED - %d identifier(s) survived redaction:" % len(findings))
        for f in findings:
            print("   %s" % f)
        print()
        print("No .card was written and no window was opened, so nothing "
              "downstream can render this figure.")
        print("Fix the redaction or the command, then run again.")
        return 1

    # ---- only now does anything become a file a reader could see ----
    from datetime import datetime, timezone
    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    evidence.write_text("# captured %s\n%s" % (stamp, body),
                        encoding="utf-8", newline="\n")
    card = week_dir / "docs" / "blog" / ("%s.card" % slot)
    card.parent.mkdir(parents=True, exist_ok=True)
    write_card(card, meta, body)
    print("scan clean: %d command(s), no identifiers survived" % len(cmds))
    print("  text  -> %s" % evidence.relative_to(REPO))
    print("  card  -> %s" % card.relative_to(REPO))

    if render:
        png = week_dir / "docs" / "blog" / "screenshots" / ("%s.png" % slot)
        png.parent.mkdir(parents=True, exist_ok=True)
        rc = subprocess.run(
            [sys.executable, str(REPO / "scripts" / "render_terminal_card.py"),
             str(card), "--out", str(png)]).returncode
        if rc:
            print("render failed (exit %d)" % rc)
            return rc
        print("  png   -> %s" % png.relative_to(REPO))
    return 0


def self_test() -> int:
    """Prove the gate holds, and that the echo cannot drift from the command."""
    import shutil
    import tempfile

    tmp = Path(tempfile.mkdtemp())
    week = tmp / "week-16-demo"
    (week / "docs").mkdir(parents=True)

    global REPO
    real_repo = REPO
    REPO = tmp

    def fake(out):
        return lambda cmd, cwd: out

    def write_cmds(name, text):
        p = week / "docs" / name
        p.write_text(text, encoding="utf-8")
        return p

    clean = write_cmds("01-clean.cmds",
                       "# title: A clean run\n# subtitle: nothing secret\n"
                       "echo hello\n")
    dirty = write_cmds("02-dirty.cmds",
                       "# title: A leaky run\n# subtitle: oops\necho leak\n")

    env_secret = [("123456789012", "organization ID")]

    # 1. a dirty capture must refuse, and must leave NO card and NO png
    rc_dirty = capture("week-16-demo", dirty,
                       runner=fake("org is 123456789012\n"), render=False)
    dirty_card = (week / "docs" / "blog" / "02-dirty.card").exists()

    # 2. a clean capture proceeds
    rc_clean = capture("week-16-demo", clean, runner=fake("hello\n"),
                       render=False)
    clean_card = (week / "docs" / "blog" / "01-clean.card").exists()
    clean_txt = (week / "docs" / "evidence" / "01-clean.txt")

    # 3. the echoed command is the executed command
    seen = []
    run_commands(["gcloud foo --bar"], week,
                 runner=lambda c, d: seen.append(c) or "out\n")
    echoed = run_commands(["gcloud foo --bar"], week,
                          runner=lambda c, d: "out\n")

    # 4. each identifier class is caught
    cases = [
        ("an exact organization ID", scan("x 123456789012 y", env_secret)),
        ("a human email", scan("someone@jayanthkatta.com", [])),
        ("a billing account", scan("ABCDEF-123456-ABCDEF", [])),
        ("a 12-digit project number", scan("project 987654321098", [])),
    ]
    allowed = scan("billing-budget-alert@system.gserviceaccount.com", [])

    checks = [
        ("a dirty capture is refused", rc_dirty == 1),
        ("a refused capture writes no .card", not dirty_card),
        ("a clean capture succeeds", rc_clean == 0),
        ("a clean capture writes its .card", clean_card),
        ("a clean capture writes timestamped text",
         clean_txt.exists() and clean_txt.read_text().startswith("# captured ")),
        ("the echoed command is the one that ran",
         seen == ["gcloud foo --bar"] and "$ gcloud foo --bar" in echoed),
        ("a Google service identity is NOT flagged", allowed == []),
        # A command the shell refused must not become a figure.
        ("a command that never ran is refused",
         capture("week-16-demo", clean,
                 runner=fake("The system cannot find the path specified.\n"),
                 render=False) == 1),
    ] + [("%s is caught" % label, bool(found)) for label, found in cases]

    for label, ok in checks:
        print("  [%s] %s" % (" ok " if ok else "FAIL", label))
    bad = [c for c in checks if not c[1]]

    REPO = real_repo
    shutil.rmtree(tmp, ignore_errors=True)
    if bad:
        print("\n%d rule(s) DO NOT WORK. Their green means nothing." % len(bad))
        return 1
    print("\nAll %d self-test(s) passed - the scan really does gate the render."
          % len(checks))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("week", nargs="?", help="week folder name")
    ap.add_argument("cmds", nargs="?", help="path to a .cmds file")
    ap.add_argument("--no-render", action="store_true",
                    help="scan and write the card, but do not open a window")
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args()

    if a.self_test:
        return self_test()
    if not (a.week and a.cmds):
        print(__doc__)
        return 2
    p = Path(a.cmds)
    if not p.is_absolute():
        p = REPO / p
    if not p.is_file():
        print("No such .cmds file: %s" % p)
        return 2
    return capture(a.week, p, render=not a.no_render)


if __name__ == "__main__":
    raise SystemExit(main())
