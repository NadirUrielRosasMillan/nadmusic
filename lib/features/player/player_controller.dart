import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../../core/config.dart';
import '../../core/metadata_store.dart';
import '../../core/recent_service.dart';
import '../../models/track.dart';

enum PlayerRepeatMode { off, all, one }

class PlayerController extends ChangeNotifier {
  PlayerController({
    AudioPlayer? player,
    ServerConfig? config,
    TrackMetadataStore? metadataStore,
  })  : _injectedPlayer = player,
        _config = config ?? serverConfig,
        _metadataStore = metadataStore ?? trackMetadataStore {
    _metadataStore.addListener(_onMetadataUpdated);
  }

  final AudioPlayer? _injectedPlayer;
  final ServerConfig _config;
  final TrackMetadataStore _metadataStore;
  AudioPlayer? _player;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  List<Track> _queue = [];
  int _currentIndex = -1;
  bool _audioSessionConfigured = false;
  bool _hasLoadedQueue = false;

  bool _loading = false;
  String? _error;
  bool _isShuffle = false;
  PlayerRepeatMode _repeatMode = PlayerRepeatMode.off;

  List<Track> get queue =>
      List.unmodifiable(_queue.map(_metadataStore.displayTrack));
  int get currentIndex => _currentIndex;
  Track? get currentTrack =>
      (_currentIndex >= 0 && _currentIndex < _queue.length)
          ? _metadataStore.displayTrack(_queue[_currentIndex])
          : null;

  void _onMetadataUpdated() {
    if (_queue.isNotEmpty) {
      notifyListeners();
    }
  }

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

  Future<void> _ensureAudioSessionActive() async {
    if (_injectedPlayer != null) return;
    try {
      final session = await AudioSession.instance;
      if (!_audioSessionConfigured) {
        await session.configure(const AudioSessionConfiguration.music());
        _audioSessionConfigured = true;
      }
      await session.setActive(true);
    } catch (_) {
      // Ignorar si no hay canal nativo disponible (ej. tests/web)
    }
  }

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;

    final player = _injectedPlayer ?? AudioPlayer();
    _player = player;
    _subscriptions.addAll([
      player.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed &&
            _repeatMode == PlayerRepeatMode.off &&
            !_isShuffle &&
            _currentIndex + 1 >= _queue.length) {
          // Fin natural de la cola
        }
        notifyListeners();
      }),
      player.currentIndexStream.listen((index) {
        if (index != null &&
            index >= 0 &&
            index < _queue.length &&
            index != _currentIndex) {
          _currentIndex = index;
          notifyListeners();
        }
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

  AudioSource _buildAudioSource(Track rawTrack) {
    final track = _metadataStore.displayTrack(rawTrack);
    final url = '${_config.baseUrl}/api/v1/tracks/${track.id}/stream';

    Uri? artUri;
    if (track.coverUrl != null && track.coverUrl!.isNotEmpty) {
      final coverStr = track.coverUrl!;
      artUri = Uri.parse(
        coverStr.startsWith('http') ? coverStr : '${_config.baseUrl}$coverStr',
      );
    } else {
      artUri = Uri.parse('${_config.baseUrl}/api/v1/tracks/${track.id}/cover');
    }

    final mediaItem = MediaItem(
      id: track.id.toString(),
      album: track.album,
      title: track.title,
      artist: track.artist,
      duration: track.durationMs != null
          ? Duration(milliseconds: track.durationMs!)
          : null,
      artUri: artUri,
    );

    if (_injectedPlayer != null || kIsWeb) {
      return AudioSource.uri(Uri.parse(url), tag: mediaItem);
    } else {
      return LockCachingAudioSource(Uri.parse(url), tag: mediaItem);
    }
  }

  Future<void> playQueue(List<Track> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    _queue = List.from(tracks);
    _currentIndex = initialIndex.clamp(0, _queue.length - 1);
    await _loadAndPlayQueue();
  }

  Future<void> playTrack(Track track, {List<Track>? queue, int initialIndex = -1}) async {
    bool queueChanged = false;
    if (queue != null && queue.isNotEmpty) {
      _queue = List.from(queue);
      _currentIndex = (initialIndex >= 0 && initialIndex < _queue.length)
          ? initialIndex
          : _queue.indexWhere((t) => t.id == track.id);
      if (_currentIndex == -1) {
        _queue.insert(0, track);
        _currentIndex = 0;
      }
      queueChanged = true;
    } else {
      final index = (initialIndex >= 0 && initialIndex < _queue.length)
          ? initialIndex
          : _queue.indexWhere((t) => t.id == track.id);
      if (index != -1) {
        _currentIndex = index;
      } else {
        _queue = [track];
        _currentIndex = 0;
        queueChanged = true;
      }
    }

    if (!queueChanged && _hasLoadedQueue && _player != null) {
      await _seekToIndexAndPlay(_currentIndex);
    } else {
      await _loadAndPlayQueue();
    }
  }

  Future<void> playNext(Track track) async {
    if (_queue.isEmpty || !_hasLoadedQueue || _player == null) {
      await playTrack(track);
      return;
    }
    final insertIndex = (_currentIndex >= 0 && _currentIndex < _queue.length) ? _currentIndex + 1 : _queue.length;
    _queue.insert(insertIndex, track);
    try {
      final source = _buildAudioSource(track);
      final currentSource = _player?.audioSource;
      if (currentSource is ConcatenatingAudioSource) {
        await currentSource.insert(insertIndex, source);
      } else {
        final sources = _queue.map(_buildAudioSource).toList(growable: false);
        final pos = _player?.position ?? Duration.zero;
        await _player?.setAudioSources(sources, initialIndex: _currentIndex, initialPosition: pos);
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> addToQueue(Track track) async {
    if (_queue.isEmpty || !_hasLoadedQueue || _player == null) {
      await playTrack(track);
      return;
    }
    final insertIndex = _queue.length;
    _queue.add(track);
    try {
      final source = _buildAudioSource(track);
      final currentSource = _player?.audioSource;
      if (currentSource is ConcatenatingAudioSource) {
        await currentSource.add(source);
      } else {
        final sources = _queue.map(_buildAudioSource).toList(growable: false);
        final pos = _player?.position ?? Duration.zero;
        await _player?.setAudioSources(sources, initialIndex: _currentIndex, initialPosition: pos);
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> _seekToIndexAndPlay(int index) async {
    final player = _ensurePlayer();
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await _ensureAudioSessionActive();
      await player.seek(Duration.zero, index: index);
      _loading = false;
      notifyListeners();
      await player.play();
    } catch (error) {
      _loading = false;
      _error = 'No se pudo reproducir "${currentTrack?.title ?? ''}": $error';
      notifyListeners();
    }
  }

  Future<void> _loadAndPlayQueue() async {
    final rawTrack = (_currentIndex >= 0 && _currentIndex < _queue.length)
        ? _queue[_currentIndex]
        : null;
    if (rawTrack == null) return;

    final player = _ensurePlayer();
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      await _ensureAudioSessionActive();
      if (_injectedPlayer == null &&
          _metadataStore.needsOnlineResolution(rawTrack)) {
        await _metadataStore
            .resolveTrack(rawTrack)
            .timeout(const Duration(milliseconds: 1400), onTimeout: () => rawTrack);
      }
      final sources = _queue.map(_buildAudioSource).toList(growable: false);
      await player.setAudioSources(
        sources,
        initialIndex: _currentIndex,
        initialPosition: Duration.zero,
      );
      if (kIsWeb && _currentIndex >= 0 && _currentIndex < _queue.length) {
        await player.seek(Duration.zero, index: _currentIndex);
      }
      await player.setShuffleModeEnabled(_isShuffle);
      await player.setLoopMode(_toLoopMode(_repeatMode));
      _hasLoadedQueue = true;
      _loading = false;
      notifyListeners();
      await player.play();
      recentTracksService.addTrack(rawTrack);
    } catch (error) {
      _hasLoadedQueue = false;
      _loading = false;
      final trackTitle = currentTrack?.title ?? rawTrack.title;
      _error = 'No se pudo reproducir "$trackTitle": $error';
      notifyListeners();
    }
  }

  LoopMode _toLoopMode(PlayerRepeatMode mode) {
    switch (mode) {
      case PlayerRepeatMode.off:
        return LoopMode.off;
      case PlayerRepeatMode.all:
        return LoopMode.all;
      case PlayerRepeatMode.one:
        return LoopMode.one;
    }
  }

  Future<void> _crossfadeTransition(Future<void> Function() action) async {
    final player = _player;
    if (player == null || !player.playing || _injectedPlayer != null) {
      await action();
      return;
    }

    try {
      // Fade out
      for (double vol = 1.0; vol >= 0.0; vol -= 0.25) {
        await player.setVolume(vol.clamp(0.0, 1.0));
        await Future.delayed(const Duration(milliseconds: 30));
      }

      await action();

      // Fade in
      for (double vol = 0.0; vol <= 1.0; vol += 0.25) {
        await player.setVolume(vol.clamp(0.0, 1.0));
        await Future.delayed(const Duration(milliseconds: 30));
      }
      await player.setVolume(1.0);
    } catch (_) {
      try {
        await player.setVolume(1.0);
      } catch (_) {}
      await action();
    }
  }

  Future<void> next() async {
    await _crossfadeTransition(() async {
      if (_queue.isEmpty) return;
      final player = _player;
      if (player != null && _hasLoadedQueue) {
        try {
          await _ensureAudioSessionActive();
          if (player.hasNext) {
            await player.seekToNext();
          } else if (_repeatMode == PlayerRepeatMode.all) {
            await player.seek(Duration.zero, index: 0);
          }
          if (!player.playing) {
            await player.play();
          }
          return;
        } catch (_) {
          // Fallback al índice local
        }
      }

      if (_currentIndex + 1 < _queue.length) {
        _currentIndex++;
      } else if (_repeatMode == PlayerRepeatMode.all) {
        _currentIndex = 0;
      } else {
        return;
      }
      await _loadAndPlayQueue();
    });
  }

  Future<void> previous() async {
    await _crossfadeTransition(() async {
      if (_queue.isEmpty) return;

      if (position.inSeconds > 3) {
        await seek(Duration.zero);
        return;
      }

      final player = _player;
      if (player != null && _hasLoadedQueue) {
        try {
          await _ensureAudioSessionActive();
          if (player.hasPrevious) {
            await player.seekToPrevious();
          } else if (_repeatMode == PlayerRepeatMode.all) {
            await player.seek(Duration.zero, index: _queue.length - 1);
          } else {
            await player.seek(Duration.zero);
          }
          if (!player.playing) {
            await player.play();
          }
          return;
        } catch (_) {
          // Fallback al índice local
        }
      }

      if (_currentIndex > 0) {
        _currentIndex--;
      } else if (_repeatMode == PlayerRepeatMode.all) {
        _currentIndex = _queue.length - 1;
      } else {
        await seek(Duration.zero);
        return;
      }
      await _loadAndPlayQueue();
    });
  }

  void toggleShuffle() {
    _isShuffle = !_isShuffle;
    try {
      _player?.setShuffleModeEnabled(_isShuffle);
    } catch (_) {}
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
    try {
      _player?.setLoopMode(_toLoopMode(_repeatMode));
    } catch (_) {}
    notifyListeners();
  }

  Future<void> retryCurrent() async {
    final track = currentTrack;
    if (track != null) {
      await _loadAndPlayQueue();
    }
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    if (oldIndex < 0 ||
        oldIndex >= _queue.length ||
        newIndex < 0 ||
        newIndex > _queue.length) {
      return;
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

    try {
      if (_hasLoadedQueue) {
        _player?.moveAudioSource(oldIndex, newIndex);
      }
    } catch (_) {}
    notifyListeners();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;
    _queue.removeAt(index);
    final wasCurrent = index == _currentIndex;
    if (wasCurrent) {
      if (_queue.isEmpty) {
        _currentIndex = -1;
        _hasLoadedQueue = false;
        _player?.stop();
      } else {
        _currentIndex = _currentIndex.clamp(0, _queue.length - 1);
      }
    } else if (index < _currentIndex) {
      _currentIndex--;
    }

    try {
      if (_hasLoadedQueue) {
        _player?.removeAudioSourceAt(index);
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> jumpToIndex(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _currentIndex = index;
    await _loadAndPlayQueue();
  }

  Future<void> togglePlayPause() async {
    final player = _player;
    if (player == null) return;
    if (player.playing) {
      await player.pause();
    } else {
      await _ensureAudioSessionActive();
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
    _metadataStore.removeListener(_onMetadataUpdated);
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _player?.dispose();
    super.dispose();
  }
}

final PlayerController playerController = PlayerController();
