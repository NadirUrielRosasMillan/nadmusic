import 'package:flutter/material.dart';
import '../../core/profile_service.dart';

class ProfilePickerScreen extends StatefulWidget {
  const ProfilePickerScreen({super.key, required this.onUnlocked});

  final VoidCallback onUnlocked;

  @override
  State<ProfilePickerScreen> createState() => _ProfilePickerScreenState();
}

class _ProfilePickerScreenState extends State<ProfilePickerScreen> {
  void _promptPin(UserProfile profile) {
    final controller = TextEditingController();
    String? errorText;

    showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: Text('Ingresar como ${profile.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                profile.isAdmin
                    ? 'Ingresa tu PIN de Administrador:'
                    : 'Ingresa tu PIN de perfil:',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'PIN de 4 dígitos',
                  errorText: errorText,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (val) {
                  if (profileService.verifyPin(profile, val)) {
                    Navigator.of(context).pop();
                    profileService.unlockSession(profile);
                    widget.onUnlocked();
                  } else {
                    setStateDialog(() => errorText = 'PIN incorrecto. Intenta de nuevo.');
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFA233B),
              ),
              onPressed: () {
                final entered = controller.text.trim();
                if (profileService.verifyPin(profile, entered)) {
                  Navigator.of(context).pop();
                  profileService.unlockSession(profile);
                  widget.onUnlocked();
                } else {
                  setStateDialog(() => errorText = 'PIN incorrecto. Intenta de nuevo.');
                }
              },
              child: const Text('Entrar'),
            ),
          ],
        ),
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
                  setState(() {});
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
    return Scaffold(
      backgroundColor: const Color(0xFF0C0C0E),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.asset(
                    'assets/images/logo.png',
                    width: 72,
                    height: 72,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(Icons.music_note, size: 64, color: Color(0xFFFA233B)),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'NadMusic',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  '¿Quién está escuchando ahora?',
                  style: TextStyle(color: Colors.white60, fontSize: 15),
                ),
                const SizedBox(height: 36),

                // Grid de Perfiles
                AnimatedBuilder(
                  animation: profileService,
                  builder: (context, _) {
                    final profiles = profileService.profiles;
                    return Wrap(
                      spacing: 20,
                      runSpacing: 20,
                      alignment: WrapAlignment.center,
                      children: [
                        ...profiles.map((profile) {
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => _promptPin(profile),
                              child: Container(
                                width: 120,
                                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.15),
                                    width: 0.8,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Container(
                                      width: 64,
                                      height: 64,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: profile.isAdmin ? const Color(0xFFFA233B) : Colors.white24,
                                      ),
                                      child: Icon(
                                        profile.isAdmin ? Icons.admin_panel_settings_rounded : Icons.person_rounded,
                                        size: 36,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      profile.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      profile.isAdmin ? 'Admin' : 'Familiar',
                                      style: const TextStyle(
                                        color: Colors.white54,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                        // Botón Añadir Perfil
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: _showCreateProfileDialog,
                            child: Container(
                              width: 120,
                              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
                              decoration: BoxDecoration(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white24,
                                  width: 1.0,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Container(
                                    width: 64,
                                    height: 64,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white10,
                                    ),
                                    child: const Icon(
                                      Icons.add_rounded,
                                      size: 36,
                                      color: Colors.white70,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Nuevo Perfil',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: Colors.white70,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  const Text(
                                    'Agregar',
                                    style: TextStyle(
                                      color: Colors.white38,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
