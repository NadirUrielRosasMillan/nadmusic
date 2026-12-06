import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/config.dart';
import '../../core/metadata_store.dart';
import '../../core/recent_service.dart';
import '../../models/track.dart';
import '../common/track_cover_image.dart';
import '../player/player_controller.dart';

class ListenNowScreen extends StatefulWidget {
  const ListenNowScreen({super.key, this.api});

  final MusicApi? api;

  @override
  State<ListenNowScreen> createState() => _ListenNowScreenState();
}

class _ListenNowScreenState extends State<ListenNowScreen> {
  late final MusicApi _api = widget.api ?? MusicApi();
  late Future<List<Track>> _tracksFuture;

  @override
  void initState() {
    super.initState();
    _tracksFuture = _fetchAndResolve();
    playerController.addListener(_onPlayerChanged);
  }

  @override
  void dispose() {
    playerController.removeListener(_onPlayerChanged);
    super.dispose();
  }

  void _onPlayerChanged() {
    if (mounted) setState(() {});
  }

  Future<List<Track>> _fetchAndResolve() async {
    final tracks = await _api.fetchTracks(limit: 20);
    if (widget.api == null && tracks.isNotEmpty) {
      trackMetadataStore.resolveTracksInBackground(tracks);
    }
    return tracks;
  }

  Future<void> _reload() async {
    setState(() {
      _tracksFuture = _fetchAndResolve();
    });
  }

  Future<void> _openServerDialog() async {
    await showDialog<bool>(
      context: context,
      builder: (_) => _ServerDialog(api: _api),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset('assets/images/logo.png', width: 28, height: 28),
            ),
            const SizedBox(width: 10),
            const Text('NadMusic'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Configurar Servidor',
            icon: const Icon(Icons.dns_outlined),
            onPressed: _openServerDialog,
          ),
          IconButton(
            tooltip: 'Perfil / Ajustes',
            icon: CircleAvatar(
              radius: 14,
              backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.2),
              child: Icon(
                Icons.person,
                size: 18,
                color: theme.colorScheme.primary,
              ),
            ),
            onPressed: _openServerDialog,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: FutureBuilder<List<Track>>(
        future: _tracksFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off, size: 64),
                    const SizedBox(height: 16),
                    Text(
                      'No se pudo conectar con NadMusic',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      snapshot.error.toString(),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _reload,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            );
          }

          final rawTracks = snapshot.data ?? const <Track>[];
          if (rawTracks.isEmpty) {
            return const Center(
              child: Text('No hay canciones disponibles en tu servidor.'),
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
                SliverPadding(
                  padding: const EdgeInsets.only(top: 12),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top Action Hero Card
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: isDark
                                    ? [
                                        const Color(0xFFFA233B),
                                        const Color(0xFF8B0000),
                                      ]
                                    : [
                                        const Color(0xFFFF416C),
                                        const Color(0xFFFF4B2B),
                                      ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFFA233B)
                                      .withValues(alpha: 0.3),
                                  blurRadius: 16,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'ESTACIÓN DE MÚSICA',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Tu Biblioteca',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        foregroundColor: Colors.black,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(24),
                                        ),
                                      ),
                                      onPressed: () =>
                                          playerController.playQueue(
                                        tracks,
                                        initialIndex: 0,
                                      ),
                                      icon: const Icon(Icons.play_arrow),
                                      label: const Text(
                                        'Reproducir',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(
                                          color: Colors.white,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(24),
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
                                      label: const Text('Aleatorio'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),

                        // Sección: Escuchado recientemente
                        (() {
                          final recent = recentTracksService.tracks;
                          if (recent.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16),
                              child: Text(
                                'Aún no has reproducido ninguna canción recientemente.',
                                style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey),
                              ),
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Escuchado recientemente',
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 20,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 190,
                                child: ListView.builder(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  itemCount: recent.length,
                                  itemBuilder: (context, index) {
                                    final track = recent[index];
                                    return Container(
                                      width: 130,
                                      margin: const EdgeInsets.only(right: 14),
                                      child: Material(
                                        color: Colors.transparent,
                                        borderRadius: BorderRadius.circular(16),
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
                                    );
                                  },
                                ),
                              ),
                            ],
                          );
                        })(),

                        const SizedBox(height: 24),
                        // Sección: Canciones Destacadas
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            'Canciones',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.only(bottom: 12),
                  sliver: SliverList.separated(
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
                          queue: tracks,
                        ),
                      );
                    },
                  ),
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

  Future<void> _resetServerLibrary() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Empezar desde cero?'),
        content: const Text('Esto borrará todas las canciones y archivos guardados en el servidor permanentemente.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Borrar todo'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() {
      _testing = true;
      _statusMessage = 'Reiniciando biblioteca...';
    });

    try {
      await widget.api.resetLibrary();
      await trackMetadataStore.clearCache();
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusIsError = false;
        _statusMessage = 'Biblioteca reiniciada a cero con éxito.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _statusIsError = true;
        _statusMessage = 'Error al reiniciar: $e';
      });
    }
  }

  void _save() {
    final candidate = _urlController.text.trim();
    if (!ServerConfig.isValidUrl(candidate)) {
      setState(() {
        _statusIsError = true;
        _statusMessage = 'Ingresa una URL válida (ej. https://loose-front-cognitive-sons.trycloudflare.com)';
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
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            decoration: const InputDecoration(
              labelText: 'URL del servidor',
              hintText: 'https://loose-front-cognitive-sons.trycloudflare.com',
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
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red,
              side: const BorderSide(color: Colors.red),
            ),
            onPressed: _testing ? null : _resetServerLibrary,
            icon: const Icon(Icons.delete_forever),
            label: const Text('Borrar todo y empezar de cero'),
          ),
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
