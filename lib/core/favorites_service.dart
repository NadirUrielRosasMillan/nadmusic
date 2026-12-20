import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FavoritesService extends ChangeNotifier {
  static const String _favKey = 'nadmusic_favorites_set_v1';
  final Set<int> _favoriteTrackIds = {};
  bool _initialized = false;

  Set<int> get favoriteTrackIds => Set.unmodifiable(_favoriteTrackIds);

  Future<void> init() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_favKey) ?? [];
      _favoriteTrackIds.addAll(list.map((e) => int.tryParse(e) ?? -1).where((id) => id > 0));
    } catch (_) {}
    _initialized = true;
    notifyListeners();
  }

  bool isFavorite(int trackId) => _favoriteTrackIds.contains(trackId);

  Future<void> toggleFavorite(int trackId) async {
    await init();
    if (_favoriteTrackIds.contains(trackId)) {
      _favoriteTrackIds.remove(trackId);
    } else {
      _favoriteTrackIds.add(trackId);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_favKey, _favoriteTrackIds.map((e) => e.toString()).toList());
    } catch (_) {}
  }
}

final FavoritesService favoritesService = FavoritesService();
