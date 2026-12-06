import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/download_service.dart';
import '../../core/metadata_store.dart';
import '../../models/track.dart';
import '../../models/youtube_result.dart';
import '../common/track_cover_image.dart';
import '../player/player_controller.dart';

enum _SearchSource { library, youtube }

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.api});

  final MusicApi? api;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final MusicApi _api = widget.api ?? MusicApi();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  _SearchSource _source = _SearchSource.library;
  int _requestSeq = 0;

  List<Track> _searchResults = [];
  List<YoutubeResult> _ytResults = [];
  bool _loading = false;
  String? _error;
  String _query = '';

  /// Importaciones conocidas por videoId.
  final Map<String, ImportJob> _jobs = {};

  /// Canciones ya guardadas en el servidor: videoId -> trackId.
  final Map<String, int> _savedTrackIds = {};

  /// Canciones que se están descargando al dispositivo.
  final Set<int> _deviceDownloads = {};

  Timer? _pollTimer;
  bool _polling = false;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _pollTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Búsqueda
  // ---------------------------------------------------------------------------

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _query = value.trim();
    if (_query.isEmpty) {
      _requestSeq++;
      setState(() {
        _searchResults = [];
        _ytResults = [];
        _loading = false;
        _error = null;
      });
      return;
    }

    final delay = _source == _SearchSource.youtube
        ? const Duration(milliseconds: 700)
        : const Duration(milliseconds: 300);
    _searchDebounce = Timer(delay, _runSearch);
  }

  void _onSubmitted(String value) {
    _searchDebounce?.cancel();
    _query = value.trim();
    if (_query.isNotEmpty) _runSearch();
  }

  void _onSourceChanged(_SearchSource source) {
    if (source == _source) return;
    _searchDebounce?.cancel();
    setState(() {
      _source = source;
      _error = null;
    });
    if (_query.isNotEmpty) _runSearch();
  }

  Future<void> _runSearch() async {
    final seq = ++_requestSeq;
    final source = _source;
    final query = _query;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (source == _SearchSource.library) {
        final results = await _searchLibrary(query);
        if (!mounted || seq != _requestSeq) return;
        setState(() {
          _searchResults = results;
          _loading = false;
        });
      } else {
        final results = await _api.searchYoutube(query);
        if (!mounted || seq != _requestSeq) return;
        setState(() {
          for (final r in results) {
            final vid = r.videoId;
            if (vid != null) {
              if (r.trackId != null) _savedTrackIds[vid] = r.trackId!;
              if (r.job != null && r.job!.isActive) _jobs[vid] = r.job!;
            }
          }
          _ytResults = results;
          _loading = false;
        });
        _ensurePolling();
      }
    } catch (err) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _error = err.toString();
        _loading = false;
      });
    }
  }

  Future<List<Track>> _searchLibrary(String query) async {
    var results = await _api.fetchTracks(search: query);
    if (results.isEmpty) {
      final allTracks = await _api.fetchTracks();
      final needle = query.toLowerCase();
      results = allTracks.where((raw) {
        final t = trackMetadataStore.displayTrack(raw);
        return t.title.toLowerCase().contains(needle) ||
            t.artist.toLowerCase().contains(needle) ||
            t.album.toLowerCase().contains(needle);
      }).toList();
    }
    if (widget.api == null && results.isNotEmpty) {
      trackMetadataStore.resolveTracksInBackground(results);
    }
    return results;
  }

  // ---------------------------------------------------------------------------
  // Importación al servidor
  // ---------------------------------------------------------------------------

  Future<void> _saveToServer(YoutubeResult result) async {
    final videoId = result.videoId;
    if (videoId == null) return;
    try {
      final job = await _api.importFromYoutube(videoId, title: result.title);
      if (!mounted) return;
      setState(() => _jobs[videoId] = job);
      if (job.isDone) {
        _onImported(job, result.title);
      } else {
        _ensurePolling();
      }
    } catch (err) {
      _showSnack('No se pudo guardar: $err');
    }
  }

  Future<void> _savePlaylistToServer(YoutubeResult result) async {
    final playlistId = result.playlistId;
    if (playlistId == null) return;
    try {
      final job = await _api.importPlaylistFromYoutube(playlistId, title: result.title);
      if (!mounted) return;
      setState(() => _jobs[playlistId] = job);
      _ensurePolling();
      _showSnack('Importando álbum "${result.title}"...');
    } catch (err) {
      _showSnack('No se pudo importar álbum: $err');
    }
  }

  void _ensurePolling() {
    if (_pollTimer != null) return;
    if (!_jobs.values.any((j) => j.isActive)) return;
    _pollTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _pollJobs());
  }

  Future<void> _pollJobs() async {
    if (_polling) return;
    final active = _jobs.values.where((j) => j.isActive).toList();
    if (active.isEmpty) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }

    _polling = true;
    try {
      for (final job in active) {
        try {
          final updated = await _api.fetchImportJob(job.id);
          if (!mounted) return;
          setState(() => _jobs[updated.videoId] = updated);
          if (updated.isDone) {
            _onImported(updated, updated.title ?? job.title);
          } else if (updated.isError) {
            _showSnack('Falló la descarga de "${updated.title ?? job.title ?? job.videoId}"');
          }
        } catch (_) {
          // Error de red puntual: se reintenta en el siguiente ciclo.
        }
      }
    } finally {
      _polling = false;
    }
  }

  void _onImported(ImportJob job, String? title) {
    final trackId = job.trackId;
    if (trackId == null) return;
    setState(() => _savedTrackIds[job.videoId] = trackId);
    _showSnack(
      '"${title ?? 'Canción'}" guardada en tu servidor',
      action: SnackBarAction(
        label: 'Descargar',
        onPressed: () => _downloadToDevice(trackId),
      ),
    );
  }

  Future<void> _downloadToDevice(int trackId) async {
    if (_deviceDownloads.contains(trackId)) return;
    setState(() => _deviceDownloads.add(trackId));
    try {
      final track = await _api.fetchTrack(trackId);
      await downloadService.downloadTrack(track);
      _showSnack('"${track.title}" descargada en tu dispositivo');
    } catch (err) {
      _showSnack('No se pudo descargar: $err');
    } finally {
      if (mounted) setState(() => _deviceDownloads.remove(trackId));
    }
  }

  Future<void> _playSaved(int trackId) async {
    try {
      final track = await _api.fetchTrack(trackId);
      final display = trackMetadataStore.displayTrack(track);
      await playerController.playTrack(display, queue: [display], initialIndex: 0);
    } catch (err) {
      _showSnack('No se pudo reproducir: $err');
    }
  }

  void _showSnack(String message, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        action: action,
        duration: const Duration(seconds: 4),
      ));
  }

  Future<void> _showImportUrlDialog() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Importar por enlace de YouTube'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Pega el enlace de una canción, álbum o playlist completa de YouTube:'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                hintText: 'https://www.youtube.com/watch?v=... o playlist?list=...',
                border: OutlineInputBorder(),
              ),
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Importar'),
          ),
        ],
      ),
    );

    if (result == null || result.isEmpty) return;

    if (result.contains('list=') || result.contains('playlist')) {
      try {
        final job = await _api.importPlaylistFromYoutube(result, title: 'Álbum / Playlist de YouTube');
        setState(() => _jobs[result] = job);
        _ensurePolling();
        _showSnack('Importando playlist/álbum completo...');
      } catch (err) {
        _showSnack('No se pudo importar: $err');
      }
    } else {
      String videoId = result;
      if (result.contains('v=')) {
        try {
          final uri = Uri.parse(result);
          videoId = uri.queryParameters['v'] ?? result;
        } catch (_) {}
      }
      if (videoId.length > 11) {
        videoId = videoId.substring(0, 11);
      }
      try {
        final job = await _api.importFromYoutube(videoId);
        setState(() => _jobs[videoId] = job);
        _ensurePolling();
        _showSnack('Importando canción...');
      } catch (err) {
        _showSnack('No se pudo importar: $err');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isYoutube = _source == _SearchSource.youtube;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Buscar'),
        actions: [
          if (isYoutube)
            IconButton(
              tooltip: 'Pegar enlace de YouTube',
              icon: const Icon(Icons.link),
              onPressed: _showImportUrlDialog,
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: isDark ? Colors.grey.shade900 : Colors.grey.shade200,
                borderRadius: BorderRadius.circular(12),
              ),
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  icon: const Icon(Icons.search, color: Colors.grey),
                  hintText: isYoutube
                      ? 'Busca cualquier canción en YouTube...'
                      : 'Artistas, canciones, álbumes...',
                  border: InputBorder.none,
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 20),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        )
                      : null,
                ),
                onChanged: _onSearchChanged,
                onSubmitted: _onSubmitted,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_SearchSource>(
                segments: const [
                  ButtonSegment(
                    value: _SearchSource.library,
                    icon: Icon(Icons.library_music_outlined),
                    label: Text('Mi biblioteca'),
                  ),
                  ButtonSegment(
                    value: _SearchSource.youtube,
                    icon: Icon(Icons.travel_explore),
                    label: Text('YouTube'),
                  ),
                ],
                selected: {_source},
                onSelectionChanged: (s) => _onSourceChanged(s.first),
              ),
            ),
          ),
          Expanded(
            child: isYoutube ? _buildYoutubeBody(theme) : _buildSearchBody(theme),
          ),
        ],
      ),
    );
  }

  Widget _buildYoutubeBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    }

    if (_query.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_download_outlined,
                  size: 56, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text(
                'Busca una canción y guárdala en tu servidor',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Aparecerá en tu biblioteca y podrás descargarla para escucharla sin conexión.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    if (_ytResults.isEmpty) {
      return Center(child: Text('No se encontraron resultados para "$_query".'));
    }

    return ListView.separated(
      itemCount: _ytResults.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 108),
      itemBuilder: (context, index) => _buildYoutubeTile(theme, _ytResults[index]),
    );
  }

  Widget _buildYoutubeTile(ThemeData theme, YoutubeResult result) {
    if (result.isPlaylist) {
      final playlistId = result.playlistId ?? '';
      final job = _jobs[playlistId];
      final String subtitle;
      Color? subtitleColor;
      if (job != null && job.isActive) {
        subtitle = job.statusLabel;
        subtitleColor = theme.colorScheme.primary;
      } else if (job != null && job.isError) {
        subtitle = 'Error en importación';
        subtitleColor = theme.colorScheme.error;
      } else if (job != null && job.isDone) {
        subtitle = 'Álbum guardado en el servidor';
        subtitleColor = Colors.green;
      } else {
        subtitle = ['Álbum / Playlist', result.channel].where((s) => s.isNotEmpty).join(' · ');
      }

      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 80,
            height: 45,
            color: theme.colorScheme.primaryContainer,
            child: Icon(Icons.album, color: theme.colorScheme.onPrimaryContainer),
          ),
        ),
        title: Text(
          result.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: subtitleColor != null ? TextStyle(color: subtitleColor) : null,
        ),
        trailing: job != null && job.isActive
            ? const _ProgressBox()
            : FilledButton.tonalIcon(
                onPressed: () => _savePlaylistToServer(result),
                icon: const Icon(Icons.download, size: 16),
                label: const Text('Descargar álbum'),
              ),
      );
    }

    final videoId = result.videoId ?? '';
    final savedId = _savedTrackIds[videoId];
    final job = _jobs[videoId];

    final String subtitle;
    Color? subtitleColor;
    if (job != null && (job.isActive || job.isError)) {
      subtitle = job.statusLabel;
      subtitleColor = job.isError ? theme.colorScheme.error : theme.colorScheme.primary;
    } else if (savedId != null) {
      subtitle = 'En tu servidor · ${result.channel}';
      subtitleColor = Colors.green;
    } else {
      subtitle = [result.channel, result.durationLabel]
          .where((s) => s.isNotEmpty)
          .join(' · ');
    }

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.network(
          result.thumbnailUrl,
          width: 80,
          height: 45,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            width: 80,
            height: 45,
            color: Colors.grey.shade800,
            child: const Icon(Icons.music_note, color: Colors.white54),
          ),
        ),
      ),
      title: Text(
        result.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: subtitleColor != null ? TextStyle(color: subtitleColor) : null,
      ),
      trailing: _buildYoutubeAction(theme, result, savedId, job),
      onTap: savedId != null ? () => _playSaved(savedId) : null,
    );
  }

  Widget _buildYoutubeAction(
    ThemeData theme,
    YoutubeResult result,
    int? savedId,
    ImportJob? job,
  ) {
    if (savedId != null) {
      if (_deviceDownloads.contains(savedId)) {
        return const _ProgressBox();
      }
      final downloaded = downloadService.isDownloaded(savedId);
      return IconButton(
        tooltip: downloaded ? 'Ya está en tu dispositivo' : 'Descargar al dispositivo',
        icon: Icon(
          downloaded ? Icons.download_done : Icons.download_for_offline_outlined,
          color: downloaded ? Colors.green : null,
        ),
        onPressed: downloaded ? null : () => _downloadToDevice(savedId),
      );
    }

    if (job != null && job.isActive) {
      final determinate = job.status == 'downloading' && job.progress > 0;
      return _ProgressBox(value: determinate ? job.progress : null);
    }

    if (job != null && job.isError) {
      return IconButton(
        tooltip: 'Reintentar',
        icon: Icon(Icons.refresh, color: theme.colorScheme.error),
        onPressed: () => _saveToServer(result),
      );
    }

    return IconButton(
      tooltip: 'Guardar en mi servidor',
      icon: const Icon(Icons.cloud_download_outlined),
      onPressed: () => _saveToServer(result),
    );
  }

  Widget _buildSearchBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    }

    if (_query.isNotEmpty && _searchResults.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'No se encontraron resultados para "$_query".',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () => _onSourceChanged(_SearchSource.youtube),
                icon: const Icon(Icons.travel_explore),
                label: const Text('Buscar en YouTube'),
              ),
            ],
          ),
        ),
      );
    }

    if (_query.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Explorar categorías',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.8,
                children: const [
                  _CategoryTile(
                    title: 'Pop / Éxitos',
                    color: Colors.pinkAccent,
                    icon: Icons.star,
                  ),
                  _CategoryTile(
                    title: 'Rock & Alternative',
                    color: Colors.orangeAccent,
                    icon: Icons.graphic_eq,
                  ),
                  _CategoryTile(
                    title: 'Urbano / Reggaeton',
                    color: Colors.purpleAccent,
                    icon: Icons.equalizer,
                  ),
                  _CategoryTile(
                    title: 'Electrónica / Dance',
                    color: Colors.blueAccent,
                    icon: Icons.speaker,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return AnimatedBuilder(
      animation: trackMetadataStore,
      builder: (context, _) {
        final resolved =
            _searchResults.map(trackMetadataStore.displayTrack).toList();
        return ListView.separated(
          itemCount: resolved.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 64),
          itemBuilder: (context, index) {
            final track = resolved[index];
            return ListTile(
              leading: TrackCoverImage(
                coverUrl: _api.coverUrlForTrackObject(track),
                width: 46,
                height: 46,
                borderRadius: BorderRadius.circular(10),
              ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                track.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                track.durationLabel,
                style: theme.textTheme.bodySmall,
              ),
              onTap: () => playerController.playTrack(
                track,
                queue: resolved,
                initialIndex: index,
              ),
            );
          },
        );
      },
    );
  }
}

class _ProgressBox extends StatelessWidget {
  const _ProgressBox({this.value});

  final double? value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2.5, value: value),
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.title,
    required this.color,
    required this.icon,
  });

  final String title;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.3),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.white, size: 28),
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}
