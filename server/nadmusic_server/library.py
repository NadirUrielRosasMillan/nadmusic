"""Índice de la biblioteca: lectura de etiquetas, carátulas y escaneo de carpetas."""

from __future__ import annotations

import base64
import logging
import mimetypes
import re
import sqlite3
from pathlib import Path
from typing import Any, Iterable

import mutagen
from mutagen.flac import Picture
from mutagen.mp4 import MP4Cover

from . import db
from .config import AUDIO_EXTENSIONS, LEGACY_DB_PATH, MUSIC_DIR

log = logging.getLogger(__name__)

_YT_ID_IN_NAME = re.compile(r"\[([A-Za-z0-9_-]{11})\]")


# --------------------------------------------------------------------------- #
# Etiquetas y carátulas
# --------------------------------------------------------------------------- #

def _parse_int(value: str | None) -> int | None:
    if not value:
        return None
    match = re.match(r"\s*(\d+)", value)
    return int(match.group(1)) if match else None


def _clean_artist_name(raw_artist: str | None) -> str:
    if not raw_artist or not raw_artist.strip():
        return "Desconocido"
    artist = raw_artist.strip()

    # 1. Separar colaboradores principales
    for sep in (",", ";", "/"):
        if sep in artist:
            artist = artist.split(sep)[0].strip()

    # 2. Limpiar sufijos ft. / feat.
    artist = re.sub(r"\s*[({\[]?\s*(?:feat|ft|featuring)\.?:?.*$", "", artist, flags=re.IGNORECASE).strip()

    # 3. Normalizar mayúsculas/minúsculas
    if artist.isupper() or artist.islower():
        artist = artist.title()

    return artist or "Desconocido"


def read_tags(path: Path) -> dict[str, Any]:
    title = artist = album = None
    track_no = year = duration_ms = None

    try:
        audio = mutagen.File(path, easy=True)
    except Exception:  # archivo corrupto o formato raro
        audio = None

    if audio is not None:
        length = getattr(getattr(audio, "info", None), "length", None)
        if length:
            duration_ms = int(length * 1000)
        tags = audio.tags or {}

        def first(key: str) -> str | None:
            try:
                values = tags.get(key)
            except Exception:
                return None
            if values:
                text = str(values[0]).strip()
                return text or None
            return None

        title = first("title")
        raw_artist = first("artist") or first("albumartist")
        artist = _clean_artist_name(raw_artist)
        album = first("album")
        track_no = _parse_int(first("tracknumber"))
        year = _parse_int((first("date") or "")[:4])

    return {
        "title": title or path.stem,
        "artist": artist or "Desconocido",
        "album": album or "Sin álbum",
        "duration_ms": duration_ms,
        "track_no": track_no,
        "year": year,
        "has_cover": extract_cover(path) is not None,
    }


def _crop_to_square(data: bytes) -> bytes:
    try:
        from io import BytesIO
        from PIL import Image
        img = Image.open(BytesIO(data))
        w, h = img.size
        if w == h:
            return data
        min_dim = min(w, h)
        left = (w - min_dim) // 2
        top = (h - min_dim) // 2
        right = left + min_dim
        bottom = top + min_dim
        cropped = img.crop((left, top, right, bottom))

        output = BytesIO()
        fmt = img.format if img.format in ("JPEG", "PNG") else "JPEG"
        cropped.save(output, format=fmt, quality=92)
        return output.getvalue()
    except Exception:
        return data


def extract_cover(path: Path) -> tuple[bytes, str] | None:
    """Devuelve (bytes, mime) de la carátula incrustada o de un archivo vecino, recortada a 1:1."""
    res = _extract_raw_cover(path)
    if res is None:
        return None
    raw_bytes, mime = res
    return _crop_to_square(raw_bytes), mime


def _extract_raw_cover(path: Path) -> tuple[bytes, str] | None:
    """Devuelve (bytes, mime) de la carátula incrustada o de un archivo vecino."""
    try:
        audio = mutagen.File(path)
        tags = getattr(audio, "tags", None) if audio is not None else None

        # MP3 (ID3)
        if tags is not None and hasattr(tags, "getall"):
            for frame in tags.getall("APIC"):
                return bytes(frame.data), frame.mime or "image/jpeg"

        # M4A / MP4
        if tags is not None and hasattr(tags, "get") and not hasattr(tags, "getall"):
            covr = None
            try:
                covr = tags.get("covr")
            except Exception:
                covr = None
            if covr:
                img = covr[0]
                fmt = getattr(img, "imageformat", MP4Cover.FORMAT_JPEG)
                mime = "image/png" if fmt == MP4Cover.FORMAT_PNG else "image/jpeg"
                return bytes(img), mime

        # FLAC
        pictures = getattr(audio, "pictures", None)
        if pictures:
            return bytes(pictures[0].data), pictures[0].mime or "image/jpeg"

        # OGG / OPUS
        if tags is not None:
            try:
                blocks = tags.get("metadata_block_picture")
            except Exception:
                blocks = None
            if blocks:
                pic = Picture(base64.b64decode(blocks[0]))
                return bytes(pic.data), pic.mime or "image/jpeg"
    except Exception:
        log.debug("No se pudo leer la carátula de %s", path, exc_info=True)

    for candidate in (
        path.with_suffix(".jpg"),
        path.with_suffix(".png"),
        path.with_suffix(".webp"),
        path.parent / "cover.jpg",
        path.parent / "folder.jpg",
        path.parent / "cover.png",
    ):
        if candidate.is_file():
            mime = mimetypes.guess_type(candidate.name)[0] or "image/jpeg"
            return candidate.read_bytes(), mime
    return None


# --------------------------------------------------------------------------- #
# Base de datos
# --------------------------------------------------------------------------- #

def _infer_source(path: Path) -> tuple[str | None, str | None]:
    match = _YT_ID_IN_NAME.search(path.stem)
    if match:
        return "youtube", match.group(1)
    return None, None


def upsert_file(
    path: Path,
    source: str | None = None,
    source_id: str | None = None,
    preferred_id: int | None = None,
    profile_id: str = "admin",
) -> int:
    path = path.resolve()
    if source is None:
        source, source_id = _infer_source(path)
    meta = read_tags(path)
    mtime = path.stat().st_mtime
    values = (
        meta["title"], meta["artist"], meta["album"], meta["duration_ms"],
        meta["track_no"], meta["year"], int(meta["has_cover"]), mtime,
    )
    with db.connect() as conn:
        row = conn.execute("SELECT id FROM tracks WHERE path = ?", (str(path),)).fetchone()
        if row:
            conn.execute(
                """UPDATE tracks SET title=?, artist=?, album=?, duration_ms=?, track_no=?,
                   year=?, has_cover=?, mtime=?, source=COALESCE(?, source),
                   source_id=COALESCE(?, source_id) WHERE id=?""",
                (*values, source, source_id, row["id"]),
            )
            return int(row["id"])
        if preferred_id is not None and conn.execute(
            "SELECT 1 FROM tracks WHERE id = ?", (preferred_id,)
        ).fetchone() is None:
            conn.execute(
                """INSERT INTO tracks (title, artist, album, duration_ms, track_no, year,
                   has_cover, mtime, source, source_id, path, id, profile_id)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                (*values, source, source_id, str(path), preferred_id, profile_id),
            )
            return preferred_id
        cur = conn.execute(
            """INSERT INTO tracks (title, artist, album, duration_ms, track_no, year,
               has_cover, mtime, source, source_id, path, profile_id)
               VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
            (*values, source, source_id, str(path), profile_id),
        )
        return int(cur.lastrowid)


def _is_candidate(path: Path) -> bool:
    name = path.name.lower()
    return (
        path.suffix.lower() in AUDIO_EXTENSIONS
        and ".part" not in name
        and ".temp." not in name
        and path.is_file()
    )


def _load_legacy_ids() -> dict[str, int]:
    """Lee la BD del servidor anterior y devuelve {ruta_absoluta: id}."""
    if LEGACY_DB_PATH is None or not LEGACY_DB_PATH.is_file():
        return {}
    try:
        conn = sqlite3.connect(f"file:{LEGACY_DB_PATH.as_posix()}?mode=ro", uri=True)
    except Exception:
        log.warning("No se pudo abrir la BD anterior %s", LEGACY_DB_PATH, exc_info=True)
        return {}
    try:
        tables = [r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")]
        tables.sort(key=lambda t: (t.lower() != "tracks", t))
        for table in tables:
            cols = [r[1] for r in conn.execute(f'PRAGMA table_info("{table}")')]
            if "id" not in cols:
                continue
            path_col = next(
                (c for c in ("path", "file_path", "filepath", "relative_path", "rel_path", "file")
                 if c in cols),
                None,
            )
            if path_col is None:
                continue
            mapping: dict[str, int] = {}
            for track_id, raw in conn.execute(f'SELECT id, "{path_col}" FROM "{table}"'):
                if raw is None or track_id is None:
                    continue
                p = Path(str(raw))
                if not p.is_absolute():
                    p = MUSIC_DIR / p
                mapping[str(p.resolve())] = int(track_id)
            if mapping:
                log.info("Conservando %d ids de la BD anterior (%s.%s)", len(mapping), table, path_col)
                return mapping
    except Exception:
        log.warning("No se pudieron leer ids de la BD anterior", exc_info=True)
    finally:
        conn.close()
    return {}


def scan() -> dict[str, int]:
    MUSIC_DIR.mkdir(parents=True, exist_ok=True)
    with db.connect() as conn:
        existing = {
            r["path"]: (r["id"], r["mtime"])
            for r in conn.execute("SELECT id, path, mtime FROM tracks")
        }
    legacy_ids = _load_legacy_ids()

    files = [f for f in MUSIC_DIR.rglob("*") if _is_candidate(f)]
    # Primero las que tienen id heredado, para que nadie más ocupe ese id.
    files.sort(key=lambda f: str(f.resolve()) not in legacy_ids)

    seen: set[str] = set()
    added = updated = 0
    for file in files:
        key = str(file.resolve())
        seen.add(key)
        previous = existing.get(key)
        if previous and previous[1] is not None and abs(previous[1] - file.stat().st_mtime) < 1e-3:
            continue
        try:
            upsert_file(file, preferred_id=legacy_ids.get(key))
        except Exception:
            log.warning("No se pudo indexar %s", file, exc_info=True)
            continue
        if previous:
            updated += 1
        else:
            added += 1

    removed_ids = [track_id for path, (track_id, _) in existing.items() if path not in seen]
    if removed_ids:
        with db.connect() as conn:
            conn.executemany("DELETE FROM tracks WHERE id = ?", [(i,) for i in removed_ids])

    return {"added": added, "updated": updated, "removed": len(removed_ids), "total": len(seen)}


def get_track_row(track_id: int):
    with db.connect() as conn:
        return conn.execute("SELECT * FROM tracks WHERE id = ?", (track_id,)).fetchone()


def track_ids_for_sources(source: str, source_ids: Iterable[str]) -> dict[str, int]:
    ids = list(source_ids)
    if not ids:
        return {}
    placeholders = ",".join("?" for _ in ids)
    with db.connect() as conn:
        rows = conn.execute(
            f"SELECT id, path, source_id FROM tracks WHERE source = ? AND source_id IN ({placeholders})",
            (source, *ids),
        ).fetchall()
    return {r["source_id"]: int(r["id"]) for r in rows if Path(r["path"]).is_file()}


def track_to_json(row) -> dict[str, Any]:
    return {
        "id": row["id"],
        "title": row["title"],
        "artist": row["artist"],
        "album": row["album"],
        "duration_ms": row["duration_ms"],
        "track_no": row["track_no"],
        "year": row["year"],
        "cover_url": f"/api/v1/tracks/{row['id']}/cover" if row["has_cover"] else None,
        "source": row["source"],
        "added_at": row["added_at"],
    }
