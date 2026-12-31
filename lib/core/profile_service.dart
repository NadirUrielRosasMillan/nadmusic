import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';

class UserProfile {
  const UserProfile({
    required this.id,
    required this.name,
    required this.pin,
    required this.avatarIconName,
    this.isAdmin = false,
  });

  final String id;
  final String name;
  final String pin;
  final String avatarIconName;
  final bool isAdmin;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'pin': pin,
        'avatarIconName': avatarIconName,
        'isAdmin': isAdmin,
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] as String? ?? 'user_${DateTime.now().millisecondsSinceEpoch}',
        name: json['name'] as String? ?? 'Perfil',
        pin: json['pin'] as String? ?? '0000',
        avatarIconName: json['avatarIconName'] as String? ?? 'person',
        isAdmin: json['isAdmin'] as bool? ?? false,
      );
}

class ProfileService extends ChangeNotifier {
  static const String _profilesKey = 'nadmusic_user_profiles_v3';
  static const String _activeProfileKey = 'nadmusic_active_profile_id_v3';
  static const String _sessionUnlockedKey = 'nadmusic_session_unlocked_v3';

  static const UserProfile defaultAdmin = UserProfile(
    id: 'admin',
    name: 'Nadir (Admin)',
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
            pin: item['pin'] as String? ?? '0000',
            avatarIconName: item['avatar_icon'] as String? ?? 'person',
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
    final query = usernameOrId.trim().toLowerCase();
    for (final prof in _profiles) {
      if ((prof.name.toLowerCase() == query || prof.id.toLowerCase() == query) &&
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

  Future<void> updatePin(String profileId, String newPin) async {
    final idx = _profiles.indexWhere((p) => p.id == profileId);
    if (idx != -1) {
      final old = _profiles[idx];
      final updated = UserProfile(
        id: old.id,
        name: old.name,
        pin: newPin,
        avatarIconName: old.avatarIconName,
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
    required String pin,
    required String avatarIconName,
  }) async {
    final newId = 'profile_${DateTime.now().millisecondsSinceEpoch}';
    final profile = UserProfile(
      id: newId,
      name: name,
      pin: pin,
      avatarIconName: avatarIconName,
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
    if (profileId == 'admin') return; // Cannot delete admin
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
