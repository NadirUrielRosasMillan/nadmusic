import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../../core/config.dart';
import '../../core/download_service.dart';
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
    notifyListeners();
  }

  bool get isPlaying => _player?.playing ?? false;
  bool get loading => _loading;
  String? get error => _error;
  bool get isShuffle => _isShuffle;
  PlayerRepeatMode get repeatMode => _repeatMode;

  Duration get position => _player?.position ?? Duration.zero;
  Duration get duration => _player?.duration ?? Duration.zero;
  bool get hasNext => _currentIndex + 1 < _queue.length;
  bool get hasPrevious => _currentIndex > 0;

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

  Future<AudioSource> _buildAudioSource(Track rawTrack) async {
    final track = _metadataStore.displayTrack(rawTrack);

    final localAudioPath = await downloadService.getLocalAudioPath(track);
    final localCoverPath = await downloadService.getLocalCoverPath(track);

    final Uri audioUri = (localAudioPath != null && File(localAudioPath).existsSync())
        ? Uri.file(localAudioPath)
        : Uri.parse('${_config.baseUrl}/api/v1/tracks/${track.id}/stream');

    Uri? artUri;
    if (localCoverPath != null && File(localCoverPath).existsSync()) {
      artUri = Uri.file(localCoverPath);
    } else if (track.coverUrl != null && track.coverUrl!.isNotEmpty) {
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

    return AudioSource.uri(audioUri, tag: mediaItem);
  }

  Future<List<AudioSource>> _buildAudioSources(List<Track> tracks) async {
    final list = <AudioSource>[];
    for (final t in tracks) {
      list.add(await _buildAudioSource(t));
    }
    return list;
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

  bool get _canEditLoadedQueue =>
      _queue.isNotEmpty && _hasLoadedQueue && _player != null;

  /// Inserta [track] justo después de la canción actual.
  Future<void> playNext(Track track) async {
    if (!_canEditLoadedQueue) {
      await playTrack(track);
      return;
    }
    final insertIndex = (_currentIndex + 1).clamp(0, _queue.length);
    _queue.insert(insertIndex, track);
    notifyListeners();
    try {
      final source = await _buildAudioSource(track);
      await _player!.insertAudioSource(insertIndex, source);
    } catch (_) {
      await _resyncAudioSources();
    }
  }

  /// Añade [track] al final de la cola.
  Future<void> addToQueue(Track track) async {
    if (!_canEditLoadedQueue) {
      await playTrack(track);
      return;
    }
    _queue.add(track);
    notifyListeners();
    try {
      final source = await _buildAudioSource(track);
      await _player!.addAudioSource(source);
    } catch (_) {
      await _resyncAudioSources();
    }
  }

  /// Reconstruye las fuentes del reproductor conservando la posición actual.
  Future<void> _resyncAudioSources() async {
    final player = _player;
    if (player == null || _queue.isEmpty) return;
    try {
      final sources = await _buildAudioSources(_queue);
      await player.setAudioSources(
        sources,
        initialIndex: _currentIndex.clamp(0, _queue.length - 1),
        initialPosition: player.position,
      );
    } catch (_) {}
  }

  /// Reordena la cola del reproductor.
  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (newIndex < 0 || newIndex > _queue.length) return;

    var actualNewIndex = newIndex;
    if (oldIndex < actualNewIndex) {
      actualNewIndex -= 1;
    }
    if (oldIndex == actualNewIndex) return;

    final item = _queue.removeAt(oldIndex);
    _queue.insert(actualNewIndex, item);

    if (_currentIndex == oldIndex) {
      _currentIndex = actualNewIndex;
    } else if (oldIndex < _currentIndex && actualNewIndex >= _currentIndex) {
      _currentIndex -= 1;
    } else if (oldIndex > _currentIndex && actualNewIndex <= _currentIndex) {
      _currentIndex += 1;
    }

    notifyListeners();

    final player = _player;
    if (player != null && _hasLoadedQueue) {
      try {
        await player.moveAudioSource(oldIndex, actualNewIndex);
      } catch (_) {
        await _resyncAudioSources();
      }
    }
  }

  /// Elimina la canción en [index] de la cola.
  Future<void> removeFromQueue(int index) async {
    if (index < 0 || index >= _queue.length) return;
    if (_queue.length == 1) {
      await stop();
      return;
    }

    _queue.removeAt(index);
    if (index < _currentIndex) {
      _currentIndex -= 1;
    } else if (index == _currentIndex) {
      if (_currentIndex >= _queue.length) {
        _currentIndex = _queue.length - 1;
      }
    }
    notifyListeners();

    final player = _player;
    if (player != null && _hasLoadedQueue) {
      try {
        await player.removeAudioSourceAt(index);
      } catch (_) {
        await _resyncAudioSources();
      }
    }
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
      final sources = await _buildAudioSources(_queue);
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

  Future<void> removeTrackById(int trackId) async {
    final idx = _queue.indexWhere((t) => t.id == trackId);
    if (idx != -1) {
      await removeFromQueue(idx);
    }
  }

  Future<void> togglePlayPause() async {
    final player = _player;
    if (player == null) {
      if (_queue.isNotEmpty) {
        _currentIndex = 0;
        await _loadAndPlayQueue();
      }
      return;
    }
    if (player.playing) {
      await player.pause();
    } else {
      await player.play();
    }
    notifyListeners();
  }

  Future<void> seek(Duration pos) async {
    final player = _player;
    if (player != null) {
      await player.seek(pos);
      notifyListeners();
    }
  }

  Future<void> next() async {
    if (!hasNext) return;
    _currentIndex++;
    notifyListeners();
    if (_hasLoadedQueue && _player != null) {
      await _seekToIndexAndPlay(_currentIndex);
    } else {
      await _loadAndPlayQueue();
    }
  }

  Future<void> previous() async {
    if (!hasPrevious) return;
    _currentIndex--;
    notifyListeners();
    if (_hasLoadedQueue && _player != null) {
      await _seekToIndexAndPlay(_currentIndex);
    } else {
      await _loadAndPlayQueue();
    }
  }

  Future<void> toggleShuffle() async {
    _isShuffle = !_isShuffle;
    notifyListeners();
    final player = _player;
    if (player != null) {
      await player.setShuffleModeEnabled(_isShuffle);
    }
  }

  Future<void> toggleRepeat() async {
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
    final player = _player;
    if (player != null) {
      await player.setLoopMode(_toLoopMode(_repeatMode));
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

  Future<void> retryCurrent() async {
    if (_queue.isEmpty) return;
    await _loadAndPlayQueue();
  }

  Future<void> stop() async {
    final player = _player;
    if (player != null) {
      await player.stop();
    }
    _queue = [];
    _currentIndex = -1;
    _hasLoadedQueue = false;
    _loading = false;
    _error = null;
    notifyListeners();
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
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _player?.dispose();
    super.dispose();
  }
}

final PlayerController playerController = PlayerController();
