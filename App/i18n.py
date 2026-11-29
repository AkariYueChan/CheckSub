"""Interface language for the embedded backend: English (default) and Simplified Chinese.

T() looks a message up by its English text, so a message without a translation still reads
correctly. The selection is process-wide (set_language). Bridge entry points pin it for the
duration of one call, and worker threads must receive it explicitly (see using) because
context variables are not inherited by new threads.
"""
import contextvars
import threading
from contextlib import contextmanager
from functools import wraps

EN, ZH = "en", "zh-Hans"
LANGUAGES = (EN, ZH)

_selected = EN
_lock = threading.Lock()
_pinned = contextvars.ContextVar("checksub_ui_language", default=None)
_zh = None


def normalize(language):
    """Return a supported language code, or None when the tag is not supported."""
    if not isinstance(language, str):
        return None
    tag = language.strip().replace("_", "-").lower()
    if tag == "en" or tag.startswith("en-"):
        return EN
    if tag in {"zh", "zh-cn", "zh-sg"} or tag.startswith(("zh-hans", "zh-cn-", "zh-sg-")):
        return ZH
    return None


def set_language(language):
    global _selected
    code = normalize(language)
    if code is None:
        raise ValueError(language)
    with _lock:
        _selected = code
    return code


def current():
    return _pinned.get() or _selected


@contextmanager
def using(language):
    """Use an explicitly captured language, for example inside a worker thread."""
    token = _pinned.set(normalize(language) or EN)
    try:
        yield
    finally:
        _pinned.reset(token)


def pinned(function):
    """Capture the language once at the start of a bridge call so one call never mixes languages."""
    @wraps(function)
    def wrapper(*args, **kwargs):
        with using(current()):
            return function(*args, **kwargs)
    return wrapper


def _chinese():
    global _zh
    if _zh is None:
        from i18n_zh_io import ZH as part_io
        from i18n_zh_ledger import ZH as part_ledger
        _zh = {**part_ledger, **part_io}
    return _zh


def catalog():
    """The Simplified Chinese table, keyed by English message text."""
    return dict(_chinese())


def T(text, **values):
    """Translate a fixed English message or label. Only fixed text goes in; user data is formatted in as values."""
    if text and current() == ZH:
        text = _chinese().get(text, text)
    return text.format(**values) if values else text


def join(items):
    return ("、" if current() == ZH else ", ").join(items)
