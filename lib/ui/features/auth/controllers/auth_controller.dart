import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/role_definition.dart';
import '../../../../data/models/staff_credentials.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../common/widgets/app_toast.dart';

class AuthController extends GetxController {
  final AuthRepository _authRepo;

  final Rxn<UserProfile> user = Rxn<UserProfile>();
  final RxBool isLoading = false.obs;
  final RxMap<String, UserProfile> userCache = <String, UserProfile>{}.obs;
  final RxList<RoleDefinition> roles = <RoleDefinition>[].obs;
  final RxMap<String, RoleDefinition> rolesMap = <String, RoleDefinition>{}.obs;

  /// Whether the permission matrix has been fetched successfully.
  ///
  /// [can] denies while this is false, which is the safe default for hiding UI
  /// but the wrong basis for a route redirect — bouncing someone to the
  /// dashboard because the cache had not loaded yet is a bug, not a denial.
  /// Route guards should consult [permissionsReady] first.
  final RxBool rolesLoaded = false.obs;

  /// Set when the roles fetch failed, so the UI can say permissions are
  /// unavailable rather than silently behaving as if everything is forbidden.
  final RxnString rolesError = RxnString();

  /// True while a badge session is being swapped in. The swap never passes
  /// through a signed-out state; this only drives progress in the UI.
  final RxBool isSwitching = false.obs;

  /// Set once someone signs in with a badge, until the next logout. On a
  /// shared device the theme stays put instead of flipping to each person's
  /// preference as the tablet changes hands.
  bool _sharedDeviceSession = false;
  bool get isSharedDeviceSession => _sharedDeviceSession;

  /// True once we know both who the user is and what their role may do.
  bool get permissionsReady => user.value != null && rolesLoaded.value;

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
    loadRolesCache();
    loadUsersCache();
    _authRepo.onAuthStateChanged.listen((updatedUser) {
      user.value = updatedUser;
      if (updatedUser == null) {
        // Permissions belong to the session that just ended.
        roles.clear();
        rolesMap.clear();
        rolesLoaded.value = false;
        rolesError.value = null;
        RoleDisplay.resolver = null;
        return;
      }
      userCache[updatedUser.uid] = updatedUser;
      if (updatedUser.themeMode != null && !_sharedDeviceSession) {
        _applyTheme(updatedUser.themeMode);
      }
      // A restored session (deep link, page refresh) reaches this listener
      // without going through login(), so the matrix has to be (re)fetched here
      // too — otherwise every can() call denies until something else triggers it.
      if (!rolesLoaded.value) {
        loadRolesCache();
      }
    });
  }

  Future<void> loadRolesCache() async {
    try {
      final loaded = await _authRepo.getRoles();
      roles.assignAll(loaded);
      rolesMap.clear();
      for (final r in loaded) {
        rolesMap[r.id] = r;
      }
      rolesLoaded.value = true;
      rolesError.value = null;
      // Let `someRoleId.displayName` read through the live table instead of a
      // second hardcoded copy of the role list.
      RoleDisplay.resolver = (id) => rolesMap[id]?.name;
    } catch (e) {
      // Do not fall back to a guessed matrix: leave rolesLoaded false so the
      // UI hides privileged affordances, and tell the user why.
      debugPrint('Error loading roles cache: $e');
      rolesLoaded.value = false;
      rolesError.value = e.toString().replaceAll('Exception: ', '');
      _showSnackbar(
        'Permissions Unavailable',
        'Could not load role permissions. Some actions will be hidden until '
            'this is retried.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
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

  /// Permission checker: returns true if the current user has the given capability.
  /// Administrators automatically bypass all permission checks.
  bool can(String permissionCode) {
    final current = user.value;
    if (current == null) return false;
    if (current.isAdmin) return true;
    // Matrix not loaded (or failed to load) — deny. Callers that must
    // distinguish "not yet known" from "forbidden" should check
    // [permissionsReady].
    if (!rolesLoaded.value) return false;
    return rolesMap[current.role]?.hasPermission(permissionCode) ?? false;
  }

  /// Permission check with NO admin bypass — the Dart counterpart of the
  /// database's `has_permission_strict()`.
  ///
  /// [can] short-circuits role [AppRoles.admin] to true, as does
  /// `RoleDefinition.hasPermission` and as does `has_permission()` in
  /// Postgres. That is right for every operational permission in this system
  /// and wrong for exactly one: an MHPSS session note is sealed against the
  /// administrator too.
  ///
  /// Use this only for [AppPermissions.readMhpssNote]. The database refuses
  /// an admin's read regardless, so what this prevents is subtler than a
  /// leak: without it the chart offers an administrator a button that opens
  /// nothing, and tells them they are inside a seal they are not.
  bool canStrict(String permissionCode) {
    final current = user.value;
    if (current == null) return false;
    if (!rolesLoaded.value) return false;
    final role = rolesMap[current.role];
    if (role == null) return false;
    // Reads the list itself, because RoleDefinition.hasPermission carries
    // the same admin short-circuit this method exists to avoid.
    return role.permissions.contains(permissionCode);
  }

  /// Returns true if the current user has AT LEAST ONE of the specified permissions.
  bool canAny(List<String> permissionCodes) {
    final current = user.value;
    if (current == null) return false;
    if (current.isAdmin) return true;
    return permissionCodes.any((p) => can(p));
  }

  /// Returns true if the current user has ALL of the specified permissions.
  bool canAll(List<String> permissionCodes) {
    final current = user.value;
    if (current == null) return false;
    if (current.isAdmin) return true;
    return permissionCodes.every((p) => can(p));
  }

  /// Display name for a given role ID.
  String getRoleDisplayName(String? roleId, {String fallback = 'Staff'}) {
    if (roleId == null || roleId.isEmpty) return fallback;
    final r = rolesMap[roleId];
    if (r != null) return r.name;
    if (roleId == AppRoles.admin) return 'Administrator';
    return roleId.substring(0, 1).toUpperCase() + roleId.substring(1);
  }

  /// Helper method to return the user's name given a user ID or display string.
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
    _refreshUserCacheOnMiss();
    return clean;
  }

  /// Returns the full cached [UserProfile] for [uid], or null if unknown.
  UserProfile? userById(String? uid) {
    if (uid == null || uid.trim().isEmpty) return null;
    return userCache[uid.trim()];
  }

  /// Registered staff with the given dynamic [role], sourced from cache.
  List<UserProfile> usersByRole(String role) =>
      userCache.values.where((u) => u.role.toLowerCase() == role.toLowerCase()).toList()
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
    ToastType? type,
  }) {
    final lowerTitle = title.toLowerCase();
    ToastType resolvedType = type ?? ToastType.info;
    if (type == null) {
      if (lowerTitle.contains('fail') ||
          lowerTitle.contains('error') ||
          lowerTitle.contains('denied')) {
        resolvedType = ToastType.error;
      } else if (lowerTitle.contains('success') ||
          lowerTitle.contains('updated') ||
          lowerTitle.contains('logged in') ||
          lowerTitle.contains('signed in')) {
        resolvedType = ToastType.success;
      } else if (lowerTitle.contains('unavailable') ||
          lowerTitle.contains('warn') ||
          lowerTitle.contains('caution')) {
        resolvedType = ToastType.warning;
      }
    }

    AppToast.show(
      title: title,
      message: message,
      type: resolvedType,
    );
  }

  Future<void> login(String email, String password) async {
    try {
      isLoading.value = true;
      final profile = await _authRepo.login(email, password);
      user.value = profile;
      await loadRolesCache();
      if (!rolesLoaded.value) {
        debugPrint('Logged in but permission matrix unavailable.');
      }
      final roleTitle = getRoleDisplayName(profile.role);
      _showSnackbar(
        'Success',
        'Logged in as ${profile.name} ($roleTitle)',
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
    String role,
  ) async {
    try {
      isLoading.value = true;
      final profile = await _authRepo.register(email, password, name, role);
      user.value = profile;
      await loadRolesCache();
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

  /// The current session's access token, which badge-auth uses to end the
  /// outgoing person's session on the server.
  String? get currentAccessToken => _authRepo.currentAccessToken;

  /// Makes a badge's owner the signed-in user **in place**.
  ///
  /// No logout, no navigation, nothing torn down: open charts, tabs, drafts
  /// and live streams stay exactly where they are, and everything written
  /// from now on is attributed to the new person because RLS reads the new
  /// token. See docs/shared-device-auth-design.md §5.
  Future<UserProfile> adoptBadgeSession(BadgeSession session) async {
    isSwitching.value = true;
    _sharedDeviceSession = true;
    try {
      final profile = await _authRepo.adoptSession(session);
      user.value = profile;
      userCache[profile.uid] = profile;
      if (!rolesLoaded.value) await loadRolesCache();
      return profile;
    } finally {
      isSwitching.value = false;
    }
  }

  Future<void> logout() async {
    try {
      isLoading.value = true;
      await _authRepo.logout();
      user.value = null;
      _sharedDeviceSession = false;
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
