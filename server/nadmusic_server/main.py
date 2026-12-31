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


# --------------------------------------------------------------------------- #
# Perfiles
# --------------------------------------------------------------------------- #

class ProfileBody(BaseModel):
    id: str | None = None
    name: str = Field(..., min_length=1)
    pin: str = Field(..., min_length=1, max_length=10)
    avatar_icon: str = "person"
    is_admin: bool = False


@app.get("/api/v1/profiles")
def list_profiles():
    with db.connect() as conn:
        rows = conn.execute("SELECT * FROM profiles ORDER BY is_admin DESC, created_at ASC").fetchall()
    return {"items": [dict(r) for r in rows]}


@app.post("/api/v1/profiles")
def save_profile(body: ProfileBody):
    import time
    prof_id = body.id or f"profile_{int(time.time() * 1000)}"
    with db.connect() as conn:
        existing = conn.execute("SELECT id FROM profiles WHERE id = ?", (prof_id,)).fetchone()
        if existing:
            conn.execute(
                "UPDATE profiles SET name=?, pin=?, avatar_icon=?, is_admin=? WHERE id=?",
                (body.name, body.pin, body.avatar_icon, int(body.is_admin), prof_id),
            )
        else:
            conn.execute(
                "INSERT INTO profiles (id, name, pin, avatar_icon, is_admin) VALUES (?, ?, ?, ?, ?)",
                (prof_id, body.name, body.pin, body.avatar_icon, int(body.is_admin)),
            )
        conn.commit()
    return {"status": "saved", "id": prof_id}


@app.delete("/api/v1/profiles/{profile_id}")
def delete_profile(profile_id: str):
    if profile_id == "admin":
        raise HTTPException(400, "No se puede eliminar el perfil de Administrador Maestro")
    with db.connect() as conn:
        conn.execute("DELETE FROM profiles WHERE id = ?", (profile_id,))
        conn.commit()
    return {"status": "deleted", "id": profile_id}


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
# SharePlay
# --------------------------------------------------------------------------- #

class HostSharePlayRequest(BaseModel):
    host_name: str = "Admin"
    track_id: int | None = None
    position_ms: int = 0
    is_playing: bool = False


class JoinSharePlayRequest(BaseModel):
    code: str
    participant_name: str


class ControlSharePlayRequest(BaseModel):
    code: str
    track_id: int | None = None
    position_ms: int = 0
    is_playing: bool = False
    sender: str = "User"


_active_shareplay_sessions: dict[str, dict[str, Any]] = {}


@app.post("/api/v1/shareplay/host")
def shareplay_host(body: HostSharePlayRequest):
    import random
    code = f"{random.randint(1000, 9999)}"
    session = {
        "code": code,
        "host_name": body.host_name,
        "track_id": body.track_id,
        "position_ms": body.position_ms,
        "is_playing": body.is_playing,
        "participants": [body.host_name],
        "participant_count": 1,
    }
    _active_shareplay_sessions[code] = session
    return session


@app.post("/api/v1/shareplay/join")
def shareplay_join(body: JoinSharePlayRequest):
    code = body.code.strip()
    session = _active_shareplay_sessions.get(code)
    if not session:
        session = {
            "code": code,
            "host_name": "Host",
            "track_id": None,
            "position_ms": 0,
            "is_playing": False,
            "participants": [],
            "participant_count": 1,
        }
        _active_shareplay_sessions[code] = session

    if body.participant_name not in session["participants"]:
        session["participants"].append(body.participant_name)
    session["participant_count"] = len(session["participants"])
    return session


@app.get("/api/v1/shareplay/session")
def shareplay_get_session(code: str):
    session = _active_shareplay_sessions.get(code)
    if not session:
        raise HTTPException(404, "Sesión no encontrada")
    return session


@app.post("/api/v1/shareplay/control")
def shareplay_control(body: ControlSharePlayRequest):
    session = _active_shareplay_sessions.get(body.code)
    if not session:
        session = {
            "code": body.code,
            "host_name": body.sender,
            "track_id": body.track_id,
            "position_ms": body.position_ms,
            "is_playing": body.is_playing,
            "participants": [body.sender],
            "participant_count": 1,
        }
        _active_shareplay_sessions[body.code] = session

    session["track_id"] = body.track_id
    session["position_ms"] = body.position_ms
    session["is_playing"] = body.is_playing
    return session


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
        job = youtube.jobs.submit(body.video_id, body.title, profile_id=body.profile_id or "admin")
    except ValueError as exc:
        raise HTTPException(422, str(exc)) from exc
    return JSONResponse(job.to_json(), status_code=200 if job.status == "done" else 202)


@app.post("/api/v1/youtube/import-playlist", status_code=202)
def youtube_import_playlist(body: PlaylistImportRequest):
    if not ffmpeg_available():
        raise HTTPException(503, "ffmpeg no está instalado en el servidor")
    try:
        job = youtube.jobs.submit_playlist(body.playlist_id, body.title, profile_id=body.profile_id or "admin")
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
