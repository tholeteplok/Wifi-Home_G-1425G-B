import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/constants/app_constants.dart';

/// Wrapper flutter_secure_storage untuk menyimpan kredensial router.
///
/// Semua data sensitif (username, password, router IP) disimpan di
/// Android Keystore — tidak pernah sebagai teks polos di SharedPreferences.
///
/// PRD §F1: "menyimpan kredensial di penyimpanan aman perangkat (Keystore)"
class SecureStorageService {
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  // ─────────────────────────────────────────────
  // Kredensial Router
  // ─────────────────────────────────────────────

  Future<void> saveCredentials({
    required String username,
    required String password,
    required String routerIp,
  }) async {
    await Future.wait([
      _storage.write(key: AppConstants.keyUsername, value: username),
      _storage.write(key: AppConstants.keyPassword, value: password),
      _storage.write(key: AppConstants.keyRouterIp, value: routerIp),
    ]);
  }

  Future<RouterCredentials?> loadCredentials() async {
    final results = await Future.wait([
      _storage.read(key: AppConstants.keyUsername),
      _storage.read(key: AppConstants.keyPassword),
      _storage.read(key: AppConstants.keyRouterIp),
    ]);

    final username = results[0];
    final password = results[1];
    final routerIp = results[2];

    if (username == null || password == null) return null;

    return RouterCredentials(
      username: username,
      password: password,
      routerIp: routerIp ?? AppConstants.defaultRouterIp,
    );
  }

  Future<void> clearCredentials() async {
    await Future.wait([
      _storage.delete(key: AppConstants.keyUsername),
      _storage.delete(key: AppConstants.keyPassword),
      _storage.delete(key: AppConstants.keyRouterIp),
    ]);
  }

  Future<bool> hasCredentials() async {
    final u = await _storage.read(key: AppConstants.keyUsername);
    return u != null && u.isNotEmpty;
  }

  // ─────────────────────────────────────────────
  // App Lock PIN
  // ─────────────────────────────────────────────

  Future<void> savePin(String pin) async {
    await _storage.write(key: AppConstants.keyAppLockPin, value: pin);
    await _storage.write(key: AppConstants.keyAppLockEnabled, value: 'true');
  }

  Future<String?> loadPin() async {
    return _storage.read(key: AppConstants.keyAppLockPin);
  }

  Future<bool> isAppLockEnabled() async {
    final val = await _storage.read(key: AppConstants.keyAppLockEnabled);
    return val == 'true';
  }

  Future<void> disableAppLock() async {
    await Future.wait([
      _storage.delete(key: AppConstants.keyAppLockPin),
      _storage.write(key: AppConstants.keyAppLockEnabled, value: 'false'),
    ]);
  }

  Future<bool> verifyPin(String input) async {
    final stored = await loadPin();
    return stored != null && stored == input;
  }
}

// ─────────────────────────────────────────────
// Data class
// ─────────────────────────────────────────────

class RouterCredentials {
  final String username;
  final String password;
  final String routerIp;

  const RouterCredentials({
    required this.username,
    required this.password,
    required this.routerIp,
  });
}
