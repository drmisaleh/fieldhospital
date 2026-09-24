import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Keeps the Supabase session in the platform keystore instead of plain
/// app preferences.
///
/// The default store writes the access and refresh tokens as plain text in
/// SharedPreferences: an XML file on Android, UserDefaults on iOS and macOS.
/// On a personal phone that is a known trade-off. On a shared ward tablet it
/// means anyone with the device, a backup, or another app with storage
/// access can lift a clinician's refresh token. The keystore is what the
/// platform provides for exactly this.
///
/// A session already saved by the old store is moved across on first use,
/// so nobody is signed out by the upgrade. On the web the default store is
/// kept: the browser's localStorage is the only option there.
class SecureSessionStorage extends LocalStorage {
  static const _key = 'SUPABASE_PERSIST_SESSION_KEY';

  final FlutterSecureStorage _secure;

  SecureSessionStorage({FlutterSecureStorage? secure})
      : _secure = secure ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
              mOptions: MacOsOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
            );

  /// The store for this platform: the keystore, or the default on the web.
  static LocalStorage forPlatform() =>
      kIsWeb ? SharedPreferencesLocalStorage(persistSessionKey: _key) : SecureSessionStorage();

  @override
  Future<void> initialize() async {
    WidgetsFlutterBinding.ensureInitialized();
    await _migrateFromPreferences();
  }

  Future<void> _migrateFromPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(_key);
      if (legacy == null) return;
      if (await _secure.read(key: _key) == null) {
        await _secure.write(key: _key, value: legacy);
      }
      await prefs.remove(_key);
    } catch (e) {
      debugPrint('Session migration to secure storage skipped: $e');
    }
  }

  @override
  Future<bool> hasAccessToken() async => await _secure.containsKey(key: _key);

  @override
  Future<String?> accessToken() => _secure.read(key: _key);

  @override
  Future<void> removePersistedSession() => _secure.delete(key: _key);

  @override
  Future<void> persistSession(String persistSessionString) =>
      _secure.write(key: _key, value: persistSessionString);
}
