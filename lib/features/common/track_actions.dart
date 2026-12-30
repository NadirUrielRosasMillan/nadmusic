import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/download_service.dart';
import '../../core/favorites_service.dart';
import '../../core/recent_service.dart';
import '../../models/track.dart';
import '../player/player_controller.dart';
import 'track_cover_image.dart';

const Color kPlayNextColor = Color(0xFF7C4DFF);
const Color kAddToQueueColor = Color(0xFFFF9F0A);
const Color kDangerColor = Color(0xFFFA233B);

void showQuickSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
}

/// Envuelve una fila de canción con gestos de deslizamiento:
/// * Deslizar a la **derecha** → se reproduce a continuación.
/// * Deslizar a la **izquierda** → se añade al final de la cola.
///
/// Ambos comportamientos se pueden reemplazar (p. ej. en la cola del
/// reproductor, donde deslizar a la izquierda quita la canción).
class TrackSwipe extends StatelessWidget {
  const TrackSwipe({
    super.key,
    required this.track,
    required this.child,
    this.dismissKey,
    this.onSwipeRight,
    this.rightLabel = 'Reproducir siguiente',
    this.onSwipeLeft,
    this.leftLabel = 'Al final de la cola',
    this.leftIcon = Icons.queue_music_rounded,
    this.leftColor = kAddToQueueColor,
    this.leftRemovesItem = false,
  });

  final Track track;
  final Widget child;
  final Key? dismissKey;

  /// Si es null, la canción se reproduce a continuación.
  final VoidCallback? onSwipeRight;
  final String rightLabel;

  /// Si es null, la canción se añade al final de la cola.
  final VoidCallback? onSwipeLeft;
  final String leftLabel;
  final IconData leftIcon;
  final Color leftColor;

  /// Si es true, la fila desaparece con animación al deslizar a la izquierda.
  final bool leftRemovesItem;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: dismissKey ?? ValueKey('swipe_${track.id}'),
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.25,
        DismissDirection.endToStart: 0.25,
      },
      background: _SwipeBackground(
        color: kPlayNextColor,
        icon: Icons.playlist_play_rounded,
        label: rightLabel,
        alignStart: true,
      ),
      secondaryBackground: _SwipeBackground(
        color: leftColor,
        icon: leftIcon,
        label: leftLabel,
        alignStart: false,
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          if (onSwipeRight != null) {
            onSwipeRight!();
          } else {
            playerController.playNext(track);
            showQuickSnack(context, '"${track.title}" sonará a continuación');
          }
          return false;
        }
        if (onSwipeLeft != null) {
          onSwipeLeft!();
        } else {
          playerController.addToQueue(track);
          showQuickSnack(context, '"${track.title}" añadida al final de la cola');
        }
        return leftRemovesItem;
      },
      child: child,
    );
  }
}

class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({
    required this.color,
    required this.icon,
    required this.label,
    required this.alignStart,
  });

  final Color color;
  final IconData icon;
  final String label;
  final bool alignStart;

  @override
  Widget build(BuildContext context) {
    final children = [
      Icon(icon, color: Colors.white),
      const SizedBox(width: 8),
      Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
    ];
    return Container(
      color: color,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisAlignment: alignStart ? MainAxisAlignment.start : MainAxisAlignment.end,
        children: alignStart ? children : children.reversed.toList(),
      ),
    );
  }
}

/// Fila estándar de canción: portada, título, subtítulo, duración, menú (⋮)
/// y gestos de deslizamiento para la cola.
class TrackListTile extends StatelessWidget {
  const TrackListTile({
    super.key,
    required this.track,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.dismissKey,
    this.onChanged,
    this.onDeleted,
  });

  final Track track;
  final VoidCallback onTap;
  final String? subtitle;
  final Widget? leading;
  final Key? dismissKey;

  /// Se llama cuando cambia algo de la canción (descarga, favorito...).
  final VoidCallback? onChanged;

  /// Se llama cuando la canción se eliminó del servidor.
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void openOptions() => showTrackOptions(
          context,
          track,
          onChanged: onChanged,
          onDeleted: onDeleted,
        );

    return TrackSwipe(
      track: track,
      dismissKey: dismissKey,
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 16, right: 4),
        leading: leading ??
            TrackCoverImage(
              coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
              width: 44,
              height: 44,
              borderRadius: BorderRadius.circular(8),
            ),
        title: Text(
          track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle ?? track.subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (downloadService.isDownloaded(track.id))
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Icon(
                  Icons.download_done_rounded,
                  size: 16,
                  color: theme.colorScheme.primary,
                ),
              ),
            Text(track.durationLabel, style: theme.textTheme.bodySmall),
            IconButton(
              tooltip: 'Opciones',
              icon: const Icon(Icons.more_vert),
              onPressed: openOptions,
            ),
          ],
        ),
        onTap: onTap,
        onLongPress: openOptions,
      ),
    );
  }
}

enum _TrackAction { playNext, addToQueue, favorite, download, removeDownload, deleteFromServer }

/// Hoja de opciones de una canción (cola, favoritos, descarga y eliminar
/// del servidor).
Future<void> showTrackOptions(
  BuildContext context,
  Track track, {
  VoidCallback? onChanged,
  VoidCallback? onDeleted,
}) async {
  final isFav = favoritesService.isFavorite(track.id);
  final isDownloaded = downloadService.isDownloaded(track.id);

  final action = await showModalBottomSheet<_TrackAction>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: TrackCoverImage(
              coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
              width: 48,
              height: 48,
              borderRadius: BorderRadius.circular(8),
            ),
            title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(track.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const Divider(height: 1),
          _optionTile(ctx, Icons.playlist_play_rounded, 'Reproducir siguiente', _TrackAction.playNext),
          _optionTile(ctx, Icons.queue_music_rounded, 'Añadir al final de la cola', _TrackAction.addToQueue),
          _optionTile(
            ctx,
            isFav ? Icons.star_rounded : Icons.star_border_rounded,
            isFav ? 'Quitar de Favoritas' : 'Añadir a Favoritas',
            _TrackAction.favorite,
          ),
          if (isDownloaded)
            _optionTile(ctx, Icons.file_download_off_outlined, 'Quitar descarga', _TrackAction.removeDownload)
          else
            _optionTile(ctx, Icons.download_rounded, 'Descargar en el dispositivo', _TrackAction.download),
          const Divider(height: 1),
          _optionTile(
            ctx,
            Icons.delete_forever_rounded,
            'Eliminar del servidor',
            _TrackAction.deleteFromServer,
            color: kDangerColor,
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );

  if (action == null || !context.mounted) return;

  switch (action) {
    case _TrackAction.playNext:
      playerController.playNext(track);
      showQuickSnack(context, '"${track.title}" sonará a continuación');
    case _TrackAction.addToQueue:
      playerController.addToQueue(track);
      showQuickSnack(context, '"${track.title}" añadida al final de la cola');
    case _TrackAction.favorite:
      await favoritesService.toggleFavorite(track.id);
      onChanged?.call();
    case _TrackAction.download:
      final messenger = ScaffoldMessenger.of(context);
      messenger.showSnackBar(SnackBar(content: Text('Descargando "${track.title}"...')));
      try {
        await downloadService.downloadTrack(track);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('"${track.title}" descargada')));
        onChanged?.call();
      } catch (e) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Error al descargar: $e')));
      }
    case _TrackAction.removeDownload:
      await downloadService.removeDownload(track.id);
      onChanged?.call();
    case _TrackAction.deleteFromServer:
      final deleted = await confirmAndDeleteFromServer(context, track);
      if (deleted) onDeleted?.call();
  }
}

Widget _optionTile(
  BuildContext ctx,
  IconData icon,
  String label,
  _TrackAction action, {
  Color? color,
}) {
  return ListTile(
    leading: Icon(icon, color: color),
    title: Text(label, style: color != null ? TextStyle(color: color, fontWeight: FontWeight.w600) : null),
    onTap: () => Navigator.of(ctx).pop(action),
  );
}

/// Pide confirmación y borra la canción del servidor. También la quita de la
/// cola, descargas, favoritas y recientes. Devuelve `true` si se eliminó.
Future<bool> confirmAndDeleteFromServer(BuildContext context, Track track) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.delete_forever_rounded, color: kDangerColor),
      title: const Text('¿Eliminar del servidor?'),
      content: Text(
        'Se borrará "${track.title}" de tu servidor de forma permanente. '
        'Esta acción no se puede deshacer.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kDangerColor),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Eliminar', style: TextStyle(color: Colors.white)),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;

  final messenger = ScaffoldMessenger.of(context);
  try {
    await defaultMusicApi.deleteTrackFromServer(track.id);
    playerController.removeTrackById(track.id);
    await Future.wait([
      downloadService.removeDownload(track.id),
      favoritesService.removeFavorite(track.id),
      recentTracksService.removeTrack(track.id),
    ]);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('"${track.title}" eliminada del servidor')));
    return true;
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('No se pudo eliminar: $e')));
    return false;
  }
}
