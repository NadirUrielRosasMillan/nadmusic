import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../core/api.dart';
import '../common/track_cover_image.dart';
import 'player_controller.dart';

class PlayerSheet extends StatefulWidget {
  const PlayerSheet({super.key});

  @override
  State<PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<PlayerSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _vinylController;
  PaletteGenerator? _palette;
  int? _lastTrackId;

  @override
  void initState() {
    super.initState();
    _vinylController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 15),
    );
    if (playerController.isPlaying) {
      _vinylController.repeat();
    }
    playerController.addListener(_onPlayerChanged);
    _updatePalette();
  }

  void _onPlayerChanged() {
    _updatePalette();
  }

  @override
  void didUpdateWidget(PlayerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updatePalette();
  }

  Future<void> _updatePalette() async {
    final track = playerController.currentTrack;
    if (track == null || track.id == _lastTrackId) return;
    _lastTrackId = track.id;

    final coverUrl = defaultMusicApi.coverUrlForTrackObject(track);
    try {
      final palette = await PaletteGenerator.fromImageProvider(
        ResizeImage(NetworkImage(coverUrl), width: 100, height: 100),
        maximumColorCount: 16,
      );
      if (mounted && _lastTrackId == track.id) {
        setState(() {
          _palette = palette;
        });
      }
    } catch (_) {
      // Fallback if image fails to load
    }
  }

  @override
  void dispose() {
    playerController.removeListener(_onPlayerChanged);
    _vinylController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return AnimatedBuilder(
      animation: playerController,
      builder: (context, _) {
        final track = playerController.currentTrack;
        if (track == null) return const SizedBox.shrink();

        if (playerController.isPlaying) {
          if (!_vinylController.isAnimating) _vinylController.repeat();
        } else {
          if (_vinylController.isAnimating) _vinylController.stop();
        }

        final duration = playerController.duration;
        final position = playerController.position;
        final maxMs = duration.inMilliseconds.toDouble();
        final valueMs = position.inMilliseconds
            .clamp(0, duration.inMilliseconds)
            .toDouble();

        final queueLength = playerController.queue.length;
        final currentIndex = playerController.currentIndex;

        // Dynamic color extraction based on album artwork
        final dominantColor = _palette?.vibrantColor?.color ??
            _palette?.dominantColor?.color ??
            theme.colorScheme.primary;

        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? [
                      dominantColor.withValues(alpha: 0.38),
                      const Color(0xFF1C1C1E),
                      const Color(0xFF1C1C1E),
                    ]
                  : [
                      dominantColor.withValues(alpha: 0.25),
                      Colors.white,
                      Colors.white,
                    ],
              stops: const [0.0, 0.45, 1.0],
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              children: [
                // Top Drag Handle
                Center(
                  child: Container(
                    width: 36,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2.5),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Header info / Queue count / Lyrics & Queue buttons
                if (queueLength > 0)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Pista ${currentIndex + 1} de $queueLength',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.outline,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Letra',
                            icon: const Icon(Icons.lyrics_outlined),
                            onPressed: () {
                              showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                useSafeArea: true,
                                builder: (_) => SizedBox(
                                  height: MediaQuery.of(context).size.height * 0.8,
                                  child: const _LyricsSheet(),
                                ),
                              );
                            },
                          ),
                          IconButton(
                            tooltip: 'Cola de reproducción',
                            icon: const Icon(Icons.queue_music),
                            onPressed: () {
                              showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                useSafeArea: true,
                                builder: (_) => SizedBox(
                                  height: MediaQuery.of(context).size.height * 0.75,
                                  child: const _QueueSheet(),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                const SizedBox(height: 12),

                // Artwork Card with Circular Visualizer & Vinyl Rotation Animation
                Center(
                  child: CircularAudioVisualizer(
                    isPlaying: playerController.isPlaying,
                    dynamicColor: dominantColor,
                    child: RotationTransition(
                      turns: _vinylController,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        child: TrackCoverImage(
                          key: ValueKey(track.id),
                          coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
                          width: 220,
                          height: 220,
                          borderRadius: BorderRadius.circular(110), // Vinyl circular aesthetic!
                          boxShadow: [
                            BoxShadow(
                              color: dominantColor.withValues(alpha: isDark ? 0.6 : 0.3),
                              blurRadius: 28,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Title & Subtitle with AnimatedSwitcher
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Column(
                    key: ValueKey(track.id),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: 22,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${track.artist} — ${track.album}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontSize: 16,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Slider
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                  ),
                  child: Slider(
                    value: maxMs > 0 ? valueMs : 0.0,
                    max: maxMs > 0 ? maxMs : 1.0,
                    onChanged: maxMs > 0
                        ? (value) => playerController.seek(
                              Duration(milliseconds: value.round()),
                            )
                        : null,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _format(position),
                        style: theme.textTheme.bodySmall,
                      ),
                      Text(
                        _format(duration),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Karaoke / Vocal Control (Apple Music Sing style)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest
                        .withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Icon(
                                playerController.isKaraokeMode
                                    ? Icons.mic_off_rounded
                                    : Icons.mic_rounded,
                                size: 20,
                                color: playerController.isKaraokeMode
                                    ? dominantColor
                                    : theme.colorScheme.outline,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Modo Karaoke (Voz / Beat)',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: playerController.isKaraokeMode
                                      ? dominantColor
                                      : theme.colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                          Switch.adaptive(
                            value: playerController.isKaraokeMode,
                            activeTrackColor: dominantColor,
                            onChanged: (_) =>
                                playerController.toggleKaraokeMode(),
                          ),
                        ],
                      ),
                      if (playerController.isKaraokeMode) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Text('Voz', style: TextStyle(fontSize: 12)),
                            Expanded(
                              child: Slider(
                                value: playerController.vocalLevel,
                                min: 0.0,
                                max: 1.0,
                                divisions: 10,
                                activeColor: dominantColor,
                                label:
                                    '${(playerController.vocalLevel * 100).round()}%',
                                onChanged: (val) =>
                                    playerController.setVocalLevel(val),
                              ),
                            ),
                            const Text('Beat', style: TextStyle(fontSize: 12)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Control buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: 'Aleatorio',
                      icon: Icon(
                        Icons.shuffle,
                        color: playerController.isShuffle
                            ? dominantColor
                            : theme.colorScheme.outline,
                      ),
                      onPressed: playerController.toggleShuffle,
                    ),
                    IconButton(
                      iconSize: 36,
                      tooltip: 'Anterior',
                      icon: const Icon(Icons.skip_previous_rounded),
                      onPressed: playerController.hasPrevious
                          ? playerController.previous
                          : null,
                    ),
                    IconButton(
                      iconSize: 64,
                      tooltip: playerController.isPlaying
                          ? 'Pausar'
                          : 'Reproducir',
                      onPressed: playerController.togglePlayPause,
                      icon: Icon(
                        playerController.isPlaying
                            ? Icons.pause_circle_filled_rounded
                            : Icons.play_circle_filled_rounded,
                        color: dominantColor,
                      ),
                    ),
                    IconButton(
                      iconSize: 36,
                      tooltip: 'Siguiente',
                      icon: const Icon(Icons.skip_next_rounded),
                      onPressed: playerController.hasNext
                          ? playerController.next
                          : null,
                    ),
                    IconButton(
                      tooltip: 'Repetir',
                      icon: Icon(
                        playerController.repeatMode == PlayerRepeatMode.one
                            ? Icons.repeat_one
                            : Icons.repeat,
                        color: playerController.repeatMode != PlayerRepeatMode.off
                            ? dominantColor
                            : theme.colorScheme.outline,
                      ),
                      onPressed: playerController.toggleRepeat,
                    ),
                  ],
                ),

                if (playerController.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      playerController.error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _format(Duration value) {
    final minutes = value.inMinutes;
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class CircularAudioVisualizer extends StatefulWidget {
  const CircularAudioVisualizer({
    super.key,
    required this.isPlaying,
    required this.dynamicColor,
    required this.child,
  });

  final bool isPlaying;
  final Color dynamicColor;
  final Widget child;

  @override
  State<CircularAudioVisualizer> createState() => _CircularAudioVisualizerState();
}

class _CircularAudioVisualizerState extends State<CircularAudioVisualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );
    if (widget.isPlaying) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(CircularAudioVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          painter: _CircularWavePainter(
            animationValue: widget.isPlaying ? _controller.value : 0.0,
            dynamicColor: widget.dynamicColor,
          ),
          child: Padding(
            padding: const EdgeInsets.all(26),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _CircularWavePainter extends CustomPainter {
  _CircularWavePainter({
    required this.animationValue,
    required this.dynamicColor,
  });

  final double animationValue;
  final Color dynamicColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (animationValue == 0.0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = math.min(size.width, size.height) / 2 - 10;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;

    for (int i = 0; i < 3; i++) {
      final progress = (animationValue + (i * 0.35)) % 1.0;
      final radius = baseRadius + (progress * 45);
      final opacity = (1.0 - progress).clamp(0.0, 1.0) * 0.65;

      paint.color = dynamicColor.withValues(alpha: opacity);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CircularWavePainter oldDelegate) {
    return oldDelegate.animationValue != animationValue ||
        oldDelegate.dynamicColor != dynamicColor;
  }
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: playerController,
      builder: (context, _) {
        final queue = playerController.queue;
        final currentIndex = playerController.currentIndex;
        final theme = Theme.of(context);

        return Scaffold(
          appBar: AppBar(
            title: Text('A continuación (${queue.length})'),
            automaticallyImplyLeading: false,
            actions: [
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          body: ReorderableListView.builder(
            itemCount: queue.length,
            onReorder: (oldIndex, newIndex) {
              playerController.reorderQueue(oldIndex, newIndex);
            },
            itemBuilder: (context, index) {
              final track = queue[index];
              final isPlayingTrack = index == currentIndex;
              return ListTile(
                key: ValueKey('${track.id}_$index'),
                leading: TrackCoverImage(
                  coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
                  width: 40,
                  height: 40,
                  borderRadius: BorderRadius.circular(8),
                ),
                title: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: isPlayingTrack
                      ? TextStyle(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.bold,
                        )
                      : null,
                ),
                subtitle: Text(
                  track.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(track.durationLabel),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, size: 20),
                      color: theme.colorScheme.error.withValues(alpha: 0.8),
                      onPressed: () => playerController.removeFromQueue(index),
                      tooltip: 'Eliminar de la cola',
                    ),
                  ],
                ),
                onTap: () {
                  playerController.playTrack(track);
                },
              );
            },
          ),
        );
      },
    );
  }
}

class _LyricsSheet extends StatelessWidget {
  const _LyricsSheet();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: playerController,
      builder: (context, _) {
        final track = playerController.currentTrack;
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;

        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              AppBar(
                title: const Text('Letra'),
                backgroundColor: Colors.transparent,
                elevation: 0,
                automaticallyImplyLeading: false,
                actions: [
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Expanded(
                child: track == null
                    ? const Center(child: Text('No hay pista reproduciéndose'))
                    : ListView(
                        padding: const EdgeInsets.all(24),
                        children: [
                          Center(
                            child: Text(
                              track.title,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Center(
                            child: Text(
                              track.artist,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w500,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(height: 32),
                          Center(
                            child: Container(
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Column(
                                children: [
                                  const Icon(
                                    Icons.music_note,
                                    size: 48,
                                    color: Colors.grey,
                                  ),
                                    const SizedBox(height: 16),
                                    Text(
                                      'Letras no disponibles para "${track.title}"',
                                      style: theme.textTheme.bodyLarge?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Disfruta de tu música local con NadMusic.',
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: theme.colorScheme.onSurfaceVariant,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
