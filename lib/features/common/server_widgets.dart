import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/config.dart';

/// Muestra el diálogo para cambiar la URL del servidor.
/// Devuelve `true` si la conexión se probó y guardó correctamente.
Future<bool> showServerDialog(BuildContext context) async {
  final updated = await showDialog<bool>(
    context: context,
    builder: (_) => const ServerDialog(),
  );
  return updated == true;
}

class ServerDialog extends StatefulWidget {
  const ServerDialog({super.key});

  @override
  State<ServerDialog> createState() => _ServerDialogState();
}

class _ServerDialogState extends State<ServerDialog> {
  static const _exampleUrl = 'https://loose-front-cognitive-sons.trycloudflare.com';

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
        _statusMessage = 'Ingresa una URL válida (ej. $_exampleUrl)';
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
                hintText: _exampleUrl,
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

/// Vista de error cuando no se puede contactar al servidor.
class ServerErrorView extends StatelessWidget {
  const ServerErrorView({
    super.key,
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
            Icon(Icons.cloud_off_rounded, size: 64, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(
              'No se pudo conectar al servidor',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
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
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onConfigureServer,
                  icon: const Icon(Icons.dns_outlined),
                  label: const Text('Cambiar Servidor'),
                ),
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

/// Franja que indica que se está mostrando contenido guardado sin conexión.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      color: colors.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.offline_bolt_rounded, size: 18, color: colors.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: colors.onErrorContainer,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
