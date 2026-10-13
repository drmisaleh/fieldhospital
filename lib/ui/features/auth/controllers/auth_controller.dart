import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../app/theme/app_text_scale.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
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

  /// Calls [onChange] whenever a different person becomes the reader - a
  /// badge switch on a shared tablet, or someone signing in after a sign-out
  /// - and not when the same person's profile is merely re-read.
  ///
  /// A Supabase stream selects its first rows under whoever was signed in when
  /// it opened, and since 20261025100000 different people may read different
  /// rows. A stream opened for one person and kept for the next shows the next
  /// person the first one's rows: a doctor taking over from a technician
  /// would see only the laboratory's orders. Streams over such tables reopen
  /// through this.
  Worker everReader(void Function(UserProfile reader) onChange) {
    var last = user.value?.uid;
    return ever<UserProfile?>(user, (current) {
      if (current == null) {
        last = null;
        return;
      }
      if (current.uid == last) return;
      last = current.uid;
      onChange(current);
    });
  }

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
      _applyTextScale(current.textScale);
    }
    loadRolesCache();
    loadUsersCache();
    _watchUsers();
    _authRepo.onAuthStateChanged.listen((updatedUser) {
      user.value = updatedUser;
      if (updatedUser == null) {
        _textScale?.reset();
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
      // Unlike the theme, text size follows the person on a shared tablet
      // too: it is about their eyes, not the room.
      _applyTextScale(updatedUser.textScale);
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

  /// The live staff list. One subscription for the whole app.
  StreamSubscription<List<UserProfile>>? _usersSubscription;

  /// Ids a completed lookup did not find, and when it failed to find them.
  ///
  /// An id that is not in profiles - a name written where an id belongs, or a
  /// record carried in from elsewhere - misses the cache on every rebuild.
  /// Without this it sent a fetch every time, which is why selecting a chart
  /// tab put a request on the wire.
  ///
  /// Staff are deactivated here, never deleted, so a profile does not vanish
  /// from under a cached name: an id that resolves once keeps resolving, and
  /// deactivation arrives as an ordinary row change.
  ///
  /// A negative answer only stands while [_feedHealthy]: the feed is what
  /// would take it back, by announcing the profile if it ever appears. With
  /// the feed down nothing can correct this, so the timestamp is what keeps
  /// the entry from becoming permanent - see [_shouldSkipLookup].
  final Map<String, DateTime> _unknownUserIds = <String, DateTime>{};

  /// How long a "no such profile" answer is trusted while the feed is down.
  ///
  /// Short enough that a clinician registered mid-shift appears without a
  /// restart, long enough that an id which genuinely does not exist is not
  /// re-read on every rebuild.
  static const Duration _unknownRetryInterval = Duration(minutes: 2);

  /// Whether the feed is currently delivering.
  ///
  /// Not decoration: it is the premise the negative cache rests on. False
  /// until the first emission arrives, and again from the moment the stream
  /// errors or ends.
  bool _feedHealthy = false;

  Timer? _feedRetryTimer;
  Timer? _staleRefreshTimer;
  int _feedRetryAttempt = 0;

  /// Backoff between resubscribe attempts, and the interval at which the
  /// staff list is re-read while the feed is down.
  ///
  /// A field hospital's link drops; the app should not need a restart to
  /// notice that it has come back.
  static const List<Duration> _feedRetryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(minutes: 1),
  ];
  static const Duration _staleRefreshInterval = Duration(minutes: 5);

  /// Ids with a lookup already in flight, so a screen rebuilding while it
  /// waits asks once rather than once per build.
  final Set<String> _pendingUserLookups = <String>{};

  /// Set when the staff list could not be loaded at all.
  ///
  /// The cache used to swallow this, which left every name on every chart
  /// showing a raw id with nothing to explain why.
  final RxnString usersError = RxnString();

  /// True while [retryUsersCache] is in flight, so the banner over
  /// [usersError] can say so rather than looking inert.
  final RxBool isRetryingUsers = false.obs;

  /// True while [retryRolesCache] is in flight.
  final RxBool isRetryingRoles = false.obs;

  /// Re-fetches the permission matrix.
  ///
  /// Worth offering separately from [retryUsersCache] because the failure is
  /// worse than an unreadable name: [can] denies while the matrix is
  /// missing, so a clinician is not short of labels, they are short of
  /// actions they actually hold - and nothing on screen distinguishes that
  /// from not being allowed.
  Future<void> retryRolesCache() async {
    if (isRetryingRoles.value) return;
    isRetryingRoles.value = true;
    try {
      await loadRolesCache();
    } finally {
      isRetryingRoles.value = false;
    }
  }

  /// Re-reads the staff list and re-opens the feed.
  ///
  /// Both halves of the failure - the list that could not be read and the
  /// feed that could not be held - are mended by the same call, so a
  /// clinician offered this is not asked to know which of the two broke.
  Future<void> retryUsersCache() async {
    if (isRetryingUsers.value) return;
    isRetryingUsers.value = true;
    try {
      // An explicit retry outranks whatever the backoff was waiting for.
      _feedRetryTimer?.cancel();
      _feedRetryTimer = null;
      _feedRetryAttempt = 0;
      // Asked for by hand, so nothing concluded during the outage stands.
      _unknownUserIds.clear();
      _watchUsers();
      await loadUsersCache();
    } finally {
      isRetryingUsers.value = false;
    }
  }

  /// Fills the cache once at startup.
  ///
  /// [_watchUsers] would deliver the same rows on its first emission, so on a
  /// good connection this is a second read of a small table. It is here for
  /// the connection that is not good: where the websocket cannot be
  /// established, this is what the staff list falls back to.
  Future<void> loadUsersCache() async {
    try {
      final allUsers = await _authRepo.getAllUsers();
      _absorbUsers(allUsers);
      usersError.value = null;
    } catch (e) {
      usersError.value = '$e';
    }
  }

  /// Keeps the cache current from one realtime feed.
  ///
  /// The staff list is small and read constantly - every note, order and
  /// result on a chart carries an author - so it is worth holding all of it
  /// in memory and being told when it changes, rather than asking per name.
  void _watchUsers() {
    _usersSubscription?.cancel();
    _usersSubscription = _authRepo.watchAllUsers().listen(
      (users) {
        _onFeedAlive();
        _absorbUsers(users);
        usersError.value = null;
      },
      onError: (Object e) {
        // A dropped feed is not an empty staff list. The cache keeps serving
        // what it already holds, and a miss still falls back to a per-id
        // read, so names resolve either way.
        usersError.value = '$e';
        _onFeedLost();
      },
      // A stream that simply ends looks like nothing at all from here. Left
      // unhandled it stopped the watch for the life of the process, and the
      // staff list quietly stopped being current.
      onDone: _onFeedLost,
    );
  }

  /// The feed is delivering again.
  void _onFeedAlive() {
    _feedRetryAttempt = 0;
    _feedRetryTimer?.cancel();
    _feedRetryTimer = null;
    _staleRefreshTimer?.cancel();
    _staleRefreshTimer = null;
    if (_feedHealthy) return;
    _feedHealthy = true;
    // We were blind for some interval. Whatever we concluded was missing in
    // that time was concluded without anything able to correct it, so none of
    // it is trusted now.
    _unknownUserIds.clear();
  }

  /// The feed errored or ended.
  void _onFeedLost() {
    _feedHealthy = false;
    _scheduleFeedRetry();
    // Until it is back, nothing announces a rename, a role change or a
    // deactivation. Re-reading the list occasionally is what keeps a cached
    // profile from going stale for the rest of the session.
    _staleRefreshTimer ??= Timer.periodic(_staleRefreshInterval, (_) {
      if (_feedHealthy) return;
      loadUsersCache();
    });
  }

  void _scheduleFeedRetry() {
    if (_feedRetryTimer != null) return;
    final delay =
        _feedRetryDelays[_feedRetryAttempt.clamp(
          0,
          _feedRetryDelays.length - 1,
        )];
    _feedRetryAttempt++;
    _feedRetryTimer = Timer(delay, () {
      _feedRetryTimer = null;
      _watchUsers();
    });
  }

  void _absorbUsers(List<UserProfile> users) {
    for (final u in users) {
      userCache[u.uid] = u;
      // It exists after all, so stop answering for it from memory.
      _unknownUserIds.remove(u.uid);
    }
  }

  /// Whether the current user holds [permissionCode].
  ///
  /// No role bypasses this, [AppRoles.admin] included. An administrator holds
  /// what the roles screen says they hold, like everybody else — see
  /// 20260922900000, which removed the same short-circuit from
  /// `has_permission()` in Postgres so that the two agree.
  ///
  /// A check the client answers differently from the database is worse than
  /// no check: the screen offers a button the server then refuses, and the
  /// person holding the tablet learns to distrust both.
  bool can(String permissionCode) {
    final current = user.value;
    if (current == null) return false;
    // Matrix not loaded (or failed to load) — deny. Callers that must
    // distinguish "not yet known" from "forbidden" should check
    // [permissionsReady].
    if (!rolesLoaded.value) return false;
    return rolesMap[current.role]?.hasPermission(permissionCode) ?? false;
  }

  /// Returns true if the current user has AT LEAST ONE of the specified permissions.
  bool canAny(List<String> permissionCodes) {
    final current = user.value;
    if (current == null) return false;
    return permissionCodes.any((p) => can(p));
  }

  /// Returns true if the current user has ALL of the specified permissions.
  bool canAll(List<String> permissionCodes) {
    final current = user.value;
    if (current == null) return false;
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
    // Only a uuid can be a profile id. `profiles.id` references auth.users,
    // so anything else here is already a display name — most callers pass a
    // `createdBy` that may hold either.
    //
    // Looking a name up asked the server for `id = eq.Clinician`, which is a
    // uuid syntax error rather than an empty result. A failed request is
    // deliberately not recorded as unknown, because a failure says nothing
    // about whether the profile exists — so the next rebuild asked again, and
    // a screen showing one name-shaped author re-queried for as long as it
    // stayed open.
    if (!_looksLikeUuid(clean)) return clean;

    // Fire and forget: this is called from build and has to answer now. The
    // cache is reactive, so whatever the lookup finds repaints the name in
    // place of the placeholder returned here.
    //
    // Never the id itself: a raw uuid on a chart ("Hospital Admission
    // Started · 9e0f0580-...") reads as a fault and names nobody.
    unawaited(_resolveUserOnMiss(clean));
    return _unknownUserIds.containsKey(clean) ? unknownUserName : resolvingUserName;
  }

  /// Shown for an author id with no profile behind it.
  static const unknownUserName = 'Unknown user';

  /// Shown for an author id while its profile is being looked up.
  static const resolvingUserName = 'Loading…';

  /// Whether [value] could be a profile id at all.
  ///
  /// Accepts the hyphenated form Postgres returns. Deliberately shape-only:
  /// this is not validating a uuid, only refusing to send the server
  /// something that cannot be one.
  static final RegExp _uuidShape = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool _looksLikeUuid(String value) => _uuidShape.hasMatch(value);

  /// Returns the full cached [UserProfile] for [uid], or null if unknown.
  UserProfile? userById(String? uid) {
    if (uid == null || uid.trim().isEmpty) return null;
    return userCache[uid.trim()];
  }

  /// Registered staff with the given dynamic [role], sourced from cache.
  List<UserProfile> usersByRole(String role) =>
      userCache.values
          .where((u) => u.role.toLowerCase() == role.toLowerCase())
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  /// Whether a previous "no such profile" answer still stands for [uid].
  ///
  /// With the feed live it stands indefinitely, because the feed is what
  /// would take it back. With the feed down it stands only briefly: a
  /// clinician registered while the link is out would otherwise show as a
  /// raw id until someone restarted the app.
  bool _shouldSkipLookup(String uid) {
    final missedAt = _unknownUserIds[uid];
    if (missedAt == null) return false;
    if (_feedHealthy) return true;
    return DateTime.now().difference(missedAt) < _unknownRetryInterval;
  }

  /// Looks up one id the cache has never seen.
  ///
  /// This replaced a refresh of the whole profiles table. That refresh was
  /// guarded against running twice at once, but not against running again on
  /// the next rebuild, so an id it could never resolve re-read every profile
  /// in the hospital for as long as the screen stayed open.
  Future<void> _resolveUserOnMiss(String uid) async {
    if (_shouldSkipLookup(uid)) return;
    if (!_pendingUserLookups.add(uid)) return;
    try {
      final profile = await _authRepo.getUserById(uid);
      if (profile != null) {
        userCache[uid] = profile;
        _unknownUserIds.remove(uid);
      } else {
        _unknownUserIds[uid] = DateTime.now();
      }
    } catch (_) {
      // Deliberately not recorded as unknown: a request that failed says
      // nothing about whether the profile exists, so a later rebuild is
      // allowed to try again.
    } finally {
      _pendingUserLookups.remove(uid);
    }
  }

  @override
  void onClose() {
    _feedRetryTimer?.cancel();
    _staleRefreshTimer?.cancel();
    _usersSubscription?.cancel();
    super.onClose();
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

    AppToast.show(title: title, message: message, type: resolvedType);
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
      _applyTextScale(profile.textScale);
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
      _textScale?.reset();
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

  AppTextScaleController? get _textScale =>
      Get.isRegistered<AppTextScaleController>() ? Get.find<AppTextScaleController>() : null;

  void _applyTextScale(double value) => _textScale?.apply(value);

  /// Saves the signed-in user's text size and applies it at once. Applied
  /// first, so the screen answers the choice even if the save fails; the
  /// next sign-in then reads whatever was last saved.
  Future<void> updateTextScalePreference(double scale) async {
    final current = user.value;
    if (current == null) return;
    final value = AppTextScale.normalize(scale);
    _applyTextScale(value);
    try {
      await Supabase.instance.client
          .from('profiles')
          .update({'text_scale': value})
          .eq('id', current.uid);
      final updated = current.copyWith(textScale: value);
      user.value = updated;
      userCache[updated.uid] = updated;
    } catch (e) {
      _showSnackbar(
        'Error',
        'Failed to save text size: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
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

/// Who asked for [order], by name.
///
/// An order read back from the database knows its orderer only by id
/// (`requested_by_id`), and the model keeps that id as `requestedBy` too, so
/// printing `requestedBy` as it stands shows a uuid. This looks the id up
/// instead, and never answers with the id itself.
String orderRequesterName(ClinicalAction order) {
  if (!Get.isRegistered<AuthController>()) {
    return order.requestedBy == order.requestedById ? 'Clinician' : order.requestedBy;
  }
  return Get.find<AuthController>().getUserName(
    order.requestedById ?? order.requestedBy,
    fallback: 'Clinician',
  );
}
