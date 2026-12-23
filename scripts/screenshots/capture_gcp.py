#!/usr/bin/env python3
"""
Capture a blog screenshot of a Google Cloud console (or HCP Terraform) page.

Why this exists rather than reusing the AWS lab's capture.py:

  1. Its redaction only knows about AWS account IDs. A Google Cloud console page
     renders organization IDs, project numbers and billing account IDs, and none
     of those would be masked — they would go straight into a published post.
  2. It navigates with wait_until="load" and a hard 30s cap. The Cloud console
     holds long-poll connections open and never fires `load`, so every capture
     times out. This one waits for "domcontentloaded" and then settles.

Everything else follows the same discipline as the AWS script, for the same
reasons it was learned there: never save a sign-in page, and assert the secrets
are gone *after* redacting rather than trusting the redaction ran.

Authentication is not handled here. Sign in yourself in the Chrome that
`start-capture-chrome.bat` opens, then attach to it with --cdp. No password ever
passes through this script.

Usage:
  python capture_gcp.py <url> <output.png> --cdp 9222 [--wait-ms 9000] [--height 1000]

Identifiers to mask are read from the environment so they never appear in shell
history or in this file:
  GCP_ORG_ID, GCP_BILLING_ACCOUNT, GCP_PROJECT_NUMBERS, GCP_PROJECT_IDS
  (comma-separated project numbers and IDs)
"""

import argparse
import os
import re
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

MASK = "█" * 12

# Addresses that are safe to publish, matched on domain suffix.
#
# A blanket "mask every email" rule is wrong here and would have destroyed the
# evidence it was added alongside. Week 06's whole finding is which service agent
# Cloud Billing grants Publisher to — billing-budget-alert@system.gserviceaccount.com
# — and that address IS the screenshot. Google-owned service identities are public
# facts about the platform; a human's address is a personal identifier. The rule
# is the distinction between those two, not the @ sign.
PUBLISHABLE_EMAIL_DOMAINS = (
    ".gserviceaccount.com",
    ".iam.gserviceaccount.com",
    "@system.gserviceaccount.com",
    ".googleapis.com",
)

EMAIL_RE = re.compile(r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}")


def is_publishable_email(addr: str) -> bool:
    low = addr.lower()
    return any(low.endswith(d) or d in low for d in PUBLISHABLE_EMAIL_DOMAINS)


def human_emails_on_page(page) -> list[str]:
    """Every address rendered on the page that is not a service identity.

    The console puts the signed-in account into an avatar tooltip and an
    aria-label, neither of which is obvious when framing a shot, which is how a
    personal address reaches a PNG without anyone deciding to put it there.
    """
    visible = page.evaluate(
        """() => {
            let s = document.body ? document.body.innerText : '';
            for (const el of document.querySelectorAll('[title],[aria-label],input,textarea')) {
                for (const a of ['title', 'aria-label']) {
                    const v = el.getAttribute && el.getAttribute(a);
                    if (v) s += '\\n' + v;
                }
                if (typeof el.value === 'string' && el.value) s += '\\n' + el.value;
            }
            return s;
        }"""
    )
    return sorted({m for m in EMAIL_RE.findall(visible) if not is_publishable_email(m)})


def secrets_from_env() -> list[tuple[str, str]]:
    """Identifier -> label pairs to mask. Missing ones are simply skipped."""
    out = []
    if org := os.environ.get("GCP_ORG_ID", "").strip():
        out.append((org, "organization ID"))
    if bill := os.environ.get("GCP_BILLING_ACCOUNT", "").strip():
        out.append((bill, "billing account ID"))
        out.append((bill.replace("-", "_"), "billing export suffix"))
    for project in os.environ.get("GCP_PROJECT_IDS", "").split(","):
        if project := project.strip():
            out.append((project, "project ID"))
    for num in os.environ.get("GCP_PROJECT_NUMBERS", "").split(","):
        if num := num.strip():
            out.append((num, "project number"))
    return out


def settle(page) -> None:
    """Let navigation finish before touching the DOM.

    A redaction pass is a page.evaluate(), and evaluate() throws if a navigation
    lands mid-call. The Cloud console redirects after load more often than not
    (project picker, consent, ?pli=1), so settling first is not optional.
    """
    try:
        page.wait_for_load_state("networkidle", timeout=12000)
    except Exception:
        pass  # never settles on long-poll pages; the explicit wait below covers it
    page.wait_for_timeout(800)


# Hosts and paths that only ever serve authentication. Landing on one means the
# session is not there, whatever the page happens to render.
LOGIN_HOSTS = ("accounts.google.com", "signin.aws.amazon.com")
LOGIN_PATHS = ("/login", "/signin", "/servicelogin", "/sso/saml")


def assert_not_a_login_page(page) -> None:
    """Refuse to save a sign-in screen.

    The leak assertions answer "did anything escape", not "did we capture the
    page we asked for". A login page passes them all trivially — it contains
    nothing. The AWS lab shipped two identical pictures of an HCP login form in
    Week 15 for exactly this reason, and this script reproduced the same failure
    on 2026-08-21, before the URL check below existed.

    The URL is the reliable signal. Google's sign-in page renders "Sign in" in a
    plain div rather than an h1, and its title lags the redirect, so a DOM-text
    check alone misses it — which is precisely how the bad capture got through.
    Content checks are kept as a second layer, not the first.
    """
    url = page.url or ""
    low = url.lower()
    if any(h in low for h in LOGIN_HOSTS) or any(p in low for p in LOGIN_PATHS):
        sys.exit(
            f"REFUSING TO SAVE: redirected to an authentication URL.\n"
            f"  landed on: {url}\n"
            f"  Fix: sign in to this service in the Chrome on the --cdp port, then retry."
        )

    hit = page.evaluate(
        """() => {
            if (document.querySelector('input[type=password]')) return 'password field';
            if (document.querySelector('input[type=email]')) return 'email field';
            const t = (document.title || '').toLowerCase();
            if (t.includes('sign in') || t.includes('log in')) return 'title: ' + document.title;
            const text = (document.body ? document.body.innerText : '').trim().toLowerCase();
            for (const p of ['sign in', 'log in', 'choose an account', 'forgot email']) {
                if (text.startsWith(p)) return 'body starts with: ' + p;
            }
            return null;
        }"""
    )
    if hit:
        sys.exit(
            f"REFUSING TO SAVE: this looks like a sign-in page ({hit}).\n"
            f"  Fix: sign in inside the Chrome on the --cdp port, then retry."
        )


def assert_not_an_error_page(page) -> None:
    """Refuse to save a 404 or a permission wall.

    The console answers a bad URL with a styled page inside the normal chrome —
    same nav, same header, same everything but the content. A capture of it looks
    like a real screenshot at a glance and is only caught by reading the words,
    which nobody does when reviewing sixty images before publishing.

    Cheaper to fail here than to publish a picture of "URL not found" captioned
    as a custom constraint.
    """
    body = page.inner_text("body")[:4000]
    # "Requested constraint not found" is a TOAST, not a page. The console
    # silently returns to the list underneath it, so the capture looks like a
    # perfectly good screenshot of the wrong page — the failure that produced
    # this line was exactly that.
    # "You need additional access" is the console's permission-denied page. It
    # renders inside the normal chrome with a plausible heading and a roles
    # table, so it photographs like a real view. Week 13 saved one as a figure.
    # "Permission denied. Review your IAM permissions" is Logs Explorer's
    # wording, and it is NOT the same string as the console's "You need
    # additional access" above. Week 18 captured a Logs Explorer page carrying
    # it, over "0 results", with "Select a project" in the header - the capture
    # saved cleanly because none of the markers then listed matched. A guard
    # that knows one service's phrasing for refused and not another's is a
    # guard against one service.
    for marker in ("URL not found", "We couldn't find what you were looking for",
                   "You don't have permission", "Error 404",
                   "You need additional access", "Missing or blocked permissions",
                   "Data could not be loaded",
                   "Permission denied", "Failed to load default log scope",
                   "Requested constraint not found", "not found"):
        if marker in body:
            raise SystemExit(f"refusing to save: page shows {marker!r} — {page.url}")


def dismiss_panels(page) -> None:
    """Close the console's side panels before capturing.

    The Cloud console opens a "Learn"/tutorial drawer over the right third of
    the page on several product screens. It is not part of the product being
    documented, and on a table view it covers the rightmost COLUMNS — which on
    the VM instances page are Internal IP and External IP, the two values a
    screenshot about a VM with no public address exists to show.

    Best-effort: a missing panel is not an error, so every selector is tried and
    failures are ignored. Refusing to capture because there was nothing to close
    would be worse than capturing.
    """
    for sel in ("button[aria-label*='Close' i]",
                "button[aria-label*='Dismiss' i]",
                "cfc-panel button[aria-label*='close' i]"):
        try:
            for i in range(page.locator(sel).count()):
                el = page.locator(sel).nth(i)
                if el.is_visible():
                    el.click(timeout=3000)
                    page.wait_for_timeout(700)
        except Exception:
            continue
    park_cursor(page)
    settle(page)
    page.wait_for_timeout(1200)


def scroll_by(page, px: int) -> None:
    """Scroll the console's real scroll container, not the window.

    page.mouse.wheel() scrolls whatever is under the pointer, and the Cloud
    console puts its content in an inner element with its own overflow - so a
    wheel event over the page margin does nothing at all and the capture comes
    back identical to the unscrolled one. Looking like it worked is the
    problem: two different form sections silently become the same screenshot.

    Finds the tallest scrollable element and scrolls that, falling back to the
    window. Reports what it did so a no-op is visible rather than assumed.
    """
    moved = page.evaluate(
        """(px) => {
            const cands = [document.scrollingElement, document.body];
            for (const el of document.querySelectorAll('*')) {
                if (el.scrollHeight > el.clientHeight + 40) {
                    const st = getComputedStyle(el).overflowY;
                    if (st === 'auto' || st === 'scroll') cands.push(el);
                }
            }
            let best = null, bestH = 0;
            for (const el of cands) {
                if (!el) continue;
                const h = el.scrollHeight - el.clientHeight;
                if (h > bestH) { best = el; bestH = h; }
            }
            if (!best) return 0;
            const before = best.scrollTop;
            best.scrollTop = before + px;
            return best.scrollTop - before;
        }""",
        px,
    )
    page.wait_for_timeout(1500)
    if not moved:
        print("NOTE: --scroll-px moved nothing; the page may not be scrollable.")
    else:
        print("scrolled %d px" % moved)


def park_cursor(page) -> None:
    """Move the pointer somewhere harmless and wait for tooltips to fade.

    Closing the Learn drawer leaves the cursor wherever the close button was,
    which on the Cloud console is next to the account avatar. The avatar then
    shows an "Account: <name> (<email>)" tooltip, and it sits in the frame of
    every figure captured afterwards. The email is masked by the redaction
    pass, so what ships is a black bar in the corner of each screenshot --
    tidy enough to miss in review and wrong in every one of them.
    """
    try:
        page.mouse.move(8, 400)
        page.wait_for_timeout(900)
    except Exception:                                           # noqa: BLE001
        pass


def click_text(page, text: str, settle_ms: int = 6000) -> None:
    """Click the first visible element whose text contains `text`, then settle.

    Failure is loud rather than silent. A missed click produces a screenshot of
    the wrong view that still looks plausible — the unfiltered list rather than
    the filtered one — and that is far worse than no screenshot, because it gets
    published as evidence of something it does not show.
    """
    for sel in (f"button:has-text('{text}')", f"a:has-text('{text}')", f"text={text}"):
        try:
            el = page.locator(sel).first
            if el.count() and el.is_visible():
                el.click(timeout=10000)
                settle(page)
                page.wait_for_timeout(settle_ms)
                return
        except Exception:
            continue
    raise SystemExit(f"click-text: nothing visible matching {text!r} — refusing to capture the wrong view")


def expand_tree(page, rounds: int = 4) -> None:
    """Expand every collapsed row in the Manage resources tree.

    The page loads with folders collapsed, so a straight capture shows the org
    and its top-level folders and nothing beneath — hiding the nesting that a
    hierarchy screenshot exists to demonstrate.

    Looped rather than done once: expanding a folder reveals child folders that
    were not in the DOM before, and those start collapsed too. It stops early
    when a pass finds nothing left to click.

    Scoped to the table on purpose. A bare [aria-expanded="false"] selector also
    matches the console's left navigation, and clicking those navigates away from
    the page entirely — on 2026-08-21 it landed on org Settings and captured the
    wrong screen. Restricting to rows inside a table, and re-asserting the URL
    afterwards, keeps that from happening silently.
    """
    before = page.url
    for _ in range(rounds):
        toggles = page.locator('table [aria-expanded="false"], [role="treegrid"] [aria-expanded="false"]')
        n = toggles.count()
        if n == 0:
            break
        for i in range(n):
            try:
                toggles.nth(i).click(timeout=3000)
                page.wait_for_timeout(400)
            except Exception:
                pass  # row re-rendered under us; the next pass picks it up
        page.wait_for_timeout(1200)

    if page.url.split("?")[0] != before.split("?")[0]:
        sys.exit(
            f"REFUSING TO SAVE: expanding the tree navigated away.\n"
            f"  from: {before}\n"
            f"  to:   {page.url}"
        )


def redact(page, secrets: list[tuple[str, str]]) -> None:
    """Replace each identifier in every text node, and in value/title/aria attributes."""
    if not secrets:
        return
    page.evaluate(
        """([pairs, mask]) => {
            const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
            const nodes = [];
            while (walk.nextNode()) nodes.push(walk.currentNode);
            for (const n of nodes) {
                let v = n.nodeValue;
                for (const [needle] of pairs) if (v.includes(needle)) v = v.split(needle).join(mask);
                if (v !== n.nodeValue) n.nodeValue = v;
            }
            for (const el of document.querySelectorAll('[value],[title],[aria-label]')) {
                for (const attr of ['value', 'title', 'aria-label']) {
                    const cur = el.getAttribute(attr);
                    if (!cur) continue;
                    let v = cur;
                    for (const [needle] of pairs) if (v.includes(needle)) v = v.split(needle).join(mask);
                    if (v !== cur) el.setAttribute(attr, v);
                }
            }
            // Form controls render the `value` PROPERTY, not the attribute, and
            // the two are independent once the page has scripted the field. The
            // Cloud console's org Settings page puts the organization ID in a
            // read-only <input>, which the attribute pass above leaves untouched
            // and which innerText never sees — that combination leaked an org ID
            // to disk on 2026-08-21.
            for (const el of document.querySelectorAll('input, textarea')) {
                let v = el.value;
                if (typeof v !== 'string' || !v) continue;
                for (const [needle] of pairs) if (v.includes(needle)) v = v.split(needle).join(mask);
                if (v !== el.value) el.value = v;
            }
        }""",
        [secrets, MASK],
    )


def assert_gone(page, secrets: list[tuple[str, str]]) -> None:
    """Last line of defence: fail loudly rather than write a leaking PNG.

    Scans form-control values as well as innerText. innerText alone is not
    enough — it excludes <input> values, so a read-only field showing an
    organization ID passes an innerText check while rendering the ID in plain
    sight. That is exactly how a leak reached disk on 2026-08-21.
    """
    visible = page.evaluate(
        """() => {
            let s = document.body ? document.body.innerText : '';
            for (const el of document.querySelectorAll('input, textarea')) {
                if (typeof el.value === 'string') s += '\\n' + el.value;
                const a = el.getAttribute('value');
                if (a) s += '\\n' + a;
            }
            return s;
        }"""
    )
    for needle, label in secrets:
        if needle in visible:
            sys.exit(f"REFUSING TO SAVE: {label} still visible after redaction.")


def screenshot_via_cdp(page, out: Path) -> None:
    """Capture through the DevTools protocol rather than page.screenshot().

    page.screenshot() waits for the page to stop changing before it fires. The
    Cloud console never stops changing — it holds long-poll connections and
    repaints continuously — so the call hangs for its whole timeout and then
    fails having written nothing. `animations="disabled"` does not help, because
    the instability is network-driven repaint, not CSS animation.

    Page.captureScreenshot has no stability heuristic. It grabs the frame as it
    is, which is all a blog screenshot needs.
    """
    import base64

    client = page.context.new_cdp_session(page)
    try:
        result = client.send("Page.captureScreenshot", {"format": "png", "captureBeyondViewport": False})
        out.write_bytes(base64.b64decode(result["data"]))
    finally:
        try:
            client.detach()
        except Exception:
            pass


def clear_stale(out: Path) -> None:
    """Delete any previous file at this path before attempting a capture.

    Every guard in this script refuses to SAVE. None of them delete, so a refused
    run leaves the previous attempt's file sitting at the output path, with a
    fresh-looking timestamp from whenever it was written. The reviewer sees a
    file where they expected one and moves on.

    Removing it first makes a refusal visible as an absence, which is the only
    honest outcome of a capture that did not happen.
    """
    try:
        out.unlink()
    except FileNotFoundError:
        pass



def _refresh_hcp_session(path):
    """Best-effort: pull a fresh cookie from a running signed-in Chrome.

    HCP rotates _atlas_session_data as the live session is used, so a saved
    snapshot goes stale within the hour. Refreshing costs one CDP call.
    """
    if not path:
        return
    try:
        import sys as _sys, pathlib as _pl
        _sys.path.insert(0, str(_pl.Path(__file__).parent))
        from hcp_session import refresh_if_possible
        refresh_if_possible(path)
    except Exception:
        pass


def prepare_panel(page, steps):
    """Walk a form by accessible names. Never submit or click a generic button."""
    for step in steps:
        role, sep, arg = step.partition(":")
        name, assignment, value = arg.partition("=")
        if not sep or not name or role not in ("textbox", "radio", "combobox", "option", "checkbox"):
            raise ValueError("Use role:Exact name or textbox:Exact name=value")
        if (role == "textbox") != bool(assignment):
            raise ValueError("Only textboxes take a value")
        control = page.get_by_role(role, name=name, exact=True)
        control.wait_for(state="visible", timeout=10000)
        if role == "textbox":
            control.fill(value)
            control.blur()
            if control.input_value() != value:
                raise ValueError("The form did not retain the requested value")
        elif role in ("checkbox", "radio"):
            if not control.is_checked():
                control.click()
            if not control.is_checked():
                raise ValueError("The requested control was not selected")
        else:
            control.click()
    if steps:
        page.wait_for_timeout(1000)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("url")
    ap.add_argument("output_path")
    ap.add_argument("--panel", action="append", default=[],
                    help="Ordered non-submit form interaction, e.g. radio:Private or textbox:Zone name=wk17-private")
    ap.add_argument("--cdp", type=int, default=None, help="Port of the already-signed-in Chrome")
    ap.add_argument("--load-session", default=None, metavar="FILE",
                    help="Replay cookies exported by save_hcp_session.py. For HCP Terraform this "
                         "removes the need for --cdp and for signing in by hand.")
    ap.add_argument("--wait-ms", type=int, default=8000, help="Settle time after load")
    ap.add_argument("--height", type=int, default=1000)
    ap.add_argument("--width", type=int, default=1400)
    ap.add_argument("--goto-timeout", type=int, default=60000)
    ap.add_argument("--full-page", action="store_true")
    ap.add_argument("--color-scheme", default="light", choices=["light", "dark"],
                    help="Force the page's colour scheme so a figure set stays "
                         "consistent when the machine theme changes.")
    ap.add_argument("--reuse-tab", action="store_true",
                    help="Capture in a console tab that is already open and "
                         "signed in, instead of opening a new one. Some "
                         "console surfaces refuse a fresh tab even with the "
                         "same cookies.")
    ap.add_argument(
        "--scroll-px",
        type=int,
        default=0,
        help=(
            "Scroll the page down this many pixels before capturing. A console "
            "form is one long page and its sections are separate decisions a "
            "reader makes; without this every form slot would be the same shot "
            "of the top, or one unreadably tall full-page image."
        ),
    )
    ap.add_argument(
        "--dismiss-panels",
        action="store_true",
        help="Close console side panels (the Learn drawer) before capturing.",
    )
    ap.add_argument(
        "--click-text",
        action="append",
        default=[],
        help=(
            "Click the first clickable element whose text contains this string, "
            "then wait, then capture. The console's useful views are often behind "
            "a button rather than a URL — 'View dry-run policies' filters the "
            "list to the five that matter out of nearly two hundred, and there is "
            "no query parameter that does the same."
        ),
    )
    ap.add_argument(
        "--expand-tree",
        action="store_true",
        help=(
            "Click every collapsed row toggle before capturing. The Manage "
            "resources page loads with folders collapsed, which hides the very "
            "thing a hierarchy screenshot is meant to show."
        ),
    )
    args = ap.parse_args()

    secrets = secrets_from_env()
    if not secrets:
        print("NOTE: no GCP_* identifiers set, nothing will be masked.")

    out = Path(args.output_path)
    out.parent.mkdir(parents=True, exist_ok=True)

    _refresh_hcp_session(args.load_session)

    if not args.cdp and not args.load_session:
        raise SystemExit(
            "Give either --cdp <port> (attach to a signed-in Chrome) or "
            "--load-session <file> (replay a saved session). For HCP Terraform, "
            "run scripts/screenshots/save_hcp_session.py once and use --load-session.")

    with sync_playwright() as pw:
        if args.cdp:
            # Try IPv4 and IPv6 on the same port. Three labs share this machine
            # and all use 9222; on 2026-11-22 another session's Chrome held
            # 127.0.0.1 while this lab's capture profile was on [::1]. They are
            # separate listeners, so both start happily and connecting to the
            # wrong one fails with "Browser context management is not
            # supported" - which reads like the capture Chrome is broken.
            browser = None
            problems = []
            for host in ("127.0.0.1", "[::1]"):
                try:
                    b = pw.chromium.connect_over_cdp(f"http://{host}:{args.cdp}")
                    if b.contexts:
                        browser = b
                        break
                    problems.append(f"{host}: no browser context")
                    b.close()
                except Exception as exc:                        # noqa: BLE001
                    problems.append(f"{host}: {str(exc)[:70]}")
            if browser is None:
                sys.exit("Could not attach to the capture Chrome on port "
                         f"{args.cdp}:\n  " + "\n  ".join(problems))
            context = browser.contexts[0]
        else:
            # HCP Terraform needs no --cdp and no manual sign-in.
            #
            # It was believed for weeks that HCP auth is a memory-only session
            # cookie, so captures had to attach to a browser a human had signed
            # in by hand. Measured 2026-10-23 in the Azure lab: app.terraform.io
            # sets exactly ONE cookie, _atlas_session_data, and it is
            # PERSISTENT. Replaying it into a clean headless context loads the
            # workspace page fully authenticated.
            #
            # The session file is a CREDENTIAL: outside every repo, never
            # committed. Re-export it when a capture lands on the sign-in page.
            import json as _json
            from pathlib import Path as _Path
            _sess = _Path(args.load_session)
            if not _sess.is_file():
                raise SystemExit(
                    "--load-session file not found: %s. "
                    "Run scripts/screenshots/save_hcp_session.py first." % _sess)
            _cookies = _json.loads(_sess.read_text(encoding="utf-8")).get("cookies", [])
            if not _cookies:
                raise SystemExit("--load-session file has no cookies: %s" % _sess)
            browser = pw.chromium.launch(headless=True)
            context = browser.new_context(
                viewport={"width": args.width, "height": args.height},
                device_scale_factor=2,
            )
            context.add_cookies(_cookies)
            print("Replayed %d cookies from %s" % (len(_cookies), _sess))
        page = context.new_page()
        page.set_viewport_size({"width": args.width, "height": args.height})
        # Pin the colour scheme. The console follows prefers-color-scheme, so a
        # machine that flips to dark halfway through a week produces a figure
        # set that is half light and half dark - which reads as broken rather
        # than as two screenshots taken on different afternoons. Week 18 caught
        # this between figure 12 and figure 13.
        try:
            page.emulate_media(color_scheme=args.color_scheme)
        except Exception:                                       # noqa: BLE001
            pass
        try:
            # "load" never fires on the Cloud console — it holds long-poll
            # connections open indefinitely. domcontentloaded plus an explicit
            # settle is what actually works.
            clear_stale(out)
            page.goto(args.url, wait_until="domcontentloaded", timeout=args.goto_timeout)
            settle(page)
            page.wait_for_timeout(args.wait_ms)

            assert_not_a_login_page(page)
            assert_not_an_error_page(page)

            if args.dismiss_panels:
                dismiss_panels(page)

            if args.expand_tree:
                expand_tree(page)

            # Clicking happens BEFORE redaction, not after. A click can trigger a
            # fetch that repaints the table, and a repaint restores the original
            # text — so redacting first would put the identifiers back on screen
            # in the frame that gets saved.
            # Repeatable, and applied in order. Some views are two clicks deep:
            # the dry-run filter narrows nearly two hundred constraints to four,
            # and only then is the custom constraint's link on screen to open.
            for t in args.click_text:
                click_text(page, t)
            prepare_panel(page, args.panel)

            # Scrolling comes AFTER the clicks, not before. A click that
            # expands a collapsed section makes the page taller, and a scroll
            # that ran first is capped at the old height - which is how the
            # "Advanced configurations" figure came back showing the section
            # opening and cut off exactly where its contents began.
            if args.scroll_px:
                scroll_by(page, args.scroll_px)

            # Dismissed again, because a panel can open AFTER the clicks and the
            # pre-click pass cannot know about it. The Cloud Assist drawer opens
            # on its own on some pages and covers the right-hand third of the
            # window, which is exactly where the console puts detail panels — a
            # permissions table photographed behind it shows a Gemini advert and
            # none of the evidence the shot was taken for.
            if args.dismiss_panels:
                dismiss_panels(page)

            # Human addresses are discovered on the page rather than configured,
            # because they cannot be known in advance. The signed-in account is
            # rendered in an avatar tooltip and an aria-label on every console
            # page, and a shot framed around something else carries it anyway.
            #
            # Folding them into `secrets` rather than refusing outright is
            # deliberate: refusing would block every capture this lab takes,
            # since the console always shows who is signed in. They then go
            # through the same masking and the same post-hoc assertion as every
            # other identifier, so there is one code path to trust, not two.
            secrets = secrets + [(e, "account email") for e in human_emails_on_page(page)]

            redact(page, secrets)
            assert_gone(page, secrets)

            # Re-scan for addresses the masking pass could have revealed or
            # missed. assert_gone only proves the needles it was given are gone;
            # it cannot notice an address nobody thought to look for.
            if leftover := human_emails_on_page(page):
                sys.exit(
                    "REFUSING TO SAVE: a personal email address is still visible "
                    f"after redaction: {', '.join(leftover)}"
                )

            # One more dismissal pass, closest to the shot. The console raises
            # a satisfaction survey over the lower-right of the page on a timer
            # rather than on load, so a pass that runs early sees nothing and
            # the popup arrives in time to be photographed. Cheap to repeat;
            # a missing panel is not an error.
            if args.dismiss_panels:
                dismiss_panels(page)

            # Any click above can leave the pointer hovering a control, and the
            # console shows a tooltip under it. Parked here as well as in
            # dismiss_panels because this is the call closest to the shot, and
            # a tooltip raised by --click-text would otherwise survive.
            park_cursor(page)

            # Checked twice on purpose. A session can lapse and redirect between
            # the first check and the save, and the screenshot is what reaches
            # disk — so the guard that matters is the one closest to it.
            assert_not_a_login_page(page)
            assert_not_an_error_page(page)
            redact(page, secrets)
            assert_gone(page, secrets)
            if human_emails_on_page(page):
                sys.exit("REFUSING TO SAVE: visible email after final redaction")
            screenshot_via_cdp(page, out)
            masked = ", ".join(sorted({label for _, label in secrets})) or "nothing"
            print(f"Verified: masked {masked}")
            print(f"Saved: {out}")
        finally:
            # The browser belongs to the user. Close only the tab we opened.
            try:
                page.close()
            except Exception:
                pass


if __name__ == "__main__":
    main()
