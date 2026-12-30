import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track.dart';
import 'config.dart';
import 'profile_service.dart';

class DownloadService extends ChangeNotifier {
  DownloadService();

  final Map<String, Map<int, Track>> _profileDownloads = {};

  String get _currentKey => 'nadmusic_downloads_${profileService.currentProfile.id}';

  Map<int, Track> get _activeMap {
    final key = _currentKey;
    if (!_profileDownloads.containsKey(key)) {
      _loadProfileDownloads(key);
      return {};
    }
    return _profileDownloads[key]!;
  }

  bool isDownloaded(int trackId) => _activeMap.containsKey(trackId);

  List<Track> get downloadedTracks => _activeMap.values.toList();

  Future<void> _loadProfileDownloads(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(key);
      final map = <int, Track>{};
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final list = jsonDecode(jsonStr) as List<dynamic>;
        for (final item in list) {
          final track = Track.fromJson(item as Map<String, dynamic>);
          map[track.id] = track;
        }
      }
      _profileDownloads[key] = map;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> init() async {
    await _loadProfileDownloads(_currentKey);
  }

  Future<void> cacheTracks(List<Track> tracks) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = tracks.map((t) => t.toJson()).toList();
      await prefs.setString('nadmusic_cached_track_objects_v1', jsonEncode(jsonList));
    } catch (_) {}
  }

  Future<List<Track>> getCachedTracks() async {
    return downloadedTracks;
  }

  Future<String?> getLocalAudioPath(Track track, {ServerConfig? config}) async {
    if (!isDownloaded(track.id)) return null;
    final cfg = config ?? serverConfig;
    final streamUrl = '${cfg.baseUrl}/api/v1/tracks/${track.id}/stream';
    try {
      final fileInfo = await DefaultCacheManager().getFileFromCache(streamUrl);
      if (fileInfo != null && fileInfo.file.existsSync()) {
        return fileInfo.file.path;
      }
    } catch (_) {}
    return null;
  }

  Future<String?> getLocalCoverPath(Track track, {ServerConfig? config}) async {
    if (!isDownloaded(track.id)) return null;
    final cfg = config ?? serverConfig;
    final coverUrl = track.coverUrl != null && track.coverUrl!.isNotEmpty
        ? (track.coverUrl!.startsWith('http') ? track.coverUrl! : '${cfg.baseUrl}${track.coverUrl}')
        : '${cfg.baseUrl}/api/v1/tracks/${track.id}/cover';
    try {
      final fileInfo = await DefaultCacheManager().getFileFromCache(coverUrl);
      if (fileInfo != null && fileInfo.file.existsSync()) {
        return fileInfo.file.path;
      }
    } catch (_) {}
    return null;
  }

  Future<void> downloadTrack(Track track, {ServerConfig? config}) async {
    final key = _currentKey;
    final map = _profileDownloads.putIfAbsent(key, () => {});

    if (!kIsWeb) {
      final cfg = config ?? serverConfig;
      final streamUrl = '${cfg.baseUrl}/api/v1/tracks/${track.id}/stream';
      final coverUrl = track.coverUrl != null && track.coverUrl!.isNotEmpty
          ? (track.coverUrl!.startsWith('http') ? track.coverUrl! : '${cfg.baseUrl}${track.coverUrl}')
          : '${cfg.baseUrl}/api/v1/tracks/${track.id}/cover';

      await DefaultCacheManager().downloadFile(streamUrl);
      await DefaultCacheManager().downloadFile(coverUrl);
    }

    map[track.id] = track;
    notifyListeners();
    await _saveProfileDownloads(key, map);
  }

  Future<void> removeDownload(int trackId) async {
    final key = _currentKey;
    final map = _profileDownloads.putIfAbsent(key, () => {});
    if (map.containsKey(trackId)) {
      final track = map.remove(trackId);
      if (track != null && !kIsWeb) {
        try {
          final cfg = serverConfig;
          final streamUrl = '${cfg.baseUrl}/api/v1/tracks/${track.id}/stream';
          final coverUrl = track.coverUrl != null && track.coverUrl!.isNotEmpty
              ? (track.coverUrl!.startsWith('http') ? track.coverUrl! : '${cfg.baseUrl}${track.coverUrl}')
              : '${cfg.baseUrl}/api/v1/tracks/${track.id}/cover';
          await DefaultCacheManager().removeFile(streamUrl);
          await DefaultCacheManager().removeFile(coverUrl);
        } catch (_) {}
      }
      notifyListeners();
      await _saveProfileDownloads(key, map);
    }
  }

  Future<void> clearAllDownloads() async {
    final key = _currentKey;
    final map = _profileDownloads.putIfAbsent(key, () => {});
    for (final track in map.values) {
      if (!kIsWeb) {
        try {
          final cfg = serverConfig;
          final streamUrl = '${cfg.baseUrl}/api/v1/tracks/${track.id}/stream';
          final coverUrl = track.coverUrl != null && track.coverUrl!.isNotEmpty
              ? (track.coverUrl!.startsWith('http') ? track.coverUrl! : '${cfg.baseUrl}${track.coverUrl}')
              : '${cfg.baseUrl}/api/v1/tracks/${track.id}/cover';
          await DefaultCacheManager().removeFile(streamUrl);
          await DefaultCacheManager().removeFile(coverUrl);
        } catch (_) {}
      }
    }
    map.clear();
    notifyListeners();
    await _saveProfileDownloads(key, map);
  }

  Future<void> _saveProfileDownloads(String key, Map<int, Track> map) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = map.values.map((t) => t.toJson()).toList();
      await prefs.setString(key, jsonEncode(jsonList));
    } catch (_) {}
  }
}

final DownloadService downloadService = DownloadService();
