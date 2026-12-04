import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:nadmusic/core/api.dart';
import 'package:nadmusic/core/config.dart';
import 'package:nadmusic/features/library/library_screen.dart';
import 'package:nadmusic/features/player/player_controller.dart';
import 'package:nadmusic/models/track.dart';

class MockAudioPlayer extends Fake implements AudioPlayer {
  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
  @override
  Stream<int?> get currentIndexStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  Stream<PlayerException> get errorStream => const Stream.empty();
  @override
  Duration get position => Duration.zero;
  @override
  Duration? get duration => Duration.zero;
  @override
  bool get playing => false;
  @override
  bool get hasNext => false;
  @override
  bool get hasPrevious => false;

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> audioSources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async =>
      Duration.zero;

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {}

  @override
  Future<void> setLoopMode(LoopMode mode) async {}

  @override
  Future<void> seekToNext() async {}

  @override
  Future<void> seekToPrevious() async {}

  @override
  Future<void> moveAudioSource(int currentIndex, int newIndex) async {}

  @override
  Future<void> removeAudioSourceAt(int index) async {}

  @override
  Future<void> stop() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #setUrl) {
      return Future.value(Duration.zero);
    }
    if (invocation.memberName == #play ||
        invocation.memberName == #pause ||
        invocation.memberName == #seek ||
        invocation.memberName == #dispose) {
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  group('ServerConfig', () {
    test('normalizes missing scheme and trailing slashes', () {
      expect(
        ServerConfig.normalize('192.168.0.29:8000/'),
        'http://192.168.0.29:8000',
      );
      expect(
        ServerConfig.normalize(' https://music.local/// '),
        'https://music.local',
      );
    });

    test('validates URLs properly', () {
      expect(ServerConfig.isValidUrl('http://192.168.0.29:8000'), isTrue);
      expect(ServerConfig.isValidUrl('10.0.2.2:8000'), isTrue);
      expect(ServerConfig.isValidUrl(''), isFalse);
      expect(ServerConfig.isValidUrl('http://'), isFalse);
    });
  });

  group('MusicApi', () {
    test('fetchTracks parses items and builds stream URL', () async {
      final config = ServerConfig(initialUrl: 'http://192.168.0.29:8000/');
      final client = MockClient((request) async {
        expect(request.url.path, '/api/v1/tracks');
        expect(request.url.queryParameters['sort'], 'artist');
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 7,
                'title': 'Canción de Prueba',
                'artist': 'Artista',
                'album': 'Álbum',
                'duration_ms': 185000,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final api = MusicApi(client: client, config: config);
      final tracks = await api.fetchTracks();

      expect(tracks, hasLength(1));
      expect(tracks.first.title, 'Canción de Prueba');
      expect(tracks.first.durationLabel, '3:05');
      expect(
        api.streamUrlForTrack(tracks.first.id),
        'http://192.168.0.29:8000/api/v1/tracks/7/stream',
      );
    });

    test('health returns decoded JSON on 200', () async {
      final config = ServerConfig(initialUrl: 'http://192.168.0.29:8000');
      final client = MockClient((request) async {
        expect(request.url.path, '/api/v1/health');
        return http.Response(jsonEncode({'status': 'ok'}), 200);
      });

      final api = MusicApi(client: client, config: config);
      final result = await api.health();
      expect(result['status'], 'ok');
    });
  });

  group('PlayerController Queue & Modes', () {
    final t1 = const Track(id: 1, title: 'Track 1', artist: 'Art 1', album: 'Alb 1');
    final t2 = const Track(id: 2, title: 'Track 2', artist: 'Art 2', album: 'Alb 2');
    final t3 = const Track(id: 3, title: 'Track 3', artist: 'Art 3', album: 'Alb 3');

    test('toggling shuffle and repeat cycles states', () {
      final controller = PlayerController(player: MockAudioPlayer());
      expect(controller.isShuffle, isFalse);
      controller.toggleShuffle();
      expect(controller.isShuffle, isTrue);

      expect(controller.repeatMode, PlayerRepeatMode.off);
      controller.toggleRepeat();
      expect(controller.repeatMode, PlayerRepeatMode.all);
      controller.toggleRepeat();
      expect(controller.repeatMode, PlayerRepeatMode.one);
      controller.toggleRepeat();
      expect(controller.repeatMode, PlayerRepeatMode.off);
    });

    test('playQueue updates queue and index correctly', () async {
      final controller = PlayerController(player: MockAudioPlayer());
      await controller.playTrack(t1, queue: [t1, t2, t3]);
      expect(controller.queue.length, 3);
      expect(controller.currentIndex, 0);
      expect(controller.currentTrack?.title, 'Track 1');
      expect(controller.hasNext, isTrue);
      expect(controller.hasPrevious, isFalse);
    });
  });

  group('LibraryScreen', () {
    testWidgets('renders fetched tracks', (tester) async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'items': [
              {
                'id': 1,
                'title': 'Track Uno',
                'artist': 'Banda X',
                'album': 'Disco Y',
                'duration_ms': 120000,
              },
            ],
          }),
          200,
        );
      });
      final api = MusicApi(
        client: client,
        config: ServerConfig(initialUrl: 'http://192.168.0.29:8000'),
      );

      await tester.pumpWidget(MaterialApp(home: LibraryScreen(api: api)));
      await tester.pumpAndSettle();

      expect(find.text('Track Uno'), findsOneWidget);
      expect(find.text('Banda X · Disco Y'), findsOneWidget);
      expect(find.text('2:00'), findsOneWidget);
    });

    testWidgets('shows error and server button when request fails',
        (tester) async {
      final client = MockClient((request) async {
        return http.Response('Error', 500);
      });
      final api = MusicApi(
        client: client,
        config: ServerConfig(initialUrl: 'http://192.168.0.29:8000'),
      );

      await tester.pumpWidget(MaterialApp(home: LibraryScreen(api: api)));
      await tester.pumpAndSettle();

      expect(find.text('No se pudo cargar la biblioteca'), findsOneWidget);
      expect(find.text('Cambiar servidor'), findsOneWidget);
    });
  });
}
