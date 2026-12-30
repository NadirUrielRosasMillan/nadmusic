import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/profile_service.dart';
import '../library/library_screen.dart';
import '../listen_now/listen_now_screen.dart';
import '../player/mini_player.dart';
import '../profile/login_screen.dart';
import '../search/search_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;

  final List<Widget> _screens = const [
    ListenNowScreen(),
    LibraryScreen(),
    SearchScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: profileService,
      builder: (context, _) {
        if (!profileService.isSessionUnlocked) {
          return LoginScreen(
            onLoggedIn: () {
              setState(() {});
            },
          );
        }

        return Scaffold(
          extendBody: true,
          body: IndexedStack(
            index: _currentIndex,
            children: _screens,
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const MiniPlayer(),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(26),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF16161C).withValues(alpha: 0.70),
                      borderRadius: BorderRadius.circular(26),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.18),
                        width: 0.8,
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      minimum: const EdgeInsets.only(bottom: 2),
                      child: Container(
                        height: 46,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _buildNavItem(
                              index: 0,
                              icon: CupertinoIcons.play_circle,
                              activeIcon: CupertinoIcons.play_circle_fill,
                              label: 'Escuchar',
                            ),
                            _buildNavItem(
                              index: 1,
                              icon: CupertinoIcons.music_albums,
                              activeIcon: CupertinoIcons.music_albums_fill,
                              label: 'Biblioteca',
                            ),
                            _buildNavItem(
                              index: 2,
                              icon: CupertinoIcons.search,
                              activeIcon: CupertinoIcons.search,
                              label: 'Buscar',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
  }) {
    final isSelected = _currentIndex == index;
    const activeColor = Color(0xFFFA233B);
    const inactiveColor = Color(0xFF8E8E93);

    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            _currentIndex = index;
          });
        },
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isSelected ? activeIcon : icon,
              size: 21,
              color: isSelected ? activeColor : inactiveColor,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? activeColor : inactiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
