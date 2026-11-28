"""Run with python3 Tests/test_transfer.py from the CheckSub project directory."""
import base64
import hashlib
import sqlite3
import sys
import tempfile
import types
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "App"))
sys.modules.setdefault("checksub_network", types.SimpleNamespace(get_quote=lambda _: None))
import ledger
import transfer


class TransferTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.sender = self.root / "iPhone" / "ledger.sqlite3"
        self.receiver = self.root / "Mac" / "ledger.sqlite3"
        self.backup = self.root / "账本.sql"
        for path in (self.sender, self.receiver):
            ledger.initialize(path)
        with ledger.database(self.sender) as db:
            _, logo = ledger.create_custom_logo(db, {
                "en": "笔记", "zh": "", "mime": "image/svg+xml",
                "data": base64.b64encode(b'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect width="15" height="15"/></svg>').decode(),
            })
        with ledger.database(self.sender) as db:
            pay = ledger.save_payment(db, dict(kind="bank_card", network="VISA", last4="0009", notes="测试"))
            ledger.create_category(db, {"name": "未使用的类别"})
        with ledger.database(self.sender) as db:
            ledger.save_subscription(db, dict(name="Family's 方案", amount="123.45", currency="TWD",
                category="工具", cycle="custom_days", interval_days=45, renewal_date="2026-11-27",
                logo_id=logo["id"], notes="第一行;\r\n第二行 ' 好", payment_method_id=pay["id"],
                request_id="example-roundtrip-01",reminder_dates=["2026-11-29"]))
        with ledger.database(self.sender) as db:
            ledger.save_subscription(db, dict(name="预付课程", amount="40", currency="MOP", prepaid=True,
                include_in_bill=False, renewal_date="2026-10-03", end_date="2026-12-01"))
        transfer.export_sql(self.sender, self.backup)

    def snapshot(self, path):
        with ledger.database(path) as db:
            ledger.attach_library(db)
            return {name: list(map(tuple, db.execute(
                f"SELECT {','.join(cols)} FROM {transfer.target(name)} ORDER BY 1"))) for name,cols in transfer.COLUMNS.items()}

    def test_sql_is_readable_and_round_trips_both_ways(self):
        with sqlite3.connect(":memory:") as plain:
            plain.executescript(self.backup.read_text())
            self.assertEqual(plain.execute("select notes from subscriptions where id=1").fetchone()[0], "第一行;\r\n第二行 ' 好")
        baseline = self.snapshot(self.sender)
        for _ in range(2):
            transfer.restore(self.receiver, self.backup)
            self.assertEqual(baseline, self.snapshot(self.receiver))
        returned = self.root / "return.sql"
        transfer.export_sql(self.receiver, returned)
        self.assertEqual(self.backup.read_bytes(), returned.read_bytes())

    def test_rejects_damage_without_changing_either_database(self):
        transfer.restore(self.receiver, self.backup)
        baseline = self.snapshot(self.receiver)
        raw = self.backup.read_bytes()
        damaged = self.root / "damaged.sql"
        for contents in (b"not a backup",raw[:-40],raw.replace(b"VISA",b"OTHER",1)):
            damaged.write_bytes(contents)
            with self.assertRaises(ledger.Problem):
                transfer.restore(self.receiver, damaged)
            self.assertEqual(baseline, self.snapshot(self.receiver))

    def test_invalid_reference_rolls_back_and_existing_data_survives(self):
        original = self.snapshot(self.receiver)
        text = self.backup.read_bytes().split(transfer.FOOTER)[0]
        # A structurally valid file whose only payment method no longer matches the subscription.
        text = text.replace(b"INSERT INTO payment_methods VALUES(1,", b"INSERT INTO payment_methods VALUES(99,")
        damaged = self.root / "invalid-reference.sql"
        damaged.write_bytes(text + transfer.FOOTER + hashlib.sha256(text).hexdigest().encode() + b"\n")
        with self.assertRaises(ledger.Problem):
            transfer.restore(self.receiver, damaged)
        self.assertEqual(original, self.snapshot(self.receiver))

    def test_concurrent_exports_have_consistent_data(self):
        names = [self.root / ("export-%d.sql" % n) for n in range(3)]
        with ThreadPoolExecutor(3) as pool:
            list(pool.map(lambda path: transfer.export_sql(self.sender, path), names))
        self.assertTrue(all(path.read_bytes() == self.backup.read_bytes() for path in names))


if __name__ == "__main__":
    unittest.main()
