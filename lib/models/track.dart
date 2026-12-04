class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    this.durationMs,
    this.trackNo,
    this.year,
    this.coverUrl,
  });

  final int id;
  final String title;
  final String artist;
  final String album;
  final int? durationMs;
  final int? trackNo;
  final int? year;
  final String? coverUrl;

  factory Track.fromJson(Map<String, dynamic> json) {
    return Track(
      id: (json['id'] as num).toInt(),
      title: json['title'] as String? ?? 'Sin título',
      artist: json['artist'] as String? ?? 'Desconocido',
      album: json['album'] as String? ?? 'Sin álbum',
      durationMs: (json['duration_ms'] as num?)?.toInt(),
      trackNo: (json['track_no'] as num?)?.toInt(),
      year: (json['year'] as num?)?.toInt(),
      coverUrl: json['cover_url'] as String?,
    );
  }

  String get subtitle {
    if (album.isEmpty || album == 'Sin álbum') return artist;
    return '$artist · $album';
  }

  String get durationLabel {
    final ms = durationMs;
    if (ms == null || ms <= 0) return '--:--';
    final total = Duration(milliseconds: ms);
    final minutes = total.inMinutes;
    final seconds = total.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}
