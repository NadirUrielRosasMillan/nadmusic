import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track.dart';

class RecentTracksService {
  static const String _key = 'nadmusic_recent_tracks_v1';
  final List<Track> _recent = [];
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_key);
      if (str != null && str.isNotEmpty) {
        final list = jsonDecode(str) as List<dynamic>;
        _recent.clear();
        _recent.addAll(list.map((e) => Track.fromJson(e as Map<String, dynamic>)));
      }
    } catch (_) {}
    _initialized = true;
  }

  List<Track> get tracks => List.unmodifiable(_recent);

  Future<void> addTrack(Track track) async {
    await init();
    _recent.removeWhere((t) => t.id == track.id);
    _recent.insert(0, track);
    if (_recent.length > 20) {
      _recent.removeRange(20, _recent.length);
    }
    await _save();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = _recent.map((t) => t.toJson()).toList();
      await prefs.setString(_key, jsonEncode(jsonList));
    } catch (_) {}
  }
}

final RecentTracksService recentTracksService = RecentTracksService();
