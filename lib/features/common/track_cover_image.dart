import 'package:flutter/material.dart';

class TrackCoverImage extends StatelessWidget {
  const TrackCoverImage({
    super.key,
    required this.coverUrl,
    required this.width,
    required this.height,
    this.borderRadius,
    this.boxShadow,
    this.iconSize,
    this.fallbackIcon = Icons.music_note,
    this.heroTag,
  });

  final String coverUrl;
  final double width;
  final double height;
  final BorderRadius? borderRadius;
  final List<BoxShadow>? boxShadow;
  final double? iconSize;
  final IconData fallbackIcon;
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final effectiveRadius = borderRadius ?? BorderRadius.circular(12);
    final effectiveIconSize = iconSize ?? (width * 0.45);

    Widget fallbackContainer() {
      return ClipRRect(
        borderRadius: effectiveRadius,
        child: Image.asset(
          'assets/images/logo.png',
          width: width,
          height: height,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: effectiveRadius,
            ),
            child: Center(
              child: Icon(
                fallbackIcon,
                size: effectiveIconSize,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ),
      );
    }

    Widget content;
    if (coverUrl.isEmpty) {
      content = Container(
        decoration: BoxDecoration(
          borderRadius: effectiveRadius,
          boxShadow: boxShadow,
        ),
        child: fallbackContainer(),
      );
    } else {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final memWidth = width.isFinite ? (width * dpr).round().clamp(32, 1024) : 512;
      final memHeight = height.isFinite ? (height * dpr).round().clamp(32, 1024) : 512;

      content = Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: effectiveRadius,
          boxShadow: boxShadow,
        ),
        child: ClipRRect(
          borderRadius: effectiveRadius,
          child: Image.network(
            coverUrl,
            width: width,
            height: height,
            cacheWidth: memWidth,
            cacheHeight: memHeight,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, loadingProgress) {
              if (loadingProgress == null) return child;
              return Container(
                width: width,
                height: height,
                color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
                child: Center(
                  child: SizedBox(
                    width: width * 0.25,
                    height: height * 0.25,
                    child: const CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              );
            },
            errorBuilder: (context, error, stackTrace) {
              return fallbackContainer();
            },
          ),
        ),
      );
    }

    final mainContent = AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: KeyedSubtree(
        key: ValueKey(coverUrl),
        child: content,
      ),
    );

    if (heroTag != null) {
      return Hero(
        tag: heroTag!,
        child: Material(
          color: Colors.transparent,
          child: mainContent,
        ),
      );
    }
    return mainContent;
  }
}
