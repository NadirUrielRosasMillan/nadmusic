import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/download_service.dart';
import '../../core/favorites_service.dart';
import '../../core/metadata_store.dart';
import '../../core/profile_service.dart';
import '../../models/track.dart';
import '../common/track_cover_image.dart';
import '../player/player_controller.dart';

void openAnimatedSheet(BuildContext context, Widget sheet) {
  final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

  showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Cerrar',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 400),
    pageBuilder: (ctx, anim1, anim2) {
      final sheetHeight = MediaQuery.of(ctx).size.height * (isLandscape ? 1.0 : 0.94);
      return Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          height: sheetHeight,
          width: double.infinity,
          child: sheet,
        ),
      );
    },
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: Curves.fastOutSlowIn,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.0, 0.25),
          end: Offset.zero,
        ).animate(curve),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.90, end: 1.0).animate(curve),
          child: FadeTransition(
            opacity: animation,
            child: child,
          ),
        ),
      );
    },
  );
}

class _ArtistGroup {
  const _ArtistGroup({
    required this.artistName,
    required this.tracks,
    required this.firstTrack,
  });

  final String artistName;
  final List<Track> tracks;
  final Track firstTrack;
}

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
      profileService.syncWithServer(_api);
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
    } catch (_) {}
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

  List<_ArtistGroup> _getArtistsFromTracks(List<Track> tracks) {
    final Map<String, List<Track>> map = {};
    for (final t in tracks) {
      final key = t.artist.trim().isNotEmpty ? t.artist.trim() : 'Desconocido';
      map.putIfAbsent(key, () => []).add(t);
    }
    final list = <_ArtistGroup>[];
    map.forEach((artistName, artistTracks) {
      if (artistTracks.isNotEmpty) {
        list.add(_ArtistGroup(
          artistName: artistName,
          tracks: artistTracks,
          firstTrack: artistTracks.first,
        ));
      }
    });
    list.sort((a, b) => a.artistName.toLowerCase().compareTo(b.artistName.toLowerCase()));
    return list;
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

  void _showProfileSwitcherDialog() {
    showDialog<void>(
      context: context,
      builder: (context) => AnimatedBuilder(
        animation: profileService,
        builder: (context, _) {
          final current = profileService.currentProfile;
          final isAdmin = profileService.isAdmin;
          final profiles = profileService.profiles;

          return AlertDialog(
            title: Text(isAdmin ? 'Administrar Perfiles Familiares' : 'Mi Perfil'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                    ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: isAdmin ? const Color(0xFFFA233B) : Colors.white24,
                      child: Icon(
                        isAdmin ? Icons.admin_panel_settings_rounded : Icons.person_rounded,
                        color: Colors.white,
                      ),
                    ),
                    title: Text(current.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(isAdmin ? 'Administrador Maestro' : 'Perfil Familiar'),
                  ),
                  const Divider(),
                  if (isAdmin) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Text('Perfiles Creados:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white70)),
                    ),
                    ...profiles.map((p) {
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          p.isAdmin ? Icons.star_rounded : Icons.person_outline_rounded,
                          color: p.id == current.id ? const Color(0xFFFA233B) : Colors.white70,
                        ),
                        title: Text(p.name),
                        subtitle: Text('PIN: ${p.pin}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Modificar PIN',
                              icon: const Icon(Icons.key_rounded, size: 20, color: Colors.white70),
                              onPressed: () => _showEditPinDialog(p),
                            ),
                            if (!p.isAdmin)
                              IconButton(
                                tooltip: 'Eliminar Perfil',
                                icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.redAccent),
                                onPressed: () => _confirmDeleteProfile(p),
                              ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.add_circle_outline_rounded, color: Colors.greenAccent),
                      title: const Text('Crear Nuevo Perfil Familiar'),
                      onTap: () {
                        Navigator.of(context).pop();
                        _showCreateProfileDialog();
                      },
                    ),
                    const Divider(),
                  ],
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.logout_rounded, color: Color(0xFFFA233B)),
                    title: const Text('Cerrar Sesión', style: TextStyle(color: Color(0xFFFA233B))),
                    onTap: () {
                      Navigator.of(context).pop();
                      profileService.lockSession();
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cerrar'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showEditPinDialog(UserProfile profile) {
    final pinController = TextEditingController(text: profile.pin);
    String? errorText;

    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: Text('Modificar PIN de ${profile.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: pinController,
                keyboardType: TextInputType.number,
                maxLength: 4,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Nuevo PIN de 4 dígitos',
                  errorText: errorText,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFA233B)),
              onPressed: () async {
                final newPin = pinController.text.trim();
                if (newPin.length != 4) {
                  setStateDialog(() => errorText = 'El PIN debe tener 4 dígitos');
                  return;
                }
                await profileService.updatePin(profile.id, newPin);
                if (context.mounted) {
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('PIN de "${profile.name}" actualizado a $newPin')),
                  );
                }
              },
              child: const Text('Guardar PIN'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeleteProfile(UserProfile profile) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Eliminar perfil "${profile.name}"'),
        content: Text('¿Deseas eliminar permanentemente el perfil de ${profile.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              await profileService.deleteProfile(profile.id);
              if (context.mounted) {
                Navigator.of(context).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Perfil "${profile.name}" eliminado')),
                );
              }
            },
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
  }

  void _showCreateProfileDialog() {
    final nameController = TextEditingController();
    final pinController = TextEditingController(text: '0000');
    String? errorText;

    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: const Text('Crear Nuevo Perfil Familiar'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del perfil (ej. Hermana)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  autofocus: true,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pinController,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  decoration: InputDecoration(
                    labelText: 'Asignar PIN de 4 dígitos',
                    errorText: errorText,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFA233B)),
              onPressed: () async {
                final name = nameController.text.trim();
                final pin = pinController.text.trim();
                if (name.isEmpty) {
                  setStateDialog(() => errorText = 'Ingresa un nombre');
                  return;
                }
                if (pin.length != 4) {
                  setStateDialog(() => errorText = 'El PIN debe ser de 4 dígitos');
                  return;
                }
                await profileService.createProfile(
                  name: name,
                  username: '@${name.toLowerCase().replaceAll(" ", "")}',
                  pin: pin,
                  avatarIconName: 'person',
                );
                if (context.mounted) {
                  Navigator.of(context).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Perfil "$name" creado con éxito. PIN: $pin')),
                  );
                }
              },
              child: const Text('Crear Perfil'),
            ),
          ],
        ),
      ),
    );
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
          AnimatedBuilder(
            animation: profileService,
            builder: (context, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Perfil (${profileService.currentProfile.name})',
                    icon: Icon(
                      profileService.isAdmin ? Icons.account_circle : Icons.account_circle_outlined,
                      color: profileService.isAdmin ? Colors.white : const Color(0xFFFA233B),
                    ),
                    onPressed: _showProfileSwitcherDialog,
                  ),
                  if (profileService.isAdmin)
                    IconButton(
                      tooltip: 'Servidor',
                      onPressed: _openServerDialog,
                      icon: const Icon(Icons.dns_outlined),
                    ),
                ],
              );
            },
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
              final tracks = rawTracks.map(trackMetadataStore.displayTrack).toList();
              final artistGroups = _getArtistsFromTracks(tracks);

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
                              Icon(
                                Icons.offline_bolt_rounded,
                                size: 18,
                                color: theme.colorScheme.onErrorContainer,
                              ),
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
                              openAnimatedSheet(
                                context,
                                _AllTracksSheet(
                                  tracks: tracks,
                                  api: _api,
                                  onReload: _reload,
                                ),
                              );
                            },
                          ),
                          _LibraryCategoryTile(
                            icon: Icons.album,
                            title: 'Álbumes',
                            count: '${_uniqueCount(tracks, (t) => t.album)}',
                            onTap: () {
                              openAnimatedSheet(context, _AlbumsSheet(tracks: tracks));
                            },
                          ),
                          _LibraryCategoryTile(
                            icon: Icons.person,
                            title: 'Artistas',
                            count: '${artistGroups.length}',
                            onTap: () {
                              openAnimatedSheet(context, _ArtistsSheet(tracks: tracks));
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
                                  openAnimatedSheet(context, _FavoritesSheet(tracks: favTracks));
                                },
                              );
                            },
                          ),
                          AnimatedBuilder(
                            animation: downloadService,
                            builder: (context, _) {
                              final downloadedCount = downloadService.downloadedTracks.length;
                              return _LibraryCategoryTile(
                                icon: Icons.download_rounded,
                                title: 'Descargadas',
                                count: '$downloadedCount',
                                onTap: () {
                                  openAnimatedSheet(context, _DownloadedTracksSheet(api: _api));
                                },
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
                                      padding: const EdgeInsets.symmetric(vertical: 12),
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
                                      padding: const EdgeInsets.symmetric(vertical: 12),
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

                          // Section Header: Artistas
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Artistas',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 20,
                                  ),
                                ),
                                Text(
                                  '${artistGroups.length} artistas',
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Cuadrícula de Círculos Grandes de Artistas (Apple Music Style)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: MediaQuery.of(context).orientation == Orientation.landscape ? 4 : 2,
                          mainAxisSpacing: 20,
                          crossAxisSpacing: 18,
                          childAspectRatio: 0.85,
                        ),
                        itemCount: artistGroups.length,
                        itemBuilder: (context, index) {
                          final artist = artistGroups[index];
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(100),
                              onTap: () {
                                openAnimatedSheet(
                                  context,
                                  _ArtistDetailSheet(
                                    artistName: artist.artistName,
                                    tracks: artist.tracks,
                                  ),
                                );
                              },
                              child: Column(
                                children: [
                                  Expanded(
                                    child: AspectRatio(
                                      aspectRatio: 1.0,
                                      child: TrackCoverImage(
                                        coverUrl: _api.coverUrlForTrackObject(artist.firstTrack),
                                        width: double.infinity,
                                        height: double.infinity,
                                        borderRadius: BorderRadius.circular(100),
                                        fallbackIcon: Icons.person,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.35),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    artist.artistName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${artist.tracks.length} canciones',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SliverPadding(
                      padding: EdgeInsets.only(bottom: 120),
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

class _AllTracksSheet extends StatefulWidget {
  const _AllTracksSheet({
    required this.tracks,
    required this.api,
    required this.onReload,
  });

  final List<Track> tracks;
  final MusicApi api;
  final VoidCallback onReload;

  @override
  State<_AllTracksSheet> createState() => _AllTracksSheetState();
}

class _AllTracksSheetState extends State<_AllTracksSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.tracks.where((t) {
      if (_filter.isEmpty) return true;
      final q = _filter.toLowerCase();
      return t.title.toLowerCase().contains(q) ||
          t.artist.toLowerCase().contains(q) ||
          t.album.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text('Canciones (${filtered.length})'),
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
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Filtrar canciones...',
                prefixIcon: const Icon(Icons.search, color: Colors.grey),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                isDense: true,
              ),
              onChanged: (val) {
                setState(() => _filter = val.trim());
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFA233B),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () {
                      playerController.playQueue(filtered, initialIndex: 0);
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.play_arrow_rounded, color: Colors.white),
                    label: const Text(
                      'Reproducir',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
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
                      playerController.playQueue(filtered, initialIndex: 0);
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
          const Divider(height: 16),
          Expanded(
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (context, index) {
                final track = filtered[index];
                return Dismissible(
                  key: ValueKey('all_tracks_${track.id}_$index'),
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
                          'Eliminar del servidor',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                        ),
                        SizedBox(width: 8),
                        Icon(Icons.delete_outline, color: Colors.white),
                      ],
                    ),
                  ),
                  confirmDismiss: (direction) async {
                    if (direction == DismissDirection.startToEnd) {
                      playerController.addToQueue(track);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('"${track.title}" añadida a la cola'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                      return false;
                    } else {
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
                          await widget.api.deleteTrackFromServer(track.id);
                          await downloadService.removeDownload(track.id);
                          widget.onReload();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Canción eliminada del servidor'), duration: Duration(seconds: 2)),
                            );
                          }
                          return true;
                        } catch (err) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Error al eliminar: $err'), duration: Duration(seconds: 2)),
                            );
                          }
                          return false;
                        }
                      }
                      return false;
                    }
                  },
                  child: ListTile(
                    leading: TrackCoverImage(
                      coverUrl: widget.api.coverUrlForTrackObject(track),
                      width: 44,
                      height: 44,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(track.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: PopupMenuButton<String>(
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
                              await widget.api.deleteTrackFromServer(track.id);
                              await downloadService.removeDownload(track.id);
                              widget.onReload();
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
                      ],
                    ),
                    onTap: () {
                      playerController.playTrack(track, queue: filtered, initialIndex: index);
                      Navigator.of(context).pop();
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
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
              openAnimatedSheet(context, AlbumDetailSheet(albumName: album, tracks: albumTracks));
            },
          );
        },
      ),
    );
  }
}

class AlbumDetailSheet extends StatefulWidget {
  const AlbumDetailSheet({super.key, required this.albumName, required this.tracks});
  final String albumName;
  final List<Track> tracks;

  @override
  State<AlbumDetailSheet> createState() => _AlbumDetailSheetState();
}

class _AlbumDetailSheetState extends State<AlbumDetailSheet> {
  bool _isDownloading = false;

  Future<void> _downloadAlbum({List<Track>? targetTracks}) async {
    if (_isDownloading) return;
    setState(() => _isDownloading = true);

    final tracksToProcess = targetTracks ?? widget.tracks;
    final failedTracks = <Track>[];

    try {
      for (final track in tracksToProcess) {
        if (!downloadService.isDownloaded(track.id)) {
          bool downloaded = false;
          for (int attempt = 0; attempt < 2; attempt++) {
            try {
              await downloadService.downloadTrack(track);
              downloaded = true;
              break;
            } catch (_) {
              await Future.delayed(const Duration(milliseconds: 400));
            }
          }
          if (!downloaded) {
            failedTracks.add(track);
          }
        }
      }

      if (!mounted) return;

      final totalDownloaded = widget.tracks.where((t) => downloadService.isDownloaded(t.id)).length;
      final totalTracks = widget.tracks.length;

      if (failedTracks.isNotEmpty) {
        final failedNames = failedTracks.map((t) => t.title).join(', ');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Descargadas $totalDownloaded de $totalTracks. Faltan ${failedTracks.length}: $failedNames',
            ),
            duration: const Duration(seconds: 6),
            action: SnackBarAction(
              label: 'Reintentar (${failedTracks.length})',
              onPressed: () => _downloadAlbum(targetTracks: failedTracks),
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Álbum "${widget.albumName}" descargado al 100% ($totalDownloaded de $totalTracks canciones)'),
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
    final yearStr = firstTrack?.year != null ? '${firstTrack!.year} · ' : '';

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // Apple Music Hero Album Header Panorámico
          SliverAppBar(
            expandedHeight: 220,
            pinned: true,
            flexibleSpace: FlexibleSpaceBar(
              title: Text(
                widget.albumName,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              background: Stack(
                fit: StackFit.expand,
                children: [
                  TrackCoverImage(
                    coverUrl: firstTrack != null
                        ? defaultMusicApi.coverUrlForTrackObject(firstTrack)
                        : '',
                    width: double.infinity,
                    height: double.infinity,
                    borderRadius: BorderRadius.zero,
                  ),
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black26,
                          Colors.black87,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),

          // Header Details & Action Buttons (Reproducir, Aleatorio, Descargar)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${firstTrack?.artist ?? "Artista"} · $yearStr${widget.tracks.length} canciones',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFFA233B),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            playerController.playQueue(widget.tracks);
                            Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.play_arrow_rounded, color: Colors.white),
                          label: const Text(
                            'Reproducir',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () {
                            playerController.playQueue(widget.tracks, initialIndex: 0);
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
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: allDownloaded ? 'Álbum descargado' : 'Descargar álbum completo',
                        icon: _isDownloading
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(allDownloaded ? Icons.download_done_rounded : Icons.download_rounded),
                        color: allDownloaded ? Theme.of(context).colorScheme.primary : Colors.white70,
                        onPressed: _isDownloading ? null : _downloadAlbum,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Lista Numerada de Canciones del Álbum con Gestos al Deslizar
          SliverList.builder(
            itemCount: widget.tracks.length,
            itemBuilder: (context, index) {
              final track = widget.tracks[index];
              final isDownloaded = downloadService.isDownloaded(track.id);

              return Dismissible(
                key: ValueKey('album_track_${track.id}_$index'),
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
                        'Eliminar del reproductor',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                      SizedBox(width: 8),
                      Icon(Icons.delete_outline, color: Colors.white),
                    ],
                  ),
                ),
                confirmDismiss: (direction) async {
                  if (direction == DismissDirection.startToEnd) {
                    playerController.addToQueue(track);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('"${track.title}" añadida a la cola'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                    return false;
                  } else {
                    playerController.removeFromQueue(index);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('"${track.title}" eliminada de la cola'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                    return false;
                  }
                },
                child: ListTile(
                  leading: SizedBox(
                    width: 24,
                    child: Center(
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(track.durationLabel),
                      const SizedBox(width: 4),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: Icon(
                          isDownloaded ? Icons.download_done_rounded : Icons.download_outlined,
                          size: 20,
                          color: isDownloaded ? Theme.of(context).colorScheme.primary : Colors.grey,
                        ),
                        tooltip: isDownloaded ? 'Descargado' : 'Descargar solo esta canción',
                        onPressed: isDownloaded
                            ? null
                            : () async {
                                try {
                                  await downloadService.downloadTrack(track);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('"${track.title}" descargada con éxito')),
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('Error al descargar "${track.title}": $e')),
                                    );
                                  }
                                }
                              },
                      ),
                    ],
                  ),
                  onTap: () {
                    playerController.playTrack(track, queue: widget.tracks, initialIndex: index);
                    Navigator.of(context).pop();
                  },
                ),
              );
            },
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
              openAnimatedSheet(
                context,
                _ArtistDetailSheet(artistName: artist, tracks: artistTracks),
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
      body: CustomScrollView(
        slivers: [
          // Apple Music Hero Header Panorámico
          SliverAppBar(
            expandedHeight: 220,
            pinned: true,
            flexibleSpace: FlexibleSpaceBar(
              title: Text(
                artistName,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              background: Stack(
                fit: StackFit.expand,
                children: [
                  TrackCoverImage(
                    coverUrl: firstTrack != null
                        ? defaultMusicApi.coverUrlForTrackObject(firstTrack)
                        : '',
                    width: double.infinity,
                    height: double.infinity,
                    borderRadius: BorderRadius.zero,
                    fallbackIcon: Icons.person,
                  ),
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black26,
                          Colors.black87,
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFFA233B),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        playerController.playQueue(tracks);
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.play_arrow_rounded, color: Colors.white),
                      label: const Text(
                        'Reproducir artista',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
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
          ),
          // Lista de canciones del artista con gestos al deslizar
          SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, index) {
              final track = tracks[index];
              return Dismissible(
                key: ValueKey('artist_track_${track.id}_$index'),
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
                        'Eliminar del reproductor',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                      SizedBox(width: 8),
                      Icon(Icons.delete_outline, color: Colors.white),
                    ],
                  ),
                ),
                confirmDismiss: (direction) async {
                  if (direction == DismissDirection.startToEnd) {
                    playerController.addToQueue(track);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('"${track.title}" añadida a la cola'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                    return false;
                  } else {
                    playerController.removeFromQueue(index);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('"${track.title}" eliminada de la cola'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                    return false;
                  }
                },
                child: ListTile(
                  leading: TrackCoverImage(
                    coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
                    width: 44,
                    height: 44,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(track.album, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text(track.durationLabel),
                  onTap: () {
                    playerController.playTrack(track, queue: tracks, initialIndex: index);
                    Navigator.of(context).pop();
                  },
                ),
              );
            },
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

class _DownloadedTracksSheet extends StatelessWidget {
  const _DownloadedTracksSheet({required this.api});

  final MusicApi api;

  Future<void> _deleteSingleDownload(BuildContext context, Track track) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar descarga'),
        content: Text('¿Deseas eliminar "${track.title}" del almacenamiento de tu celular?'),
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
      await downloadService.removeDownload(track.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('"${track.title}" eliminada de tus descargas')),
        );
      }
    }
  }

  Future<void> _deleteAllDownloads(BuildContext context, List<Track> downloaded) async {
    if (downloaded.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar TODAS las descargas'),
        content: Text('¿Deseas borrar las ${downloaded.length} canciones descargadas de tu celular?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Eliminar todas'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await downloadService.clearAllDownloads();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Todas las descargas han sido eliminadas')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AnimatedBuilder(
      animation: downloadService,
      builder: (context, _) {
        final downloaded = downloadService.downloadedTracks;

        return Scaffold(
          appBar: AppBar(
            title: Text('Descargadas (${downloaded.length})'),
            automaticallyImplyLeading: false,
            actions: [
              if (downloaded.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.delete_sweep_rounded, color: Colors.redAccent),
                  tooltip: 'Borrar todas las descargas',
                  onPressed: () => _deleteAllDownloads(context, downloaded),
                ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          body: downloaded.isEmpty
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
                          'No hay canciones descargadas en este perfil',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Toca el botón de descarga en cualquier canción para escucharla sin conexión.',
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
                  itemCount: downloaded.length,
                  separatorBuilder: (_, _) => const Divider(height: 1, indent: 64),
                  itemBuilder: (context, index) {
                    final track = downloaded[index];
                    return Dismissible(
                      key: ValueKey('downloaded_${track.id}_$index'),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: const Color(0xFFFA233B),
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text('Eliminar descarga', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                            SizedBox(width: 8),
                            Icon(Icons.delete_outline, color: Colors.white),
                          ],
                        ),
                      ),
                      confirmDismiss: (_) async {
                        await _deleteSingleDownload(context, track);
                        return false;
                      },
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                        leading: TrackCoverImage(
                          coverUrl: api.coverUrlForTrackObject(track),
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
                          icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                          tooltip: 'Eliminar esta descarga',
                          onPressed: () => _deleteSingleDownload(context, track),
                        ),
                        onTap: () {
                          playerController.playQueue(downloaded, initialIndex: index);
                          Navigator.of(context).pop();
                        },
                      ),
                    );
                  },
                ),
        );
      },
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
  Future<Map<String, dynamic>>? _statsFuture;

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  void _loadStats() {
    setState(() {
      _statsFuture = widget.api.fetchStats();
    });
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    final candidate = _urlController.text.trim();
    if (!ServerConfig.isValidUrl(candidate)) {
      setState(() {
        _statusIsError = true;
        _statusMessage = 'Ingresa una URL válida (ej. https://loose-front-cognitive-sons.trycloudflare.com)';
      });
      return;
    }

    setState(() {
      _testing = true;
      _statusMessage = null;
    });

    final testApi = MusicApi(config: ServerConfig(initialUrl: candidate));
    try {
      final info = await testApi.health();
      final tracks = info['tracks'] ?? 0;
      serverConfig.setBaseUrl(candidate);

      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusIsError = false;
        _statusMessage = '¡Conexión exitosa! Servidor con $tracks canciones.';
      });

      await Future<void>.delayed(const Duration(milliseconds: 1200));
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusIsError = true;
        _statusMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: const Text('Configurar Servidor NadMusic'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Ingresa la URL pública de tu servidor (ejemplo Cloudflare Tunnel o red local):',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: 'URL del servidor',
                hintText: 'https://loose-front-cognitive-sons.trycloudflare.com',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              keyboardType: TextInputType.url,
              autocorrect: false,
            ),
            FutureBuilder<Map<String, dynamic>>(
              future: _statsFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                }
                if (snapshot.hasData) {
                  final stats = snapshot.data!;
                  final usedGb = (stats['disk_used_gb'] ?? 0.0) as num;
                  final freeGb = (stats['disk_free_gb'] ?? 0.0) as num;
                  final totalGb = (stats['disk_total_gb'] ?? 0.0) as num;
                  final estSongs = (stats['estimated_songs_remaining'] ?? 0) as num;
                  final tracksCount = (stats['tracks'] ?? 0) as num;

                  final usageRatio = totalGb > 0 ? (usedGb / totalGb).clamp(0.0, 1.0) : 0.0;

                  return Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Capacidad del Servidor',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              '${usedGb.toStringAsFixed(1)} GB / ${totalGb.toStringAsFixed(1)} GB',
                              style: const TextStyle(fontSize: 12, color: Colors.white70),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: usageRatio.toDouble(),
                            minHeight: 6,
                            backgroundColor: Colors.white10,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              usageRatio > 0.9 ? Colors.red : theme.colorScheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Icon(Icons.storage_rounded, size: 16, color: Color(0xFFFA233B)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Disco libre: ${freeGb.toStringAsFixed(1)} GB ($tracksCount guardadas)',
                                style: const TextStyle(fontSize: 12, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(Icons.music_note_rounded, size: 16, color: Colors.greenAccent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Puedes guardar ~$estSongs canciones más',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.greenAccent),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
            if (_statusMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _statusIsError
                      ? theme.colorScheme.errorContainer
                      : theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _statusMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    color: _statusIsError
                        ? theme.colorScheme.onErrorContainer
                        : theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _testing ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _testing ? null : _testConnection,
          child: _testing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Guardar y Probar'),
        ),
      ],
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
  final VoidCallback onRetry;
  final VoidCallback onConfigureServer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 64,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              'No se pudo conectar al servidor',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              error,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: onConfigureServer,
                  icon: const Icon(Icons.dns_outlined),
                  label: const Text('Cambiar Servidor'),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
