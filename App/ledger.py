"""Subscription scheduling, persistence and reference-rate conversion."""
import base64
import binascii
import calendar
import hashlib
import json
import re
import sqlite3
import time
from contextlib import contextmanager
from datetime import date
from decimal import Decimal, InvalidOperation
from fractions import Fraction
from http.client import HTTPException
from pathlib import Path
from checksub_network import get_quote
from uuid import uuid4

from logo_store import APPLICATION_ID as LOGO_LIBRARY_ID, attach_library, prepare_library, subscription_plates
from logo_images import MAX_IMAGE, clean_png, clean_svg
from i18n import T, join as join_labels

ROOT = Path(__file__).resolve().parent
CURRENCIES = {
    "CNY": "Chinese yuan", "USD": "US dollar", "EUR": "Euro", "HKD": "Hong Kong dollar", "MOP": "Macanese pataca", "SGD": "Singapore dollar",
    "TWD": "New Taiwan dollar", "JPY": "Japanese yen", "GBP": "British pound", "AUD": "Australian dollar", "CAD": "Canadian dollar", "CHF": "Swiss franc",
    "NZD": "New Zealand dollar", "KRW": "South Korean won", "MYR": "Malaysian ringgit", "INR": "Indian rupee",
    "THB": "Thai baht", "SEK": "Swedish krona",
}
CYCLES = {"monthly": 1, "quarterly": 3, "yearly": 12}
LEGACY_FIELDS = ("name", "amount", "currency", "cycle", "renewal_date", "end_date", "category", "notes")
FIELDS = LEGACY_FIELDS + ("interval_days", "payment_method_id")
PAYMENT_KINDS = {"bank_card", "alipay", "wechat_pay", "gift_card", "paypal", "apple_pay"}
MOP_PER_HKD = Fraction("1.03")  # Monetary Authority of Macao's linked exchange rate.
QUOTED_CURRENCIES = tuple(code for code in CURRENCIES if code not in {"EUR", "MOP", "TWD"})
RATE_URL = "https://api.frankfurter.dev/v1/latest?base=EUR&symbols=" + ",".join(QUOTED_CURRENCIES)
TWD_RATE_URL = "https://api.frankfurter.dev/v2/rate/EUR/TWD"
RATE_SOURCE = "Frankfurter · ECB"


class Problem(Exception):
    def __init__(self, message, status=400):
        super().__init__(message)
        self.status = status


@contextmanager
def database(path):
    db = sqlite3.connect(path, uri=True, timeout=8)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA foreign_keys=ON")
    try:
        with db:
            yield db
    finally:
        db.close()


def initialize(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    with database(path) as db:
        if db.execute("PRAGMA application_id").fetchone()[0] == LOGO_LIBRARY_ID:
            raise Problem(T("Use --db to select the subscription ledger. Its icon library is linked automatically."))
        schema_version = db.execute("PRAGMA user_version").fetchone()[0]
        if schema_version > 7:
            raise Problem(T("Open this ledger in a newer version of CheckSub."))
        db.execute("PRAGMA journal_mode=WAL")
        db.executescript("""
            CREATE TABLE IF NOT EXISTS subscriptions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL, amount TEXT NOT NULL, currency TEXT NOT NULL,
                cycle TEXT NOT NULL, renewal_date TEXT NOT NULL, end_date TEXT,
                category TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
                version INTEGER NOT NULL DEFAULT 1
            );
            CREATE TABLE IF NOT EXISTS preferences (
                singleton INTEGER PRIMARY KEY CHECK(singleton=1), display_currency TEXT NOT NULL
            );
            INSERT OR IGNORE INTO preferences VALUES (1, 'CNY');
            CREATE TABLE IF NOT EXISTS exchange (
                singleton INTEGER PRIMARY KEY CHECK(singleton=1), date TEXT NOT NULL,
                rates TEXT NOT NULL, fetched_at INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS create_receipts (
                request_id TEXT PRIMARY KEY, fingerprint TEXT NOT NULL, subscription_id INTEGER NOT NULL
            );
        """)
        db.execute("CREATE TABLE IF NOT EXISTS logo_library_link (singleton INTEGER PRIMARY KEY CHECK(singleton=1), owner TEXT NOT NULL)")
        db.execute("INSERT OR IGNORE INTO logo_library_link VALUES(1,?)", (uuid4().hex,))
        # A retry after interruption must identify the same companion file.
        db.commit()
        # Replacing the referenced payment table requires disabling FK actions before
        # BEGIN. The migration checks all references before committing the new schema.
        if schema_version < 7:
            db.execute("PRAGMA foreign_keys=OFF")
        migrate(db, path)
        db.commit()
        db.execute("PRAGMA foreign_keys=ON")
        seed = json.loads((ROOT / "rates.json").read_text(), parse_float=Decimal)
        today = date.today().isoformat()
        if seed["date"] <= today and not db.execute("SELECT 1 FROM exchange").fetchone():
            save_ecb_quotes(db, seed, 0)
        if seed["twd"]["date"] <= today and not db.execute("SELECT 1 FROM currency_quotes WHERE currency='TWD'").fetchone():
            save_twd_quote(db, seed["twd"], 0)


def migrate(db, path):
    db.execute("BEGIN IMMEDIATE")
    version = db.execute("PRAGMA user_version").fetchone()[0]
    if version > 7:
        raise Problem(T("Open this ledger in a newer version of CheckSub."))
    if version < 2:
        migrate_billing_fields(db)
    if version < 3:
        db.execute("""
            CREATE TABLE subscription_reminders (
                subscription_id INTEGER NOT NULL REFERENCES subscriptions(id) ON DELETE CASCADE,
                remind_on TEXT NOT NULL, PRIMARY KEY(subscription_id, remind_on)
            ) WITHOUT ROWID
        """)
        db.execute("""
            CREATE TABLE currency_quotes (
                currency TEXT PRIMARY KEY, date TEXT NOT NULL, rate TEXT NOT NULL, fetched_at INTEGER NOT NULL
            )
        """)
    if version < 4:
        db.execute("ALTER TABLE subscriptions ADD COLUMN logo_id TEXT")
    if version < 5:
        db.execute("CREATE INDEX subscriptions_logo ON subscriptions(logo_id) WHERE logo_id IS NOT NULL")
    owner = db.execute("SELECT owner FROM logo_library_link WHERE singleton=1").fetchone()[0]
    prepare_library(path, db, owner, version)
    if version == 5:
        db.execute("DROP TABLE main.custom_logos")
    if version < 6:
        db.execute("ALTER TABLE subscriptions ADD COLUMN prepaid INTEGER NOT NULL DEFAULT 0 CHECK(prepaid IN (0,1) AND (prepaid=0 OR (end_date IS NOT NULL AND end_date>=renewal_date AND cycle='monthly' AND interval_days IS NULL)))")
        db.execute("ALTER TABLE subscriptions ADD COLUMN include_in_bill INTEGER NOT NULL DEFAULT 1 CHECK(include_in_bill IN (0,1) AND (prepaid=1 OR include_in_bill=1))")
    if 2 <= version < 7:
        counter = db.execute("SELECT seq FROM sqlite_sequence WHERE name='payment_methods'").fetchone()
        create_payments_table(db, "payment_methods_v7")
        db.execute("INSERT INTO payment_methods_v7 SELECT * FROM payment_methods")
        db.execute("DROP TABLE payment_methods")
        db.execute("ALTER TABLE payment_methods_v7 RENAME TO payment_methods")
        if counter:
            db.execute("DELETE FROM sqlite_sequence WHERE name='payment_methods'")
            db.execute("INSERT INTO sqlite_sequence(name,seq) VALUES ('payment_methods',?)", (counter[0],))
    if version < 7:
        db.execute("ALTER TABLE subscriptions ADD COLUMN calendar_uid TEXT")
        for row in db.execute("SELECT id,name,renewal_date FROM subscriptions"):
            db.execute("UPDATE subscriptions SET calendar_uid=? WHERE id=?", (legacy_calendar_uid(row), row["id"]))
        db.execute("CREATE UNIQUE INDEX subscriptions_calendar_uid ON subscriptions(calendar_uid)")
        db.execute("""CREATE TRIGGER assign_calendar_uid AFTER INSERT ON subscriptions
                      WHEN NEW.calendar_uid IS NULL BEGIN
                        UPDATE subscriptions SET calendar_uid=lower(hex(randomblob(16))) WHERE id=NEW.id;
                      END""")
        if db.execute("PRAGMA main.foreign_key_check").fetchone():
            raise sqlite3.IntegrityError(T("Payment method references could not be verified."))
        db.execute("PRAGMA user_version=7")


def legacy_calendar_uid(row):
    # v1 backups have no event identifier. Migrating and re-importing the same row
    # must produce the same identifier, including on a second Mac.
    data = json.dumps([row["id"], row["name"], row["renewal_date"]], ensure_ascii=False).encode()
    return hashlib.sha256(data).hexdigest()[:32]


def create_payments_table(db, table):
    db.execute(f"""
        CREATE TABLE {table} (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL CHECK(kind IN ('bank_card','alipay','wechat_pay','gift_card','paypal','apple_pay')),
            label TEXT NOT NULL DEFAULT '', network TEXT NOT NULL DEFAULT '',
            last4 TEXT NOT NULL DEFAULT '' CHECK(last4='' OR last4 GLOB '[0-9][0-9][0-9][0-9]'),
            notes TEXT NOT NULL DEFAULT '', version INTEGER NOT NULL DEFAULT 1,
            CHECK(kind!='bank_card' OR length(network)>0),
            UNIQUE(kind,label,network,last4,notes)
        )
    """)


def migrate_billing_fields(db):
    create_payments_table(db, "payment_methods")
    db.execute("""
        ALTER TABLE subscriptions ADD COLUMN interval_days INTEGER CHECK (
            (cycle IN ('monthly','quarterly','yearly') AND interval_days IS NULL)
            OR (cycle='custom_days' AND typeof(interval_days)='integer' AND interval_days BETWEEN 1 AND 36500)
        )
    """)
    db.execute("ALTER TABLE subscriptions ADD COLUMN payment_method_id INTEGER REFERENCES payment_methods(id) ON DELETE RESTRICT")
    db.execute("CREATE INDEX subscriptions_payment ON subscriptions(payment_method_id)")
    db.execute("CREATE TABLE categories (name TEXT PRIMARY KEY COLLATE NOCASE)")
    db.execute("INSERT OR IGNORE INTO categories SELECT trim(category) FROM subscriptions WHERE trim(category)!='' ORDER BY id")
    for event, suffix in (("INSERT", "insert"), ("UPDATE OF category", "edit")):
        db.execute(f"""
            CREATE TRIGGER remember_category_{suffix} AFTER {event} ON subscriptions
            WHEN trim(NEW.category)!=''
            BEGIN
                INSERT INTO categories(name) VALUES(trim(NEW.category)) ON CONFLICT(name) DO NOTHING;
            END
        """)


def digits(code):
    return 0 if code in {"JPY", "KRW"} else 2


def valid_date(value, label):
    if isinstance(value, str) and re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", value):
        try:
            return date.fromisoformat(value)
        except ValueError:
            pass
    raise Problem(T("Enter a valid {label}.", label=T(label)))


def selected_month(value, today):
    if value is None:
        return today.replace(day=1)
    return valid_date(value + "-01", "month")


def clean_text(data, key, label, maximum, required=False):
    value = data.get(key, "")
    if not isinstance(value, str):
        raise Problem(T("Enter text for {label}.", label=T(label)))
    value = value.strip()
    if required and not value:
        raise Problem(T("Enter the {label}.", label=T(label)))
    if len(value) > maximum or re.search(r"[\x00\ud800-\udfff]", value):
        raise Problem(T("Use up to {maximum} valid characters for {label}.", maximum=maximum, label=T(label)))
    return value


def currency(code):
    if not isinstance(code, str) or code not in CURRENCIES:
        raise Problem(T("Choose a supported currency."))
    return code


def validate_subscription(data):
    name = clean_text(data, "name", "subscription name", 80, True)
    code = currency(data.get("currency"))
    cycle = data.get("cycle")
    if not isinstance(cycle, str) or (cycle not in CYCLES and cycle != "custom_days"):
        raise Problem(T("Choose a billing cycle."))
    interval = None
    if cycle == "custom_days":
        interval = data.get("interval_days")
        if type(interval) is not int or not 1 <= interval <= 36500:
            raise Problem(T("Enter a whole number of days from 1 to 36,500."))
    raw_amount = str(data.get("amount", "")).strip()
    if not re.fullmatch(r"[0-9]{1,10}(\.[0-9]{1,2})?", raw_amount):
        raise Problem(T("Enter a nonnegative amount with up to 10 digits before the decimal point and two after it."))
    amount = Decimal(raw_amount)
    unit = Decimal(1).scaleb(-digits(code))
    if amount != amount.quantize(unit):
        raise Problem(T("Enter a whole amount for {code}.", code=code))
    anchor_label = "payment date" if data.get("prepaid") else "first charge date"
    anchor = valid_date(data.get("renewal_date"), anchor_label)
    end = data.get("end_date")
    if data.get("prepaid") and not end:
        raise Problem(T("Set an end date for a prepaid subscription."))
    if end not in (None, ""):
        if valid_date(end, "end date") < anchor:
            raise Problem(T("The end date must be on or after the {anchor_label}.", anchor_label=T(anchor_label)))
    method_id = data.get("payment_method_id")
    if method_id is not None and (type(method_id) is not int or not 0 < method_id < 2**63):
        raise Problem(T("Choose a valid payment method."))
    return (name, format(amount.quantize(unit), "f"), code, cycle, anchor.isoformat(), end or None,
            clean_text(data, "category", "category", 40), clean_text(data, "notes", "notes", 1000),
            interval, method_id)


def save_reminders(db, item_id, dates):
    if dates is None:  # An earlier client omitted this field on edit.
        return
    db.execute("DELETE FROM subscription_reminders WHERE subscription_id=?", (item_id,))
    db.executemany("INSERT INTO subscription_reminders(subscription_id, remind_on) VALUES (?, ?)",
                   ((item_id, day) for day in dates))


def custom_logo_entry(row):
    return dict(id=row["id"], en=row["en"], zh=row["zh"], aliases=[], custom=True, url="/custom-logos/" + row["id"])


def create_custom_logo(db, data):
    en = clean_text(data, "en", "icon name", 80, required=True)
    zh = clean_text(data, "zh", "Chinese name", 80)
    mime, encoded = data.get("mime"), data.get("data")
    if mime not in ("image/svg+xml", "image/png") or not isinstance(encoded, str) or not encoded:
        raise Problem(T("Choose a valid SVG or bitmap image."))
    if len(encoded) > (MAX_IMAGE + 2) // 3 * 4:
        raise Problem(T("Choose an icon no larger than 1 MiB."), 413)
    try:
        raw = base64.b64decode(encoded, validate=True)
    except (ValueError, binascii.Error) as exc:
        raise Problem(T("The icon file has an invalid encoding.")) from exc
    if len(raw) > MAX_IMAGE:
        raise Problem(T("Choose an icon no larger than 1 MiB."), 413)
    try:
        image = clean_svg(raw) if mime == "image/svg+xml" else clean_png(raw)
    except (ValueError, OverflowError) as exc:
        raise Problem(T("The icon could not be read. Export it as a PNG or choose another file.")) from exc
    digest = hashlib.sha256(image).hexdigest()
    attach_library(db)
    if not db.in_transaction:
        db.execute("BEGIN IMMEDIATE")
    cur = db.execute("""
        INSERT INTO icons.custom_logos(id,en,zh,mime,digest,image) VALUES (?,?,?,?,?,?)
        ON CONFLICT(en,zh,digest) DO NOTHING
    """, ("custom-" + uuid4().hex, en, zh, mime, digest, image))
    row = db.execute("SELECT id,en,zh FROM icons.custom_logos WHERE en=? AND zh=? AND digest=?", (en, zh, digest)).fetchone()
    return (201 if cur.rowcount else 200), custom_logo_entry(row)


def delete_custom_logo(db, key):
    attach_library(db)
    db.execute("BEGIN IMMEDIATE")
    if db.execute("SELECT 1 FROM subscriptions WHERE logo_id=? LIMIT 1", (key,)).fetchone():
        raise Problem(T("Change this icon on the subscriptions that use it before deleting it."), 409)
    if not db.execute("DELETE FROM icons.custom_logos WHERE id=?", (key,)).rowcount:
        raise Problem(T("This custom icon has already been deleted."), 404)


def save_subscription(db, data, item_id=None):
    if data.get("logo_id") is not None:
        attach_library(db)
    if not db.in_transaction:
        db.execute("BEGIN IMMEDIATE")
    data = dict(data)
    if item_id is not None:
        old = db.execute("SELECT payment_method_id,prepaid,include_in_bill FROM subscriptions WHERE id=?", (item_id,)).fetchone()
        if old:
            data.setdefault("payment_method_id", old["payment_method_id"])
            data.setdefault("prepaid", bool(old["prepaid"]))
            data.setdefault("include_in_bill", bool(old["include_in_bill"]))
    prepaid = data.get("prepaid", False)
    included = data.get("include_in_bill", True)
    if type(prepaid) is not bool or type(included) is not bool:
        raise Problem(T("The prepaid and billing options must be true or false."))
    if prepaid:
        data.update(cycle="monthly", interval_days=None)
    else:
        included = True
    values = validate_subscription(data)
    fields = FIELDS + ("prepaid", "include_in_bill")
    stored_values = values + (int(prepaid), int(included))
    logo_id = data.get("logo_id")
    if "logo_id" in data:
        if logo_id is not None:
            if isinstance(logo_id, str) and re.fullmatch(r"custom-[a-f0-9]{32}", logo_id):
                if not db.execute("SELECT 1 FROM icons.custom_logos WHERE id=?", (logo_id,)).fetchone():
                    raise Problem(T("This custom icon was deleted. Choose another icon."), 409)
            elif not isinstance(logo_id, str) or not db.execute("SELECT 1 FROM icons.brands WHERE id=?", (logo_id,)).fetchone():
                raise Problem(T("Choose an icon from the library or restore the default."))
        fields += ("logo_id",)
        stored_values += (logo_id,)
    dates = None
    if "reminder_dates" in data:
        raw_dates = data["reminder_dates"]
        if not isinstance(raw_dates, list):
            raise Problem(T("Provide a list of reminder dates."))
        dates = sorted({valid_date(day, "reminder date").isoformat() for day in raw_dates})
    if item_id is None:
        request_id = data.get("request_id")
        if request_id is not None:
            if not isinstance(request_id, str) or not re.fullmatch(r"[A-Za-z0-9_-]{16,100}", request_id):
                raise Problem(T("The request could not be identified. Reopen the form."))
            fingerprint_values = values[:len(LEGACY_FIELDS)] if values[-2:] == (None, None) else values
            if prepaid:
                fingerprint_values += ({"prepaid": True, "include_in_bill": included},)
            if dates:
                fingerprint_values += (dates,)
            if logo_id is not None:
                fingerprint_values += ({"logo_id": logo_id},)
            fingerprint = hashlib.sha256(json.dumps(fingerprint_values).encode()).hexdigest()
            receipt = db.execute("SELECT * FROM create_receipts WHERE request_id=?", (request_id,)).fetchone()
            if receipt:
                if receipt["fingerprint"] != fingerprint:
                    raise Problem(T("The submitted details have changed. Reopen the form."), 409)
                return {"id": receipt["subscription_id"], "version": 1}
        validate_method_link(db, values[-1])
        placeholders = ", ".join("?" for _ in fields)
        cursor = db.execute(f"INSERT INTO subscriptions ({', '.join(fields)}) VALUES ({placeholders})", stored_values)
        save_reminders(db, cursor.lastrowid, dates)
        if request_id is not None:
            db.execute("INSERT INTO create_receipts VALUES (?,?,?)", (request_id, fingerprint, cursor.lastrowid))
        return {"id": cursor.lastrowid, "version": 1}
    version = expected_version(data)
    validate_method_link(db, values[-1])
    columns = ", ".join(f"{field}=?" for field in fields)
    cursor = db.execute(f"UPDATE subscriptions SET {columns}, version=version+1 WHERE id=? AND version=?",
                        stored_values + (item_id, version))
    check_mutation(db, cursor, item_id)
    save_reminders(db, item_id, dates)
    return {"id": item_id, "version": version + 1}


def validate_method_link(db, method_id):
    if method_id is not None and not db.execute("SELECT 1 FROM payment_methods WHERE id=?", (method_id,)).fetchone():
        raise Problem(T("This payment method no longer exists. Choose another one."), 409)


def create_category(db, data):
    name = clean_text(data, "name", "category name", 40, required=True)
    cursor = db.execute("INSERT INTO categories(name) VALUES(?) ON CONFLICT(name) DO NOTHING", (name,))
    stored = db.execute("SELECT name FROM categories WHERE name=?", (name,)).fetchone()
    return {"name": stored["name"], "created": cursor.rowcount == 1}


def delete_category(db, data):
    name = clean_text(data, "name", "category name", 40, required=True)
    expected = data.get("expected_count")
    if type(expected) is not int or expected < 0:
        raise Problem(T("Check how many subscriptions use this category."))
    if not db.in_transaction:
        db.execute("BEGIN IMMEDIATE")
    stored = db.execute("SELECT name FROM categories WHERE name=?", (name,)).fetchone()
    if stored is None:
        raise Problem(T("This category no longer exists. Choose another one."), 404)

    # Match the normalization used to populate the category table during migration.
    matches = "trim(category) COLLATE NOCASE=?"
    rows = db.execute(f"SELECT id, version FROM subscriptions WHERE {matches} ORDER BY id", (name,)).fetchall()
    if len(rows) != expected:
        raise Problem(T("The number of subscriptions in this category changed. Review it before deleting."), 409)
    db.execute(f"UPDATE subscriptions SET category='', version=version+1 WHERE {matches}", (name,))
    db.execute("DELETE FROM categories WHERE name=?", (name,))
    updated = [{"id": row["id"], "previous_version": row["version"], "version": row["version"] + 1}
               for row in rows]
    return {"name": stored["name"], "affected_count": len(updated), "updated_subscriptions": updated}


def validate_payment(data):
    kind = data.get("kind")
    if not isinstance(kind, str) or kind not in PAYMENT_KINDS:
        raise Problem(T("Choose a payment method type."))
    label = clean_text(data, "label", "payment method name", 60)
    network = clean_text(data, "network", "card network", 40, required=kind == "bank_card")
    last4 = clean_text(data, "last4", "card ending", 4)
    if last4 and not re.fullmatch(r"[0-9]{4}", last4):
        raise Problem(T("Enter the last four digits of the card, such as 0086."))
    notes = clean_text(data, "notes", "payment notes", 300)
    return kind, label, network, last4, notes


def check_method_version(db, item_id, data):
    version = expected_version(data)
    row = db.execute("SELECT version FROM payment_methods WHERE id=?", (item_id,)).fetchone()
    if row is None:
        raise Problem(T("This payment method was deleted. Refresh and try again."), 404)
    if version != row[0]:
        raise Problem(T("This payment method changed in another window. Refresh and try again."), 409)


def save_payment(db, data, item_id=None):
    values = validate_payment(data)
    if not db.in_transaction:
        db.execute("BEGIN IMMEDIATE")
    existing = db.execute("""
        SELECT * FROM payment_methods WHERE kind=? AND label=? AND network=? AND last4=? AND notes=?
    """, values).fetchone()
    if item_id is None:
        if existing:
            return dict(existing)
        created = db.execute("INSERT INTO payment_methods(kind,label,network,last4,notes) VALUES (?,?,?,?,?)", values)
        item_id = created.lastrowid
    else:
        check_method_version(db, item_id, data)
        if existing and existing["id"] != item_id:
            raise Problem(T("An identical payment method already exists. Select it from the list."), 409)
        db.execute("UPDATE payment_methods SET kind=?,label=?,network=?,last4=?,notes=?,version=version+1 WHERE id=?",
                   values + (item_id,))
    return dict(db.execute("SELECT * FROM payment_methods WHERE id=?", (item_id,)).fetchone())


def delete_payment(db, item_id, data):
    if not db.in_transaction:
        db.execute("BEGIN IMMEDIATE")
    check_method_version(db, item_id, data)
    used = db.execute("SELECT count(*) FROM subscriptions WHERE payment_method_id=?", (item_id,)).fetchone()[0]
    if used:
        raise Problem(T("Change or clear the payment method on each linked subscription before deleting it ({used} linked).", used=used), 409)
    db.execute("DELETE FROM payment_methods WHERE id=?", (item_id,))


def expected_version(data):
    version = data.get("version")
    if type(version) is not int or not 0 < version < 2**63:
        raise Problem(T("The record version is missing or invalid. Refresh and try again."))
    return version


def check_mutation(db, cursor, item_id):
    if cursor.rowcount:
        return
    if db.execute("SELECT 1 FROM subscriptions WHERE id=?", (item_id,)).fetchone():
        raise Problem(T("This subscription changed in another window. Refresh and try again."), 409)
    raise Problem(T("This subscription was deleted. Refresh the list."), 404)


def delete_subscription(db, item_id, data):
    cursor = db.execute("DELETE FROM subscriptions WHERE id=? AND version=?", (item_id, expected_version(data)))
    check_mutation(db, cursor, item_id)


def quote_date(value):
    published = valid_date(value, "exchange rate date")
    if published > date.today():
        raise ValueError("future exchange rate")
    return published.isoformat()


def quote_rate(value):
    rate = Decimal(str(value))
    if not rate.is_finite() or not Decimal("0.000001") <= rate <= Decimal("1000000"):
        raise ValueError("invalid exchange rate")
    return str(rate)


def unpack_rates(payload):
    if payload["base"] != "EUR" or Decimal(str(payload["amount"])) != 1:
        raise ValueError("unexpected base")
    rates = {"EUR": "1"}
    for code in QUOTED_CURRENCIES:
        rates[code] = quote_rate(payload["rates"][code])
    return quote_date(payload["date"]), rates


def save_ecb_quotes(db, payload, fetched_at):
    published, rates = unpack_rates(payload)
    return db.execute("""
        INSERT INTO exchange(singleton, date, rates, fetched_at) VALUES (1, ?, ?, ?)
        ON CONFLICT(singleton) DO UPDATE SET
            date=excluded.date, rates=excluded.rates, fetched_at=excluded.fetched_at
        WHERE exchange.date<=excluded.date
    """, (published, json.dumps(rates), fetched_at)).rowcount


def save_twd_quote(db, payload, fetched_at):
    if payload["base"] != "EUR" or payload["quote"] != "TWD":
        raise ValueError("unexpected TWD pair")
    return db.execute("""
        INSERT INTO currency_quotes(currency, date, rate, fetched_at) VALUES ('TWD', ?, ?, ?)
        ON CONFLICT(currency) DO UPDATE SET
            date=excluded.date, rate=excluded.rate, fetched_at=excluded.fetched_at
        WHERE currency_quotes.date<=excluded.date
    """, (quote_date(payload["date"]), quote_rate(payload["rate"]), fetched_at)).rowcount


def refresh_rates(path):
    failed = []
    for label, url, save in (("ECB", RATE_URL, save_ecb_quotes), ("New Taiwan dollar", TWD_RATE_URL, save_twd_quote)):
        try:
            payload = json.loads(get_quote(url), parse_float=Decimal)
            with database(path) as db:
                if not save(db, payload, int(time.time())):
                    failed.append(label)
        except (OSError, HTTPException, ValueError, KeyError, TypeError, InvalidOperation, Problem):
            failed.append(label)
    if failed:
        raise Problem(T("{failed} rates could not be refreshed. Cached rates are still in use.", failed=join_labels([T(label) for label in failed])), 503)


def charge_date(subscription, month):
    if subscription.get("prepaid"):
        paid = subscription["renewal_date"]
        return paid if subscription["include_in_bill"] and paid[:7] == month.isoformat()[:7] else None
    anchor = date.fromisoformat(subscription["renewal_date"])
    elapsed = (month.year - anchor.year) * 12 + month.month - anchor.month
    if elapsed < 0 or elapsed % CYCLES[subscription["cycle"]]:
        return None
    last_day = calendar.monthrange(month.year, month.month)[1]
    due = month.replace(day=min(anchor.day, last_day)).isoformat()
    if subscription["end_date"] and due > subscription["end_date"]:
        return None
    return due


def calendar_events(db, month):
    """One all-day event per subscription and day, using the billing engine's actual dates."""
    db.execute("BEGIN")
    first = month.replace(day=1).isoformat()
    last = month.replace(day=calendar.monthrange(month.year, month.month)[1]).isoformat()
    reminders = {}
    for row in db.execute("SELECT subscription_id,remind_on FROM subscription_reminders WHERE remind_on BETWEEN ? AND ?", (first, last)):
        reminders.setdefault(row["subscription_id"], []).append(row["remind_on"])
    events = []
    for row in db.execute("SELECT id,calendar_uid,name,cycle,interval_days,renewal_date,end_date,prepaid,include_in_bill FROM subscriptions"):
        sub = dict(row)
        days = {day: [T("Prepaid" if sub["prepaid"] else "Charge")] for day in charge_dates(sub, month)}
        end = sub["end_date"]
        if end and first <= end <= last:
            days.setdefault(end, []).append(T("Expiration"))
        for day in reminders.get(sub["id"], []):
            days.setdefault(day, []).append(T("Reminder"))
        for day, kinds in days.items():
            events.append(dict(uid=sub["calendar_uid"], day=day, title=sub["name"] + " · " + join_labels(kinds)))
    return sorted(events, key=lambda event: (event["day"], event["title"], event["uid"]))


def next_charge(subscription, today):
    if subscription.get("prepaid"):
        return None
    if subscription["cycle"] == "custom_days":
        ordinal = next_custom_ordinal(subscription, today)
        last = date.fromisoformat(subscription["end_date"]) if subscription["end_date"] else date.max
        return date.fromordinal(ordinal).isoformat() if ordinal <= last.toordinal() else None
    anchor = date.fromisoformat(subscription["renewal_date"])
    first = (anchor.year - 1) * 12 + anchor.month - 1
    current = (today.year - 1) * 12 + today.month - 1
    step = CYCLES[subscription["cycle"]]
    candidate = first + max(0, (current - first) // step) * step
    for index in (candidate, candidate + step):
        year, month = divmod(index, 12)
        if year >= date.max.year:
            return None
        due = charge_date(subscription, date(year + 1, month + 1, 1))
        if due and due >= today.isoformat():
            return due
    return None


def next_custom_ordinal(subscription, start):
    anchor = date.fromisoformat(subscription["renewal_date"]).toordinal()
    days = subscription["interval_days"]
    elapsed = max(0, start.toordinal() - anchor)
    return anchor + ((elapsed + days - 1) // days) * days


def charge_dates(subscription, month):
    if subscription["cycle"] != "custom_days":
        due = charge_date(subscription, month)
        return [due] if due else []
    first = next_custom_ordinal(subscription, month.replace(day=1))
    last = month.replace(day=calendar.monthrange(month.year, month.month)[1])
    if subscription["end_date"]:
        last = min(last, date.fromisoformat(subscription["end_date"]))
    return [date.fromordinal(day).isoformat()
            for day in range(first, last.toordinal() + 1, subscription["interval_days"])]


def convert(amount, original, display, rates):
    value = Fraction(amount)
    # Use the same HKD quote for live, bundled and older cached rate tables.
    if original == "MOP":
        original = "HKD"
        value /= MOP_PER_HKD
    if display == "MOP":
        display = "HKD"
        value *= MOP_PER_HKD
    if original != display and value:
        if not rates.get(original) or not rates.get(display):
            return None
        value *= Fraction(rates[display]) / Fraction(rates[original])
    return value


def rounded_result(value, places):
    """Format an exact nonnegative value, rounding half up only at output."""
    scale = 10 ** places
    units, remainder = divmod(value.numerator * scale, value.denominator)
    if 2 * remainder >= value.denominator:
        units += 1
    if not places:
        return str(units)
    integer, fraction = divmod(units, scale)
    return f"{integer}.{fraction:0{places}d}"


def category_breakdown(amounts, total, places):
    ordered = sorted(amounts.items(), key=lambda item: (-item[1], item[0]))
    return [dict(name=name, amount=rounded_result(value, places), fraction=float(value / total),
                 percent=rounded_result(value * 100 / total, 2)) for name, value in ordered]


def demo_records(today):
    # Anchor the sample to this month to keep a fresh, clearly separate demo.
    specs = [
        ("Apple Music", "11.00", "CNY", "monthly", 3, "Music", "apple-music"),
        ("iCloud+", "21.00", "CNY", "monthly", 9, "Cloud storage", "icloud"),
        ("Figma", "45.00", "USD", "quarterly", 16, "Design", "figma"),
        ("Notion", "96.00", "USD", "yearly", 22, "Productivity", "notion"),
        ("Netflix", "98.00", "HKD", "monthly", 27, "Entertainment", "netflix"),
    ]
    records = []
    for index, (name, amount, code, cycle, day, category, logo_id) in enumerate(specs, 1):
        anchor = today.replace(year=today.year - 1, day=day)
        records.append(dict(id=index, name=name, amount=amount, currency=code, cycle=cycle,
                            renewal_date=anchor.isoformat(), end_date=None, category=T(category), notes="", version=1,
                            logo_id=logo_id))
    records.append(dict(id=6, name=T("Coffee bean delivery"), amount="65.00", currency="CNY", cycle="custom_days",
                        interval_days=45, renewal_date=today.replace(day=13).isoformat(), end_date=None,
                        category=T("Lifestyle"), notes="", version=1, logo_id=None))
    return records


def demo_payments():
    samples = [
        ("bank_card", "Everyday Visa", "VISA", "1024", ""),
        ("alipay", "Alipay", "UnionPay", "0808", ""),
        ("paypal", "PayPal", "Mastercard", "0058", "Charged to linked Mastercard"),
        ("gift_card", "Account balance", "", "", ""),
        ("wechat_pay", "WeChat Pay", "", "", "WeChat balance"),
    ]
    return [dict(id=i, kind=kind, label=T(label), network=network, last4=last4, notes=T(notes), version=1)
            for i, (kind, label, network, last4, notes) in enumerate(samples, 1)]


def quote_status(row, today):
    if row is None:
        return "missing"
    recent_fetch = time.time() - row["fetched_at"] < 86400
    recent_date = (today - date.fromisoformat(row["date"])).days <= 4
    return "current" if recent_fetch and recent_date else "cached"


def dashboard(db, month, demo=False, today=None):
    today = today or date.today()
    # Keep the preferences, rates and subscription list in one read snapshot.
    db.execute("BEGIN")
    display = db.execute("SELECT display_currency FROM preferences WHERE singleton=1").fetchone()[0]
    fx = db.execute("SELECT * FROM exchange WHERE singleton=1").fetchone()
    rates = json.loads(fx["rates"]) if fx else {"EUR": "1"}
    twd = db.execute("SELECT date, rate, fetched_at FROM currency_quotes WHERE currency='TWD'").fetchone()
    if twd:
        rates["TWD"] = twd["rate"]
    reminders = {}
    if demo:
        records = demo_records(today)
        methods = demo_payments()
        categories = sorted({row["category"] for row in records})
        for record, method_id in zip(records, (4, 1, 3, 1, 2, 5)):
            record["payment_method_id"] = method_id
            record.setdefault("interval_days", None)
    else:
        records = [dict(row) for row in db.execute("SELECT * FROM subscriptions ORDER BY name COLLATE NOCASE, id")]
        methods = [dict(row) for row in db.execute("SELECT * FROM payment_methods ORDER BY label COLLATE NOCASE, id")]
        categories = [row[0] for row in db.execute("SELECT name FROM categories ORDER BY name COLLATE NOCASE")]
        for item_id, day in db.execute("SELECT subscription_id, remind_on FROM subscription_reminders ORDER BY subscription_id, remind_on"):
            reminders.setdefault(item_id, []).append(day)
    by_id = {method["id"]: method for method in methods}
    plates = subscription_plates(db, records)
    charges = []
    places = digits(display)
    total = Fraction(0)
    remaining = Fraction(0)
    by_category = {}
    today_iso = today.isoformat()
    missing = 0
    visible = []
    archived_prepaid = []
    first = month.replace(day=1).isoformat()
    last = month.replace(day=calendar.monthrange(month.year, month.month)[1]).isoformat()
    if first <= today_iso <= last:
        first = last = today_iso
    for record in records:
        record["logo_plate"] = plates.get(record.get("logo_id"))
        record["prepaid"] = bool(record.get("prepaid", False))
        record["include_in_bill"] = bool(record.get("include_in_bill", True))
        if record["prepaid"] and (record["renewal_date"] > last or record["end_date"] < first):
            archived_prepaid.append(record)
        else:
            visible.append(record)
        record["payment_method"] = by_id.get(record["payment_method_id"])
        record["next_date"] = next_charge(record, today)
        dates = charge_dates(record, month)
        if not dates:
            continue
        value = convert(record["amount"], record["currency"], display, rates)
        if value is None:
            missing += len(dates)
        else:
            subtotal = value * len(dates)
            total += subtotal
            if not record["prepaid"]:
                remaining += value * sum(due >= today_iso for due in dates)
            if subtotal:
                category = record["category"] or T("Uncategorized")
                by_category[category] = by_category.get(category, 0) + subtotal
        displayed = rounded_result(value, places) if value is not None else None
        for due in dates:
            charges.append(dict(record, date=due, converted_amount=displayed))
    charges.sort(key=lambda row: (row["date"], row["name"].casefold(), row["id"]))
    today_reminders = []
    for record in records:
        record["reminder_dates"] = reminders.get(record["id"], [])
        if today_iso in record["reminder_dates"]:
            today_reminders.append(dict(id=record["id"], name=record["name"], date=today_iso))
    status = quote_status(fx, today)
    published = fx["date"] if fx else None
    source = T(RATE_SOURCE)
    currencies = {charge["currency"] for charge in charges} | {display}
    if "TWD" in currencies:
        twd_status = quote_status(twd, today)
        if currencies <= {"TWD", "EUR"}:
            source = T("Frankfurter · TWD reference rate")
            published = twd["date"] if twd else None
            status = twd_status
        elif twd:
            source = T("Frankfurter TWD reference rate ({date})", date=twd["date"]) + " · " + source
            if status == "current" and twd_status == "cached":
                status = "cached"
        else:
            source = T("TWD rate unavailable") + " · " + source
            status = "missing"
    if "MOP" in currencies:
        source += " · " + T("1 HKD = 1.03 MOP")
    return dict(month=month.isoformat()[:7], today=today.isoformat(), display_currency=display,
                currencies=[dict(code=code, name=T(name), digits=digits(code)) for code, name in CURRENCIES.items()],
                subscriptions=visible, archived_prepaid=archived_prepaid, charges=charges, total=rounded_result(total, places), unconverted_count=missing,
                remaining_total=rounded_result(remaining, places), category_breakdown=category_breakdown(by_category, total, places),
                categories=categories, payment_methods=methods, today_reminders=today_reminders,
                fx=dict(source=source, date=published, status=status))
