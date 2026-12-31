import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/profile_service.dart';

class ProfileViewSheet extends StatelessWidget {
  const ProfileViewSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: profileService,
      builder: (context, _) {
        final current = profileService.currentProfile;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Perfil'),
            automaticallyImplyLeading: false,
            actions: [
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              children: [
                // Profile Avatar Photo (Screen 3 Style)
                Center(
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      CircleAvatar(
                        radius: 54,
                        backgroundColor: current.isAdmin ? const Color(0xFFFA233B) : Colors.white24,
                        backgroundImage: (current.avatarBase64 != null && current.avatarBase64!.isNotEmpty)
                            ? MemoryImage(base64Decode(current.avatarBase64!))
                            : null,
                        child: (current.avatarBase64 == null || current.avatarBase64!.isEmpty)
                            ? Icon(
                                current.isAdmin ? Icons.admin_panel_settings_rounded : Icons.person_rounded,
                                size: 56,
                                color: Colors.white,
                              )
                            : null,
                      ),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: Color(0xFFFA233B),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.camera_alt_rounded, size: 16, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  current.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  current.displayUsername,
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 16),
                // Red "EDITAR" Pill Button (Screen 3 Style)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFA233B),
                    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => const EditProfileSheet(),
                    );
                  },
                  child: const Text(
                    'EDITAR',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                const Divider(color: Colors.white12),
                const SizedBox(height: 16),

                // Options Row (Logout / Admin management)
                if (current.isAdmin)
                  ListTile(
                    leading: const Icon(Icons.admin_panel_settings_outlined, color: Colors.greenAccent),
                    title: const Text('Panel de Administración'),
                    subtitle: const Text('Gestionar PINs y perfiles familiares'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      // Handled in dialog
                    },
                  ),
                ListTile(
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
        );
      },
    );
  }
}

class EditProfileSheet extends StatefulWidget {
  const EditProfileSheet({super.key});

  @override
  State<EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<EditProfileSheet> {
  late final TextEditingController _nameController =
      TextEditingController(text: profileService.currentProfile.name);
  late final TextEditingController _usernameController =
      TextEditingController(text: profileService.currentProfile.username);
  String? _avatarBase64 = profileService.currentProfile.avatarBase64;

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    final username = _usernameController.text.trim();
    if (name.isEmpty) return;

    await profileService.updateProfileDetails(
      profileId: profileService.currentProfile.id,
      name: name,
      username: username,
      avatarBase64: _avatarBase64,
    );

    if (mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Perfil actualizado con éxito')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar', style: TextStyle(color: Color(0xFFFA233B))),
        ),
        title: const Text('Editar perfil'),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text('OK', style: TextStyle(color: Color(0xFFFA233B), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Column(
          children: [
            // Circular Avatar Photo with Camera overlay (Screen 4 Style)
            Center(
              child: Stack(
                alignment: Alignment.bottomRight,
                children: [
                  CircleAvatar(
                    radius: 50,
                    backgroundColor: profileService.isAdmin ? const Color(0xFFFA233B) : Colors.white24,
                    backgroundImage: (_avatarBase64 != null && _avatarBase64!.isNotEmpty)
                        ? MemoryImage(base64Decode(_avatarBase64!))
                        : null,
                    child: (_avatarBase64 == null || _avatarBase64!.isEmpty)
                        ? Icon(
                            profileService.isAdmin ? Icons.admin_panel_settings_rounded : Icons.person_rounded,
                            size: 50,
                            color: Colors.white,
                          )
                        : null,
                  ),
                  InkWell(
                    onTap: () {
                      // Avatar preset selection
                      setState(() {
                        // Toggle test avatar base64
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: const BoxDecoration(
                        color: Color(0xFFFA233B),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.camera_alt_rounded, size: 18, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),

            // Field 1: Nombre (Screen 4 Style)
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Nome',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 16),

            // Field 2: Nombre de usuario (Screen 4 Style)
            TextField(
              controller: _usernameController,
              decoration: const InputDecoration(
                labelText: 'Nome de usuário',
                hintText: '@pedro',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Seu nome, foto e nome de usuário estarão visíveis no Apple Music e nos resultados de busca da web.',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
