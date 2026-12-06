# Servidor NadMusic

API (FastAPI) compatible con la app: sirve tu biblioteca y permite **buscar en YouTube
y guardar canciones en el servidor** con `yt-dlp`.

## Requisitos

- Python 3.10+
- `ffmpeg` en el PATH (o define `NADMUSIC_FFMPEG`)

## Instalación

```bash
cd server
python -m venv .venv
# Windows: .venv\Scripts\activate   |   Linux/macOS: source .venv/bin/activate
pip install -r requirements.txt
```

## Ejecutar

```bash
# Usa la carpeta donde ya tienes tu música (si existe)
export NADMUSIC_MUSIC_DIR=/ruta/a/tu/musica      # PowerShell: $env:NADMUSIC_MUSIC_DIR="D:\Musica"
uvicorn nadmusic_server.main:app --host 0.0.0.0 --port 8000
```

Documentación interactiva: `http://<ip-del-servidor>:8000/docs`

## Variables de entorno

| Variable | Por defecto | Descripción |
|---|---|---|
| `NADMUSIC_MUSIC_DIR` | `server/music` | Carpeta de la biblioteca |
| `NADMUSIC_DB_PATH` | `server/nadmusic.db` | Índice SQLite |
| `NADMUSIC_YOUTUBE_SUBDIR` | `YouTube` | Subcarpeta para las importaciones |
| `NADMUSIC_AUDIO_FORMAT` | `m4a` | `m4a`, `mp3` u `opus` |
| `NADMUSIC_FFMPEG` | — | Ruta a ffmpeg |
| `NADMUSIC_MAX_DOWNLOADS` | `2` | Descargas simultáneas |

## Endpoints nuevos

| Método | Ruta | Uso |
|---|---|---|
| GET | `/api/v1/youtube/search?q=...&limit=20` | Busca videos |
| POST | `/api/v1/youtube/import` `{"video_id": "..."}` | Descarga el audio a la biblioteca |
| GET | `/api/v1/jobs/{id}` | Progreso de una importación |
| GET | `/api/v1/jobs` | Últimas importaciones |

> Mantén `yt-dlp` actualizado (`pip install -U yt-dlp`): YouTube cambia seguido y las
> versiones viejas dejan de funcionar.
>
> Úsalo solo con contenido que tengas derecho a descargar; descargar de YouTube puede ir
> contra sus Términos de Servicio.
