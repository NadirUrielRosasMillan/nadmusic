import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../../core/config.dart';
import '../../models/track.dart';

enum PlayerRepeatMode { off, all, one }

class PlayerController extends ChangeNotifier {
  PlayerController({
    AudioPlayer? player,
    ServerConfig? config,
  })  : _injectedPlayer = player,
        _config = config ?? serverConfig;

  final AudioPlayer? _injectedPlayer;
  final ServerConfig _config;
  AudioPlayer? _player;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  List<Track> _queue = [];
  int _currentIndex = -1;

  bool _loading = false;
  String? _error;
  bool _isShuffle = false;
  PlayerRepeatMode _repeatMode = PlayerRepeatMode.off;

  List<Track> get queue => List.unmodifiable(_queue);
  int get currentIndex => _currentIndex;
  Track? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _queue[_currentIndex]
          : null;

  bool get loading => _loading;
  String? get error => _error;
  bool get isPlaying => _player?.playing ?? false;
  Duration get position => _player?.position ?? Duration.zero;
  Duration get duration => _player?.duration ?? Duration.zero;

  bool get isShuffle => _isShuffle;
  PlayerRepeatMode get repeatMode => _repeatMode;

  bool get hasNext {
    if (_queue.isEmpty) return false;
    if (_isShuffle ||
        _repeatMode == PlayerRepeatMode.all ||
        _repeatMode == PlayerRepeatMode.one) {
      return true;
    }
    return _currentIndex >= 0 && _currentIndex + 1 < _queue.length;
  }

  bool get hasPrevious {
    if (_queue.isEmpty) return false;
    if (position.inSeconds > 3) return true;
    if (_isShuffle ||
        _repeatMode == PlayerRepeatMode.all ||
        _repeatMode == PlayerRepeatMode.one) {
      return true;
    }
    return _currentIndex > 0;
  }

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;

    final player = _injectedPlayer ?? AudioPlayer();
    _player = player;
    _subscriptions.addAll([
      player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed) {
          _onTrackCompleted();
        }
        notifyListeners();
      }),
      player.positionStream.listen((_) => notifyListeners()),
      player.durationStream.listen((_) => notifyListeners()),
      player.errorStream.listen((Object error) {
        _error = 'Error de reproducción: $error';
        _loading = false;
        notifyListeners();
      }),
    ]);
    return player;
  }

  Future<void> playQueue(List<Track> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    _queue = List.from(tracks);
    _currentIndex = initialIndex.clamp(0, _queue.length - 1);
    await _loadAndPlayCurrent();
  }

  Future<void> playTrack(Track track, {List<Track>? queue}) async {
    if (queue != null && queue.isNotEmpty) {
      _queue = List.from(queue);
      _currentIndex = _queue.indexWhere((t) => t.id == track.id);
      if (_currentIndex == -1) {
        _queue.insert(0, track);
        _currentIndex = 0;
      }
    } else {
      final index = _queue.indexWhere((t) => t.id == track.id);
      if (index != -1) {
        _currentIndex = index;
      } else {
        _queue = [track];
        _currentIndex = 0;
      }
    }
    await _loadAndPlayCurrent();
  }

  Future<void> _loadAndPlayCurrent() async {
    final track = currentTrack;
    if (track == null) return;

    final player = _ensurePlayer();
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final url = '${_config.baseUrl}/api/v1/tracks/${track.id}/stream';

      Uri? artUri;
      if (track.coverUrl != null && track.coverUrl!.isNotEmpty) {
        final coverStr = track.coverUrl!;
        artUri = Uri.parse(coverStr.startsWith('http') ? coverStr : '${_config.baseUrl}$coverStr');
      } else {
        artUri = Uri.parse('${_config.baseUrl}/api/v1/tracks/${track.id}/cover');
      }

      final audioSource = AudioSource.uri(
        Uri.parse(url),
        tag: MediaItem(
          id: track.id.toString(),
          album: track.album,
          title: track.title,
          artist: track.artist,
          artUri: artUri,
        ),
      );

      await player.setAudioSource(audioSource);
      _loading = false;
      notifyListeners();
      await player.play();
    } catch (error) {
      _loading = false;
      _error = 'No se pudo reproducir "${track.title}": $error';
      notifyListeners();
    }
  }

  void _onTrackCompleted() {
    if (_repeatMode == PlayerRepeatMode.one) {
      _loadAndPlayCurrent();
      return;
    }
    if (hasNext) {
      next();
    }
  }

  Future<void> next() async {
    if (_queue.isEmpty) return;

    if (_repeatMode == PlayerRepeatMode.one) {
      await _loadAndPlayCurrent();
      return;
    }

    if (_isShuffle) {
      if (_queue.length > 1) {
        int nextIndex;
        final rand = math.Random();
        do {
          nextIndex = rand.nextInt(_queue.length);
        } while (nextIndex == _currentIndex);
        _currentIndex = nextIndex;
      }
    } else if (_currentIndex + 1 < _queue.length) {
      _currentIndex++;
    } else if (_repeatMode == PlayerRepeatMode.all) {
      _currentIndex = 0;
    } else {
      return;
    }

    await _loadAndPlayCurrent();
  }

  Future<void> previous() async {
    if (_queue.isEmpty) return;

    if (position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }

    if (_repeatMode == PlayerRepeatMode.one) {
      await _loadAndPlayCurrent();
      return;
    }

    if (_isShuffle) {
      if (_queue.length > 1) {
        int prevIndex;
        final rand = math.Random();
        do {
          prevIndex = rand.nextInt(_queue.length);
        } while (prevIndex == _currentIndex);
        _currentIndex = prevIndex;
      }
    } else if (_currentIndex > 0) {
      _currentIndex--;
    } else if (_repeatMode == PlayerRepeatMode.all) {
      _currentIndex = _queue.length - 1;
    } else {
      await seek(Duration.zero);
      return;
    }

    await _loadAndPlayCurrent();
  }

  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    notifyListeners();
  }

  void toggleRepeat() {
    switch (_repeatMode) {
      case PlayerRepeatMode.off:
        _repeatMode = PlayerRepeatMode.all;
        break;
      case PlayerRepeatMode.all:
        _repeatMode = PlayerRepeatMode.one;
        break;
      case PlayerRepeatMode.one:
        _repeatMode = PlayerRepeatMode.off;
        break;
    }
    notifyListeners();
  }

  Future<void> retryCurrent() async {
    final track = currentTrack;
    if (track != null) {
      await _loadAndPlayCurrent();
    }
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final item = _queue.removeAt(oldIndex);
    _queue.insert(newIndex, item);

    if (_currentIndex == oldIndex) {
      _currentIndex = newIndex;
    } else if (oldIndex < _currentIndex && newIndex >= _currentIndex) {
      _currentIndex--;
    } else if (oldIndex > _currentIndex && newIndex <= _currentIndex) {
      _currentIndex++;
    }
    notifyListeners();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    _queue.removeAt(index);
    if (index == _currentIndex) {
      if (_queue.isEmpty) {
        _currentIndex = -1;
        _player?.stop();
      } else {
        _currentIndex = _currentIndex.clamp(0, _queue.length - 1);
        _loadAndPlayCurrent();
      }
    } else if (index < _currentIndex) {
      _currentIndex--;
    }
    notifyListeners();
  }

  bool _isKaraokeMode = false;
  double _vocalLevel = 1.0;

  bool get isKaraokeMode => _isKaraokeMode;
  double get vocalLevel => _vocalLevel;

  void toggleKaraokeMode() {
    _isKaraokeMode = !_isKaraokeMode;
    if (_isKaraokeMode && _vocalLevel == 1.0) {
      _vocalLevel = 0.0;
    }
    notifyListeners();
  }

  void setVocalLevel(double level) {
    _vocalLevel = level.clamp(0.0, 1.0);
    if (_vocalLevel > 0.1 && !_isKaraokeMode) {
      _isKaraokeMode = true;
    } else if (_vocalLevel >= 0.95) {
      _isKaraokeMode = false;
    }
    notifyListeners();
  }

  Future<void> togglePlayPause() async {
    final player = _player;
    if (player == null) return;
    if (player.playing) {
      await player.pause();
    } else {
      await player.play();
    }
    notifyListeners();
  }

  Future<void> seek(Duration position) async {
    final player = _player;
    if (player == null) return;
    await player.seek(position);
    notifyListeners();
  }

  @override
  void dispose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _player?.dispose();
    super.dispose();
  }
}

final PlayerController playerController = PlayerController();
