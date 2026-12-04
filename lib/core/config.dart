import 'package:flutter/foundation.dart';

const String kApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://192.168.0.29:8000',
);

class ServerConfig extends ChangeNotifier {
  ServerConfig({String initialUrl = kApiBaseUrl})
      : _baseUrl = normalize(initialUrl);

  String _baseUrl;

  String get baseUrl => _baseUrl;

  static String normalize(String url) {
    var trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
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

  void setBaseUrl(String newUrl) {
    final normalized = normalize(newUrl);
    if (!isValidUrl(normalized)) {
      throw ArgumentError('URL de servidor inválida: $newUrl');
    }
    if (_baseUrl != normalized) {
      _baseUrl = normalized;
      notifyListeners();
    }
  }
}

final ServerConfig serverConfig = ServerConfig();
