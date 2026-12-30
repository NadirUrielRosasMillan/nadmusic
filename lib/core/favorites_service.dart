import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'profile_service.dart';

class FavoritesService extends ChangeNotifier {
  final Map<String, Set<int>> _profileFavorites = {};

  String get _currentKey => 'nadmusic_favorites_${profileService.currentProfile.id}';

  Set<int> get favoriteTrackIds {
    final key = _currentKey;
    if (!_profileFavorites.containsKey(key)) {
      _loadProfileFavorites(key);
      return const {};
    }
    return Set.unmodifiable(_profileFavorites[key]!);
  }

  Future<void> _loadProfileFavorites(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(key) ?? [];
      final set = list.map((e) => int.tryParse(e) ?? -1).where((id) => id > 0).toSet();
      _profileFavorites[key] = set;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> init() async {
    await _loadProfileFavorites(_currentKey);
  }

  bool isFavorite(int trackId) {
    return favoriteTrackIds.contains(trackId);
  }

  Future<void> removeFavorite(int trackId) async {
    if (isFavorite(trackId)) await toggleFavorite(trackId);
  }

  Future<void> toggleFavorite(int trackId) async {
    final key = _currentKey;
    final set = _profileFavorites.putIfAbsent(key, () => {});
    if (set.contains(trackId)) {
      set.remove(trackId);
    } else {
      set.add(trackId);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(key, set.map((e) => e.toString()).toList());
    } catch (_) {}
  }
}

final FavoritesService favoritesService = FavoritesService();
