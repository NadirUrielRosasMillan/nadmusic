import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../core/api.dart';
import '../../core/download_service.dart';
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

class _PlayerSheetState extends State<PlayerSheet> {
  PaletteGenerator? _palette;
  int? _lastTrackId;
  LyricsResult? _lyrics;
  bool _loadingLyrics = false;
  double _volume = 1.0;

  final ScrollController _lyricsScrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  int _lastActiveIndex = -1;
  bool _userScrolled = false;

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
        ResizeImage(NetworkImage(coverUrl), width: 100, height: 100),
        maximumColorCount: 16,
      );
      if (mounted && _lastTrackId == track.id) {
        setState(() => _palette = palette);
      }
    } catch (_) {}
  }

  Future<void> _loadLyrics(Track track) async {
    setState(() => _loadingLyrics = true);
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
    final theme = Theme.of(context);

    return AnimatedBuilder(
      animation: playerController,
      builder: (context, _) {
        final track = playerController.currentTrack;
        if (track == null) return const SizedBox.shrink();

        final duration = playerController.duration;
        final position = playerController.position;
        final maxMs = duration.inMilliseconds.toDouble();
        final valueMs = position.inMilliseconds.clamp(0, duration.inMilliseconds).toDouble();

        final dominantColor = _palette?.vibrantColor?.color ??
            _palette?.dominantColor?.color ??
            const Color(0xFF2C3E50);

        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF121216),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.alphaBlend(dominantColor.withValues(alpha: 0.70), const Color(0xFF121216)),
                const Color(0xFF141418),
                const Color(0xFF0F0F13),
              ],
              stops: const [0.0, 0.45, 0.90],
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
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

                  // Header: Small Artwork + Title & Artist + Menu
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
                      IconButton(
                        tooltip: 'Cola de reproducción',
                        icon: const Icon(Icons.format_list_bulleted_rounded, color: Colors.white70),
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

                  // Center Stage: Live Synced Lyrics (Apple Music style)
                  Expanded(
                    child: _buildLyricsCenterStage(track, position),
                  ),

                  const SizedBox(height: 16),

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
                  const SizedBox(height: 12),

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
                ],
              ),
            ),
          ),
        );
      },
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

    return NotificationListener<UserScrollNotification>(
      onNotification: (notification) {
        if (notification.direction != ScrollDirection.idle && !_userScrolled) {
          setState(() => _userScrolled = true);
        }
        return false;
      },
      child: ListView.builder(
        controller: _lyricsScrollController,
        padding: const EdgeInsets.symmetric(vertical: 20),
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
                    fontWeight: isActive ? FontWeight.bold : FontWeight.w600,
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
  LyricsResult? _lyrics;
  bool _loading = true;
  bool _searchMode = false;
  bool _searching = false;
  final TextEditingController _searchController = TextEditingController();
  List<LyricsResult> _searchResults = [];

  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};
  int _lastActiveIndex = -1;
  bool _userScrolled = false;

  @override
  void initState() {
    super.initState();
    _loadLyrics();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadLyrics() async {
    final track = playerController.currentTrack;
    if (track == null) return;

    setState(() {
      _loading = true;
      _userScrolled = false;
      _lastActiveIndex = -1;
      _lineKeys.clear();
    });

    try {
      final res = await lyricsService.getLyricsForTrack(track);
      if (mounted) {
        setState(() {
          _lyrics = res;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _performSearch(String query) async {
    if (query.trim().isEmpty) return;
    setState(() {
      _searching = true;
    });

    try {
      final candidates = await trackMetadataStore.searchMetadataCandidates(query);
      final results = <LyricsResult>[];

      for (final c in candidates) {
        final res = await lyricsService.getLyricsForTrack(
          Track(
            id: -1,
            title: c.title,
            artist: c.artist,
            album: c.album ?? '',
          ),
        );
        if (res != null && res.hasAnyLyrics) {
          results.add(res);
        }
      }

      if (mounted) {
        setState(() {
          _searching = false;
          _searchResults = results;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _searching = false;
        });
      }
    }
  }

  void _selectSearchResult(LyricsResult result) {
    setState(() {
      _lyrics = result;
      _searchMode = false;
      _userScrolled = false;
      _lastActiveIndex = -1;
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
                    : _buildLyricsBody(theme, isDark, accent, track),
              ),
            ],
          ),
        );
      },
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
            ],
          ),
        ),
      );
    }

    final lines = lyrics.lines;
    final activeIndex = _findActiveLineIndex(lines, playerController.position);
    _scheduleAutoScroll(activeIndex);

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(20),
      itemCount: lines.length,
      itemBuilder: (context, index) {
        final line = lines[index];
        final isActive = index == activeIndex;
        final key = _lineKeys.putIfAbsent(index, () => GlobalKey());

        return Container(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            line.text,
            style: TextStyle(
              fontSize: isActive ? 26 : 18,
              fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
              color: isActive ? Colors.white : Colors.white38,
            ),
          ),
        );
      },
    );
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
                key: ValueKey(track.id),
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
