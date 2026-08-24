import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';

class AuthController extends GetxController {
  final AuthRepository _authRepo;

  final Rxn<UserProfile> user = Rxn<UserProfile>();
  final RxBool isLoading = false.obs;
  final RxMap<String, UserProfile> userCache = <String, UserProfile>{}.obs;

  AuthController(this._authRepo);

  @override
  void onInit() {
    super.onInit();
    // Bind current user
    final current = _authRepo.currentUser;
    user.value = current;
    if (current != null) {
      userCache[current.uid] = current;
      if (current.themeMode != null) {
        _applyTheme(current.themeMode);
      }
    }
    loadUsersCache();
    _authRepo.onAuthStateChanged.listen((updatedUser) {
      user.value = updatedUser;
      if (updatedUser != null) {
        userCache[updatedUser.uid] = updatedUser;
        if (updatedUser.themeMode != null) {
          _applyTheme(updatedUser.themeMode);
        }
      }
    });
  }

  bool _isRefreshingUserCache = false;

  Future<void> loadUsersCache() async {
    try {
      final allUsers = await _authRepo.getAllUsers();
      for (final u in allUsers) {
        userCache[u.uid] = u;
      }
    } catch (_) {}
  }

  /// Helper method to return the user's name given a user ID or display string.
  /// If [idOrName] matches a known user ID, returns the user's name.
  /// If [idOrName] is null or empty, returns [fallback].
  /// Otherwise, returns [idOrName] as-is.
  String getUserName(String? idOrName, {String fallback = 'N/A'}) {
    if (idOrName == null || idOrName.trim().isEmpty) {
      return fallback;
    }
    final clean = idOrName.trim();
    final cached = userCache[clean];
    if (cached != null) {
      return cached.name;
    }
    final currentUserVal = user.value;
    if (currentUserVal != null && currentUserVal.uid == clean) {
      return currentUserVal.name;
    }
    // Unresolved id not in this session's cache yet (e.g. a staff account
    // created after the cache was loaded) — refresh once in the background
    // so the next rebuild of any Obx watching userCache picks up the real
    // name, instead of re-fetching per lookup.
    _refreshUserCacheOnMiss();
    return clean;
  }

  /// Returns the full cached [UserProfile] for [uid], or null if unknown.
  /// Prefer [getUserName] for display; use this when the caller needs more
  /// than the name (role, photo, active status, etc.).
  UserProfile? userById(String? uid) {
    if (uid == null || uid.trim().isEmpty) return null;
    return userCache[uid.trim()];
  }

  /// Registered staff with the given [role], sourced entirely from the
  /// session cache — used to populate staff-assignment pickers (surgeon,
  /// scrub nurse, etc.) without an extra query.
  List<UserProfile> usersByRole(UserRole role) =>
      userCache.values.where((u) => u.role == role).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  void _refreshUserCacheOnMiss() {
    if (_isRefreshingUserCache) return;
    _isRefreshingUserCache = true;
    loadUsersCache().whenComplete(() => _isRefreshingUserCache = false);
  }

  void _showSnackbar(
    String title,
    String message, {
    SnackPosition snackPosition = SnackPosition.BOTTOM,
    Color? backgroundColor,
    Color? colorText,
  }) {
    final ctx = Get.overlayContext ?? Get.key.currentContext;
    if (ctx != null) {
      Get.snackbar(
        title,
        message,
        snackPosition: snackPosition,
        backgroundColor: backgroundColor,
        colorText: colorText,
      );
    } else {
      debugPrint('[$title] $message');
    }
  }

  Future<void> login(String email, String password) async {
    try {
      isLoading.value = true;
      final profile = await _authRepo.login(email, password);
      user.value = profile;
      _showSnackbar(
        'Success',
        'Logged in as ${profile.name} (${profile.role.displayName})',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      debugPrint("Login error: $e");
      _showSnackbar(
        'Login Failed',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> register(
    String email,
    String password,
    String name,
    UserRole role,
  ) async {
    try {
      isLoading.value = true;
      final profile = await _authRepo.register(email, password, name, role);
      user.value = profile;
      _showSnackbar(
        'Success',
        'Registered user ${profile.name}',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      _showSnackbar(
        'Registration Failed',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> logout() async {
    try {
      isLoading.value = true;
      await _authRepo.logout();
      user.value = null;
      Get.changeThemeMode(ThemeMode.system);
    } catch (e) {
      _showSnackbar(
        'Error',
        'Failed to log out: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateUserProfile({String? name, String? photoUrl}) async {
    try {
      isLoading.value = true;
      final updated = await _authRepo.updateProfile(
        name: name,
        photoUrl: photoUrl,
      );
      user.value = updated;
      _showSnackbar(
        'Profile Updated',
        'User profile updated successfully.',
        snackPosition: SnackPosition.TOP,
        backgroundColor: const Color(0xFF0D9488),
        colorText: Colors.white,
      );
    } catch (e) {
      _showSnackbar(
        'Update Failed',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  void _applyTheme(String? val) {
    if (val == null) return;
    ThemeMode mode = ThemeMode.system;
    if (val == 'light') mode = ThemeMode.light;
    if (val == 'dark') mode = ThemeMode.dark;
    Get.changeThemeMode(mode);
  }

  Future<void> updateThemePreference(String themeValue) async {
    if (user.value == null) return;
    try {
      final updated = user.value!.copyWith(themeMode: themeValue);
      await Supabase.instance.client
          .from('profiles')
          .update({'theme_mode': themeValue})
          .eq('id', updated.uid);
      _applyTheme(themeValue);
      user.value = updated;
    } catch (e) {
      _showSnackbar(
        'Error',
        'Failed to save theme: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }
}
