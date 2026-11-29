"""Portable, data-only CheckSub SQL backups. Imported SQL is parsed as data, never executed."""
import hashlib
import hmac
import json
import os
import re
import sqlite3
from contextlib import suppress
from decimal import InvalidOperation
from pathlib import Path

from ledger import (Problem, legacy_calendar_uid, clean_text, currency, database, quote_rate, validate_payment,
                    validate_subscription, valid_date, QUOTED_CURRENCIES)
from logo_images import MAX_IMAGE, clean_svg, clean_png
from logo_store import attach_library
from i18n import T

# Explicit columns make the transfer format independent of physical SQLite column order.
TABLES = {
    "preferences": "singleton:i display_currency",
    "exchange": "singleton:i date rates fetched_at:i",
    "currency_quotes": "currency date rate fetched_at:i",
    "categories": "name",
    "payment_methods": "id:i kind label network last4 notes version:i",
    "custom_logos": "id en zh mime digest image:b",
    "subscriptions": "id:i name amount currency cycle renewal_date end_date:?s category notes version:i interval_days:?i payment_method_id:?i logo_id:?s prepaid:i include_in_bill:i calendar_uid",
    "subscription_reminders": "subscription_id:i remind_on",
    "create_receipts": "request_id fingerprint subscription_id:i",
    "id_counters": "name seq:i",
}
COLUMNS = {name: [item.partition(":")[0] for item in spec.split()] for name, spec in TABLES.items()}
KINDS = {name: [(item.partition(":")[2] or "s") for item in spec.split()] for name, spec in TABLES.items()}
TYPE = {"i": "INTEGER", "s": "TEXT", "b": "BLOB"}
LEGACY_HEADER = b"-- CheckSub SQL backup v1 (UTF-8)\n"
HEADER = b"-- CheckSub SQL backup v2 (UTF-8)\n"
END = b"COMMIT;\n"
FOOTER = b"-- SHA256 "
MAX_LINE = MAX_IMAGE * 2 + 16384
BAD = "The CheckSub SQL backup is incomplete or contains invalid data."


def definition(name):
    return ", ".join(col + " " + TYPE[kind.lstrip("?")] for col, kind in zip(COLUMNS[name], KINDS[name]))


def schema(header=HEADER):
    definitions = {name: definition(name) for name in TABLES}
    if header == LEGACY_HEADER:
        definitions["subscriptions"] = definitions["subscriptions"].removesuffix(", calendar_uid TEXT")
    return header + b"BEGIN TRANSACTION;\n" + b"".join(
        f"CREATE TABLE {name} ({columns});\n".encode() for name, columns in definitions.items())


def target(name):
    if name == "custom_logos":
        return "icons.custom_logos"
    if name == "id_counters":
        return "main.sqlite_sequence"
    return "main." + name


def literal(value):
    if value is None:
        return "NULL"
    if isinstance(value, int):
        return str(value)
    if isinstance(value, bytes):
        return "X'" + value.hex() + "'"
    if any(c in value for c in "\0\r\n"):
        return "CAST(X'" + value.encode().hex() + "' AS TEXT)"
    return "'" + value.replace("'", "''") + "'"


def export_sql(ledger, destination):
    file = Path(destination)
    with database(ledger) as db, file.open("xb") as out:
        attach_library(db)
        db.execute("BEGIN IMMEDIATE")
        digest = hashlib.sha256()

        def write(data):
            digest.update(data)
            out.write(data)

        write(schema())
        for name, columns in COLUMNS.items():
            columns_sql = ",".join(columns)
            condition = " WHERE name IN ('subscriptions','payment_methods')" if name == "id_counters" else ""
            order = "1,2" if len(columns) > 1 else "1"
            rows = db.execute(f"SELECT {columns_sql} FROM {target(name)}{condition} ORDER BY {order}")
            for row in rows:
                values = ",".join(literal(value) for value in row)
                write(f"INSERT INTO {name} VALUES({values});\n".encode())
        write(END)
        out.write(FOOTER + digest.hexdigest().encode() + b"\n")
        out.flush()
        os.fsync(out.fileno())


INTEGER = re.compile(r"-?[0-9]{1,19}")
# Excludes unescaped quotes. Long plain text is consumed as a single span.
TEXT = re.compile(r"'((?:[^']++|'')*)'")
HEX = re.compile(r"[0-9a-fA-F]*")


def read_value(line, at, kind):
    if kind.startswith("?") and line.startswith("NULL", at):
        return None, at + 4
    kind = kind.lstrip("?")
    if kind == "i":
        match = INTEGER.match(line, at)
        if match and -(2**63) <= int(match[0]) < 2**63:
            return int(match[0]), match.end()
    elif kind == "s" and line.startswith("'", at):
        match = TEXT.match(line, at)
        if match:
            return match[1].replace("''", "'"), match.end()
    else:
        prefix, suffix = ("X'", "'") if kind == "b" else ("CAST(X'", "' AS TEXT)")
        if line.startswith(prefix, at):
            match = HEX.match(line, at + len(prefix))
            if line.startswith(suffix, match.end()):
                value = bytes.fromhex(match[0])
                return (value if kind == "b" else value.decode()), match.end() + len(suffix)
    raise Problem(T(BAD))


def stage(db, path):
    for name in TABLES:
        db.execute(f"CREATE TEMP TABLE incoming_{name} ({definition(name)})")
    with Path(path).open("rb") as src:
        header = src.readline(100)
        if header not in (HEADER, LEGACY_HEADER):
            raise Problem(T("Choose a .sql backup exported by CheckSub."))
        start = schema(header)
        if src.read(len(start)-len(header)) != start[len(header):]:
            raise Problem(T("Choose a .sql backup exported by CheckSub."))
        digest = hashlib.sha256(start)
        while True:
            raw = src.readline(MAX_LINE)
            if not raw.endswith(b"\n"):
                raise Problem(T(BAD))
            digest.update(raw)
            if raw == END:
                break
            line = raw.decode()
            match = re.match(r"INSERT INTO ([a-z_]+) VALUES\(", line)
            if not match or match[1] not in COLUMNS:
                raise Problem(T(BAD))
            name = match[1]
            pos = match.end()
            values = []
            legacy_subscription = header == LEGACY_HEADER and name == "subscriptions"
            kinds = KINDS[name][:-1] if legacy_subscription else KINDS[name]
            for i, kind in enumerate(kinds):
                if i:
                    if line[pos:pos+1] != ",":
                        raise Problem(T(BAD))
                    pos += 1
                value, pos = read_value(line, pos, kind)
                values.append(value)
            if line[pos:] != ");\n":
                raise Problem(T(BAD))
            record = dict(zip(COLUMNS[name], values))
            if legacy_subscription:
                record["calendar_uid"] = legacy_calendar_uid(record)
                values.append(record["calendar_uid"])
            validate_record(name, record)
            marks = ",".join("?" for _ in values)
            db.execute(f"INSERT INTO temp.incoming_{name} VALUES ({marks})", values)
        expected = FOOTER + digest.hexdigest().encode() + b"\n"
        if not hmac.compare_digest(src.read(len(expected)+1), expected):
            raise Problem(T("The backup checksum is incorrect. Choose a complete copy."))
    db.commit()


def validate_record(name, row):
    if name in ("subscriptions", "payment_methods"):
        if not (0 < row["id"] < 2**63-1 and 0 < row["version"] < 2**63-1):
            raise Problem(T(BAD))
        (validate_subscription if name == "subscriptions" else validate_payment)(row)
        if name == "subscriptions" and not re.fullmatch(r"[0-9a-f]{32}", row["calendar_uid"]):
            raise Problem(T(BAD))
    elif name == "subscription_reminders":
        valid_date(row["remind_on"], "reminder date")
    elif name == "categories":
        clean_text(row, "name", "category", 40, required=True)
    elif name == "preferences":
        currency(row["display_currency"])
    elif name == "custom_logos":
        data = row["image"]
        if (not re.fullmatch(r"custom-[a-f0-9]{32}", row["id"]) or len(data) > MAX_IMAGE
                or row["mime"] not in ("image/png", "image/svg+xml")
                or hashlib.sha256(data).hexdigest() != row["digest"]):
            raise Problem(T(BAD))
        clean_text(row, "en", "icon name", 80, required=True)
        clean_text(row, "zh", "Chinese icon name", 80)
        canonical = (clean_png if row["mime"] == "image/png" else clean_svg)(data)
        if canonical != data:
            raise Problem(T("The backup contains an invalid custom icon."))
    elif name in ("exchange","currency_quotes"):
        valid_date(row["date"], "exchange rate date")
        if row["fetched_at"] < 0:
            raise Problem(T(BAD))
        if name == "exchange":
            rates = json.loads(row["rates"])
            if not isinstance(rates, dict) or not set(QUOTED_CURRENCIES).issubset(rates) or rates.get("EUR") != "1":
                raise Problem(T(BAD))
            for code, rate in rates.items():
                currency(code)
                if not isinstance(rate, str) or len(rate) > 64:
                    raise Problem(T(BAD))
                quote_rate(rate)
        else:
            if row["currency"] != "TWD" or len(row["rate"]) > 64:
                raise Problem(T(BAD))
            quote_rate(row["rate"])
    elif name == "id_counters":
        if row["name"] not in ("subscriptions", "payment_methods") or not 0 <= row["seq"] < 2**63-1:
            raise Problem(T(BAD))
    elif name == "create_receipts":
        if not (re.fullmatch(r"[A-Za-z0-9_-]{16,100}",row["request_id"])
                and re.fullmatch(r"[a-f0-9]{64}",row["fingerprint"]) and row["subscription_id"] > 0):
            raise Problem(T(BAD))


def restore(ledger, source):
    """Stage and validate first. Use SQLite's multi-file rollback journal for the single replacement commit."""
    with database(ledger) as db:
        try:
            db.execute("PRAGMA temp_store=FILE")
            stage(db, source)
            if db.execute("SELECT count(*) FROM temp.incoming_preferences WHERE singleton=1").fetchone()[0] != 1:
                raise Problem(T(BAD))
            attach_library(db)
            if db.execute("PRAGMA main.journal_mode=DELETE").fetchone()[0] != "delete":
                raise Problem(T("The ledger is busy. Try importing again."))
            try:
                if db.execute("PRAGMA icons.journal_mode=DELETE").fetchone()[0] != "delete":
                    raise Problem(T("The icon library is busy. Try importing again."))
                db.execute("PRAGMA main.synchronous=FULL")
                db.execute("PRAGMA icons.synchronous=FULL")
                db.execute("BEGIN IMMEDIATE")
                for name in reversed(TABLES):
                    if name != "id_counters":
                        db.execute(f"DELETE FROM {target(name)}")
                duplicates = db.execute("SELECT name FROM temp.incoming_id_counters GROUP BY name HAVING count(*)>1").fetchone()
                if duplicates:
                    raise Problem(T(BAD))
                for name, columns in COLUMNS.items():
                    if name == "id_counters":
                        # Explicit rowids above have recreated the sequences. Preserve the source high-water marks.
                        db.execute("DELETE FROM main.sqlite_sequence WHERE name IN ('subscriptions','payment_methods')")
                    fields = ",".join(columns)
                    db.execute(f"INSERT INTO {target(name)} ({fields}) SELECT {fields} FROM temp.incoming_{name}")
                missing = db.execute("""
                    SELECT 1 FROM subscriptions s
                    WHERE s.logo_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM icons.brands WHERE id=s.logo_id)
                    AND NOT EXISTS (SELECT 1 FROM icons.custom_logos WHERE id=s.logo_id) LIMIT 1
                """).fetchone()
                if missing or db.execute("PRAGMA main.foreign_key_check").fetchone():
                    raise Problem(T("A subscription refers to a payment method, icon or reminder missing from the backup."))
                db.commit()
            finally:
                db.rollback()
                with suppress(sqlite3.OperationalError):
                    db.execute("PRAGMA main.journal_mode=WAL")
        except (UnicodeError, ValueError, OverflowError, InvalidOperation, sqlite3.IntegrityError, RecursionError) as err:
            raise Problem(T(BAD)) from err
