import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/track.dart';
import 'config.dart';

class ApiException implements Exception {
  ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class MusicApi {
  MusicApi({http.Client? client, ServerConfig? config})
      : _client = client ?? http.Client(),
        _config = config ?? serverConfig;

  final http.Client _client;
  final ServerConfig _config;

  String get baseUrl => _config.baseUrl;

  String streamUrlForTrack(int trackId) =>
      '${_config.baseUrl}/api/v1/tracks/$trackId/stream';

  String coverUrlForTrack(int trackId) =>
      '${_config.baseUrl}/api/v1/tracks/$trackId/cover';

  String coverUrlForTrackObject(Track track) {
    if (track.coverUrl != null && track.coverUrl!.isNotEmpty) {
      if (track.coverUrl!.startsWith('http://') ||
          track.coverUrl!.startsWith('https://')) {
        return track.coverUrl!;
      }
      return '${_config.baseUrl}${track.coverUrl}';
    }
    return coverUrlForTrack(track.id);
  }

  Future<List<Track>> fetchTracks({
    String? search,
    int limit = 5000,
    int offset = 0,
  }) async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/tracks').replace(
      queryParameters: <String, String>{
        'limit': '$limit',
        'offset': '$offset',
        'sort': 'artist',
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    );

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(const Duration(seconds: 10));
    } catch (error) {
      throw ApiException(_connectionErrorMessage(error));
    }

    if (response.statusCode != 200) {
      throw ApiException('El servidor respondió ${response.statusCode}');
    }

    final body =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final items = body['items'] as List<dynamic>? ?? const <dynamic>[];
    return items
        .map((item) => Track.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<Map<String, dynamic>> health() async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/health');
    final http.Response response;
    try {
      response = await _client.get(uri).timeout(const Duration(seconds: 5));
    } catch (error) {
      throw ApiException(_connectionErrorMessage(error));
    }

    if (response.statusCode != 200) {
      throw ApiException('El servidor respondió ${response.statusCode}');
    }

    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  String _connectionErrorMessage(Object error) {
    if (kIsWeb) {
      return 'No se pudo conectar con ${_config.baseUrl}. '
          'En Web verifica que el servidor esté activo y tenga CORS habilitado '
          '(Access-Control-Allow-Origin): $error';
    }
    return 'No se pudo conectar con ${_config.baseUrl}: $error';
  }
}

final MusicApi defaultMusicApi = MusicApi();
