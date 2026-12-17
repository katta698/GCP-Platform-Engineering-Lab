"""Offline checks. Never attach to a session or write screenshots."""
import sys
import unittest
from pathlib import Path
from unittest.mock import patch
from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parents[1]
sys.path.extend([str(root / "terraform"), str(root.parent / "scripts/screenshots")])
import probe
import check_plan
from server import answer
from capture_gcp import prepare_panel, redact, assert_gone


class Tests(unittest.TestCase):
    def test_collection_defaults(self):
        same = check_plan.same_attributes
        self.assertTrue(same([{"tags": None}], [{"tags": []}]))
        self.assertFalse(same({"tags": None}, {"tags": ["other"]}))
        self.assertFalse(same({"tags": None}, {}))
        self.assertFalse(same({"size": 10}, {"size": 20}))
        self.assertFalse(same(False, 0))
        self.assertFalse(same(None, False))

    def test_plan_scope(self):
        self.assertEqual([len(check_plan.inventory(i)) for i in range(8)],
                         [0, 8, 10, 11, 12, 14, 13, 14])
        rows = []
        for address in check_plan.inventory(1):
            kind = address.split(".")[0]
            data = dict(project="sandbox", name="wk17-producer", machine_type="e2-micro",
                        network_interface=[{}], source_ranges=["35.235.240.0/20"],
                        allow=[dict(protocol="tcp", ports=["22"])])
            rows.append(dict(address=address, type=kind, change=dict(actions=["create"], after=data)))
        plan = dict(resource_changes=rows, variables=dict(project_id=dict(value="sandbox"), stage=dict(value=1)))
        self.assertEqual(check_plan.check(plan, "sandbox", 1), (8, 0))
        with self.assertRaises(ValueError):
            check_plan.check(plan, "unrelated", 1)
        vm = next(r for r in rows if r["type"] == "google_compute_instance")
        vm["change"]["after"]["network_interface"][0]["access_config"] = [{}]
        with self.assertRaisesRegex(ValueError, "Public VM"):
            check_plan.check(plan, "sandbox", 1)

    def test_wire(self):
        with patch("probe.socket.socket") as ctor:
            sock = ctor.return_value.__enter__.return_value
            sock.recv.side_effect = lambda size: answer(sock.send.call_args.args[0])
            for host in ("before", "blocked", "after"):
                self.assertEqual(probe.query(host + ".corp.test"), ("NOERROR", [probe.SERVER]))
            self.assertFalse(answer(b"bad"))
            self.assertFalse(answer(sock.send.call_args.args[0].replace(b"after", b"other")))

    def test_panel(self):
        with sync_playwright() as pw:
            with pw.chromium.launch(channel="chrome", headless=True) as browser:
                page = browser.new_page()
                page.set_content("""<form onsubmit="document.title='submitted';return false">
                  <label><input type=radio onclick="document.querySelector('section').hidden=false">Private</label>
                  <section hidden><label>Zone name<input></label><label><input type=checkbox>Producer</label></section>
                  <button>Create</button></form>""")
                prepare_panel(page, ["radio:Private", "textbox:Zone name=wk17-private", "checkbox:Producer"])
                self.assertEqual(page.get_by_role("textbox").input_value(), "wk17-private")
                with self.assertRaises(ValueError):
                    prepare_panel(page, ["button:Create"])
                self.assertEqual(page.title(), "")
                secrets = [("wk17-private", "test field")]
                redact(page, secrets)
                assert_gone(page, secrets)
                self.assertNotIn("wk17-private", page.get_by_role("textbox").input_value())


if __name__ == "__main__":
    unittest.main()
