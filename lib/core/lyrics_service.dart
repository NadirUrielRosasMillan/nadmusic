import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';
import 'metadata_store.dart';

class LrcLine {
  const LrcLine({
    required this.timestamp,
    required this.text,
  });

  final Duration timestamp;
  final String text;
}

class LyricsResult {
  const LyricsResult({
    required this.trackName,
    required this.artistName,
    this.albumName,
    this.durationSeconds,
    this.plainLyrics,
    this.syncedLyrics,
    required this.lines,
  });

  final String trackName;
  final String artistName;
  final String? albumName;
  final double? durationSeconds;
  final String? plainLyrics;
  final String? syncedLyrics;
  final List<LrcLine> lines;

  bool get isSynced => lines.isNotEmpty;
  bool get hasAnyLyrics =>
      lines.isNotEmpty || (plainLyrics != null && plainLyrics!.trim().isNotEmpty);

  Map<String, dynamic> toJson() => {
        'trackName': trackName,
        'artistName': artistName,
        if (albumName != null) 'albumName': albumName,
        if (durationSeconds != null) 'duration': durationSeconds,
        if (plainLyrics != null) 'plainLyrics': plainLyrics,
        if (syncedLyrics != null) 'syncedLyrics': syncedLyrics,
      };

  factory LyricsResult.fromJson(Map<String, dynamic> json) {
    final synced = json['syncedLyrics'] as String?;
    final plain = json['plainLyrics'] as String?;
    final lines = (synced != null && synced.trim().isNotEmpty)
        ? LrcParser.parse(synced)
        : const <LrcLine>[];
    return LyricsResult(
      trackName: (json['trackName'] as String? ?? '').trim(),
      artistName: (json['artistName'] as String? ?? '').trim(),
      albumName: (json['albumName'] as String?)?.trim(),
      durationSeconds: (json['duration'] as num?)?.toDouble(),
      plainLyrics: plain?.trim(),
      syncedLyrics: synced?.trim(),
      lines: lines,
    );
  }
}

class LrcParser {
  static final RegExp _timestampRegex =
      RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
  static final RegExp _metaTagRegex = RegExp(r'^\[[a-zA-Z]+:.*\]$');

  static List<LrcLine> parse(String lrc) {
    final result = <LrcLine>[];
    final rawLines = const LineSplitter().convert(lrc);

    for (final rawLine in rawLines) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;

      final matches = _timestampRegex.allMatches(trimmed).toList();
      if (matches.isEmpty) {
        if (_metaTagRegex.hasMatch(trimmed)) continue;
        continue;
      }

      final text = trimmed.replaceAll(_timestampRegex, '').trim();
      if (text.isEmpty) continue;

      for (final match in matches) {
        final minutes = int.tryParse(match.group(1) ?? '') ?? 0;
        final seconds = int.tryParse(match.group(2) ?? '') ?? 0;
        final fracRaw = match.group(3);
        var millis = 0;
        if (fracRaw != null && fracRaw.isNotEmpty) {
          if (fracRaw.length == 1) {
            millis = (int.tryParse(fracRaw) ?? 0) * 100;
          } else if (fracRaw.length == 2) {
            millis = (int.tryParse(fracRaw) ?? 0) * 10;
          } else {
            millis = int.tryParse(fracRaw.substring(0, 3)) ?? 0;
          }
        }
        result.add(
          LrcLine(
            timestamp: Duration(
              minutes: minutes,
              seconds: seconds,
              milliseconds: millis,
            ),
            text: text,
          ),
        );
      }
    }

    result.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return result;
  }
}

class LyricsService {
  LyricsService({
    http.Client? client,
    TrackMetadataStore? metadataStore,
  })  : _client = client ?? http.Client(),
        _metadataStore = metadataStore ?? trackMetadataStore;

  static const String _prefsPrefix = 'nadmusic_lyrics_v1_';
  static const Map<String, String> _headers = {
    'User-Agent': 'NadMusic/1.0 (https://github.com/NadirUrielRosasMillan/nadmusic)',
  };

  final http.Client _client;
  final TrackMetadataStore _metadataStore;
  final Map<int, LyricsResult> _memoryCache = {};

  Future<LyricsResult?> getLyricsForTrack(Track rawTrack) async {
    final cached = await _getCached(rawTrack.id);
    if (cached != null) return cached;

    var track = _metadataStore.displayTrack(rawTrack);
    if (track.hasPlaceholderArtist) {
      track = await _metadataStore.resolveTrack(rawTrack);
    }

    final cleanTitle = Track.cleanTitleText(track.title);
    final hasRealArtist = !track.hasPlaceholderArtist;
    final cleanArtist = hasRealArtist ? Track.cleanArtistText(track.artist) : '';

    LyricsResult? found;
    if (hasRealArtist) {
      found = await _fetchExact(
        trackName: cleanTitle,
        artistName: cleanArtist,
        albumName: Track.isPlaceholderAlbum(track.album) ? null : track.album,
        durationSeconds:
            track.durationMs != null ? (track.durationMs! / 1000).round() : null,
      );
    }

    if (found == null) {
      final query = hasRealArtist ? '$cleanArtist $cleanTitle' : cleanTitle;
      final candidates = await searchLyrics(query);
      found = _pickBestLyrics(
        candidates,
        targetTitle: cleanTitle,
        targetArtist: hasRealArtist ? cleanArtist : null,
        targetDurationMs: rawTrack.durationMs,
      );
    }

    if (found != null) {
      await _saveToCache(rawTrack.id, found);
      if (rawTrack.hasPlaceholderArtist &&
          found.artistName.isNotEmpty &&
          !Track.isPlaceholderArtist(found.artistName)) {
        await _metadataStore.saveResolvedMetadata(
          rawTrack.id,
          title: found.trackName.isNotEmpty ? found.trackName : cleanTitle,
          artist: found.artistName,
          album: found.albumName,
        );
      }
    }

    return found;
  }

  Future<void> saveManualLyrics(int trackId, LyricsResult result) async {
    await _saveToCache(trackId, result);
    if (result.artistName.isNotEmpty &&
        !Track.isPlaceholderArtist(result.artistName)) {
      await _metadataStore.saveResolvedMetadata(
        trackId,
        title: result.trackName,
        artist: result.artistName,
        album: result.albumName,
      );
    }
  }

  Future<LyricsResult?> _getCached(int trackId) async {
    final mem = _memoryCache[trackId];
    if (mem != null) return mem;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsPrefix$trackId');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final parsed = LyricsResult.fromJson(decoded);
      if (parsed.hasAnyLyrics) {
        _memoryCache[trackId] = parsed;
        return parsed;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _saveToCache(int trackId, LyricsResult result) async {
    _memoryCache[trackId] = result;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_prefsPrefix$trackId', jsonEncode(result.toJson()));
    } catch (_) {}
  }

  Future<LyricsResult?> _fetchExact({
    required String trackName,
    required String artistName,
    String? albumName,
    int? durationSeconds,
  }) async {
    try {
      final params = <String, String>{
        'track_name': trackName,
        'artist_name': artistName,
        if (albumName != null && albumName.isNotEmpty) 'album_name': albumName,
        if (durationSeconds != null && durationSeconds > 0)
          'duration': '$durationSeconds',
      };
      final uri = Uri.https('lrclib.net', '/api/get', params);
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        final json = jsonDecode(
          utf8.decode(response.bodyBytes, allowMalformed: true),
        ) as Map<String, dynamic>;
        final parsed = LyricsResult.fromJson(json);
        if (parsed.hasAnyLyrics) return parsed;
      }

      // Reintentar sin duración/álbum si la versión exacta dio 404
      if (response.statusCode == 404 &&
          (durationSeconds != null || albumName != null)) {
        final fallbackUri = Uri.https('lrclib.net', '/api/get', {
          'track_name': trackName,
          'artist_name': artistName,
        });
        final fallbackRes = await _client
            .get(fallbackUri, headers: _headers)
            .timeout(const Duration(seconds: 6));
        if (fallbackRes.statusCode == 200) {
          final json = jsonDecode(
            utf8.decode(fallbackRes.bodyBytes, allowMalformed: true),
          ) as Map<String, dynamic>;
          final parsed = LyricsResult.fromJson(json);
          if (parsed.hasAnyLyrics) return parsed;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<List<LyricsResult>> searchLyrics(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final uri = Uri.https('lrclib.net', '/api/search', {'q': trimmed});
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return const [];

      final list = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      ) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(LyricsResult.fromJson)
          .where((r) => r.hasAnyLyrics)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  LyricsResult? _pickBestLyrics(
    List<LyricsResult> candidates, {
    required String targetTitle,
    String? targetArtist,
    int? targetDurationMs,
  }) {
    if (candidates.isEmpty) return null;

    final normTitle = _normalize(targetTitle);
    final normArtist = targetArtist != null ? _normalize(targetArtist) : '';

    LyricsResult? best;
    double bestScore = -999;

    for (final candidate in candidates) {
      var score = 0.0;
      final cTitle = _normalize(candidate.trackName);
      final cArtist = _normalize(candidate.artistName);

      if (cTitle == normTitle) {
        score += 80;
      } else if (cTitle.contains(normTitle) || normTitle.contains(cTitle)) {
        score += 45;
      }

      if (normArtist.isNotEmpty) {
        if (cArtist == normArtist) {
          score += 60;
        } else if (cArtist.contains(normArtist) ||
            normArtist.contains(cArtist)) {
          score += 35;
        }
      }

      if (candidate.isSynced) {
        score += 25;
      }

      if (targetDurationMs != null &&
          targetDurationMs > 0 &&
          candidate.durationSeconds != null &&
          candidate.durationSeconds! > 0) {
        final diff =
            (targetDurationMs / 1000.0 - candidate.durationSeconds!).abs();
        if (diff <= 4) {
          score += 30;
        } else if (diff <= 15) {
          score += 15;
        } else if (diff > 40) {
          score -= 25;
        }
      }

      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }

    return bestScore >= 30 ? best : null;
  }

  static String _normalize(String text) {
    return Track.cleanTitleText(text)
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

final LyricsService lyricsService = LyricsService();
