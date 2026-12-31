import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../features/player/player_controller.dart';
import 'api.dart';
import 'config.dart';
import 'profile_service.dart';

class SharePlaySession {
  SharePlaySession({
    required this.code,
    required this.hostName,
    required this.trackId,
    required this.positionMs,
    required this.isPlaying,
    required this.participantCount,
  });

  final String code;
  final String hostName;
  final int? trackId;
  final int positionMs;
  final bool isPlaying;
  final int participantCount;

  factory SharePlaySession.fromJson(Map<String, dynamic> json) {
    return SharePlaySession(
      code: json['code'] as String? ?? '8392',
      hostName: json['host_name'] as String? ?? 'Admin',
      trackId: json['track_id'] as int?,
      positionMs: json['position_ms'] as int? ?? 0,
      isPlaying: json['is_playing'] as bool? ?? false,
      participantCount: json['participant_count'] as int? ?? 1,
    );
  }
}

class SharePlayService extends ChangeNotifier {
  Timer? _pollTimer;
  SharePlaySession? _activeSession;
  bool _isHost = false;
  bool _isJoined = false;

  SharePlaySession? get activeSession => _activeSession;
  bool get isHost => _isHost;
  bool get isJoined => _isJoined;
  bool get isActive => _isHost || _isJoined;

  Future<void> hostSession(int? trackId, int positionMs, bool isPlaying) async {
    try {
      final uri = Uri.parse('${serverConfig.baseUrl}/api/v1/shareplay/host');
      final resp = await http.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'host_name': profileService.currentProfile.name,
          'track_id': trackId,
          'position_ms': positionMs,
          'is_playing': isPlaying,
        }),
      );
      if (resp.statusCode == 200 || resp.statusCode == 201) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        _activeSession = SharePlaySession.fromJson(data);
        _isHost = true;
        _isJoined = false;
        _startPolling();
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<bool> joinSession(String code) async {
    try {
      final uri = Uri.parse('${serverConfig.baseUrl}/api/v1/shareplay/join');
      final resp = await http.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code': code.trim(),
          'participant_name': profileService.currentProfile.name,
        }),
      );
      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        _activeSession = SharePlaySession.fromJson(data);
        _isHost = false;
        _isJoined = true;
        _startPolling();
        notifyListeners();
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> updateControl({int? trackId, int? positionMs, bool? isPlaying}) async {
    if (!isActive || _activeSession == null) return;
    try {
      final uri = Uri.parse('${serverConfig.baseUrl}/api/v1/shareplay/control');
      await http.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'code': _activeSession!.code,
          'track_id': trackId ?? _activeSession!.trackId,
          'position_ms': positionMs ?? _activeSession!.positionMs,
          'is_playing': isPlaying ?? _activeSession!.isPlaying,
          'sender': profileService.currentProfile.name,
        }),
      );
      await fetchCurrentSession();
    } catch (_) {}
  }

  Future<void> fetchCurrentSession() async {
    if (_activeSession == null) return;
    try {
      final uri = Uri.parse('${serverConfig.baseUrl}/api/v1/shareplay/session?code=${_activeSession!.code}');
      final resp = await http.get(uri);
      if (resp.statusCode == 200) {
        final data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        final newSession = SharePlaySession.fromJson(data);
        _activeSession = newSession;
        notifyListeners();

        if (_isJoined && newSession.trackId != null) {
          final curId = playerController.currentTrack?.id;
          if (curId != newSession.trackId) {
            try {
              final track = await defaultMusicApi.fetchTrack(newSession.trackId!);
              await playerController.playTrack(track);
              if (newSession.positionMs > 0) {
                await playerController.seek(Duration(milliseconds: newSession.positionMs));
              }
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      fetchCurrentSession();
    });
  }

  void leaveSession() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _activeSession = null;
    _isHost = false;
    _isJoined = false;
    notifyListeners();
  }
}

final SharePlayService sharePlayService = SharePlayService();
