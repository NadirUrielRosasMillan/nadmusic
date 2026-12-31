import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';

class UserProfile {
  const UserProfile({
    required this.id,
    required this.name,
    required this.username,
    required this.pin,
    required this.avatarIconName,
    this.avatarBase64,
    this.isAdmin = false,
  });

  final String id;
  final String name;
  final String username;
  final String pin;
  final String avatarIconName;
  final String? avatarBase64;
  final bool isAdmin;

  String get displayUsername {
    final clean = username.trim().replaceAll('@', '');
    return clean.isEmpty ? '@usuario' : '@$clean';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'username': username,
        'pin': pin,
        'avatarIconName': avatarIconName,
        'avatarBase64': avatarBase64,
        'isAdmin': isAdmin,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] as String? ?? 'user_${DateTime.now().millisecondsSinceEpoch}',
        name: json['name'] as String? ?? 'Perfil',
        username: json['username'] as String? ?? 'usuario',
        pin: json['pin'] as String? ?? '0000',
        avatarIconName: json['avatarIconName'] as String? ?? 'person',
        avatarBase64: json['avatarBase64'] as String?,
        isAdmin: json['isAdmin'] as bool? ?? false,
      );
}

class ProfileService extends ChangeNotifier {
  static const String _profilesKey = 'nadmusic_user_profiles_v4';
  static const String _activeProfileKey = 'nadmusic_active_profile_id_v4';
  static const String _sessionUnlockedKey = 'nadmusic_session_unlocked_v4';

  static const UserProfile defaultAdmin = UserProfile(
    id: 'admin',
    name: 'Nadir',
    username: '@nadir',
    pin: '1234',
    avatarIconName: 'admin',
    isAdmin: true,
  );

  final List<UserProfile> _profiles = [defaultAdmin];
  UserProfile _currentProfile = defaultAdmin;
  bool _isSessionUnlocked = false;

  UserProfile get currentProfile => _currentProfile;
  List<UserProfile> get profiles => List.unmodifiable(_profiles);
  bool get isAdmin => _currentProfile.isAdmin;
  bool get isSessionUnlocked => _isSessionUnlocked;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_profilesKey);
      if (str != null && str.isNotEmpty) {
        final list = jsonDecode(str) as List<dynamic>;
        _profiles.clear();
        _profiles.addAll(list.map((e) => UserProfile.fromJson(e as Map<String, dynamic>)));
      }
      final activeId = prefs.getString(_activeProfileKey);
      if (activeId != null) {
        final found = _profiles.firstWhere((p) => p.id == activeId, orElse: () => _profiles.first);
        _currentProfile = found;
      }
      _isSessionUnlocked = prefs.getBool(_sessionUnlockedKey) ?? false;
    } catch (_) {}
    notifyListeners();
  }

  Future<void> syncWithServer(MusicApi api) async {
    try {
      final remoteList = await api.fetchProfiles();
      if (remoteList.isNotEmpty) {
        _profiles.clear();
        for (final item in remoteList) {
          _profiles.add(UserProfile(
            id: item['id'] as String? ?? 'user_${DateTime.now().millisecondsSinceEpoch}',
            name: item['name'] as String? ?? 'Perfil',
            username: item['username'] as String? ?? 'usuario',
            pin: item['pin'] as String? ?? '0000',
            avatarIconName: item['avatar_icon'] as String? ?? 'person',
            avatarBase64: item['avatar_base64'] as String?,
            isAdmin: (item['is_admin'] == 1 || item['is_admin'] == true),
          ));
        }
        if (_profiles.isNotEmpty) {
          final found = _profiles.firstWhere((p) => p.id == _currentProfile.id, orElse: () => _profiles.first);
          _currentProfile = found;
        }
        notifyListeners();
        await _saveProfiles();
      }
    } catch (_) {}
  }

  bool verifyPin(UserProfile profile, String enteredPin) {
    return profile.pin.trim() == enteredPin.trim();
  }

  UserProfile? authenticateUser(String usernameOrId, String pin) {
    final query = usernameOrId.trim().toLowerCase().replaceAll('@', '');
    for (final prof in _profiles) {
      final profName = prof.name.toLowerCase();
      final profUser = prof.username.toLowerCase().replaceAll('@', '');
      final profId = prof.id.toLowerCase();
      if ((profName == query || profUser == query || profId == query) &&
          prof.pin.trim() == pin.trim()) {
        return prof;
      }
    }
    return null;
  }

  Future<void> switchProfile(UserProfile profile) async {
    await unlockSession(profile);
  }

  Future<void> unlockSession(UserProfile profile) async {
    _currentProfile = profile;
    _isSessionUnlocked = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_activeProfileKey, profile.id);
      await prefs.setBool(_sessionUnlockedKey, true);
    } catch (_) {}
  }

  Future<void> lockSession() async {
    _isSessionUnlocked = false;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_sessionUnlockedKey, false);
    } catch (_) {}
  }

  Future<void> updateProfileDetails({
    required String profileId,
    required String name,
    required String username,
    String? avatarBase64,
  }) async {
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx != -1) {
      final old = _profiles[idx];
      final updated = UserProfile(
        id: old.id,
        name: name,
        username: username,
        pin: old.pin,
        avatarIconName: old.avatarIconName,
        avatarBase64: avatarBase64 ?? old.avatarBase64,
        isAdmin: old.isAdmin,
      );
      _profiles[idx] = updated;
      if (_currentProfile.id == profileId) {
        _currentProfile = updated;
      }
      await _saveProfiles();
      notifyListeners();
      try {
        await defaultMusicApi.saveProfileOnServer(
          id: updated.id,
          name: updated.name,
          pin: updated.pin,
          avatarIconName: updated.avatarIconName,
          isAdmin: updated.isAdmin,
        );
      } catch (_) {}
    }
  }

  Future<void> updatePin(String profileId, String newPin) async {
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx != -1) {
      final old = _profiles[idx];
      final updated = UserProfile(
        id: old.id,
        name: old.name,
        username: old.username,
        pin: newPin,
        avatarIconName: old.avatarIconName,
        avatarBase64: old.avatarBase64,
        isAdmin: old.isAdmin,
      );
      _profiles[idx] = updated;
      if (_currentProfile.id == profileId) {
        _currentProfile = updated;
      }
      await _saveProfiles();
      notifyListeners();
      try {
        await defaultMusicApi.saveProfileOnServer(
          id: updated.id,
          name: updated.name,
          pin: updated.pin,
          avatarIconName: updated.avatarIconName,
          isAdmin: updated.isAdmin,
        );
      } catch (_) {}
    }
  }

  Future<void> createProfile({
    required String name,
    required String username,
    required String pin,
    required String avatarIconName,
    String? avatarBase64,
  }) async {
    final newId = 'profile_${DateTime.now().millisecondsSinceEpoch}';
    final profile = UserProfile(
      id: newId,
      name: name,
      username: username,
      pin: pin,
      avatarIconName: avatarIconName,
      avatarBase64: avatarBase64,
      isAdmin: false,
    );
    _profiles.add(profile);
    await _saveProfiles();
    notifyListeners();
    try {
      await defaultMusicApi.saveProfileOnServer(
        id: profile.id,
        name: profile.name,
        pin: profile.pin,
        avatarIconName: profile.avatarIconName,
        isAdmin: profile.isAdmin,
      );
    } catch (_) {}
  }

  Future<void> deleteProfile(String profileId) async {
    if (profileId == 'admin') return;
    _profiles.removeWhere((p) => p.id == profileId);
    if (_currentProfile.id == profileId) {
      _currentProfile = _profiles.first;
      _isSessionUnlocked = false;
    }
    await _saveProfiles();
    notifyListeners();
    try {
      await defaultMusicApi.deleteProfileOnServer(profileId);
    } catch (_) {}
  }

  Future<void> _saveProfiles() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = _profiles.map((p) => p.toJson()).toList();
      await prefs.setString(_profilesKey, jsonEncode(jsonList));
    } catch (_) {}
  }
}

final ProfileService profileService = ProfileService();
