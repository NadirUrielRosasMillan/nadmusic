"""NadMusic API — biblioteca personal + importación desde YouTube.

Ejecutar:  uvicorn nadmusic_server.main:app --host 0.0.0.0 --port 8000
"""

from __future__ import annotations

import logging
import shutil
import threading
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI, HTTPException, Query, Response
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from pydantic import BaseModel, Field

from . import __version__, db, library, youtube
from .config import AUDIO_MIME_TYPES, MUSIC_DIR, ffmpeg_available

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
log = logging.getLogger("nadmusic")

_SORT_COLUMNS = {
    "artist": "artist COLLATE NOCASE, album COLLATE NOCASE, track_no, title COLLATE NOCASE",
    "title": "title COLLATE NOCASE",
    "album": "album COLLATE NOCASE, track_no, title COLLATE NOCASE",
    "year": "year, artist COLLATE NOCASE",
    "duration": "duration_ms",
    "added": "added_at",
}


def _background_scan() -> None:
    try:
        result = library.scan()
        log.info("Escaneo inicial: %s", result)
    except Exception:
        log.exception("Error en el escaneo inicial")


@asynccontextmanager
async def lifespan(_: FastAPI):
    db.init_db()
    MUSIC_DIR.mkdir(parents=True, exist_ok=True)
    log.info("Biblioteca: %s", MUSIC_DIR)
    if not ffmpeg_available():
        log.warning("ffmpeg no está en el PATH: la importación desde YouTube fallará.")
    threading.Thread(target=_background_scan, daemon=True).start()
    yield


app = FastAPI(title="NadMusic API", version=__version__, lifespan=lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["Content-Range", "Accept-Ranges", "Content-Length"],
)


# --------------------------------------------------------------------------- #
# Biblioteca
# --------------------------------------------------------------------------- #

@app.get("/api/v1/health")
def health():
    with db.connect() as conn:
        total = conn.execute("SELECT COUNT(*) FROM tracks").fetchone()[0]
    return {
        "status": "ok",
        "version": __version__,
        "tracks": total,
        "music_dir": str(MUSIC_DIR),
        "yt_dlp": youtube.YTDLP_VERSION,
        "ffmpeg": ffmpeg_available(),
        "features": ["youtube_import"],
    }


@app.post("/api/v1/scan")
def scan():
    return library.scan()


@app.post("/api/v1/reset")
def reset_library():
    with db.connect() as conn:
        conn.execute("DELETE FROM tracks")
        conn.commit()
    for path in MUSIC_DIR.glob("**/*"):
        if path.is_file():
            try:
                path.unlink()
            except Exception:
                pass
    library.scan()
    return {"status": "reset", "message": "Biblioteca limpiada y reiniciada a cero"}


@app.get("/api/v1/tracks")
def list_tracks(
    search: str | None = None,
    artist: str | None = None,
    album: str | None = None,
    profile_id: str | None = None,
    sort: str = "artist",
    order: str = "asc",
    limit: int = Query(5000, ge=1, le=5000),
    offset: int = Query(0, ge=0),
):
    where, params = [], []
    if search and search.strip():
        needle = f"%{search.strip()}%"
        where.append("(title LIKE ? OR artist LIKE ? OR album LIKE ?)")
        params += [needle, needle, needle]
    if artist:
        where.append("STRIP_ACCENTS(artist) = STRIP_ACCENTS(?)")
        params.append(artist)
    if album:
        where.append("STRIP_ACCENTS(album) = STRIP_ACCENTS(?)")
        params.append(album)
    if profile_id and profile_id != "admin":
        where.append("(profile_id = ? OR profile_id = 'shared')")
        params.append(profile_id)

    clause = f"WHERE {' AND '.join(where)}" if where else ""
    order_by = _SORT_COLUMNS.get(sort, _SORT_COLUMNS["artist"])
    if order.lower() == "desc":
        order_by = ", ".join(f"{part} DESC" for part in order_by.split(", "))

    with db.connect() as conn:
        total = conn.execute(f"SELECT COUNT(*) FROM tracks {clause}", params).fetchone()[0]
        rows = conn.execute(
            f"SELECT * FROM tracks {clause} ORDER BY {order_by} LIMIT ? OFFSET ?",
            (*params, limit, offset),
        ).fetchall()
    return {"items": [library.track_to_json(r) for r in rows], "total": total,
            "limit": limit, "offset": offset}


def _require_track(track_id: int):
    row = library.get_track_row(track_id)
    if row is None:
        raise HTTPException(404, "Canción no encontrada")
    return row


@app.get("/api/v1/tracks/{track_id}")
def get_track(track_id: int):
    return library.track_to_json(_require_track(track_id))


@app.delete("/api/v1/tracks/{track_id}")
def delete_track(track_id: int):
    row = _require_track(track_id)
    path = Path(row["path"])
    if path.is_file():
        try:
            path.unlink()
        except Exception:
            pass
    with db.connect() as conn:
        conn.execute("DELETE FROM tracks WHERE id = ?", (track_id,))
        conn.commit()
    return {"status": "deleted", "track_id": track_id}


@app.get("/api/v1/tracks/{track_id}/stream")
def stream_track(track_id: int):
    row = _require_track(track_id)
    path = Path(row["path"])
    if not path.is_file():
        raise HTTPException(404, "El archivo ya no existe en el servidor")
    mime = AUDIO_MIME_TYPES.get(path.suffix.lower(), "application/octet-stream")
    # FileResponse soporta peticiones Range (necesario para adelantar la canción).
    return FileResponse(path, media_type=mime, filename=path.name,
                        content_disposition_type="inline")


@app.get("/api/v1/tracks/{track_id}/cover")
def get_track_cover(track_id: int):
    row = _require_track(track_id)
    cover = library.extract_cover(Path(row["path"]))
    if cover is None:
        raise HTTPException(404, "Sin carátula")
    data, mime = cover
    return Response(content=data, media_type=mime,
                    headers={"Cache-Control": "public, max-age=86400"})


@app.get("/api/v1/albums")
def list_albums(profile_id: str | None = None):
    where, params = [], []
    if profile_id and profile_id != "admin":
        where.append("(profile_id = ? OR profile_id = 'shared')")
        params.append(profile_id)
    clause = f"WHERE {' AND '.join(where)}" if where else ""

    with db.connect() as conn:
        rows = conn.execute(
            f"""SELECT MAX(album) AS album, MAX(artist) AS artist, COUNT(*) AS track_count, MAX(year) AS year,
                      MIN(id) AS cover_track_id
               FROM tracks {clause} GROUP BY STRIP_ACCENTS(album), STRIP_ACCENTS(artist)
               ORDER BY MAX(album)""",
            params,
        ).fetchall()
    return {"items": [dict(r) for r in rows]}


@app.get("/api/v1/artists")
def list_artists(profile_id: str | None = None):
    where, params = [], []
    if profile_id and profile_id != "admin":
        where.append("(profile_id = ? OR profile_id = 'shared')")
        params.append(profile_id)
    clause = f"WHERE {' AND '.join(where)}" if where else ""

    with db.connect() as conn:
        rows = conn.execute(
            f"""SELECT MAX(artist) AS artist, COUNT(*) AS track_count,
                      COUNT(DISTINCT STRIP_ACCENTS(album)) AS album_count
               FROM tracks {clause} GROUP BY STRIP_ACCENTS(artist) ORDER BY MAX(artist)""",
            params,
        ).fetchall()
    return {"items": [dict(r) for r in rows]}


@app.get("/api/v1/stats")
def stats():
    with db.connect() as conn:
        row = conn.execute(
            """SELECT COUNT(*) AS tracks,
                      COUNT(DISTINCT STRIP_ACCENTS(artist)) AS artists,
                      COUNT(DISTINCT STRIP_ACCENTS(album)) AS albums,
                      COALESCE(SUM(duration_ms), 0) AS total_duration_ms
               FROM tracks"""
        ).fetchone()

    total_bytes, used_bytes, free_bytes = shutil.disk_usage(MUSIC_DIR)
    avg_song_bytes = 7 * 1024 * 1024
    est_songs_remaining = free_bytes // avg_song_bytes

    res = dict(row)
    res["disk_total_gb"] = round(total_bytes / (1024 ** 3), 1)
    res["disk_used_gb"] = round(used_bytes / (1024 ** 3), 1)
    res["disk_free_gb"] = round(free_bytes / (1024 ** 3), 1)
    res["estimated_songs_remaining"] = est_songs_remaining
    return res


# --------------------------------------------------------------------------- #
# YouTube
# --------------------------------------------------------------------------- #

class ImportRequest(BaseModel):
    video_id: str = Field(..., min_length=11, max_length=11)
    title: str | None = None


class PlaylistImportRequest(BaseModel):
    playlist_id: str = Field(..., min_length=1)
    title: str | None = None


@app.get("/api/v1/youtube/search")
def youtube_search(q: str = Query(..., min_length=1), limit: int = Query(20, ge=1, le=50)):
    try:
        return {"items": youtube.search(q.strip(), limit)}
    except Exception as exc:  # noqa: BLE001
        log.exception("Búsqueda en YouTube falló")
        raise HTTPException(502, f"No se pudo buscar en YouTube: {exc}") from exc


@app.post("/api/v1/youtube/import", status_code=202)
def youtube_import(body: ImportRequest):
    if not ffmpeg_available():
        raise HTTPException(503, "ffmpeg no está instalado en el servidor")
    try:
        job = youtube.jobs.submit(body.video_id, body.title)
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc
    return JSONResponse(job.to_json(), status_code=200 if job.status == "done" else 202)


@app.post("/api/v1/youtube/import-playlist", status_code=202)
def youtube_import_playlist(body: PlaylistImportRequest):
    if not ffmpeg_available():
        raise HTTPException(503, "ffmpeg no está instalado en el servidor")
    try:
        job = youtube.jobs.submit_playlist(body.playlist_id, body.title)
    except Exception as exc:
        raise HTTPException(422, str(exc)) from exc
    return JSONResponse(job.to_json(), status_code=200 if job.status == "done" else 202)


@app.get("/api/v1/jobs")
def list_jobs():
    return {"items": [j.to_json() for j in youtube.jobs.list()]}


@app.get("/api/v1/jobs/{job_id}")
def get_job(job_id: str):
    job = youtube.jobs.get(job_id)
    if job is None:
        raise HTTPException(404, "Tarea no encontrada")
    return job.to_json()
