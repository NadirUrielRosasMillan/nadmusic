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

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'duration_ms': durationMs,
        'track_no': trackNo,
        'year': year,
        'cover_url': coverUrl,
      };

  Track copyWith({
    int? id,
    String? title,
    String? artist,
    String? album,
    int? durationMs,
    int? trackNo,
    int? year,
    String? coverUrl,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      durationMs: durationMs ?? this.durationMs,
      trackNo: trackNo ?? this.trackNo,
      year: year ?? this.year,
      coverUrl: coverUrl ?? this.coverUrl,
    );
  }

  static final RegExp _topicSuffixRegex = RegExp(
    r'\s*[-–—]\s*topic$',
    caseSensitive: false,
  );

  static final RegExp _noiseBracketRegex = RegExp(
    r'\s*[(\[](?:official\s*(?:music\s*)?(?:video|audio|lyric\s*video|visualizer)?|video\s*oficial|audio\s*oficial|lyric\s*video|lyrics?|letra|visualizer|en\s*vivo|live|hd|4k|hq|remastered(?:\s*\d{4})?|explicit|clean)[)\]]',
    caseSensitive: false,
  );

  static final RegExp _multiSpaceRegex = RegExp(r'\s{2,}');

  static const Set<String> _placeholderArtists = {
    '',
    'youtube',
    'youtube music',
    'yt music',
    'yt',
    'desconocido',
    'artista desconocido',
    'unknown',
    'unknown artist',
    'various artists',
    'varios artistas',
    'various',
    'sin artista',
    'na',
    'n/a',
    'none',
    '<unknown>',
    'topic',
  };

  static const Set<String> _placeholderAlbums = {
    '',
    'youtube',
    'youtube music',
    'yt music',
    'sin álbum',
    'sin album',
    'unknown',
    'unknown album',
    'downloads',
    'descargas',
    'na',
    'n/a',
  };

  static bool isPlaceholderArtist(String value) {
    final normalized = value.trim().toLowerCase();
    if (_placeholderArtists.contains(normalized)) return true;
    if (normalized.contains('youtube music') || normalized == 'youtube') {
      return true;
    }
    return false;
  }

  static bool isPlaceholderAlbum(String value) {
    final normalized = value.trim().toLowerCase();
    if (_placeholderAlbums.contains(normalized)) return true;
    if (normalized.contains('youtube music')) return true;
    return false;
  }

  static String cleanTitleText(String rawTitle) {
    var cleaned = rawTitle.replaceAll(_noiseBracketRegex, '').trim();
    cleaned = cleaned.replaceAll(_multiSpaceRegex, ' ');
    return cleaned.isEmpty ? rawTitle.trim() : cleaned;
  }

  static String cleanArtistText(String rawArtist) {
    var cleaned = rawArtist.replaceAll(_topicSuffixRegex, '').trim();
    cleaned = cleaned.replaceAll(_multiSpaceRegex, ' ');
    return cleaned;
  }

  static ({String? artist, String title}) splitArtistAndTitle(String rawTitle) {
    final cleaned = cleanTitleText(rawTitle);
    for (final separator in const [' - ', ' — ', ' – ', ' | ']) {
      final idx = cleaned.indexOf(separator);
      if (idx > 0 && idx + separator.length < cleaned.length) {
        final left = cleaned.substring(0, idx).trim();
        final right = cleaned.substring(idx + separator.length).trim();
        if (left.isNotEmpty &&
            right.isNotEmpty &&
            !isPlaceholderArtist(left)) {
          return (artist: left, title: right);
        }
      }
    }
    return (artist: null, title: cleaned);
  }

  bool get hasPlaceholderArtist => isPlaceholderArtist(artist);

  /// Normaliza títulos con ruido de YouTube y extrae "Artista - Canción"
  /// cuando el campo [artist] viene como "YouTube Music" o desconocido.
  Track normalized() {
    var nextArtist = cleanArtistText(artist);
    var nextTitle = cleanTitleText(title);
    var nextAlbum = album.trim();

    if (isPlaceholderArtist(nextArtist)) {
      final split = splitArtistAndTitle(nextTitle);
      if (split.artist != null) {
        nextArtist = split.artist!;
        nextTitle = split.title;
      }
    }

    if (isPlaceholderAlbum(nextAlbum)) {
      nextAlbum = 'Sin álbum';
    }

    if (nextArtist == artist && nextTitle == title && nextAlbum == album) {
      return this;
    }

    return copyWith(
      title: nextTitle,
      artist: nextArtist,
      album: nextAlbum,
    );
  }

  String get subtitle {
    if (album.isEmpty || album == 'Sin álbum' || isPlaceholderAlbum(album)) {
      return artist;
    }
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
