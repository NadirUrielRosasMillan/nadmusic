import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'features/main/main_navigation_screen.dart';

class NadMusicApp extends StatelessWidget {
  const NadMusicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NadMusic',
      debugShowCheckedModeBanner: false,
      theme: NadMusicTheme.lightTheme,
      darkTheme: NadMusicTheme.darkTheme,
      themeMode: ThemeMode.system,
      home: const MainNavigationScreen(),
    );
  }
}
