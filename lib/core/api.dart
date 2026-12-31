import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/track.dart';
import '../models/youtube_result.dart';
import 'config.dart';
import 'profile_service.dart';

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
    String? profileId,
    int limit = 5000,
    int offset = 0,
  }) async {
    final activeProfile = profileId ?? profileService.currentProfile.id;
    final uri = Uri.parse('${_config.baseUrl}/api/v1/tracks').replace(
      queryParameters: <String, String>{
        'limit': '$limit',
        'offset': '$offset',
        'sort': 'artist',
        'profile_id': activeProfile,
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

  Future<Map<String, dynamic>> fetchStats() async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/stats');
    return await _sendJson(() => _client.get(uri), const Duration(seconds: 10));
  }

  Future<List<Map<String, dynamic>>> fetchProfiles() async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/profiles');
    final body = await _sendJson(() => _client.get(uri), const Duration(seconds: 10));
    final items = body['items'] as List<dynamic>? ?? const <dynamic>[];
    return items.map((e) => e as Map<String, dynamic>).toList();
  }

  Future<void> saveProfileOnServer({
    String? id,
    required String name,
    required String pin,
    required String avatarIconName,
    required bool isAdmin,
  }) async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/profiles');
    await _sendJson(
      () => _client.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          if (id != null) 'id': id,
          'name': name,
          'pin': pin,
          'avatar_icon': avatarIconName,
          'is_admin': isAdmin,
        }),
      ),
      const Duration(seconds: 10),
    );
  }

  Future<void> deleteProfileOnServer(String profileId) async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/profiles/$profileId');
    await _sendJson(() => _client.delete(uri), const Duration(seconds: 10));
  }

  Future<Track> fetchTrack(int trackId) async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/tracks/$trackId');
    final body = await _sendJson(() => _client.get(uri), const Duration(seconds: 10));
    return Track.fromJson(body);
  }

  /// Busca canciones en YouTube a través del servidor.
  Future<List<YoutubeResult>> searchYoutube(String query, {int limit = 20}) async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/youtube/search').replace(
      queryParameters: <String, String>{'q': query.trim(), 'limit': '$limit'},
    );
    final body = await _sendJson(() => _client.get(uri), const Duration(seconds: 30));
    final items = body['items'] as List<dynamic>? ?? const <dynamic>[];
    return items
        .map((item) => YoutubeResult.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  /// Pide al servidor que descargue el audio del video y lo agregue a la biblioteca.
  Future<ImportJob> importFromYoutube(String videoId, {String? title, String? profileId}) async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/youtube/import');
    final activeProfile = profileId ?? profileService.currentProfile.id;
    final body = await _sendJson(
      () => _client.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({'video_id': videoId, 'title': title, 'profile_id': activeProfile}),
      ),
      const Duration(seconds: 15),
    );
    return ImportJob.fromJson(body);
  }

  /// Pide al servidor que descargue una playlist o álbum completo de YouTube.
  Future<ImportJob> importPlaylistFromYoutube(String playlistId, {String? title, String? profileId}) async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/youtube/import-playlist');
    final activeProfile = profileId ?? profileService.currentProfile.id;
    final body = await _sendJson(
      () => _client.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({'playlist_id': playlistId, 'title': title, 'profile_id': activeProfile}),
      ),
      const Duration(seconds: 30),
    );
    return ImportJob.fromJson(body);
  }

  Future<ImportJob> fetchImportJob(String jobId) async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/jobs/$jobId');
    final body = await _sendJson(() => _client.get(uri), const Duration(seconds: 10));
    return ImportJob.fromJson(body);
  }

  /// Borra la canción (archivo y registro) del servidor y avisa a las
  /// pantallas que muestran la biblioteca para que se recarguen.
  Future<void> deleteTrackFromServer(int trackId) async {
    final uri = Uri.parse('${_config.baseUrl}/api/v1/tracks/$trackId');
    await _sendJson(() => _client.delete(uri), const Duration(seconds: 15));
    notifyLibraryChanged();
  }

  Future<Map<String, dynamic>> _sendJson(
    Future<http.Response> Function() request,
    Duration timeout,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } catch (error) {
      throw ApiException(_connectionErrorMessage(error));
    }

    final text = utf8.decode(response.bodyBytes);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 404 && text.contains('Not Found')) {
        throw ApiException(
          'Tu servidor no soporta esta función. Actualízalo con el código de /server.',
        );
      }
      String detail = 'El servidor respondió ${response.statusCode}';
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map && decoded['detail'] is String) {
          detail = decoded['detail'] as String;
        }
      } catch (_) {}
      throw ApiException(detail);
    }
    return jsonDecode(text) as Map<String, dynamic>;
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

/// Se incrementa cada vez que la biblioteca del servidor cambia (canción
/// eliminada o importada) para que las pantallas se recarguen solas.
final ValueNotifier<int> libraryChanges = ValueNotifier<int>(0);

void notifyLibraryChanged() => libraryChanges.value++;
