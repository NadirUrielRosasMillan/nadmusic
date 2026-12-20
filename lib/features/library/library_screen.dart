import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/download_service.dart';
import '../../core/favorites_service.dart';
import '../../core/metadata_store.dart';
import '../../models/track.dart';
import '../common/track_cover_image.dart';
import '../player/player_controller.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.api});

  final MusicApi? api;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final MusicApi _api = widget.api ?? MusicApi();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  late Future<List<Track>> _tracksFuture;
  bool _searching = false;
  String _searchQuery = '';
  bool _isOfflineMode = false;

  @override
  void initState() {
    super.initState();
    _tracksFuture = _fetchAndResolve();
  }

  Future<List<Track>> _fetchAndResolve({String? search}) async {
    try {
      final tracks = await _api.fetchTracks(search: search);
      if (widget.api == null && tracks.isNotEmpty) {
        trackMetadataStore.resolveTracksInBackground(tracks);
        await downloadService.cacheTracks(tracks);
      }
      if (mounted) {
        setState(() {
          _isOfflineMode = false;
        });
      }
      return tracks;
    } catch (e) {
      final cached = await downloadService.getCachedTracks();
      if (cached.isNotEmpty) {
        if (mounted) {
          setState(() {
            _isOfflineMode = true;
          });
        }
        if (search != null && search.trim().isNotEmpty) {
          final query = search.trim().toLowerCase();
          return cached
              .where((t) =>
                  t.title.toLowerCase().contains(query) ||
                  t.artist.toLowerCase().contains(query) ||
                  t.album.toLowerCase().contains(query))
              .toList();
        }
        return cached;
      }
      rethrow;
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() {
      _tracksFuture = _fetchAndResolve(search: _searchQuery);
    });
    try {
      await _tracksFuture;
    } catch (_) {
      // El error se muestra en el FutureBuilder.
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      _searchQuery = value;
      _reload();
    });
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      if (!_searching) {
        _searchController.clear();
        if (_searchQuery.isNotEmpty) {
          _searchQuery = '';
          _reload();
        }
      }
    });
  }

  Future<void> _openServerDialog() async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => _ServerDialog(api: _api),
    );
    if (updated == true && mounted) {
      await _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Buscar en tu biblioteca...',
                  border: InputBorder.none,
                ),
                onChanged: _onSearchChanged,
              )
            : const Text('Biblioteca'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Cerrar búsqueda' : 'Buscar',
            onPressed: _toggleSearch,
            icon: Icon(_searching ? Icons.close : Icons.search),
          ),
          IconButton(
            tooltip: 'Servidor',
            onPressed: _openServerDialog,
            icon: const Icon(Icons.dns_outlined),
          ),
          IconButton(
            tooltip: 'Recargar',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<List<Track>>(
        future: _tracksFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return _ErrorView(
              error: snapshot.error.toString(),
              onRetry: _reload,
              onConfigureServer: _openServerDialog,
            );
          }

          final rawTracks = snapshot.data ?? const <Track>[];
          if (rawTracks.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _searchQuery.trim().isNotEmpty
                      ? 'No se encontraron canciones para "$_searchQuery".'
                      : 'La biblioteca está vacía.\n'
                          'Ejecuta el escaneo en el servidor.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return AnimatedBuilder(
            animation: trackMetadataStore,
            builder: (context, _) {
              final tracks =
                  rawTracks.map(trackMetadataStore.displayTrack).toList();
              return RefreshIndicator(
            onRefresh: _reload,
            child: CustomScrollView(
              slivers: [
                if (_isOfflineMode)
                  SliverToBoxAdapter(
                    child: Container(
                      color: theme.colorScheme.errorContainer,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        children: [
                          Icon(Icons.offline_bolt_rounded,
                              size: 18, color: theme.colorScheme.onErrorContainer),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Sin conexión — Mostrando música guardada y descargada',
                              style: TextStyle(
                                color: theme.colorScheme.onErrorContainer,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Column(
                    children: [
                      // Categorías de Apple Music estilo lista (Funcionales)
                      _LibraryCategoryTile(
                        icon: Icons.music_note,
                        title: 'Canciones',
                        count: '${tracks.length}',
                        onTap: () {
                          playerController.playQueue(tracks, initialIndex: 0);
                        },
                      ),
                      _LibraryCategoryTile(
                        icon: Icons.album,
                        title: 'Álbumes',
                        count: '${_uniqueCount(tracks, (t) => t.album)}',
                        onTap: () {
                          showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            useSafeArea: true,
                            builder: (_) => _AlbumsSheet(tracks: tracks),
                          );
                        },
                      ),
                      _LibraryCategoryTile(
                        icon: Icons.person,
                        title: 'Artistas',
                        count: '${_uniqueCount(tracks, (t) => t.artist)}',
                        onTap: () {
                          showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            useSafeArea: true,
                            builder: (_) => _ArtistsSheet(tracks: tracks),
                          );
                        },
                      ),
                      AnimatedBuilder(
                        animation: favoritesService,
                        builder: (context, _) {
                          final favIds = favoritesService.favoriteTrackIds;
                          final favTracks = tracks.where((t) => favIds.contains(t.id)).toList();
                          return _LibraryCategoryTile(
                            icon: Icons.star_rounded,
                            title: 'Favoritas',
                            count: '${favTracks.length}',
                            onTap: () {
                              showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                useSafeArea: true,
                                builder: (_) => _FavoritesSheet(tracks: favTracks),
                              );
                            },
                          );
                        },
                      ),
                      _LibraryCategoryTile(
                        icon: Icons.download_rounded,
                        title: 'Descargadas',
                        count: '${downloadService.downloadedTracks.length}',
                        onTap: () {
                          showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            useSafeArea: true,
                            builder: (_) => _DownloadedTracksSheet(api: _api),
                          );
                        },
                      ),
                      const SizedBox(height: 8),

                      // Action Play / Shuffle Header
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: () => playerController.playQueue(
                                  tracks,
                                  initialIndex: 0,
                                ),
                                icon: const Icon(Icons.play_arrow),
                                label: const Text(
                                  'Reproducir',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: () {
                                  playerController.playQueue(
                                    tracks,
                                    initialIndex: 0,
                                  );
                                  if (!playerController.isShuffle) {
                                    playerController.toggleShuffle();
                                  }
                                },
                                icon: const Icon(Icons.shuffle),
                                label: const Text(
                                  'Aleatorio',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1, indent: 16, endIndent: 16),
                    ],
                  ),
                ),

                // Lista de Canciones (virtualizada con SliverList para ahorrar memoria en iOS)
                SliverList.separated(
                  itemCount: tracks.length,
                  separatorBuilder: (_, _) => const Divider(
                    height: 1,
                    indent: 64,
                  ),
                  itemBuilder: (context, index) {
                    final track = tracks[index];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 2,
                      ),
                      leading: TrackCoverImage(
                        coverUrl: _api.coverUrlForTrackObject(track),
                        width: 44,
                        height: 44,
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
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            track.durationLabel,
                            style: theme.textTheme.bodySmall,
                          ),
                          PopupMenuButton<String>(
                            icon: const Icon(Icons.more_vert, size: 20, color: Colors.grey),
                            onSelected: (value) async {
                              if (value == 'play_next') {
                                playerController.playNext(track);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Se reproducirá a continuación'), duration: Duration(seconds: 2)),
                                );
                              } else if (value == 'add_to_queue') {
                                playerController.addToQueue(track);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Añadida a la cola de reproducción'), duration: Duration(seconds: 2)),
                                );
                              } else if (value == 'delete_server') {
                                final confirm = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: const Text('Eliminar del servidor'),
                                    content: Text('¿Deseas eliminar "${track.title}" del servidor permanentemente?'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
                                      FilledButton(
                                        style: FilledButton.styleFrom(backgroundColor: Colors.red),
                                        onPressed: () => Navigator.of(context).pop(true),
                                        child: const Text('Eliminar'),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirm == true) {
                                  try {
                                    await _api.deleteTrackFromServer(track.id);
                                    await downloadService.removeDownload(track.id);
                                    _reload();
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Canción eliminada del servidor'), duration: Duration(seconds: 2)),
                                      );
                                    }
                                  } catch (err) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Error al eliminar: $err'), duration: Duration(seconds: 2)),
                                      );
                                    }
                                  }
                                }
                              } else if (value == 'delete_download') {
                                await downloadService.removeDownload(track.id);
                                setState(() {});
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Descarga eliminada del dispositivo'), duration: Duration(seconds: 2)),
                                  );
                                }
                              }
                            },
                            itemBuilder: (context) => [
                              const PopupMenuItem(
                                value: 'play_next',
                                child: Text('Reproducir siguiente'),
                              ),
                              const PopupMenuItem(
                                value: 'add_to_queue',
                                child: Text('Añadir a la cola'),
                              ),
                              const PopupMenuDivider(),
                              const PopupMenuItem(
                                value: 'delete_server',
                                child: Text('Eliminar del servidor', style: TextStyle(color: Colors.red)),
                              ),
                              if (downloadService.isDownloaded(track.id))
                                const PopupMenuItem(
                                  value: 'delete_download',
                                  child: Text('Eliminar descarga local'),
                                ),
                            ],
                          ),
                        ],
                      ),
                      onTap: () => playerController.playTrack(track),
                    );
                  },
                ),
              ],
            ),
          );
            },
          );
        },
      ),
    );
  }

  int _uniqueCount(List<Track> tracks, String Function(Track) selector) {
    return tracks.map(selector).where((s) => s.isNotEmpty).toSet().length;
  }
}

class _AlbumsSheet extends StatelessWidget {
  const _AlbumsSheet({required this.tracks});
  final List<Track> tracks;

  @override
  Widget build(BuildContext context) {
    final albums = tracks.map((t) => t.album).where((a) => a.isNotEmpty).toSet().toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: Text('Álbumes (${albums.length})'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: albums.length,
        itemBuilder: (context, index) {
          final album = albums[index];
          final albumTracks = tracks.where((t) => t.album == album).toList();
          final firstTrack = albumTracks.isNotEmpty ? albumTracks.first : null;

          return ListTile(
            leading: TrackCoverImage(
              coverUrl: firstTrack != null ? defaultMusicApi.coverUrlForTrackObject(firstTrack) : '',
              width: 48,
              height: 48,
              borderRadius: BorderRadius.circular(8),
            ),
            title: Text(album, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${albumTracks.length} canciones'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => _AlbumDetailSheet(albumName: album, tracks: albumTracks),
              );
            },
          );
        },
      ),
    );
  }
}

class _AlbumDetailSheet extends StatefulWidget {
  const _AlbumDetailSheet({required this.albumName, required this.tracks});
  final String albumName;
  final List<Track> tracks;

  @override
  State<_AlbumDetailSheet> createState() => _AlbumDetailSheetState();
}

class _AlbumDetailSheetState extends State<_AlbumDetailSheet> {
  bool _isDownloading = false;

  Future<void> _downloadAlbum() async {
    if (_isDownloading) return;
    setState(() => _isDownloading = true);
    int successCount = 0;
    try {
      for (final track in widget.tracks) {
        if (!downloadService.isDownloaded(track.id)) {
          try {
            await downloadService.downloadTrack(track);
            successCount++;
          } catch (_) {}
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Álbum "${widget.albumName}" descargado ($successCount canciones nuevas)'),
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final firstTrack = widget.tracks.isNotEmpty ? widget.tracks.first : null;
    final allDownloaded = widget.tracks.isNotEmpty && widget.tracks.every((t) => downloadService.isDownloaded(t.id));

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.albumName),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                TrackCoverImage(
                  coverUrl: firstTrack != null ? defaultMusicApi.coverUrlForTrackObject(firstTrack) : '',
                  width: 80,
                  height: 80,
                  borderRadius: BorderRadius.circular(12),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.albumName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text('${widget.tracks.length} canciones'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () {
                              playerController.playQueue(widget.tracks);
                              Navigator.of(context).pop();
                            },
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('Reproducir'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _isDownloading ? null : _downloadAlbum,
                            icon: _isDownloading
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                : Icon(allDownloaded ? Icons.download_done_rounded : Icons.download_rounded),
                            label: Text(_isDownloading ? 'Descargando...' : (allDownloaded ? 'Descargado' : 'Descargar')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: ListView.builder(
              itemCount: widget.tracks.length,
              itemBuilder: (context, index) {
                final track = widget.tracks[index];
                final isDownloaded = downloadService.isDownloaded(track.id);
                return ListTile(
                  leading: Text('${index + 1}', style: const TextStyle(color: Colors.grey)),
                  title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(track.durationLabel),
                      const SizedBox(width: 8),
                      Icon(
                        isDownloaded ? Icons.download_done_rounded : Icons.download_outlined,
                        size: 18,
                        color: isDownloaded ? Theme.of(context).colorScheme.primary : Colors.grey,
                      ),
                    ],
                  ),
                  onTap: () {
                    playerController.playTrack(track, queue: widget.tracks, initialIndex: index);
                    Navigator.of(context).pop();
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistsSheet extends StatelessWidget {
  const _ArtistsSheet({required this.tracks});
  final List<Track> tracks;

  @override
  Widget build(BuildContext context) {
    final artists = tracks.map((t) => t.artist).where((a) => a.isNotEmpty).toSet().toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: Text('Artistas (${artists.length})'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: artists.length,
        itemBuilder: (context, index) {
          final artist = artists[index];
          final artistTracks = tracks.where((t) => t.artist == artist).toList();
          final firstTrack = artistTracks.isNotEmpty ? artistTracks.first : null;

          return ListTile(
            leading: TrackCoverImage(
              coverUrl: firstTrack != null
                  ? defaultMusicApi.coverUrlForTrackObject(firstTrack)
                  : '',
              width: 40,
              height: 40,
              borderRadius: BorderRadius.circular(20),
              fallbackIcon: Icons.person,
            ),
            title: Text(artist, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${artistTracks.length} canciones'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => _ArtistDetailSheet(artistName: artist, tracks: artistTracks),
              );
            },
          );
        },
      ),
    );
  }
}

class _ArtistDetailSheet extends StatelessWidget {
  const _ArtistDetailSheet({required this.artistName, required this.tracks});
  final String artistName;
  final List<Track> tracks;

  @override
  Widget build(BuildContext context) {
    final firstTrack = tracks.isNotEmpty ? tracks.first : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(artistName),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                TrackCoverImage(
                  coverUrl: firstTrack != null
                      ? defaultMusicApi.coverUrlForTrackObject(firstTrack)
                      : '',
                  width: 80,
                  height: 80,
                  borderRadius: BorderRadius.circular(40),
                  fallbackIcon: Icons.person,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(artistName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text('${tracks.length} canciones'),
                      const SizedBox(height: 8),
                      FilledButton.icon(
                        onPressed: () {
                          playerController.playQueue(tracks);
                          Navigator.of(context).pop();
                        },
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Reproducir artista'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: ListView.builder(
              itemCount: tracks.length,
              itemBuilder: (context, index) {
                final track = tracks[index];
                return ListTile(
                  leading: TrackCoverImage(
                    coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
                    width: 40,
                    height: 40,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(track.album, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(track.durationLabel),
                  onTap: () {
                    playerController.playTrack(track, queue: tracks, initialIndex: index);
                    Navigator.of(context).pop();
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryCategoryTile extends StatelessWidget {
  const _LibraryCategoryTile({
    required this.icon,
    required this.title,
    required this.count,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(icon, color: theme.colorScheme.primary),
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 17,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            count,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, color: Colors.grey),
        ],
      ),
      onTap: onTap,
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.error,
    required this.onRetry,
    required this.onConfigureServer,
  });

  final String error;
  final Future<void> Function() onRetry;
  final Future<void> Function() onConfigureServer;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 64),
            const SizedBox(height: 16),
            Text(
              'No se pudo cargar la biblioteca',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton(
                  onPressed: onRetry,
                  child: const Text('Reintentar'),
                ),
                OutlinedButton.icon(
                  onPressed: onConfigureServer,
                  icon: const Icon(Icons.dns_outlined),
                  label: const Text('Cambiar servidor'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerDialog extends StatefulWidget {
  const _ServerDialog({required this.api});

  final MusicApi api;

  @override
  State<_ServerDialog> createState() => _ServerDialogState();
}

class _ServerDialogState extends State<_ServerDialog> {
  late final TextEditingController _urlController =
      TextEditingController(text: serverConfig.baseUrl);
  String? _statusMessage;
  bool _statusIsError = false;
  bool _testing = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final candidate = _urlController.text;
    if (!ServerConfig.isValidUrl(candidate)) {
      setState(() {
        _statusIsError = true;
        _statusMessage = 'Ingresa una URL válida (ej. http://192.168.0.29:8000)';
      });
      return;
    }

    setState(() {
      _testing = true;
      _statusMessage = null;
    });

    final tempConfig = ServerConfig(initialUrl: candidate);
    final tempApi = MusicApi(config: tempConfig);

    try {
      final result = await tempApi.health();
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusIsError = false;
        _statusMessage = 'Conexión exitosa: ${result['status'] ?? 'OK'}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusIsError = true;
        _statusMessage = error.toString();
      });
    }
  }

  void _save() {
    final candidate = _urlController.text;
    if (!ServerConfig.isValidUrl(candidate)) {
      setState(() {
        _statusIsError = true;
        _statusMessage = 'Ingresa una URL válida (ej. http://192.168.0.29:8000)';
      });
      return;
    }
    serverConfig.setBaseUrl(candidate);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Servidor NadMusic'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'URL del servidor',
              hintText: 'http://192.168.0.29:8000',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Emulador Android: http://10.0.2.2:8000\n'
            'Web / Simulador iOS local: http://localhost:8000',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 12),
            Text(
              _statusMessage!,
              style: TextStyle(
                color: _statusIsError
                    ? Theme.of(context).colorScheme.error
                    : Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _testing ? null : _testConnection,
          child: _testing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Probar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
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

class _DownloadedTracksSheet extends StatefulWidget {
  const _DownloadedTracksSheet({required this.api});

  final MusicApi api;

  @override
  State<_DownloadedTracksSheet> createState() => _DownloadedTracksSheetState();
}

class _DownloadedTracksSheetState extends State<_DownloadedTracksSheet> {
  List<Track> _downloaded = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await downloadService.init();
    if (!mounted) return;
    setState(() {
      _downloaded = downloadService.downloadedTracks;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text('Descargadas (${_downloaded.length})'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _downloaded.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.download_outlined,
                            size: 56, color: Colors.grey),
                        const SizedBox(height: 16),
                        Text(
                          'No hay canciones descargadas',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Toca el botón de descarga en el reproductor para guardar canciones para escuchar sin conexión.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: _downloaded.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, indent: 64),
                  itemBuilder: (context, index) {
                    final track = _downloaded[index];
                    return ListTile(
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                      leading: TrackCoverImage(
                        coverUrl: widget.api.coverUrlForTrackObject(track),
                        width: 44,
                        height: 44,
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
                      trailing: IconButton(
                        icon: const Icon(Icons.download_done_rounded,
                            color: Colors.green),
                        tooltip: 'Eliminar descarga',
                        onPressed: () async {
                          await downloadService.removeDownload(track.id);
                          await _load();
                        },
                      ),
                      onTap: () {
                        playerController.playQueue(_downloaded,
                            initialIndex: index);
                        Navigator.of(context).pop();
                      },
                    );
                  },
                ),
    );
  }
}

class _FavoritesSheet extends StatelessWidget {
  const _FavoritesSheet({required this.tracks});

  final List<Track> tracks;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text('Favoritas (${tracks.length})'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      body: tracks.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.star_border_rounded, size: 56, color: Colors.grey),
                    const SizedBox(height: 12),
                    Text(
                      'No tienes canciones favoritas guardadas.',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Toca la estrella (☆) en el reproductor para agregar canciones a tus favoritas.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            playerController.playQueue(tracks);
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.play_arrow),
                          label: const Text(
                            'Reproducir',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            playerController.playQueue(tracks, initialIndex: 0);
                            if (!playerController.isShuffle) {
                              playerController.toggleShuffle();
                            }
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.shuffle),
                          label: const Text(
                            'Aleatorio',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    itemCount: tracks.length,
                    itemBuilder: (context, index) {
                      final track = tracks[index];
                      return ListTile(
                        leading: TrackCoverImage(
                          coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
                          width: 44,
                          height: 44,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: Text(track.durationLabel),
                        onTap: () {
                          playerController.playTrack(track, queue: tracks, initialIndex: index);
                          Navigator.of(context).pop();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

