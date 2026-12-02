# Console-first figures — the practice, in this lab

Adopted 2026-12-01, from Week 16 onward. The cloud-neutral statement of the
practice lives in the AWS lab at `docs/CONSOLE_FIRST_FIGURES.md`; this file is
what it means *here*, and nothing below contradicts it.

**The test: a reader should be able to reproduce the lab from the screenshots
alone, without reading a single command.**

---

## What changes

Weeks 01–15 taught through Terraform and a handful of terminal cards, with a
4–7 figure budget. Both are superseded:

| Until Week 15 | From Week 16 |
| --- | --- |
| 4–7 figures, chosen as evidence | As many as there are choices a reader makes |
| Terraform snippet shows the setting | The **console screen** where the setting is chosen shows it |
| Some figures only in the lab guide | **Every** figure in the post AND the guide |
| Word budget counted captions | Word budget counts **prose only** |

`CLAUDE.md` carries the superseded clause with its replacement, so the change
is visible rather than silently rewritten.

## The console is the default; the CLI is the exception

Terraform still builds every week — a reader can run it unchanged, and it is
how the environment is reproducible. It is **not** what the lab teaches.

The CLI earns a figure only where the Google Cloud console has no surface for
the question. When it does, **the caption says why, in one sentence**. If that
sentence cannot be written, it should have been a console figure.

Week 15 would have needed exactly one such caption: the three-stage
`curl` measurement, because no console screen shows "the same request, sent
two ways, in the same second". Everything else in that week — the Cloud Armor
rule, the backend service's security-policy field, the CDN cache mode, the
firewall's source ranges — is a console form that was shown as HCL instead.

## Numbered callouts

A screenshot shows the end state. It does not show a reader where to click.
Every console figure carries numbered badges in the order the reader acts,
each with an arrow to the control it marks.

    python scripts/screenshots/annotate.py <figure.png> <figure.marks.json>

Two rules, both enforced by the placement code rather than by care:

- **A badge or its arrow must never cover text** — not the text it points at,
  not anything else.
- **The arrow is part of the annotation.** A badge in clean whitespace that
  drags its line across three lines of a form is worse than no arrow.

Placement is chosen by reading the image's pixels. **On a dark figure — a
terminal — the content is the LIGHT pixels, so the emptiness test inverts.**
Getting that backwards puts every badge on the text. Both rules, and the
inversion, have self-tests that were each watched to fail before being
trusted:

    python scripts/screenshots/annotate.py --self-test

## The marks file

Committed next to the figure, so a figure can be re-annotated after the
environment is gone and when the console moves a button:

```json
{
  "legend": ["pick the backend service", "then attach the policy"],
  "marks": [
    {"n": 1, "at": [587, 143], "arrow": "below"},
    {"n": 2, "at": [1245, 191], "arrow": "right"}
  ]
}
```

`at` is the point being pointed **at**, in image pixels from the top-left.
`arrow` names the side the badge sits on. `legend` entries match marks by
position; a `say` on an individual mark overrides it.

**Keep the un-annotated capture as `NAME.raw.png`.** `annotate.py` writes it
automatically on first run and re-annotates from it, so annotation is
repeatable and never destructive.

## Plan before deploying, and check the order is reproducible

`docs/FIGURE_PLAN.md` is written before any Terraform, numbered in the order a
reader performs the steps. `check_figures_before_destroy.py` refuses teardown
while a declared slot is missing.

**Some orders cannot be swapped, and the plan has to say which.** Ask of every
pair: if these were photographed the other way round, could the first still be
taken? Week 15's case: the direct-to-backend `200` had to be captured **before**
the firewall was narrowed, because afterwards the same request returns `000`
and the original is unreproducible. A plan numbering them the other way would
have been impossible to follow.

## Every figure in the post

Not a selection. `check_figures_published.py` already enforces this from the
plan side — a declared slot must reach the post or be retired in
`docs/UNUSED.txt` with a reason.

## Capture and redaction (GCP-specific)

Capture is per-cloud because each console signs in differently. Here it is
`scripts/screenshots/capture_gcp.py`, driving the signed-in Chrome over CDP,
and **the redaction lives inside it** so a figure cannot be saved before it has
been checked. It masks organization IDs, project numbers and billing account
IDs, and verifies they are gone *after* redacting rather than trusting the
pass ran.

Check the capture session **before** the first apply, never after:

    python scripts/screenshots/check_capture_session.py

Terminal figures run the commands **twice**, via
`scripts/screenshots/capture_terminal.py`:

    python scripts/screenshots/capture_terminal.py week-16-... docs/16-x.cmds

Pass one captures the output as text and scans it; **only if that scan is clean
is a `.card` written and a window opened**. Nothing downstream can render a
figure the scan refused, because the `.card` it renders from does not exist
yet. Text can be searched; pixels cannot.

The commands are echoed from the same string that executes them, so the
displayed command cannot differ from the one that ran. The `.cmds` source and
the `.card` are both committed.

## What enforces this

| Check | What it refuses |
| --- | --- |
| `check_console_first.py` | a figure with no note, a note missing What/Why/Worth knowing, a console figure with no `.marks.json`, an annotated figure with no `.raw.png` |
| `annotate.py --self-test` | placement that covers text, an arrow dragged across text, the dark-figure inversion |
| `capture_terminal.py --self-test` | the scan being reordered after the render |
| `check_figures_published.py` | a declared slot that never reaches the post |
| `check_figures_before_destroy.py` | tearing down with a declared slot uncaptured |

All three self-tests run in `.githooks/pre-push`, self-test first, so a checker
broken into always-passing cannot report a clean run. Every rule above was
broken on purpose and watched to fail before it was trusted.

## A note per figure, and one reference PDF

`docs/FIGURE_NOTES.md`, one `## NN — title` section per figure, three bullets:

- **What:** the screen, in a line
- **Why:** why the step exists
- **Worth knowing:** the thing a reader would otherwise miss

Captions come from this file, so captions and notes cannot drift.

    python scripts/make_figure_pdf.py week-16-...

One page per figure, screenshot full width, bullets underneath. It reports any
figure with no note **and** any note with no figure.

## Teardown and cost are console figures too

- **Teardown** shows the console reporting nothing left, not the output of a
  destroy command. Ask the service; do not trust the thing that just ran. A
  teardown figure that admits what it could not remove is worth more than one
  that quietly omits it.
- **Cost** comes from the bill, read after the usage days have closed — never
  from a rate card. This lab reads the BigQuery billing export the day after
  teardown, and the query must not filter `cost > 0`: free-tier discount rows
  are negative and that filter drops the rows that cancel a charge.
