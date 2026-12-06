"""Configuración del servidor (todo se puede sobreescribir con variables de entorno)."""

import os
import shutil
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent

# Carpeta donde vive tu música. Si ya tenías una biblioteca, apunta aquí.
MUSIC_DIR = Path(os.environ.get("NADMUSIC_MUSIC_DIR", BASE_DIR / "music")).expanduser().resolve()

# Base de datos SQLite con el índice de canciones.
DB_PATH = Path(os.environ.get("NADMUSIC_DB_PATH", BASE_DIR / "nadmusic.db")).expanduser().resolve()

# Base de datos del servidor anterior (opcional). Si existe, se conservan sus ids de
# canciones para que las descargas hechas en la app sigan apuntando a la misma canción.
_legacy = os.environ.get("NADMUSIC_LEGACY_DB")
LEGACY_DB_PATH = Path(_legacy).expanduser().resolve() if _legacy else None

# Subcarpeta (dentro de MUSIC_DIR) donde se guardan las canciones importadas de YouTube.
YOUTUBE_SUBDIR = os.environ.get("NADMUSIC_YOUTUBE_SUBDIR", "YouTube")

# Formato final del audio: m4a (recomendado, sin recodificar), mp3 u opus.
AUDIO_FORMAT = os.environ.get("NADMUSIC_AUDIO_FORMAT", "m4a").lower()

# Ruta a ffmpeg si no está en el PATH.
FFMPEG_LOCATION = os.environ.get("NADMUSIC_FFMPEG") or None

# Descargas simultáneas.
MAX_PARALLEL_DOWNLOADS = max(1, int(os.environ.get("NADMUSIC_MAX_DOWNLOADS", "2")))

AUDIO_EXTENSIONS = {".mp3", ".m4a", ".aac", ".flac", ".ogg", ".opus", ".wav"}

AUDIO_MIME_TYPES = {
    ".mp3": "audio/mpeg",
    ".m4a": "audio/mp4",
    ".aac": "audio/aac",
    ".flac": "audio/flac",
    ".ogg": "audio/ogg",
    ".opus": "audio/ogg",
    ".wav": "audio/wav",
}


def ffmpeg_available() -> bool:
    return bool(FFMPEG_LOCATION) or shutil.which("ffmpeg") is not None
