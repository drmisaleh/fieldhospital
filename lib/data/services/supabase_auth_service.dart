import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/audit_event.dart';
import '../models/role_definition.dart';
import '../models/staff_credentials.dart';
import '../models/user_profile.dart';
import 'auth_service.dart';

/// Supabase Auth implementation of [AuthService].
class SupabaseAuthService implements AuthService {
  SupabaseClient get _db => Supabase.instance.client;

  final _currentUser = Rxn<UserProfile>();
  StreamSubscription<AuthState>? _authSub;

  SupabaseAuthService() {
    _authSub = _db.auth.onAuthStateChange.listen((state) async {
      final user = state.session?.user;
      if (user == null) {
        _currentUser.value = null;
        return;
      }
      try {
        final profile = await _loadOrCreateFallbackProfile(user);
        if (!profile.isActive) {
          // Deactivated while signed in: the access token stays cryptographically
          // valid until it expires, so end the session here rather than leaving
          // the shell up with every query denied by RLS.
          await _db.auth.signOut();
          _currentUser.value = null;
          return;
        }
        _currentUser.value = profile;
      } catch (e) {
        debugPrint('Error loading user profile: $e');
        _currentUser.value = _fallbackProfile(user);
      }
    });
  }

  static Map<String, dynamic> _rowToProfileMap(Map<String, dynamic> row) {
    return {
      'uid': row['id'],
      'name': row['name'],
      'email': row['email'],
      'role': row['role'],
      'themeMode': row['theme_mode'],
      'photoUrl': row['photo_url'],
      'isActive': row['is_active'],
      'createdAt': row['created_at'],
      'history': row['history'],
      'assignedWardIds': (row['assigned_ward_ids'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const <String>[],
    };
  }

  static UserProfile _fallbackProfile(User user) {
    return UserProfile(
      uid: user.id,
      name: (user.userMetadata?['name'] as String?) ?? 'Medical Staff',
      email: user.email ?? '',
      role: 'nurse',
    );
  }

  Future<UserProfile> _loadOrCreateFallbackProfile(User user) async {
    final row = await _db.from('profiles').select().eq('id', user.id).maybeSingle();
    if (row != null) {
      return UserProfile.fromMap(_rowToProfileMap(row));
    }
    final fallback = _fallbackProfile(user);
    await _db.from('profiles').upsert({
      'id': fallback.uid,
      'name': fallback.name,
      'email': fallback.email,
      'role': fallback.role,
      'is_active': true,
      'history': [],
    });
    return fallback;
  }

  @override
  Stream<UserProfile?> get onAuthStateChanged => _currentUser.stream;

  @override
  UserProfile? get currentUser => _currentUser.value;

  @override
  Future<UserProfile> login(String email, String password) async {
    final response = await _db.auth.signInWithPassword(email: email, password: password);
    final user = response.user;
    if (user == null) {
      throw Exception('Authentication failed: User account not found.');
    }
    final profile = await _loadOrCreateFallbackProfile(user);
    if (!profile.isActive) {
      // Belt and braces: the ban should already have blocked sign-in, but an
      // account disabled before this function was deployed would not be banned.
      await _db.auth.signOut();
      _currentUser.value = null;
      throw Exception(
        'This account has been disabled. Contact a system administrator.',
      );
    }
    _currentUser.value = profile;
    return profile;
  }

  @override
  Future<UserProfile> register(
    String email,
    String password,
    String name,
    String role,
  ) async {
    final response = await _db.auth.signUp(
      email: email,
      password: password,
      data: {'name': name},
    );
    final user = response.user;
    if (user == null) {
      throw Exception('Registration failed: User account not created.');
    }

    final profile = UserProfile(uid: user.id, name: name, email: email, role: role);
    await _db.from('profiles').insert({
      'id': profile.uid,
      'name': profile.name,
      'email': profile.email,
      'role': profile.role,
      'is_active': true,
      'history': [],
    });
    _currentUser.value = profile;
    return profile;
  }

  @override
  Future<UserProfile> updateProfile({String? name, String? photoUrl}) async {
    final current = _currentUser.value;
    if (current == null) {
      throw Exception('No active user logged in');
    }
    final updated = current.copyWith(
      name: (name != null && name.isNotEmpty) ? name : current.name,
      photoUrl: photoUrl ?? current.photoUrl,
    );
    await _db.from('profiles').update({
      'name': updated.name,
      'photo_url': updated.photoUrl,
    }).eq('id', current.uid);
    _currentUser.value = updated;
    return updated;
  }

  @override
  Future<List<UserProfile>> getAllUsers() async {
    final rows = await _db.from('profiles').select();
    return rows.map((row) => UserProfile.fromMap(_rowToProfileMap(row))).toList();
  }

  @override
  Stream<List<UserProfile>> watchAllUsers() => _db
      .from('profiles')
      .stream(primaryKey: ['id'])
      .map((rows) =>
          rows.map((row) => UserProfile.fromMap(_rowToProfileMap(row))).toList());

  @override
  Future<UserProfile?> getUserById(String uid) async {
    final row = await _db.from('profiles').select().eq('id', uid).maybeSingle();
    if (row == null) return null;
    return UserProfile.fromMap(_rowToProfileMap(row));
  }

  @override
  Future<UserProfile> createUser(UserProfile user, String password) async {
    try {
      final response = await _db.functions.invoke('create-user-account', body: {
        'email': user.email,
        'password': password,
        'name': user.name,
        'role': user.role,
        'isActive': user.isActive,
      });
      final data = response.data as Map<String, dynamic>;
      if (data['success'] == true && data['user'] != null) {
        return UserProfile.fromMap(Map<String, dynamic>.from(data['user'] as Map));
      }
      throw Exception('create-user-account did not report success: $data');
    } on FunctionException catch (e) {
      String? message;
      final details = e.details;
      if (details is Map) {
        final error = details['error'];
        if (error is Map && error['message'] is String) {
          message = error['message'] as String;
        }
      }
      throw Exception(message ?? 'Failed to create user account (status ${e.status})');
    }
  }

  @override
  Future<UserProfile> updateUser(UserProfile user) async {
    await _db.from('profiles').upsert({
      'id': user.uid,
      'name': user.name,
      'email': user.email,
      'role': user.role,
      'theme_mode': user.themeMode,
      'photo_url': user.photoUrl,
      'is_active': user.isActive,
      'history': user.history.map((e) => e.toMap()).toList(),
      'assigned_ward_ids': user.assignedWardIds,
    });
    // The admin screen disables accounts through here (toggleUserStatus builds
    // the audit entry and calls updateUser), so the ban state has to be synced
    // on this path too. Idempotent: re-asserting the current state is a no-op.
    await _setAccountActive(user.uid, user.isActive);
    if (_currentUser.value?.uid == user.uid) {
      _currentUser.value = user;
    }
    return user;
  }


  /// Writes [isActive] and, when deactivating, revokes the account's auth
  /// sessions.
  ///
  /// This has to go through an edge function: revoking a session needs the auth
  /// admin API, which needs the service_role key, which must never reach the
  /// client. Writing `is_active` straight from here would leave the account
  /// locked out of data by RLS but still holding a live session.
  Future<void> _setAccountActive(String uid, bool isActive) async {
    try {
      final response = await _db.functions.invoke('set-user-active', body: {
        'userId': uid,
        'isActive': isActive,
      });
      final data = response.data;
      if (data is Map && data['success'] == true) return;
      throw Exception('set-user-active did not report success: $data');
    } on FunctionException catch (e) {
      String? message;
      final details = e.details;
      if (details is Map) {
        final error = details['error'];
        if (error is Map && error['message'] is String) {
          message = error['message'] as String;
        }
      }
      throw Exception(
        message ?? 'Failed to update account status (status ${e.status})',
      );
    }
  }

  @override
  Future<void> toggleUserActiveStatus(String uid, bool isActive) async {
    await _setAccountActive(uid, isActive);
    if (_currentUser.value?.uid == uid) {
      _currentUser.value = _currentUser.value!.copyWith(isActive: isActive);
    }
  }

  @override
  Future<void> deleteUser(String uid) async {
    await _db.from('profiles').delete().eq('id', uid);
  }

  @override
  Future<void> logout() async {
    await _db.auth.signOut();
    _currentUser.value = null;
  }

  @override
  Future<List<AuditEvent>> getAuditEvents({
    String? entityType,
    String? entityId,
    int limit = 200,
  }) async {
    var query = _db.from('audit_events').select();
    if (entityType != null) query = query.eq('entity_type', entityType);
    if (entityId != null) query = query.eq('entity_id', entityId);
    final rows = await query.order('occurred_at', ascending: false).limit(limit);
    return (rows as List)
        .map((r) => AuditEvent.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  // --- Dynamic Role Management ---

  /// Fails closed on purpose.
  ///
  /// This previously fell back to [MockAuthService.mockRoles] on any error, so
  /// a network blip or an RLS denial silently authorized the session against a
  /// hardcoded matrix that does not match the deployed one — and roles absent
  /// from the mock (pharmacist, anesthetist, anything custom) collapsed to zero
  /// permissions with nothing shown to the user. Authorization data is not
  /// something to guess at: surface the failure and let the caller decide.
  @override
  Future<List<RoleDefinition>> getRoles() async {
    final rows = await _db.from('roles').select().order('name');
    return (rows as List)
        .map((r) => RoleDefinition.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  @override
  Future<RoleDefinition> createRole(RoleDefinition role) async {
    final row = await _db.from('roles').insert(role.toMap()).select().single();
    return RoleDefinition.fromMap(row);
  }

  @override
  Future<RoleDefinition> updateRole(RoleDefinition role) async {
    final row = await _db
        .from('roles')
        .update({
          'name': role.name,
          'description': role.description,
          'permissions': role.permissions,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', role.id)
        .select()
        .single();
    return RoleDefinition.fromMap(row);
  }

  @override
  Future<void> deleteRole(String roleId) async {
    await _db.from('roles').delete().eq('id', roleId);
  }

  // --- Shared-device badge sign-in (docs/shared-device-auth-design.md) ---

  @override
  String? get currentAccessToken => _db.auth.currentSession?.accessToken;

  /// Swaps the session in place. Deliberately not signOut() + sign-in:
  /// signOut is what tears down realtime channels and sends the router to
  /// /login. setSession fires `signedIn`, on which the Supabase client calls
  /// realtime.setAuth() with the new token, so every open patient stream keeps
  /// running and is simply re-authorised as the new person.
  @override
  Future<UserProfile> adoptSession(BadgeSession session) async {
    final response = await _db.auth.setSession(
      session.refreshToken,
      accessToken: session.accessToken,
    );
    final user = response.user ?? response.session?.user;
    if (user == null) {
      throw Exception('Badge sign-in did not produce a session.');
    }
    if (user.id != session.userId) {
      throw Exception('Badge sign-in returned a different account.');
    }
    final profile = await _loadOrCreateFallbackProfile(user);
    if (!profile.isActive) {
      await _db.auth.signOut();
      _currentUser.value = null;
      throw Exception(
        'This account has been disabled. Contact a system administrator.',
      );
    }
    _currentUser.value = profile;
    return profile;
  }

  Future<dynamic> _credentialRpc(String fn, [Map<String, dynamic>? params]) async {
    try {
      return await _db.rpc(fn, params: params);
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  @override
  Future<StaffCredentialStatus> getMyCredentialStatus() async {
    final result = await _credentialRpc('my_credential_status');
    return StaffCredentialStatus.fromMap(
      result is Map ? Map<String, dynamic>.from(result) : null,
    );
  }

  @override
  Future<void> setMyPin({String? currentPin, required String newPin}) async {
    await _credentialRpc('set_my_pin', {
      'p_current_pin': currentPin,
      'p_new_pin': newPin,
    });
  }

  @override
  Future<List<StaffCredentialSummary>> getStaffCredentialOverview() async {
    final result = await _credentialRpc('staff_credential_overview');
    return (result as List? ?? const [])
        .map((r) => StaffCredentialSummary.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  @override
  Future<IssuedBadge> issueBadge(String userId, {String? label}) async {
    final result = await _credentialRpc('issue_badge', {
      'p_user_id': userId,
      'p_label': label,
    });
    return IssuedBadge.fromMap(Map<String, dynamic>.from(result as Map));
  }

  @override
  Future<void> revokeBadge(String badgeId, String reason) async {
    await _credentialRpc('revoke_badge', {
      'p_badge_id': badgeId,
      'p_reason': reason,
    });
  }

  @override
  Future<String> resetStaffPin(String userId) async {
    final result = await _credentialRpc('admin_reset_pin', {'p_user_id': userId});
    return result as String;
  }

  @override
  Future<void> unlockStaffPin(String userId) async {
    await _credentialRpc('unlock_staff_pin', {'p_user_id': userId});
  }

  void dispose() {
    _authSub?.cancel();
  }
}
