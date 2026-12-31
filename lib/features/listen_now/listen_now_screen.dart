import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/download_service.dart';
import '../../core/metadata_store.dart';
import '../../core/profile_service.dart';
import '../../core/recent_service.dart';
import '../../models/track.dart';
import '../common/track_cover_image.dart';
import '../library/library_screen.dart';
import '../player/player_controller.dart';
import '../profile/profile_view_sheet.dart';

class _AlbumItem {
  const _AlbumItem({
    required this.albumName,
    required this.artistName,
    required this.tracks,
    required this.firstTrack,
  });

  final String albumName;
  final String artistName;
  final List<Track> tracks;
  final Track firstTrack;
}

class ListenNowScreen extends StatefulWidget {
  const ListenNowScreen({super.key, this.api});

  final MusicApi? api;

  @override
  State<ListenNowScreen> createState() => _ListenNowScreenState();
}

class _ListenNowScreenState extends State<ListenNowScreen> {
  late final MusicApi _api = widget.api ?? MusicApi();
  late Future<List<Track>> _tracksFuture;
  bool _isOfflineMode = false;

  @override
  void initState() {
    super.initState();
    _tracksFuture = _fetchAndResolve();
  }

  Future<List<Track>> _fetchAndResolve() async {
    try {
      profileService.syncWithServer(_api);
      final tracks = await _api.fetchTracks();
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
        return cached;
      }
      rethrow;
    }
  }

  Future<void> _reload() async {
    setState(() {
      _tracksFuture = _fetchAndResolve();
    });
    try {
      await _tracksFuture;
    } catch (_) {}
  }

  List<_AlbumItem> _getAlbumsFromTracks(List<Track> tracks) {
    final Map<String, List<Track>> albumMap = {};
    for (final t in tracks) {
      final key = t.album.trim().isNotEmpty ? t.album.trim() : 'Sin álbum';
      albumMap.putIfAbsent(key, () => []).add(t);
    }
    final albums = <_AlbumItem>[];
    albumMap.forEach((albumName, albumTracks) {
      if (albumTracks.isNotEmpty) {
        albums.add(_AlbumItem(
          albumName: albumName,
          artistName: albumTracks.first.artist,
          tracks: albumTracks,
          firstTrack: albumTracks.first,
        ));
      }
    });
    albums.sort((a, b) => a.albumName.toLowerCase().compareTo(b.albumName.toLowerCase()));
    return albums;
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

          return AlertDialog(
            title: Text(isAdmin ? 'Administrar Perfiles' : 'Mi Perfil'),
            content: Column(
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

  Widget _buildGreetingTitle() {
    final current = profileService.currentProfile;
    final hour = DateTime.now().hour;
    String salutation = '¡Hola';
    if (hour >= 5 && hour < 12) {
      salutation = '¡Buenos días';
    } else if (hour >= 12 && hour < 19) {
      salutation = '¡Buenas tardes';
    } else {
      salutation = '¡Buenas noches';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$salutation, ${current.name}!',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 20,
          ),
        ),
        Text(
          current.displayUsername,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: AnimatedBuilder(
          animation: profileService,
          builder: (context, _) => _buildGreetingTitle(),
        ),
        actions: [
          AnimatedBuilder(
            animation: profileService,
            builder: (context, _) {
              final current = profileService.currentProfile;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () {
                      openAnimatedSheet(context, const ProfileViewSheet());
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: CircleAvatar(
                        radius: 18,
                        backgroundColor: current.isAdmin ? const Color(0xFFFA233B) : Colors.white24,
                        child: Icon(
                          current.isAdmin ? Icons.admin_panel_settings_rounded : Icons.person_rounded,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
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
                  'No hay canciones en la biblioteca.\n'
                  'Usa la pestaña Buscar para importar canciones.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
            );
          }

          return AnimatedBuilder(
            animation: trackMetadataStore,
            builder: (context, _) {
              final tracks = rawTracks.map(trackMetadataStore.displayTrack).toList();
              final albums = _getAlbumsFromTracks(tracks);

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
                                  'Sin conexión — Mostrando contenido guardado',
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
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Sección: Escuchado Recientemente
                          (() {
                            final recent = recentTracksService.tracks.take(10).toList();
                            if (recent.isEmpty) return const SizedBox.shrink();
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                                  child: Text(
                                    'Escuchado recientemente',
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 20,
                                    ),
                                  ),
                                ),
                                SizedBox(
                                  height: 190,
                                  child: ListView.builder(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(horizontal: 12),
                                    itemCount: recent.length,
                                    itemBuilder: (context, index) {
                                      final track = recent[index];
                                      return Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 6),
                                        child: SizedBox(
                                          width: 130,
                                          child: Material(
                                            color: Colors.transparent,
                                            child: InkWell(
                                              borderRadius: BorderRadius.circular(16),
                                              onTap: () => playerController.playTrack(
                                                track,
                                                queue: recent,
                                                initialIndex: index,
                                              ),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  TrackCoverImage(
                                                    coverUrl: _api.coverUrlForTrackObject(track),
                                                    width: 130,
                                                    height: 130,
                                                    borderRadius: BorderRadius.circular(16),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: Colors.black.withValues(alpha: 0.1),
                                                        blurRadius: 8,
                                                        offset: const Offset(0, 4),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 8),
                                                  Text(
                                                    track.title,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontWeight: FontWeight.w600,
                                                      fontSize: 14,
                                                    ),
                                                  ),
                                                  Text(
                                                    track.artist,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: theme.textTheme.bodySmall,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                            );
                          })(),

                          const SizedBox(height: 16),
                          // Sección: Álbumes (Tus 19 álbumes en tarjetas grandes)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Álbumes',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 20,
                                  ),
                                ),
                                Text(
                                  '${albums.length} álbumes',
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),

                    // Grid de Tarjetas Grandes de Álbumes (1:1 Square Cards)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: MediaQuery.of(context).orientation == Orientation.landscape ? 4 : 2,
                          mainAxisSpacing: 18,
                          crossAxisSpacing: 16,
                          childAspectRatio: 0.76,
                        ),
                        itemCount: albums.length,
                        itemBuilder: (context, index) {
                          final album = albums[index];
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () {
                                openAnimatedSheet(
                                  context,
                                  AlbumDetailSheet(
                                    albumName: album.albumName,
                                    tracks: album.tracks,
                                  ),
                                );
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Carátula Cuadrada Grande 1:1
                                  Expanded(
                                    child: TrackCoverImage(
                                      coverUrl: _api.coverUrlForTrackObject(album.firstTrack),
                                      width: double.infinity,
                                      height: double.infinity,
                                      borderRadius: BorderRadius.circular(16),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.35),
                                          blurRadius: 12,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  // Título del Álbum
                                  Text(
                                    album.albumName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  // Nombre del Artista + Número de canciones
                                  Text(
                                    '${album.artistName} · ${album.tracks.length} canciones',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 11,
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
