import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track.dart';
import 'profile_service.dart';

class RecentTracksService extends ChangeNotifier {
  final Map<String, List<Track>> _profileRecents = {};

  String get _currentKey => 'nadmusic_recent_${profileService.currentProfile.id}';

  List<Track> get tracks {
    final key = _currentKey;
    if (!_profileRecents.containsKey(key)) {
      _loadProfileRecent(key);
      return const [];
    }
    return List.unmodifiable(_profileRecents[key]!);
  }

  Future<void> _loadProfileRecent(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(key);
      if (str != null && str.isNotEmpty) {
        final list = jsonDecode(str) as List<dynamic>;
        _profileRecents[key] = list.map((e) => Track.fromJson(e as Map<String, dynamic>)).toList();
      } else {
        _profileRecents[key] = [];
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> init() async {
    await _loadProfileRecent(_currentKey);
  }

  Future<void> addTrack(Track track) async {
    final key = _currentKey;
    final list = _profileRecents.putIfAbsent(key, () => []);
    list.removeWhere((t) => t.id == track.id);
    list.insert(0, track);
    if (list.length > 20) {
      list.removeRange(20, list.length);
    }
    notifyListeners();
    await _save(key, list);
  }

  Future<void> removeTrack(int trackId) async {
    final key = _currentKey;
    final list = _profileRecents.putIfAbsent(key, () => []);
    final before = list.length;
    list.removeWhere((t) => t.id == trackId);
    if (list.length != before) {
      notifyListeners();
      await _save(key, list);
    }
  }

  Future<void> _save(String key, List<Track> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = list.map((t) => t.toJson()).toList();
      await prefs.setString(key, jsonEncode(jsonList));
    } catch (_) {}
  }
}

final RecentTracksService recentTracksService = RecentTracksService();
