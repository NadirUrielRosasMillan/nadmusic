"""Búsqueda en YouTube e importación de audio a la biblioteca usando yt-dlp."""

from __future__ import annotations

import logging
import re
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any

import mutagen
from yt_dlp import YoutubeDL
from yt_dlp.version import __version__ as YTDLP_VERSION

from . import library
from .config import (
    AUDIO_FORMAT,
    FFMPEG_LOCATION,
    MAX_PARALLEL_DOWNLOADS,
    MUSIC_DIR,
    YOUTUBE_SUBDIR,
)

log = logging.getLogger(__name__)

VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
_TOPIC_RE = re.compile(r"\s*-\s*Topic$", re.IGNORECASE)
_VEVO_RE = re.compile(r"VEVO$")
_NOISE_RE = re.compile(
    r"\s*[(\[](?:official\s*(?:music\s*)?(?:video|audio|lyric\s*video|visualizer)?|"
    r"video\s*oficial|audio\s*oficial|lyric\s*video|lyrics?|letra|visualizer|"
    r"en\s*vivo|hd|4k|hq|explicit|clean)[)\]]",
    re.IGNORECASE,
)

ACTIVE_STATUSES = {"queued", "downloading", "processing"}


def _base_opts() -> dict[str, Any]:
    opts: dict[str, Any] = {"quiet": True, "no_warnings": True, "noprogress": True}
    if FFMPEG_LOCATION:
        opts["ffmpeg_location"] = FFMPEG_LOCATION
    return opts


def _clean_channel(name: str | None) -> str:
    name = _TOPIC_RE.sub("", name or "").strip()
    return _VEVO_RE.sub("", name).strip()


# --------------------------------------------------------------------------- #
# Búsqueda
# --------------------------------------------------------------------------- #

def search(query: str, limit: int = 20) -> list[dict[str, Any]]:
    query = query.strip()
    opts = _base_opts() | {"extract_flat": "in_playlist", "skip_download": True}

    if "youtube.com" in query or "youtu.be" in query:
        with YoutubeDL(opts) as ydl:
            info = ydl.extract_info(query, download=False) or {}
        if info.get("_type") == "playlist" or "list=" in query:
            pl_id = query
            return [{
                "type": "playlist",
                "playlist_id": pl_id,
                "title": info.get("title") or "Álbum / Playlist de YouTube",
                "channel": _clean_channel(info.get("uploader") or info.get("channel")),
                "thumbnail_url": "",
                "url": query,
            }]

    with YoutubeDL(opts) as ydl:
        info_vid = ydl.extract_info(f"ytsearch{limit}:{query}", download=False) or {}
        info_pl = ydl.extract_info(f"ytsearch{limit}:{query} album playlist", download=False) or {}

    raw_entries = (info_vid.get("entries") or []) + (info_pl.get("entries") or [])
    seen_ids = set()
    items = []

    video_ids = [e["id"] for e in raw_entries if e and e.get("id") and VIDEO_ID_RE.match(str(e.get("id")))]
    saved = library.track_ids_for_sources("youtube", video_ids)

    for e in raw_entries:
        if not e:
            continue
        eid = str(e.get("id", ""))
        if eid in seen_ids:
            continue
        seen_ids.add(eid)

        title = e.get("title") or eid
        channel = _clean_channel(e.get("channel") or e.get("uploader"))
        title_lower = title.lower()

        is_playlist = (
            e.get("_type") == "playlist" or
            e.get("is_playlist") or
            eid.startswith(("PL", "RD", "OLAK", "UU", "FL")) or
            "full album" in title_lower or
            "álbum completo" in title_lower or
            "album completo" in title_lower
        )

        if is_playlist or not VIDEO_ID_RE.match(eid):
            playlist_id = eid or e.get("url") or e.get("playlist_id")
            if not playlist_id:
                continue
            items.append({
                "type": "playlist",
                "playlist_id": playlist_id,
                "title": title,
                "channel": channel,
                "thumbnail_url": f"https://i.ytimg.com/vi/{e.get('thumbnail')}/hqdefault.jpg" if e.get('thumbnail') else "",
                "url": e.get("url") or f"https://www.youtube.com/playlist?list={playlist_id}",
            })
        else:
            video_id = eid
            duration = e.get("duration")
            job = jobs.active_job_for(video_id)
            items.append({
                "type": "video",
                "video_id": video_id,
                "title": title,
                "channel": channel,
                "duration_ms": int(duration * 1000) if duration else None,
                "thumbnail_url": f"https://i.ytimg.com/vi/{video_id}/hqdefault.jpg",
                "url": f"https://www.youtube.com/watch?v={video_id}",
                "track_id": saved.get(video_id),
                "job": job.to_json() if job else None,
            })
    return items[:limit * 2]


# --------------------------------------------------------------------------- #
# Importación
# --------------------------------------------------------------------------- #

@dataclass
class ImportJob:
    id: str
    video_id: str
    title: str | None = None
    status: str = "queued"  # queued | downloading | processing | done | error
    progress: float = 0.0
    track_id: int | None = None
    profile_id: str = "admin"
    error: str | None = None
    created_at: float = field(default_factory=time.time)

    def to_json(self) -> dict[str, Any]:
        data = asdict(self)
        data["progress"] = round(self.progress, 3)
        return data


def _metadata_from_info(info: dict[str, Any]) -> dict[str, Any]:
    raw_title = info.get("title") or info.get("id") or "Sin título"
    track = info.get("track")
    artists = info.get("artists") or ([info["artist"]] if info.get("artist") else None)
    channel = _clean_channel(info.get("channel") or info.get("uploader"))

    if track and artists:
        title, artist = track, ", ".join(artists)
    else:
        title = _NOISE_RE.sub("", raw_title).strip() or raw_title
        artist = channel
        for sep in (" - ", " – ", " — ", " | "):
            if sep in title:
                left, right = title.split(sep, 1)
                if left.strip() and right.strip():
                    artist, title = left.strip(), right.strip()
                break

    year = info.get("release_year")
    if not year and info.get("upload_date"):
        year = str(info["upload_date"])[:4]

    return {
        "title": title,
        "artist": artist or "Desconocido",
        "album": info.get("album"),
        "year": str(year) if year else None,
    }


def _apply_tags(path: Path, info: dict[str, Any]) -> None:
    meta = _metadata_from_info(info)
    try:
        audio = mutagen.File(path, easy=True)
        if audio is None:
            return
        if audio.tags is None:
            audio.add_tags()
        audio["title"] = meta["title"]
        audio["artist"] = meta["artist"]
        if meta["album"]:
            audio["album"] = meta["album"]
        if meta["year"]:
            audio["date"] = meta["year"]
        audio.save()
    except Exception:
        log.warning("No se pudieron escribir etiquetas en %s", path, exc_info=True)


def _final_path(info: dict[str, Any], out_dir: Path, video_id: str) -> Path:
    for item in info.get("requested_downloads") or []:
        filepath = item.get("filepath")
        if filepath and Path(filepath).is_file():
            return Path(filepath)
    matches = sorted(out_dir.glob(f"*[[]{video_id}[]].{AUDIO_FORMAT}"))
    if matches:
        return matches[0]
    raise RuntimeError("yt-dlp terminó pero no se encontró el archivo de audio")


def download_audio(job: ImportJob) -> int:
    out_dir = MUSIC_DIR / YOUTUBE_SUBDIR
    out_dir.mkdir(parents=True, exist_ok=True)

    def on_progress(d: dict[str, Any]) -> None:
        if d.get("status") == "downloading":
            job.status = "downloading"
            total = d.get("total_bytes") or d.get("total_bytes_estimate")
            if total:
                job.progress = min(0.9, (d.get("downloaded_bytes") or 0) / total * 0.9)
        elif d.get("status") == "finished":
            job.status = "processing"
            job.progress = 0.92

    def on_postprocess(d: dict[str, Any]) -> None:
        if d.get("status") == "started":
            job.status = "processing"

    fmt = "bestaudio[ext=m4a]/bestaudio/best" if AUDIO_FORMAT == "m4a" else "bestaudio/best"
    opts = _base_opts() | {
        "format": fmt,
        "outtmpl": str(out_dir / "%(title).150B [%(id)s].%(ext)s"),
        "windowsfilenames": True,
        "noplaylist": True,
        "writethumbnail": True,
        "overwrites": False,
        "progress_hooks": [on_progress],
        "postprocessor_hooks": [on_postprocess],
        "postprocessors": [
            {"key": "FFmpegThumbnailsConvertor", "format": "jpg", "when": "before_dl"},
            {"key": "FFmpegExtractAudio", "preferredcodec": AUDIO_FORMAT, "preferredquality": "192"},
            {"key": "FFmpegMetadata", "add_metadata": True},
            {"key": "EmbedThumbnail"},
        ],
    }

    url = f"https://www.youtube.com/watch?v={job.video_id}"
    with YoutubeDL(opts) as ydl:
        info = ydl.extract_info(url, download=True) or {}

    job.title = info.get("title") or job.title
    path = _final_path(info, out_dir, job.video_id)
    _apply_tags(path, info)
    return library.upsert_file(path, source="youtube", source_id=job.video_id, profile_id=job.profile_id)


class JobManager:
    def __init__(self) -> None:
        self._jobs: dict[str, ImportJob] = {}
        self._lock = threading.Lock()
        self._executor = ThreadPoolExecutor(
            max_workers=MAX_PARALLEL_DOWNLOADS, thread_name_prefix="yt-import"
        )

    def active_job_for(self, video_id: str) -> ImportJob | None:
        with self._lock:
            for job in self._jobs.values():
                if job.video_id == video_id and job.status in ACTIVE_STATUSES:
                    return job
        return None

    def get(self, job_id: str) -> ImportJob | None:
        with self._lock:
            return self._jobs.get(job_id)

    def list(self) -> list[ImportJob]:
        with self._lock:
            return sorted(self._jobs.values(), key=lambda j: j.created_at, reverse=True)

    def submit(self, video_id: str, title: str | None = None, profile_id: str = "admin") -> ImportJob:
        if not VIDEO_ID_RE.match(video_id):
            raise ValueError("video_id inválido")

        active = self.active_job_for(video_id)
        if active:
            return active

        job = ImportJob(id=uuid.uuid4().hex, video_id=video_id, title=title, profile_id=profile_id)
        existing = library.track_ids_for_sources("youtube", [video_id]).get(video_id)
        if existing:
            job.status, job.progress, job.track_id = "done", 1.0, existing

        with self._lock:
            self._jobs[job.id] = job
            self._prune()

        if job.status != "done":
            self._executor.submit(self._run, job)
        return job

    def submit_playlist(self, playlist_id: str, title: str | None = None, profile_id: str = "admin") -> ImportJob:
        job_id = uuid.uuid4().hex
        job = ImportJob(id=job_id, video_id=playlist_id, title=title or "Álbum / Playlist", status="queued", profile_id=profile_id)
        with self._lock:
            self._jobs[job_id] = job
            self._prune()
        self._executor.submit(self._run_playlist, job)
        return job

    def _run(self, job: ImportJob) -> None:
        try:
            job.status = "downloading"
            job.track_id = download_audio(job)
            job.progress = 1.0
            job.status = "done"
            log.info("Importada %s → track %s", job.video_id, job.track_id)
        except Exception as exc:  # noqa: BLE001
            log.exception("Falló la importación de %s", job.video_id)
            job.status = "error"
            job.error = str(exc)[:500]

def _fetch_apple_music_tracks(url: str) -> tuple[str, list[tuple[str, str]]]:
    import json
    import urllib.request
    match = re.search(r"/(?:album|song|playlist)/(?:[^/]+/)?(?:id)?(\d+)", url)
    if not match:
        match = re.search(r"(\d+)(?:\?|$)", url)
    if not match:
        return "", []
    entity_id = match.group(1)
    api_url = f"https://itunes.apple.com/lookup?id={entity_id}&entity=song"
    try:
        req = urllib.request.Request(api_url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        results = data.get("results") or []
        if not results:
            return "", []
        album_name = results[0].get("collectionName") or results[0].get("trackName") or "Álbum Apple Music"
        tracks = []
        for r in results:
            if r.get("wrapperType") == "track" and r.get("trackName"):
                tracks.append((r.get("artistName", ""), r.get("trackName", "")))
        return album_name, tracks
    except Exception as exc:
        log.warning("No se pudo consultar iTunes API para Apple Music URL %s: %s", url, exc)
        return "", []


    def _run_playlist(self, job: ImportJob) -> None:
        try:
            job.status = "downloading"
            job.progress = 0.0

            raw_input = job.video_id.strip()

            # 1. Si es enlace de Apple Music, consultar la API oficial de iTunes
            if "music.apple.com" in raw_input or "itunes.apple.com" in raw_input:
                album_title, apple_tracks = _fetch_apple_music_tracks(raw_input)
                if album_title:
                    job.title = album_title
                if apple_tracks:
                    total = len(apple_tracks)
                    success = 0
                    opts = _base_opts() | {"extract_flat": "in_playlist", "skip_download": True}
                    for i, (artist, song_title) in enumerate(apple_tracks):
                        query = f"{artist} - {song_title}".strip()
                        downloaded = False
                        for attempt in range(2):
                            try:
                                with YoutubeDL(opts) as ydl:
                                    search_info = ydl.extract_info(f"ytsearch1:{query}", download=False) or {}
                                entries = search_info.get("entries") or []
                                if entries and entries[0] and entries[0].get("id"):
                                    vid_str = str(entries[0]["id"])
                                    sub_job = ImportJob(id=uuid.uuid4().hex, video_id=vid_str, title=song_title)
                                    existing = library.track_ids_for_sources("youtube", [vid_str]).get(vid_str)
                                    if not existing:
                                        download_audio(sub_job)
                                    downloaded = True
                                    break
                            except Exception:
                                time.sleep(0.5)
                        if downloaded:
                            success += 1
                        time.sleep(0.3)
                        job.progress = min(0.95, (i + 1) / total)

                    job.progress = 1.0
                    job.status = "done"
                    log.info("Álbum Apple Music importado: %s (%s de %s canciones)", job.title, success, total)
                    return

            # 2. Para YouTube, Spotify y otras URLs externas
            if raw_input.startswith(("http://", "https://")):
                url = raw_input
            else:
                url = f"https://www.youtube.com/playlist?list={raw_input}"

            opts = _base_opts() | {"extract_flat": "in_playlist", "skip_download": True}
            with YoutubeDL(opts) as ydl:
                info = ydl.extract_info(url, download=False) or {}

            entries = info.get("entries") or []
            if job.title in (None, "Álbum / Playlist") and info.get("title"):
                job.title = info.get("title")

            if not entries and info.get("title"):
                album_title = info.get("title")
                uploader = info.get("uploader") or info.get("artist") or ""
                query = f"{album_title} {uploader} album".strip()
                log.info("Buscando en YouTube para URL externa '%s': %s", raw_input, query)
                with YoutubeDL(opts) as ydl:
                    search_info = ydl.extract_info(f"ytsearch20:{query}", download=False) or {}
                entries = search_info.get("entries") or []

            total = len(entries)
            if total == 0:
                raise RuntimeError("No se pudieron encontrar canciones para esta URL o lista de reproducción.")

            success = 0
            for i, entry in enumerate(entries):
                if not entry:
                    continue
                vid = entry.get("id") or entry.get("url")
                vtitle = entry.get("title")
                if vid:
                    vid_str = str(vid)
                    if "/" in vid_str:
                        match = VIDEO_ID_RE.search(vid_str)
                        if match:
                            vid_str = match.group(0)
                    if VIDEO_ID_RE.match(vid_str):
                        sub_job = ImportJob(id=uuid.uuid4().hex, video_id=vid_str, title=vtitle)
                        downloaded = False
                        for attempt in range(2):
                            try:
                                existing = library.track_ids_for_sources("youtube", [vid_str]).get(vid_str)
                                if not existing:
                                    download_audio(sub_job)
                                downloaded = True
                                break
                            except Exception:
                                time.sleep(0.5)
                        if downloaded:
                            success += 1
                        time.sleep(0.3)
                job.progress = min(0.95, (i + 1) / total)

            job.progress = 1.0
            job.status = "done"
            log.info("Playlist importada: %s (%s de %s canciones)", job.title, success, total)
        except Exception as exc:
            log.exception("Falló la importación de playlist %s", job.video_id)
            job.status = "error"
            job.error = str(exc)[:500]
            job.status = "error"
            job.error = str(exc)[:500]

    def _prune(self, keep: int = 200) -> None:
        finished = [j for j in self._jobs.values() if j.status not in ACTIVE_STATUSES]
        finished.sort(key=lambda j: j.created_at)
        for job in finished[: max(0, len(self._jobs) - keep)]:
            self._jobs.pop(job.id, None)


jobs = JobManager()

__all__ = ["search", "jobs", "ImportJob", "YTDLP_VERSION"]
