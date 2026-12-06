/// Estado de una importación de YouTube en el servidor.
class ImportJob {
  const ImportJob({
    required this.id,
    required this.videoId,
    required this.status,
    this.title,
    this.progress = 0,
    this.trackId,
    this.error,
  });

  final String id;
  final String videoId;
  final String status; // queued | downloading | processing | done | error
  final String? title;
  final double progress;
  final int? trackId;
  final String? error;

  bool get isActive =>
      status == 'queued' || status == 'downloading' || status == 'processing';
  bool get isDone => status == 'done';
  bool get isError => status == 'error';

  String get statusLabel => switch (status) {
        'queued' => 'En cola…',
        'downloading' => 'Descargando ${(progress * 100).round()}%',
        'processing' => 'Procesando…',
        'done' => 'Guardada en tu servidor',
        'error' => 'Error: ${error ?? 'desconocido'}',
        _ => status,
      };

  factory ImportJob.fromJson(Map<String, dynamic> json) {
    return ImportJob(
      id: json['id'] as String,
      videoId: json['video_id'] as String? ?? json['playlist_id'] as String? ?? '',
      status: json['status'] as String? ?? 'queued',
      title: json['title'] as String?,
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      trackId: (json['track_id'] as num?)?.toInt(),
      error: json['error'] as String?,
    );
  }
}

/// Resultado de búsqueda en YouTube devuelto por el servidor (video o playlist/álbum).
class YoutubeResult {
  const YoutubeResult({
    required this.type,
    required this.title,
    required this.channel,
    required this.thumbnailUrl,
    this.videoId,
    this.playlistId,
    this.durationMs,
    this.trackId,
    this.job,
  });

  final String type; // 'video' o 'playlist'
  final String title;
  final String channel;
  final String thumbnailUrl;
  final String? videoId;
  final String? playlistId;
  final int? durationMs;

  /// Id de la canción en el servidor si ya fue guardada.
  final int? trackId;

  /// Importación en curso (si la hay).
  final ImportJob? job;

  bool get isPlaylist => type == 'playlist';

  factory YoutubeResult.fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String? ?? 'video';
    final job = json['job'];
    return YoutubeResult(
      type: type,
      title: json['title'] as String? ?? 'Sin título',
      channel: json['channel'] as String? ?? '',
      thumbnailUrl: json['thumbnail_url'] as String? ?? '',
      videoId: json['video_id'] as String?,
      playlistId: json['playlist_id'] as String?,
      durationMs: (json['duration_ms'] as num?)?.toInt(),
      trackId: (json['track_id'] as num?)?.toInt(),
      job: job is Map<String, dynamic> ? ImportJob.fromJson(job) : null,
    );
  }

  String get durationLabel {
    final ms = durationMs;
    if (ms == null || ms <= 0) return '';
    final d = Duration(milliseconds: ms);
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (d.inHours > 0) {
      final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
      return '${d.inHours}:$minutes:$seconds';
    }
    return '${d.inMinutes}:$seconds';
  }
}
