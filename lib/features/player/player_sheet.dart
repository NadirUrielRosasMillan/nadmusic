import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../core/api.dart';
import '../../core/lyrics_service.dart';
import '../../core/metadata_store.dart';
import '../../models/track.dart';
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
                                backgroundColor: Colors.transparent,
                                builder: (_) => SizedBox(
                                  height: MediaQuery.of(context).size.height * 0.86,
                                  child: _LyricsSheet(accentColor: dominantColor),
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
                    key: ValueKey('${track.id}_${track.artist}_${track.title}'),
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
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          showDialog<void>(
                            context: context,
                            builder: (_) => _EditMetadataDialog(track: track),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${track.artist} — ${track.album}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontSize: 16,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.edit_outlined,
                                size: 16,
                                color: theme.colorScheme.outline,
                              ),
                            ],
                          ),
                        ),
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

class _LyricsSheet extends StatefulWidget {
  const _LyricsSheet({required this.accentColor});

  final Color accentColor;

  @override
  State<_LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends State<_LyricsSheet> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final Map<int, GlobalKey> _lineKeys = {};

  int? _loadedTrackId;
  bool _loading = false;
  LyricsResult? _lyrics;
  int _lastActiveIndex = -1;
  bool _userScrolled = false;

  bool _searchMode = false;
  bool _searching = false;
  List<LyricsResult> _searchResults = const [];

  @override
  void initState() {
    super.initState();
    playerController.addListener(_onPlayerChanged);
    _loadForCurrentTrack();
  }

  @override
  void dispose() {
    playerController.removeListener(_onPlayerChanged);
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onPlayerChanged() {
    final track = playerController.currentTrack;
    if (track != null && track.id != _loadedTrackId) {
      _loadForCurrentTrack();
    }
  }

  Future<void> _loadForCurrentTrack() async {
    final track = playerController.currentTrack;
    if (track == null) return;
    _loadedTrackId = track.id;

    setState(() {
      _loading = true;
      _lyrics = null;
      _lastActiveIndex = -1;
      _userScrolled = false;
      _lineKeys.clear();
      _searchMode = false;
      _searchResults = const [];
    });

    final result = await lyricsService.getLyricsForTrack(track);
    if (!mounted || _loadedTrackId != track.id) return;

    setState(() {
      _loading = false;
      _lyrics = result;
    });
  }

  Future<void> _performSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _searching = true;
      _searchResults = const [];
    });
    final results = await lyricsService.searchLyrics(trimmed);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _searchResults = results;
    });
  }

  Future<void> _selectSearchResult(LyricsResult result) async {
    final track = playerController.currentTrack;
    if (track == null) return;
    await lyricsService.saveManualLyrics(track.id, result);
    if (!mounted) return;
    setState(() {
      _lyrics = result;
      _searchMode = false;
      _searchResults = const [];
      _lastActiveIndex = -1;
      _userScrolled = false;
      _lineKeys.clear();
    });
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
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = widget.accentColor;

    return AnimatedBuilder(
      animation: playerController,
      builder: (context, _) {
        final track = playerController.currentTrack;

        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? [
                      accent.withValues(alpha: 0.45),
                      const Color(0xFF141416),
                    ]
                  : [
                      accent.withValues(alpha: 0.16),
                      Colors.white,
                    ],
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 4),
                child: Container(
                  width: 36,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2.5),
                  ),
                ),
              ),
              AppBar(
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track?.title ?? 'Letra',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (track != null)
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                backgroundColor: Colors.transparent,
                elevation: 0,
                automaticallyImplyLeading: false,
                actions: [
                  if (_lyrics != null && !_searchMode)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(right: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _lyrics!.isSynced ? 'Sincronizada' : 'Texto',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: isDark ? Colors.white : accent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: _searchMode ? 'Volver a la letra' : 'Buscar letra',
                    icon: Icon(_searchMode ? Icons.lyrics_outlined : Icons.search),
                    onPressed: track == null
                        ? null
                        : () {
                            setState(() {
                              _searchMode = !_searchMode;
                              if (_searchMode && _searchController.text.isEmpty) {
                                final artistPart = track.hasPlaceholderArtist
                                    ? ''
                                    : '${track.artist} ';
                                _searchController.text =
                                    '$artistPart${track.title}';
                              }
                            });
                          },
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Expanded(
                child: track == null
                    ? const Center(child: Text('No hay pista reproduciéndose'))
                    : _searchMode
                        ? _buildManualSearch(theme, accent)
                        : _buildLyricsBody(theme, isDark, accent, track),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildManualSearch(ThemeData theme, Color accent) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: _performSearch,
                  decoration: InputDecoration(
                    hintText: 'Ej. Artista Canción',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _searching
                    ? null
                    : () => _performSearch(_searchController.text),
                child: const Text('Buscar'),
              ),
            ],
          ),
        ),
        if (_searching)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (_searchResults.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                'Escribe el nombre real de la canción o artista y pulsa Buscar.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              itemCount: _searchResults.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final item = _searchResults[index];
                return ListTile(
                  title: Text(
                    item.trackName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    [
                      item.artistName,
                      if (item.albumName != null && item.albumName!.isNotEmpty)
                        item.albumName!,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: (item.isSynced ? accent : Colors.grey)
                          .withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      item.isSynced ? 'Sync' : 'Texto',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  onTap: () => _selectSearchResult(item),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildLyricsBody(
    ThemeData theme,
    bool isDark,
    Color accent,
    Track track,
  ) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 14),
            Text('Buscando letra...'),
          ],
        ),
      );
    }

    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.hasAnyLyrics) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lyrics_outlined, size: 52, color: Colors.grey),
              const SizedBox(height: 16),
              Text(
                'No se encontró letra automática para "${track.title}"',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Puedes buscarla manualmente por título o artista real.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  setState(() {
                    _searchMode = true;
                    final artistPart =
                        track.hasPlaceholderArtist ? '' : '${track.artist} ';
                    _searchController.text = '$artistPart${track.title}';
                  });
                  _performSearch(_searchController.text);
                },
                icon: const Icon(Icons.search),
                label: const Text('Buscar letra manualmente'),
              ),
            ],
          ),
        ),
      );
    }

    if (lyrics.isSynced) {
      final lines = lyrics.lines;
      final activeIndex = _findActiveLineIndex(lines, playerController.position);
      _scheduleAutoScroll(activeIndex);

      return Stack(
        children: [
          NotificationListener<UserScrollNotification>(
            onNotification: (notification) {
              if (notification.direction != ScrollDirection.idle &&
                  !_userScrolled) {
                setState(() {
                  _userScrolled = true;
                });
              }
              return false;
            },
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 88),
              itemCount: lines.length,
              itemBuilder: (context, index) {
                final line = lines[index];
                final isActive = index == activeIndex;
                final isPast = activeIndex >= 0 && index < activeIndex;
                final key = _lineKeys.putIfAbsent(index, () => GlobalKey());

                return InkWell(
                  key: key,
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    setState(() {
                      _userScrolled = false;
                    });
                    playerController.seek(line.timestamp);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 8,
                    ),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 220),
                      style: TextStyle(
                        fontSize: isActive ? 25 : 21,
                        height: 1.35,
                        fontWeight:
                            isActive ? FontWeight.w800 : FontWeight.w600,
                        color: isActive
                            ? (isDark ? Colors.white : Colors.black)
                            : (isDark ? Colors.white : Colors.black).withValues(
                                alpha: isPast ? 0.35 : 0.48,
                              ),
                      ),
                      child: Text(line.text),
                    ),
                  ),
                );
              },
            ),
          ),
          if (_userScrolled)
            Positioned(
              bottom: 18,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    setState(() {
                      _userScrolled = false;
                      _lastActiveIndex = -1;
                    });
                    _scheduleAutoScroll(activeIndex);
                  },
                  icon: const Icon(Icons.sync, size: 18),
                  label: const Text('Sincronizar'),
                ),
              ),
            ),
        ],
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
      child: Text(
        lyrics.plainLyrics ?? '',
        style: theme.textTheme.titleMedium?.copyWith(
          fontSize: 19,
          height: 1.6,
          fontWeight: FontWeight.w500,
        ),
      ),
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
  List<MetadataCandidate> _candidates = const [];

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    _albumController.dispose();
    super.dispose();
  }

  Future<void> _searchOnline() async {
    final query = [
      _artistController.text.trim(),
      _titleController.text.trim(),
    ].where((s) => s.isNotEmpty).join(' ');
    if (query.isEmpty) return;

    setState(() {
      _searching = true;
    });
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
