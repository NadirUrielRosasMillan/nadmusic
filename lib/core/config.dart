import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://loose-front-cognitive-sons.trycloudflare.com',
);

class ServerConfig extends ChangeNotifier {
  static const String _prefKey = 'nadmusic_server_url_v2';

  ServerConfig({String initialUrl = kApiBaseUrl})
      : _baseUrl = normalize(initialUrl);

  String _baseUrl;

  String get baseUrl => _baseUrl;

  static String normalize(String url) {
    var trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static bool isValidUrl(String url) {
    final normalized = normalize(url);
    final uri = Uri.tryParse(normalized);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKey);
      if (saved != null && saved.isNotEmpty && isValidUrl(saved)) {
        _baseUrl = normalize(saved);
      } else {
        _baseUrl = normalize(kApiBaseUrl);
        await prefs.setString(_prefKey, _baseUrl);
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setBaseUrl(String newUrl) async {
    final normalized = normalize(newUrl);
    if (!isValidUrl(normalized)) {
      throw ArgumentError('URL de servidor inválida: $newUrl');
    }
    if (_baseUrl != normalized) {
      _baseUrl = normalized;
      notifyListeners();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefKey, normalized);
      } catch (_) {}
    }
  }
}

final ServerConfig serverConfig = ServerConfig();
