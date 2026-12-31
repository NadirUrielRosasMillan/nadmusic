import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'app.dart';
import 'core/config.dart';
import 'core/download_service.dart';
import 'core/favorites_service.dart';
import 'core/metadata_store.dart';
import 'core/profile_service.dart';
import 'core/recent_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await serverConfig.init();
  await trackMetadataStore.init();
  await downloadService.init();
  await recentTracksService.init();
  await favoritesService.init();
  await profileService.init();

  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  } catch (_) {
    // Ignorar en plataformas donde audio_session no aplique
  }

  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.nadmusic.audio.channel',
      androidNotificationChannelName: 'NadMusic Reproducción',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      artDownscaleWidth: 300,
      artDownscaleHeight: 300,
    );
  }

  runApp(const NadMusicApp());
}
