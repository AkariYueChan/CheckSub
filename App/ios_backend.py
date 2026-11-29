"""In-process API for the native iOS ledger. SQLite commits use the shared ledger code."""
import json
import re
import sqlite3
import threading
import time
from datetime import date
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from ledger import (Problem, calendar_events, create_category, create_custom_logo, currency, custom_logo_entry,
                    dashboard, database, delete_category, delete_custom_logo, delete_payment,
                    delete_subscription, initialize, refresh_rates, save_payment, save_subscription,
                    selected_month)
from logo_store import list_brands, read_library
import i18n
from i18n import T, current, pinned, using

class RateUpdater:
    def __init__(self, db_path):
        self.db_path = db_path
        self.lock = threading.Lock()
        with database(db_path) as db:
            main = db.execute("SELECT fetched_at FROM exchange").fetchone()
            twd = db.execute("SELECT fetched_at FROM currency_quotes WHERE currency='TWD'").fetchone()
        self.retry_after = min(main[0], twd[0]) + 12 * 3600 if main and twd else 0

    def automatic(self):
        if time.time() >= self.retry_after and self.lock.acquire(blocking=False):
            threading.Thread(target=self._background, args=(current(),), daemon=True).start()

    def _background(self, language):
        try:
            with using(language):
                self._refresh()
        except Problem:
            pass
        finally:
            self.lock.release()

    def _refresh(self):
        self.retry_after = time.time() + 900
        refresh_rates(self.db_path)
        self.retry_after = time.time() + 12 * 3600

    def manual(self):
        with self.lock:
            self._refresh()


def mutate(db, method, route, data):
    if (method, route) == ("POST", "/api/brands/custom"):
        return create_custom_logo(db, data)
    custom = re.fullmatch(r"/api/brands/custom/(custom-[a-f0-9]{32})", route)
    if custom and method == "DELETE":
        delete_custom_logo(db, custom[1])
        return 200, {"ok": True}
    if (method, route) == ("POST", "/api/save"):
        # Forms already commit transactions. A manual save also flushes the
        # committed WAL pages into this ledger's primary SQLite file.
        db.execute("PRAGMA synchronous=FULL")
        busy, frames, written = db.execute("PRAGMA main.wal_checkpoint(FULL)").fetchone()
        if busy or written != frames:
            raise Problem(T("Another window is updating this ledger. Try Save Now again."), 503)
        return 200, {"saved_at": int(time.time())}
    if route == "/api/categories":
        if method == "POST":
            result = create_category(db, data)
            return (201 if result["created"] else 200), result
        if method == "DELETE":
            return 200, delete_category(db, data)
    if (method, route) == ("POST", "/api/payment-methods"):
        return 201, save_payment(db, data)
    payment = re.fullmatch(r"/api/payment-methods/([1-9][0-9]{0,17})", route)
    if payment:
        item_id = int(payment[1])
        if method == "PUT":
            return 200, save_payment(db, data, item_id)
        if method == "DELETE":
            delete_payment(db, item_id, data)
            return 200, {"ok": True}
    if (method, route) == ("POST", "/api/subscriptions"):
        return 201, save_subscription(db, data)
    if (method, route) == ("PUT", "/api/settings"):
        display = currency(data.get("display_currency"))
        db.execute("UPDATE preferences SET display_currency=? WHERE singleton=1", (display,))
        return 200, {"display_currency": display}
    match = re.fullmatch(r"/api/subscriptions/([1-9][0-9]{0,17})", route)
    if match:
        item_id = int(match[1])
        if method == "PUT":
            return 200, save_subscription(db, data, item_id)
        if method == "DELETE":
            delete_subscription(db, item_id, data)
            return 200, {"ok": True}
    raise Problem(T("Unknown request."), 404)

def set_ui_language(language):
    """Select the interface language (en or zh-Hans) for later calls; returns JSON bytes like api()."""
    try:
        status, result = 200, {"language": i18n.set_language(language)}
    except ValueError:
        status, result = 400, {"error": T("Unsupported interface language.")}
    return json.dumps({"status": status, "payload": result}, ensure_ascii=False).encode()


@pinned
def start(directory):
    global ledger_path, updater
    ledger_path = Path(directory) / "ledger.sqlite3"
    initialize(ledger_path)
    updater = RateUpdater(ledger_path)


@pinned
def api(method, target, body):
    try:
        url = urlsplit(target)
        query = parse_qs(url.query, keep_blank_values=True)
        demo = query.get("demo") == ["1"]
        if method == "GET" and url.path == "/api/dashboard":
            today = date.today()
            month = selected_month(query.get("month", [None])[0], today)
            updater.automatic()
            with database(ledger_path) as db:
                result = dashboard(db, month, demo=demo, today=today)
            result["fx"]["refreshing"] = updater.lock.locked()
            status = 200
        elif method == "GET" and url.path == "/api/calendar":
            if demo:
                raise Problem(T("Switch to your own ledger to add events to Calendar."), 403)
            month = selected_month(query.get("month", [None])[0], date.today())
            with database(ledger_path) as db:
                result = calendar_events(db, month)
            status = 200
        elif method == "GET" and url.path == "/api/brands":
            with read_library(ledger_path) as db:
                custom = [] if demo else [custom_logo_entry(row) for row in db.execute(
                    "SELECT id,en,zh FROM custom_logos ORDER BY en COLLATE NOCASE,id")]
                result = {"brands": custom + list_brands(db)}
                status = 200
        elif method in {"POST", "PUT", "DELETE"}:
            if demo:
                raise Problem(T("The sample ledger is read-only."), 403)
            limit = 1410000 if url.path == "/api/brands/custom" else 16384
            if len(body.encode()) > limit:
                raise Problem(T("This request is too large."), 413)
            data = json.loads(body)
            if not isinstance(data, dict):
                raise Problem(T("Invalid request."))
            if (method, url.path) == ("POST", "/api/rates/refresh"):
                updater.manual()
                status, result = 200, {"ok": True}
            else:
                with database(ledger_path) as db:
                    status, result = mutate(db, method, url.path, data)
        else:
            raise Problem(T("Unknown request."), 404)
    except Problem as error:
        status, result = error.status, {"error": str(error)}
    except sqlite3.Error:
        status, result = 503, {"error": T("The local ledger is temporarily unavailable. Try again.")}
    return json.dumps({"status": status, "payload": result}, ensure_ascii=False).encode()


def image(path):
    sprites = {"/ui-icons.svg": "@interface", "/network-logos.svg": "@networks",
               "/select-arrow.svg": "@select-arrow"}
    brand = re.fullmatch(r"/brands/([a-z0-9][a-z0-9-]{0,63})\.svg", path)
    custom = re.fullmatch(r"/custom-logos/(custom-[a-f0-9]{32})", path)
    with read_library(ledger_path) as db:
        if path in sprites or brand:
            key = sprites[path] if path in sprites else brand[1]
            row = db.execute("SELECT image FROM builtin_images WHERE id=?", (key,)).fetchone()
        elif custom:
            row = db.execute("SELECT image FROM custom_logos WHERE id=?", (custom[1],)).fetchone()
        else:
            return b""
        return row[0] if row else b""


def artwork(path, appearance):
    """Return native size-specific artwork, falling back to the original on-disk vector."""
    brand = re.fullmatch(r"/brands/([a-z0-9][a-z0-9-]{0,63})\.svg", path)
    if not brand:
        return image(path)
    key = brand[1]
    light = "@ios-light-" + key
    preferred = "@ios-dark-" + key if appearance == "dark" else light
    with read_library(ledger_path) as db:
        row = db.execute(
            "SELECT image FROM builtin_images WHERE id IN (?,?,?) "
            "ORDER BY CASE id WHEN ? THEN 0 WHEN ? THEN 1 ELSE 2 END LIMIT 1",
            (preferred, light, key, preferred, light)
        ).fetchone()
    return row[0] if row else b""



@pinned
def export_sql(path):
    from transfer import export_sql as write
    try:
        write(ledger_path, path)
    except (sqlite3.OperationalError, OSError) as error:
        raise Problem(T("The SQL backup could not be written. Check the available disk space and try again.")) from error


@pinned
def import_sql(path):
    from transfer import restore
    try:
        restore(ledger_path, path)
    except OSError as error:
        raise Problem(T("The selected file could not be read. Download it to this Mac and try again.")) from error
    except sqlite3.OperationalError as error:
        raise Problem(T("The ledger could not be updated. Check the available disk space or try again later.")) from error
