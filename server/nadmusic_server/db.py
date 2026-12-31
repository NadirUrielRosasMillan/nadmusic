"""Acceso a SQLite. Un candado global basta para un servidor personal."""

import sqlite3
import threading
import unicodedata
from contextlib import contextmanager
from typing import Iterator

from .config import DB_PATH

_lock = threading.RLock()

SCHEMA = """
CREATE TABLE IF NOT EXISTS tracks (
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    path        TEXT    NOT NULL UNIQUE,
    title       TEXT    NOT NULL,
    artist      TEXT    NOT NULL,
    album       TEXT    NOT NULL,
    duration_ms INTEGER,
    track_no    INTEGER,
    year        INTEGER,
    has_cover   INTEGER NOT NULL DEFAULT 0,
    source      TEXT,
    source_id   TEXT,
    mtime       REAL,
    profile_id  TEXT    DEFAULT 'admin',
    added_at    TEXT    NOT NULL DEFAULT (datetime('now'))
);
CREATE INDEX IF NOT EXISTS idx_tracks_source ON tracks(source, source_id);

CREATE TABLE IF NOT EXISTS profiles (
    id          TEXT PRIMARY KEY,
    name        TEXT NOT NULL,
    pin         TEXT NOT NULL,
    avatar_icon TEXT NOT NULL DEFAULT 'person',
    is_admin    INTEGER NOT NULL DEFAULT 0,
    created_at  TEXT NOT NULL DEFAULT (datetime('now'))
);
"""


def _strip_accents(text: str | None) -> str:
    if not text:
        return ""
    normalized = unicodedata.normalize("NFD", text)
    without_accents = "".join(c for c in normalized if unicodedata.category(c) != "Mn")
    return without_accents.lower().strip()


@contextmanager
def connect() -> Iterator[sqlite3.Connection]:
    with _lock:
        conn = sqlite3.connect(DB_PATH)
        conn.create_function("STRIP_ACCENTS", 1, _strip_accents)
        conn.row_factory = sqlite3.Row
        try:
            yield conn
            conn.commit()
        finally:
            conn.close()


def init_db() -> None:
    DB_PATH.parent.mkdir(parents=True, exist_ok=True)
    with connect() as conn:
        conn.executescript(SCHEMA)
        try:
            conn.execute("ALTER TABLE tracks ADD COLUMN profile_id TEXT DEFAULT 'admin'")
        except Exception:
            pass
        row = conn.execute("SELECT COUNT(*) FROM profiles").fetchone()[0]
        if row == 0:
            conn.execute(
                "INSERT INTO profiles (id, name, pin, avatar_icon, is_admin) VALUES (?, ?, ?, ?, ?)",
                ("admin", "Nadir (Admin)", "1234", "admin", 1),
            )
