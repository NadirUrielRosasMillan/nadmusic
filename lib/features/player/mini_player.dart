import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../common/track_cover_image.dart';
import 'player_controller.dart';
import 'player_sheet.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: playerController,
      builder: (context, _) {
        final track = playerController.currentTrack;
        if (track == null) return const SizedBox.shrink();

        final duration = playerController.duration;
        final position = playerController.position;
        final error = playerController.error;
        final progress = duration.inMilliseconds > 0
            ? (position.inMilliseconds / duration.inMilliseconds)
                .clamp(0.0, 1.0)
                .toDouble()
            : 0.0;

        final theme = Theme.of(context);

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 35, sigmaY: 35),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF1A1A22).withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: GestureDetector(
                    onHorizontalDragEnd: (details) {
                      if (details.primaryVelocity != null) {
                        if (details.primaryVelocity! < -200) {
                          if (playerController.hasNext) playerController.next();
                        } else if (details.primaryVelocity! > 200) {
                          if (playerController.hasPrevious) playerController.previous();
                        }
                      }
                    },
                    child: InkWell(
                      onTap: () => _openPlayerSheet(context),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 2.5,
                            child: LinearProgressIndicator(
                              value: progress,
                              backgroundColor: Colors.transparent,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                theme.colorScheme.primary,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                TrackCoverImage(
                                  coverUrl: defaultMusicApi.coverUrlForTrackObject(track),
                                  width: 44,
                                  height: 44,
                                  borderRadius: BorderRadius.circular(12),
                                  fallbackIcon: error != null
                                      ? Icons.error_outline
                                      : Icons.music_note,
                                  heroTag: 'track_cover_${track.id}',
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        error ?? track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: error != null
                                              ? theme.colorScheme.error
                                              : theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (playerController.loading)
                                  const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(strokeWidth: 2.5),
                                  )
                                else if (error != null)
                                  IconButton(
                                    tooltip: 'Reintentar',
                                    onPressed: playerController.retryCurrent,
                                    icon: const Icon(Icons.refresh),
                                  )
                                else ...[
                                  IconButton(
                                    tooltip: playerController.isPlaying
                                        ? 'Pausar'
                                        : 'Reproducir',
                                    onPressed: playerController.togglePlayPause,
                                    icon: Icon(
                                      playerController.isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 32,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Siguiente',
                                    onPressed: playerController.hasNext
                                        ? playerController.next
                                        : null,
                                    icon: const Icon(
                                      Icons.skip_next_rounded,
                                      size: 28,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _openPlayerSheet(BuildContext context) {
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar reproductor',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (ctx, anim1, anim2) {
        final sheetHeight = MediaQuery.of(ctx).size.height * (isLandscape ? 1.0 : 0.92);
        return Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            height: sheetHeight,
            width: double.infinity,
            child: const PlayerSheet(),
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
}
