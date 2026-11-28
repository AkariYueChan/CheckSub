import hashlib
import sys
import tempfile
import types
import unittest
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "App"))
sys.modules.setdefault("checksub_network", types.SimpleNamespace(get_quote=lambda _: None))
import ledger
import transfer


class CalendarAndPaymentTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.path = self.root / "ledger.sqlite3"
        ledger.initialize(self.path)

    def subscribe(self, name, **changes):
        body = dict(name=name, amount="22", currency="TWD", cycle="monthly", renewal_date="2028-01-31")
        with ledger.database(self.path) as db:
            return ledger.save_subscription(db, body | changes)

    def events(self, month):
        with ledger.database(self.path) as db:
            return ledger.calendar_events(db, date.fromisoformat(month + "-01"))

    def test_month_rules_merge_and_privacy(self):
        self.subscribe("月付", end_date="2028-02-29", reminder_dates=["2028-02-29"], notes="私密备注")
        self.subscribe("自定", cycle="custom_days", interval_days=10, renewal_date="2028-02-01")
        self.subscribe("付清", prepaid=True, include_in_bill=False, renewal_date="2028-02-02", end_date="2028-02-19")
        self.subscribe("季付", cycle="quarterly", reminder_dates=["2028-02-23"])
        self.subscribe("年付", cycle="yearly")
        events = self.events("2028-02")
        self.assertEqual([(e["day"][-2:], e["title"]) for e in events], [
            ("01", "自定 · Charge"), ("11", "自定 · Charge"), ("19", "付清 · Expiration"), ("21", "自定 · Charge"),
            ("23", "季付 · Reminder"), ("29", "月付 · Charge, Expiration, Reminder")])
        self.assertTrue(all(set(e) == {"uid", "day", "title"} and len(e["uid"]) == 32 for e in events))
        self.assertEqual(len(set(e["uid"] for e in events)), 4)
        self.assertEqual(self.events("2027-12"), [])
        self.assertIn("季付 · Charge", [e["title"] for e in self.events("2028-04")])

    def test_wallet_can_omit_card_or_include_network_and_tail(self):
        with ledger.database(self.path) as db:
            plain = ledger.save_payment(db, dict(kind="apple_pay"))
            card = ledger.save_payment(db, dict(kind="apple_pay", network="VISA", last4="0042"))
            self.assertEqual(plain["last4"], "")
            self.assertEqual(card["last4"], "0042")
            with self.assertRaises(ledger.Problem):
                ledger.save_payment(db, dict(kind="apple_pay", last4="42"))
        self.subscribe("钱包订阅", payment_method_id=card["id"])
        before = self.events("2028-02")
        sql = self.root / "backup.sql"
        transfer.export_sql(self.path, sql)
        transfer.restore(self.path, sql)
        self.assertEqual(self.events("2028-02"), before)
        with ledger.database(self.path) as db:
            row = db.execute("SELECT p.kind,p.network,p.last4 FROM subscriptions s JOIN payment_methods p ON p.id=s.payment_method_id").fetchone()
            self.assertEqual(tuple(row), ("apple_pay", "VISA", "0042"))

    def test_version_six_migration_preserves_payment_ids_and_legacy_backup_identity(self):
        with ledger.database(self.path) as db:
            card = ledger.save_payment(db, dict(kind="bank_card", network="JCB"))
            discarded = ledger.save_payment(db, dict(kind="paypal"))
            db.execute("DELETE FROM payment_methods WHERE id=?", (discarded["id"],))
        self.subscribe("旧账本", payment_method_id=card["id"])
        with ledger.database(self.path) as db:
            db.execute("DROP TRIGGER assign_calendar_uid")
            db.execute("DROP INDEX subscriptions_calendar_uid")
            db.execute("ALTER TABLE subscriptions DROP COLUMN calendar_uid")
            db.execute("PRAGMA user_version=6")
        ledger.initialize(self.path)
        ledger.initialize(self.path)
        baseline = self.events("2028-02")
        with ledger.database(self.path) as db:
            self.assertEqual(db.execute("SELECT payment_method_id FROM subscriptions").fetchone()[0], card["id"])
            self.assertIsNone(db.execute("PRAGMA foreign_key_check").fetchone())
            self.assertGreater(ledger.save_payment(db, dict(kind="apple_pay"))["id"], discarded["id"])
        # A v1 file has the original subscription columns and checksum.
        lines = [transfer.schema(transfer.LEGACY_HEADER)]
        with ledger.database(self.path) as db:
            ledger.attach_library(db)
            for table, cols in transfer.COLUMNS.items():
                cols = [col for col in cols if col != "calendar_uid"]
                for row in db.execute(f"SELECT {','.join(cols)} FROM {transfer.target(table)}"):
                    lines.append(f"INSERT INTO {table} VALUES({','.join(map(transfer.literal, row))});\n".encode())
        body = b"".join(lines) + transfer.END
        sql = self.root / "legacy.sql"
        sql.write_bytes(body + transfer.FOOTER + hashlib.sha256(body).hexdigest().encode() + b"\n")
        transfer.restore(self.path, sql)
        self.assertEqual(baseline, self.events("2028-02"))
