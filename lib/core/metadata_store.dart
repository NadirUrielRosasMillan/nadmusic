import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/track.dart';

class ResolvedTrackMetadata {
  const ResolvedTrackMetadata({
    required this.title,
    required this.artist,
    this.album,
  });

  final String title;
  final String artist;
  final String? album;

  Map<String, dynamic> toJson() => {
        'title': title,
        'artist': artist,
        if (album != null) 'album': album,
      };

  factory ResolvedTrackMetadata.fromJson(Map<String, dynamic> json) {
    return ResolvedTrackMetadata(
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      album: json['album'] as String?,
    );
  }
}

class MetadataCandidate {
  const MetadataCandidate({
    required this.title,
    required this.artist,
    this.album,
    this.durationMs,
    required this.source,
  });

  final String title;
  final String artist;
  final String? album;
  final int? durationMs;
  final String source;
}

class TrackMetadataStore extends ChangeNotifier {
  TrackMetadataStore({http.Client? client}) : _client = client ?? http.Client();

  static const String _prefsKey = 'nadmusic_resolved_metadata_v1';

  final http.Client _client;
  final Map<int, ResolvedTrackMetadata> _cache = {};
  final Set<int> _attemptedIds = {};
  final Map<int, Future<Track>> _inFlight = {};
  final List<Track> _backgroundQueue = [];
  bool _backgroundRunning = false;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final id = int.tryParse(entry.key);
          if (id != null && entry.value is Map<String, dynamic>) {
            final meta = ResolvedTrackMetadata.fromJson(
              entry.value as Map<String, dynamic>,
            );
            if (meta.artist.isNotEmpty &&
                !Track.isPlaceholderArtist(meta.artist)) {
              _cache[id] = meta;
            }
          }
        }
        if (_cache.isNotEmpty) {
          notifyListeners();
        }
      }
    } catch (_) {
      // Ignorar errores de lectura de caché
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = <String, dynamic>{
        for (final entry in _cache.entries)
          entry.key.toString(): entry.value.toJson(),
      };
      await prefs.setString(_prefsKey, jsonEncode(map));
    } catch (_) {
      // Ignorar errores de escritura en plataformas sin soporte
    }
  }

  Future<void> clearCache() async {
    _cache.clear();
    _attemptedIds.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
    notifyListeners();
  }

  Track displayTrack(Track raw) {
    final normalized = raw.normalized();
    final cached = _cache[raw.id];
    if (cached == null) return normalized;

    final nextTitle =
        cached.title.trim().isNotEmpty ? cached.title : normalized.title;
    final nextArtist = cached.artist.trim().isNotEmpty &&
            !Track.isPlaceholderArtist(cached.artist)
        ? cached.artist
        : normalized.artist;
    final nextAlbum = (cached.album != null &&
            cached.album!.trim().isNotEmpty &&
            !Track.isPlaceholderAlbum(cached.album!))
        ? cached.album!
        : normalized.album;

    return normalized.copyWith(
      title: nextTitle,
      artist: nextArtist,
      album: nextAlbum,
    );
  }

  bool needsOnlineResolution(Track raw) {
    if (_cache.containsKey(raw.id) || _attemptedIds.contains(raw.id)) {
      return false;
    }
    final normalized = raw.normalized();
    return normalized.hasPlaceholderArtist;
  }

  Future<void> saveResolvedMetadata(
    int trackId, {
    required String title,
    required String artist,
    String? album,
  }) async {
    final cleanArtist = Track.cleanArtistText(artist);
    if (cleanArtist.isEmpty || Track.isPlaceholderArtist(cleanArtist)) {
      return;
    }
    final cleanTitle = Track.cleanTitleText(title);
    final cleanAlbum = (album != null &&
            album.trim().isNotEmpty &&
            !Track.isPlaceholderAlbum(album))
        ? album.trim()
        : null;

    _cache[trackId] = ResolvedTrackMetadata(
      title: cleanTitle,
      artist: cleanArtist,
      album: cleanAlbum,
    );
    _attemptedIds.add(trackId);
    notifyListeners();
    await _persist();
  }

  Future<Track> resolveTrack(Track raw) {
    final existing = displayTrack(raw);
    if (!existing.hasPlaceholderArtist || _attemptedIds.contains(raw.id)) {
      return Future.value(existing);
    }

    final active = _inFlight[raw.id];
    if (active != null) return active;

    final future = _resolveTrackInternal(raw, existing).whenComplete(() {
      _inFlight.remove(raw.id);
    });
    _inFlight[raw.id] = future;
    return future;
  }

  Future<Track> _resolveTrackInternal(Track raw, Track existing) async {
    _attemptedIds.add(raw.id);
    try {
      final query = existing.title;
      final candidates = await _fetchCandidates(query);
      final best = _pickBestCandidate(
        candidates,
        targetTitle: existing.title,
        targetDurationMs: raw.durationMs,
      );

      if (best != null && !Track.isPlaceholderArtist(best.artist)) {
        await saveResolvedMetadata(
          raw.id,
          title: best.title.isNotEmpty ? best.title : existing.title,
          artist: best.artist,
          album: best.album,
        );
        return displayTrack(raw);
      }
    } catch (_) {
      // Silencioso para no interrumpir reproducción ni carga de biblioteca
    }
    return existing;
  }

  void resolveTracksInBackground(List<Track> tracks) {
    final existingIds = _backgroundQueue.map((t) => t.id).toSet();
    for (final track in tracks) {
      if (needsOnlineResolution(track) && !existingIds.contains(track.id)) {
        _backgroundQueue.add(track);
        existingIds.add(track.id);
      }
    }
    if (!_backgroundRunning && _backgroundQueue.isNotEmpty) {
      unawaited(_processBackgroundQueue());
    }
  }

  Future<void> _processBackgroundQueue() async {
    _backgroundRunning = true;
    try {
      while (_backgroundQueue.isNotEmpty) {
        final batch = <Track>[];
        while (batch.length < 2 && _backgroundQueue.isNotEmpty) {
          batch.add(_backgroundQueue.removeAt(0));
        }
        await Future.wait(batch.map(resolveTrack));
        if (_backgroundQueue.isNotEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 220));
        }
      }
    } finally {
      _backgroundRunning = false;
    }
  }

  Future<List<MetadataCandidate>> searchMetadataCandidates(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    return _fetchCandidates(trimmed);
  }

  Future<List<MetadataCandidate>> _fetchCandidates(String query) async {
    final results = await Future.wait([
      _searchItunes(query),
      _searchLrclib(query),
    ]);
    return [...results[0], ...results[1]];
  }

  Future<List<MetadataCandidate>> _searchItunes(String query) async {
    try {
      final uri = Uri.https('itunes.apple.com', '/search', {
        'term': query,
        'media': 'music',
        'entity': 'song',
        'limit': '8',
      });
      final response =
          await _client.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return const [];

      final json = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      ) as Map<String, dynamic>;
      final items = json['results'] as List<dynamic>? ?? const [];
      return items
          .whereType<Map<String, dynamic>>()
          .map((item) {
            final artist = (item['artistName'] as String? ?? '').trim();
            final title = (item['trackName'] as String? ?? '').trim();
            final album = (item['collectionName'] as String? ?? '').trim();
            final durationMs = (item['trackTimeMillis'] as num?)?.toInt();
            return MetadataCandidate(
              title: title,
              artist: artist,
              album: album.isEmpty ? null : album,
              durationMs: durationMs,
              source: 'iTunes',
            );
          })
          .where(
            (c) =>
                c.title.isNotEmpty &&
                c.artist.isNotEmpty &&
                !Track.isPlaceholderArtist(c.artist),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<MetadataCandidate>> _searchLrclib(String query) async {
    try {
      final uri = Uri.https('lrclib.net', '/api/search', {'q': query});
      final response = await _client.get(
        uri,
        headers: const {'User-Agent': 'NadMusic/1.0'},
      ).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return const [];

      final items = jsonDecode(
        utf8.decode(response.bodyBytes, allowMalformed: true),
      ) as List<dynamic>;
      return items
          .whereType<Map<String, dynamic>>()
          .take(8)
          .map((item) {
            final artist = (item['artistName'] as String? ?? '').trim();
            final title = (item['trackName'] as String? ?? '').trim();
            final album = (item['albumName'] as String? ?? '').trim();
            final durationSec = (item['duration'] as num?)?.toDouble();
            return MetadataCandidate(
              title: title,
              artist: artist,
              album: album.isEmpty ? null : album,
              durationMs:
                  durationSec != null ? (durationSec * 1000).round() : null,
              source: 'LRCLIB',
            );
          })
          .where(
            (c) =>
                c.title.isNotEmpty &&
                c.artist.isNotEmpty &&
                !Track.isPlaceholderArtist(c.artist),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  MetadataCandidate? _pickBestCandidate(
    List<MetadataCandidate> candidates, {
    required String targetTitle,
    int? targetDurationMs,
  }) {
    if (candidates.isEmpty) return null;

    final normTarget = _simplifyForCompare(targetTitle);
    final targetTokens = normTarget.split(' ').where((t) => t.isNotEmpty).toSet();

    MetadataCandidate? best;
    double bestScore = -1;

    for (final candidate in candidates) {
      final normCandidate = _simplifyForCompare(candidate.title);
      if (normCandidate.isEmpty) continue;

      double score = 0;
      if (normCandidate == normTarget) {
        score += 100;
      } else if (normCandidate.contains(normTarget) ||
          normTarget.contains(normCandidate)) {
        score += 65;
      }

      if (targetTokens.isNotEmpty) {
        final candTokens =
            normCandidate.split(' ').where((t) => t.isNotEmpty).toSet();
        final overlap = targetTokens.intersection(candTokens).length;
        final union = targetTokens.union(candTokens).length;
        if (union > 0) {
          score += (overlap / union) * 50;
        }
      }

      if (targetDurationMs != null &&
          targetDurationMs > 0 &&
          candidate.durationMs != null &&
          candidate.durationMs! > 0) {
        final diffSec =
            (targetDurationMs - candidate.durationMs!).abs() / 1000.0;
        if (diffSec <= 4) {
          score += 35;
        } else if (diffSec <= 12) {
          score += 20;
        } else if (diffSec > 35) {
          score -= 30;
        }
      }

      if (candidate.source == 'iTunes') {
        score += 5;
      }

      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }

    return bestScore >= 45 ? best : null;
  }

  static String _simplifyForCompare(String text) {
    final cleaned = Track.cleanTitleText(text).toLowerCase();
    return cleaned
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}

final TrackMetadataStore trackMetadataStore = TrackMetadataStore();
