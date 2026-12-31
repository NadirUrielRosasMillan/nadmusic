import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../core/api.dart';
import '../../core/favorites_service.dart';
import '../../core/lyrics_service.dart';
import '../../core/metadata_store.dart';
import '../../core/profile_service.dart';
import '../../core/shareplay_service.dart';
import '../../models/track.dart';
import '../common/track_cover_image.dart';
import 'player_controller.dart';

class PlayerSheet extends StatefulWidget {
  const PlayerSheet({super.key});

  @override
  State<PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<PlayerSheet> {
  PaletteGenerator? _palette;
  int? _lastTrackId;
  LyricsResult? _lyrics;
  bool _loadingLyrics = false;
  bool _showQueue = false;
  bool _autoPlayInfinite = true;

  final ScrollController _lyricsScrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  int _lastActiveIndex = -1;
  bool _userScrolled = false;
  Orientation? _lastOrientation;

  void _checkOrientation(Orientation current) {
    if (_lastOrientation != current) {
      _lastOrientation = current;
      _lastActiveIndex = -1;
      _userScrolled = false;
    }
  }

  @override
  void initState() {
    super.initState();
    playerController.addListener(_onPlayerChanged);
    _updateTrackData();
  }

  @override
  void dispose() {
    playerController.removeListener(_onPlayerChanged);
    _lyricsScrollController.dispose();
    super.dispose();
  }

  void _onPlayerChanged() {
    _updateTrackData();
  }

  Future<void> _updateTrackData() async {
    final track = playerController.currentTrack;
    if (track == null) return;

    if (track.id != _lastTrackId) {
      _lastTrackId = track.id;
      _userScrolled = false;
      _lastActiveIndex = -1;
      _lineKeys.clear();

      _updatePalette(track);
      _loadLyrics(track);
    }
  }

  Future<void> _updatePalette(Track track) async {
    final coverUrl = defaultMusicApi.coverUrlForTrackObject(track);
    try {
      final palette = await PaletteGenerator.fromImageProvider(
        ResizeImage(NetworkImage(coverUrl), width: 120, height: 120),
        maximumColorCount: 24,
      );
      if (mounted && _lastTrackId == track.id) {
        setState(() => _palette = palette);
      }
    } catch (_) {}
  }

  Future<void> _loadLyrics(Track track) async {
    setState(() {
      _loadingLyrics = true;
      _userScrolled = false;
      _lastActiveIndex = -1;
      _lineKeys.clear();
    });
    try {
      final res = await lyricsService.getLyricsForTrack(track);
      if (mounted && _lastTrackId == track.id) {
        setState(() {
          _lyrics = res;
          _loadingLyrics = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingLyrics = false);
    }
  }

  void _showSharePlayDialog(BuildContext context, Track track) {
    final codeController = TextEditingController();
    String? errorText;
    bool discoverable = true;

    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AnimatedBuilder(
          animation: sharePlayService,
          builder: (context, _) {
            final active = sharePlayService.isActive;
            final session = sharePlayService.activeSession;

            return AlertDialog(
              backgroundColor: const Color(0xFF222226),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              title: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.sensors_rounded, color: Colors.white, size: 22),
                  SizedBox(width: 8),
                  Text(
                    'SharePlay',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Profile Bar (Image 1 Style)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: profileService.isAdmin ? const Color(0xFFFA233B) : Colors.white24,
                            child: Icon(
                              profileService.isAdmin ? Icons.admin_panel_settings : Icons.person,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              profileService.currentProfile.name,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (active && session != null) ...[
                      // SharePlay QR Code & Info Box (Image 1 Style)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const Expanded(
                            child: Text(
                              'Scan the QR Code to join automatically. No Apple Music subscription required.',
                              style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.4),
                            ),
                          ),
                          const SizedBox(width: 12),
                          // QR Code Container
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.qr_code_2_rounded, size: 68, color: Colors.black),
                                const SizedBox(height: 2),
                                Text(
                                  session.code,
                                  style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Discoverable Switch Row (Image 1 Style)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Discoverable by Nearby Contacts',
                            style: TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                          CupertinoSwitch(
                            value: discoverable,
                            activeTrackColor: const Color(0xFF34C759),
                            onChanged: (val) {
                              setStateDialog(() => discoverable = val);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        onPressed: () {
                          sharePlayService.leaveSession();
                          Navigator.of(context).pop();
                        },
                        icon: const Icon(Icons.exit_to_app_rounded, size: 18),
                        label: const Text('Finalizar SharePlay'),
                      ),
                    ] else ...[
                      // Start SharePlay & Join Options
                      const Text(
                        'Comparte la música en tiempo real con tus amigos. Escuchen juntos, agreguen temas y controlen la reproducción:',
                        style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFFA233B),
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          await sharePlayService.hostSession(
                            track.id,
                            playerController.position.inMilliseconds,
                            playerController.isPlaying,
                          );
                        },
                        icon: const Icon(Icons.sensors_rounded, size: 18),
                        label: const Text('Iniciar Sesión SharePlay', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(height: 16),
                      const Divider(color: Colors.white12),
                      const SizedBox(height: 8),
                      TextField(
                        controller: codeController,
                        keyboardType: TextInputType.number,
                        maxLength: 4,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Ingresar código corto (ej. 8392)',
                          errorText: errorText,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          final code = codeController.text.trim();
                          if (code.isEmpty) {
                            setStateDialog(() => errorText = 'Ingresa el código');
                            return;
                          }
                          final success = await sharePlayService.joinSession(code);
                          if (success && context.mounted) {
                            Navigator.of(context).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('¡Unido con éxito a la sesión $code!')),
                            );
                          } else {
                            setStateDialog(() => errorText = 'Sesión no encontrada');
                          }
                        },
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: const Text('Unirme a Sesión'),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cerrar', style: TextStyle(color: Colors.white60)),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  int _findActiveLineIndex(List<LrcLine> lines, Duration position) {
    if (lines.isEmpty) return -1;
    final adjusted = position + const Duration(milliseconds: 250);
    int active = -1;
    for (int i = 0; i < lines.length; i++) {
      if (lines[i].timestamp <= adjusted) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  void _scheduleAutoScroll(int activeIndex) {
    if (_userScrolled || activeIndex < 0) return;
    if (activeIndex == _lastActiveIndex) return;
    _lastActiveIndex = activeIndex;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _userScrolled) return;
      final key = _lineKeys[activeIndex];
      final ctx = key?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          alignment: 0.35,
        );
      } else if (_lyricsScrollController.hasClients) {
        final targetOffset = (activeIndex * 48.0).clamp(
          0.0,
          _lyricsScrollController.position.maxScrollExtent,
        );
        _lyricsScrollController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _formatRemaining(Duration pos, Duration dur) {
    final rem = dur - pos;
    if (rem.isNegative) return '-0:00';
    return '-${_formatDuration(rem)}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: playerController,
      builder: (context, _) {
        final track = playerController.currentTrack;
        if (track == null) return const SizedBox.shrink();

        final duration = playerController.duration;
        final position = playerController.position;
        final maxMs = duration.inMilliseconds.toDouble();
        final valueMs = position.inMilliseconds.clamp(0, duration.inMilliseconds).toDouble();

        final primaryColor = _palette?.vibrantColor?.color ??
            _palette?.dominantColor?.color ??
            const Color(0xFF1E3A5F);

        final secondaryColor = _palette?.lightVibrantColor?.color ??
            _palette?.mutedColor?.color ??
            _palette?.lightMutedColor?.color ??
            const Color(0xFF8B5A2B);

        final darkColor = _palette?.darkVibrantColor?.color ??
            _palette?.darkMutedColor?.color ??
            const Color(0xFF0F172A);

        return GestureDetector(
          onVerticalDragEnd: (details) {
            if (details.primaryVelocity != null && details.primaryVelocity! > 200) {
              Navigator.of(context).pop();
            }
          },
          child: Material(
            color: Colors.transparent,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: AnimatedContainer(
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeInOut,
              child: Stack(
                children: [
                  // Base Dark Background
                  Positioned.fill(
                    child: Container(color: const Color(0xFF0B0B0E)),
                  ),

                  // Mesh Radial Blob 1 (Top Left)
                  Positioned.fill(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 600),
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-0.85, -0.85),
                          radius: 1.45,
                          colors: [
                            primaryColor.withValues(alpha: 0.65),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Mesh Radial Blob 2 (Top Right)
                  Positioned.fill(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 600),
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0.9, -0.75),
                          radius: 1.4,
                          colors: [
                            secondaryColor.withValues(alpha: 0.55),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Mesh Radial Blob 3 (Bottom Left)
                  Positioned.fill(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 600),
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(-0.7, 0.9),
                          radius: 1.35,
                          colors: [
                            darkColor.withValues(alpha: 0.60),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Dark Vignette Overlay
                  Positioned.fill(
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black12,
                            Colors.black54,
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Player Content
                  SafeArea(
                    top: false,
                    child: OrientationBuilder(
                      builder: (context, orientation) {
                        _checkOrientation(orientation);
                        if (orientation == Orientation.landscape) {
                          return _buildLandscapeLayout(
                            context,
                            track,
                            position,
                            duration,
                            maxMs,
                            valueMs,
                          );
                        }
                        return _buildPortraitLayout(
                          context,
                          track,
                          position,
                          duration,
                          maxMs,
                          valueMs,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      },
    );
  }

  Widget _buildPortraitLayout(
    BuildContext context,
    Track track,
    Duration position,
    Duration duration,
    double maxMs,
    double valueMs,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      child: Column(
        children: [
          // Drag Handle
          Center(
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.white38,
                borderRadius: BorderRadius.circular(2.5),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Header: Small Artwork + Title & Artist + Favorite Star + Menu
          Row(
            children: [
              TrackCoverImage(
                key: ValueKey(track.id),
                coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
                width: 48,
                height: 48,
                borderRadius: BorderRadius.circular(10),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.artist,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              // Favorite Star Button (Apple Music Style - Solid White)
              AnimatedBuilder(
                animation: favoritesService,
                builder: (context, _) {
                  final isFav = favoritesService.isFavorite(track.id);
                  return IconButton(
                    tooltip: isFav ? 'Quitar de Favoritos' : 'Añadir a Favoritos',
                    icon: Icon(
                      isFav ? Icons.star_rounded : Icons.star_border_rounded,
                      color: isFav ? Colors.white : Colors.white70,
                      size: 24,
                    ),
                    onPressed: () => favoritesService.toggleFavorite(track.id),
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.more_horiz, color: Colors.white70),
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => _EditMetadataDialog(track: track),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Center Stage: Swappable between Synced Lyrics and Playing Next List
          Expanded(
            child: _showQueue
                ? _buildPlayingNextCenterStage(context, track)
                : _buildLyricsCenterStage(track, position),
          ),

          const SizedBox(height: 12),

          // Progress / Seek Bar
          Column(
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                ),
                child: Slider(
                  value: valueMs,
                  min: 0.0,
                  max: maxMs > 0 ? maxMs : 1.0,
                  onChanged: (val) => playerController.seek(Duration(milliseconds: val.round())),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatDuration(position),
                      style: const TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                    Text(
                      _formatRemaining(position, duration),
                      style: const TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Playback Controls Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                iconSize: 36,
                icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                onPressed: playerController.hasPrevious ? playerController.previous : null,
              ),
              IconButton(
                iconSize: 56,
                icon: Icon(
                  playerController.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: Colors.white,
                ),
                onPressed: playerController.togglePlayPause,
              ),
              IconButton(
                iconSize: 36,
                icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                onPressed: playerController.hasNext ? playerController.next : null,
              ),
            ],
          ),

          // Bottom Action Toolbar (Apple Music iOS 18 Capsule Dock Style - Image 1)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                // Lyrics Toggle (💬)
                IconButton(
                  tooltip: 'Ver Letra',
                  icon: Icon(
                    Icons.chat_bubble_outline_rounded,
                    color: !_showQueue ? Colors.white : Colors.white38,
                    size: 22,
                  ),
                  onPressed: () {
                    setState(() => _showQueue = false);
                  },
                ),
                if (!_showQueue && _userScrolled && _findActiveLineIndex(_lyrics?.lines ?? [], position) >= 0)
                  IconButton(
                    tooltip: 'Volver a letra en vivo',
                    icon: const Icon(
                      Icons.sync_rounded,
                      color: Color(0xFFFA233B),
                      size: 22,
                    ),
                    onPressed: () {
                      setState(() {
                        _userScrolled = false;
                        _lastActiveIndex = -1;
                      });
                    },
                  ),

                // SharePlay Button (Clean Pill Style)
                AnimatedBuilder(
                  animation: sharePlayService,
                  builder: (context, _) {
                    final active = sharePlayService.isActive;
                    return InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => _showSharePlayDialog(context, track),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: active ? const Color(0xFFFA233B) : Colors.white.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withValues(alpha: 0.20), width: 0.8),
                        ),
                        child: const Icon(
                          Icons.sensors_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    );
                  },
                ),

                // Queue Toggle (≡)
                IconButton(
                  tooltip: 'A continuación',
                  icon: Icon(
                    Icons.format_list_bulleted_rounded,
                    color: _showQueue ? Colors.white : Colors.white38,
                    size: 24,
                  ),
                  onPressed: () {
                    setState(() => _showQueue = true);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLandscapeLayout(
    BuildContext context,
    Track track,
    Duration position,
    Duration duration,
    double maxMs,
    double valueMs,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Column(
        children: [
          // Header Row with Close button and Drag Handle
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white70, size: 28),
                onPressed: () => Navigator.of(context).pop(),
              ),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white38,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              AnimatedBuilder(
                animation: favoritesService,
                builder: (context, _) {
                  final isFav = favoritesService.isFavorite(track.id);
                  return IconButton(
                    tooltip: isFav ? 'Quitar de Favoritos' : 'Añadir a Favoritos',
                    icon: Icon(
                      isFav ? Icons.star_rounded : Icons.star_border_rounded,
                      color: isFav ? Colors.white : Colors.white70,
                      size: 24,
                    ),
                    onPressed: () => favoritesService.toggleFavorite(track.id),
                  );
                },
              ),
            ],
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left Pane: Cover, Metadata & Controls
                Expanded(
                  flex: 42,
                  child: Column(
                    children: [
                      // Cover Image resizes dynamically to fit
                      Expanded(
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: 1.0,
                            child: TrackCoverImage(
                              key: ValueKey(track.id),
                              coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
                              width: double.infinity,
                              height: double.infinity,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.4),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Title & Artist
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  '${track.artist} — ${track.album}',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            icon: const Icon(Icons.more_horiz, color: Colors.white70, size: 20),
                            onPressed: () {
                              showDialog<void>(
                                context: context,
                                builder: (_) => _EditMetadataDialog(track: track),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),

                      // Progress Bar
                      Column(
                        children: [
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                              overlayShape: const RoundSliderOverlayShape(overlayRadius: 8),
                              activeTrackColor: Colors.white,
                              inactiveTrackColor: Colors.white24,
                              thumbColor: Colors.white,
                            ),
                            child: Slider(
                              value: valueMs,
                              min: 0.0,
                              max: maxMs > 0 ? maxMs : 1.0,
                              onChanged: (val) => playerController.seek(Duration(milliseconds: val.round())),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  _formatDuration(position),
                                  style: const TextStyle(color: Colors.white60, fontSize: 10),
                                ),
                                Text(
                                  _formatRemaining(position, duration),
                                  style: const TextStyle(color: Colors.white60, fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),

                      // Controls Row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            icon: Icon(
                              Icons.shuffle,
                              size: 18,
                              color: playerController.isShuffle ? const Color(0xFFFA233B) : Colors.white54,
                            ),
                            onPressed: playerController.toggleShuffle,
                          ),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            iconSize: 28,
                            icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                            onPressed: playerController.hasPrevious ? playerController.previous : null,
                          ),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            iconSize: 42,
                            icon: Icon(
                              playerController.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                            ),
                            onPressed: playerController.togglePlayPause,
                          ),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            iconSize: 28,
                            icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                            onPressed: playerController.hasNext ? playerController.next : null,
                          ),
                          IconButton(
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            icon: Icon(
                              playerController.repeatMode == PlayerRepeatMode.one
                                  ? Icons.repeat_one
                                  : Icons.repeat,
                              size: 18,
                              color: playerController.repeatMode != PlayerRepeatMode.off
                                  ? const Color(0xFFFA233B)
                                  : Colors.white54,
                            ),
                            onPressed: playerController.toggleRepeat,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 20),

                // Right Pane: Swappable Stage + Bottom Right Action Capsule Buttons (Apple Music iPad Style)
                Expanded(
                  flex: 58,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: _showQueue
                            ? _buildPlayingNextCenterStage(context, track)
                            : _buildLyricsCenterStage(track, position),
                      ),
                      // Bottom-Right Action Icons (Clean bare icons without black box)
                      Positioned(
                        bottom: 4,
                        right: 4,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!_showQueue && _userScrolled && _findActiveLineIndex(_lyrics?.lines ?? [], position) >= 0)
                              IconButton(
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(4),
                                tooltip: 'Volver a letra en vivo',
                                icon: const Icon(
                                  Icons.sync_rounded,
                                  color: Color(0xFFFA233B),
                                  size: 20,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _userScrolled = false;
                                    _lastActiveIndex = -1;
                                  });
                                },
                              ),
                            if (!_showQueue && _userScrolled && _findActiveLineIndex(_lyrics?.lines ?? [], position) >= 0)
                              const SizedBox(width: 8),
                            IconButton(
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.all(4),
                              tooltip: 'Ver Letra',
                              icon: Icon(
                                Icons.chat_bubble_outline_rounded,
                                color: !_showQueue ? Colors.white : Colors.white38,
                                size: 20,
                              ),
                              onPressed: () {
                                setState(() => _showQueue = false);
                              },
                            ),
                            const SizedBox(width: 8),
                            IconButton(
                              constraints: const BoxConstraints(),
                              padding: const EdgeInsets.all(4),
                              tooltip: 'A continuación',
                              icon: Icon(
                                Icons.format_list_bulleted_rounded,
                                color: _showQueue ? Colors.white : Colors.white38,
                                size: 22,
                              ),
                              onPressed: () {
                                setState(() => _showQueue = true);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayingNextCenterStage(BuildContext context, Track track) {
    final queue = playerController.queue;
    final currentIndex = playerController.currentIndex;
    final upcomingTracks = queue.length > currentIndex + 1
        ? queue.sublist(currentIndex + 1)
        : <Track>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Playing Next Section Header & Controls Row (Apple Music Style)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'A continuación',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '${upcomingTracks.length} canciones siguientes',
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 12,
                  ),
                ),
              ],
            ),

            // Controls Row on Section Header: Shuffle, Repeat, Infinite
            Row(
              children: [
                IconButton(
                  iconSize: 20,
                  icon: Icon(
                    Icons.shuffle,
                    color: playerController.isShuffle
                        ? const Color(0xFFFA233B)
                        : Colors.white54,
                  ),
                  onPressed: playerController.toggleShuffle,
                ),
                IconButton(
                  iconSize: 20,
                  icon: Icon(
                    playerController.repeatMode == PlayerRepeatMode.one
                        ? Icons.repeat_one
                        : Icons.repeat,
                    color: playerController.repeatMode != PlayerRepeatMode.off
                        ? const Color(0xFFFA233B)
                        : Colors.white54,
                  ),
                  onPressed: playerController.toggleRepeat,
                ),
                const SizedBox(width: 4),
                // Infinite Autoplay Capsule Button
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    setState(() {
                      _autoPlayInfinite = !_autoPlayInfinite;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _autoPlayInfinite
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.all_inclusive_rounded,
                      size: 18,
                      color: _autoPlayInfinite ? Colors.black : Colors.white70,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Upcoming Track List
        Expanded(
          child: upcomingTracks.isEmpty
              ? const Center(
                  child: Text(
                    'No hay canciones siguientes en la cola',
                    style: TextStyle(color: Colors.white54, fontSize: 14),
                  ),
                )
              : ReorderableListView.builder(
                  itemCount: upcomingTracks.length,
                  onReorder: (oldIdx, newIdx) {
                    final actualOldIndex = currentIndex + 1 + oldIdx;
                    final actualNewIndex = currentIndex + 1 + newIdx;
                    playerController.reorderQueue(actualOldIndex, actualNewIndex);
                  },
                  itemBuilder: (context, index) {
                    final t = upcomingTracks[index];
                    final actualQueueIndex = currentIndex + 1 + index;

                    return Dismissible(
                      key: ValueKey('playing_next_${t.id}_$actualQueueIndex'),
                      direction: DismissDirection.horizontal,
                      background: Container(
                        color: const Color(0xFF34C759),
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: const Row(
                          children: [
                            Icon(Icons.queue_music, color: Colors.white),
                            SizedBox(width: 8),
                            Text(
                              'Añadir a la cola',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                      secondaryBackground: Container(
                        color: const Color(0xFFFA233B),
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              'Eliminar',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                            ),
                            SizedBox(width: 8),
                            Icon(Icons.delete_outline, color: Colors.white),
                          ],
                        ),
                      ),
                      confirmDismiss: (direction) async {
                        if (direction == DismissDirection.startToEnd) {
                          playerController.addToQueue(t);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('"${t.title}" añadida a la cola'),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                          return false;
                        } else {
                          playerController.removeFromQueue(actualQueueIndex);
                          return true;
                        }
                      },
                      child: ListTile(
                        key: ValueKey('list_tile_${t.id}_$actualQueueIndex'),
                        contentPadding: EdgeInsets.zero,
                        leading: TrackCoverImage(
                          coverUrl: defaultMusicApi.coverUrlForTrackObject(t),
                          width: 44,
                          height: 44,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        title: Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        subtitle: Text(
                          t.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                        trailing: const Icon(Icons.drag_handle_rounded, color: Colors.white38),
                        onTap: () {
                          playerController.playTrack(t);
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildLyricsCenterStage(Track track, Duration position) {
    if (_loadingLyrics) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white70),
      );
    }

    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.hasAnyLyrics) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                track.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                track.artist,
                style: const TextStyle(color: Colors.white70, fontSize: 16),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    final lines = lyrics.lines;
    if (lines.isEmpty) {
      return SingleChildScrollView(
        child: Text(
          lyrics.plainLyrics ?? '',
          style: const TextStyle(color: Colors.white, fontSize: 20, height: 1.6, fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
      );
    }

    final activeIndex = _findActiveLineIndex(lines, position);
    _scheduleAutoScroll(activeIndex);

    return Stack(
      children: [
        // Top and Bottom Blurred Fade Mask (Apple Music iPad Style)
        ShaderMask(
          shaderCallback: (rect) {
            return const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.black,
                Colors.black,
                Colors.transparent,
              ],
              stops: [0.0, 0.12, 0.88, 1.0],
            ).createShader(rect);
          },
          blendMode: BlendMode.dstIn,
          child: NotificationListener<UserScrollNotification>(
            onNotification: (notification) {
              if (notification.direction != ScrollDirection.idle && !_userScrolled) {
                setState(() => _userScrolled = true);
              }
              return false;
            },
            child: ListView.builder(
              controller: _lyricsScrollController,
              padding: const EdgeInsets.symmetric(vertical: 36),
              itemCount: lines.length,
              itemBuilder: (context, index) {
                final line = lines[index];
                final isActive = index == activeIndex;
                final key = _lineKeys.putIfAbsent(index, () => GlobalKey());

                return Material(
                  key: key,
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      playerController.seek(line.timestamp);
                      setState(() => _userScrolled = false);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 250),
                        style: TextStyle(
                          fontSize: isActive ? 28 : 20,
                          fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                          color: isActive ? Colors.white : Colors.white38,
                          letterSpacing: -0.5,
                        ),
                        child: Text(
                          line.text,
                          textAlign: TextAlign.left,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _EditMetadataDialog extends StatefulWidget {
  const _EditMetadataDialog({required this.track});

  final Track track;

  @override
  State<_EditMetadataDialog> createState() => _EditMetadataDialogState();
}

class _EditMetadataDialogState extends State<_EditMetadataDialog> {
  late final TextEditingController _titleController =
      TextEditingController(text: widget.track.title);
  late final TextEditingController _artistController = TextEditingController(
    text: widget.track.hasPlaceholderArtist ? '' : widget.track.artist,
  );
  late final TextEditingController _albumController = TextEditingController(
    text: Track.isPlaceholderAlbum(widget.track.album)
        ? ''
        : widget.track.album,
  );

  bool _searching = false;
  List<MetadataCandidate> _candidates = [];

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    _albumController.dispose();
    super.dispose();
  }

  Future<void> _searchOnline() async {
    final query = _titleController.text.trim();
    if (query.isEmpty) return;
    setState(() => _searching = true);

    final results = await trackMetadataStore.searchMetadataCandidates(query);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _candidates = results;
    });
  }

  Future<void> _save() async {
    final artist = _artistController.text.trim();
    final title = _titleController.text.trim();
    final album = _albumController.text.trim();
    if (artist.isEmpty || title.isEmpty) return;

    await trackMetadataStore.saveResolvedMetadata(
      widget.track.id,
      title: title,
      artist: artist,
      album: album.isEmpty ? null : album,
    );
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Corregir autor y canción'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'Título',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _artistController,
                decoration: const InputDecoration(
                  labelText: 'Artista real',
                  hintText: 'Ej. Bad Bunny',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _albumController,
                decoration: const InputDecoration(
                  labelText: 'Álbum (opcional)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _searching ? null : _searchOnline,
                icon: _searching
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search),
                label: const Text('Buscar sugerencias reales'),
              ),
              if (_candidates.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Toca una coincidencia para rellenar:',
                  style: theme.textTheme.labelSmall,
                ),
                const SizedBox(height: 4),
                ..._candidates.take(5).map(
                      (c) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          [
                            c.artist,
                            if (c.album != null) c.album!,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Text(
                          c.source,
                          style: theme.textTheme.labelSmall,
                        ),
                        onTap: () {
                          _titleController.text = c.title;
                          _artistController.text = c.artist;
                          _albumController.text = c.album ?? '';
                        },
                      ),
                    ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
