import 'package:flutter/material.dart';

/// Abre [sheet] como una hoja que sube desde abajo con escala y fundido.
/// Se usa tanto para el reproductor como para las listas de la biblioteca.
Future<void> openAnimatedSheet(
  BuildContext context,
  Widget sheet, {
  double heightFactor = 0.94,
  String barrierLabel = 'Cerrar',
}) {
  final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: barrierLabel,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 400),
    pageBuilder: (ctx, _, _) {
      final sheetHeight =
          MediaQuery.sizeOf(ctx).height * (isLandscape ? 1.0 : heightFactor);
      return Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          height: sheetHeight,
          width: double.infinity,
          child: sheet,
        ),
      );
    },
    transitionBuilder: (ctx, animation, _, child) {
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
          child: FadeTransition(opacity: animation, child: child),
        ),
      );
    },
  );
}
