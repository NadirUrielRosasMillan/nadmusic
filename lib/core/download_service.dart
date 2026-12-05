import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track.dart';
import 'config.dart';

class DownloadService {
  DownloadService();

  static const String _downloadedTracksKey = 'nadmusic_downloaded_track_objects_v2';
  static const String _cachedTrackObjectsKey = 'nadmusic_cached_track_objects_v1';

  final Map<int, Track> _downloadedTracks = {};
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_downloadedTracksKey);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final list = jsonDecode(jsonStr) as List<dynamic>;
        for (final item in list) {
          final track = Track.fromJson(item as Map<String, dynamic>);
          _downloadedTracks[track.id] = track;
        }
      }
    } catch (_) {}
    _initialized = true;
  }

  bool isDownloaded(int trackId) => _downloadedTracks.containsKey(trackId);

  List<Track> get downloadedTracks => _downloadedTracks.values.toList();

  Future<void> cacheTracks(List<Track> tracks) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = tracks.map((t) => t.toJson()).toList();
      await prefs.setString(_cachedTrackObjectsKey, jsonEncode(jsonList));
    } catch (_) {}
  }

  Future<List<Track>> getCachedTracks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_cachedTrackObjectsKey);
      if (str != null && str.isNotEmpty) {
        final list = jsonDecode(str) as List<dynamic>;
        return list.map((e) => Track.fromJson(e as Map<String, dynamic>)).toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> downloadTrack(Track track, {ServerConfig? config}) async {
    await init();
    if (kIsWeb) {
      _downloadedTracks[track.id] = track;
      await _saveToPrefs();
      return;
    }

    final cfg = config ?? serverConfig;
    final streamUrl = '${cfg.baseUrl}/api/v1/tracks/${track.id}/stream';
    final coverUrl = track.coverUrl != null && track.coverUrl!.isNotEmpty
        ? (track.coverUrl!.startsWith('http') ? track.coverUrl! : '${cfg.baseUrl}${track.coverUrl}')
        : '${cfg.baseUrl}/api/v1/tracks/${track.id}/cover';

    try {
      await DefaultCacheManager().downloadFile(streamUrl);
      await DefaultCacheManager().downloadFile(coverUrl);
      _downloadedTracks[track.id] = track;
      await _saveToPrefs();
    } catch (e) {
      rethrow;
    }
  }

  Future<void> removeDownload(int trackId) async {
    await init();
    _downloadedTracks.remove(trackId);
    await _saveToPrefs();
  }

  Future<void> _saveToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = _downloadedTracks.values.map((t) => t.toJson()).toList();
      await prefs.setString(_downloadedTracksKey, jsonEncode(jsonList));
    } catch (_) {}
  }
}

final DownloadService downloadService = DownloadService();
