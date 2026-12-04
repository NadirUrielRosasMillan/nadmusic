import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.nadmusic.audio.channel',
    androidNotificationChannelName: 'NadMusic Reproducción',
    androidNotificationOngoing: true,
    androidStopForegroundOnPause: true,
  );

  runApp(const NadMusicApp());
}
