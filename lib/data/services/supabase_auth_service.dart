import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/user_profile.dart';
import 'auth_service.dart';

/// Phase 3: Supabase Auth implementation of [AuthService].
///
/// Operational requirement: the Supabase project's Auth settings must have
/// "Confirm email" disabled (or register() needs to change) — Firebase's
/// createUserWithEmailAndPassword() logs the user in immediately, and
/// every call site of register() assumes that. Supabase's signUp() only
/// returns an active session immediately when email confirmation is off;
/// otherwise .session is null until the user clicks a confirmation link,
/// which nothing in this codebase's UI currently handles.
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
        _currentUser.value = await _loadOrCreateFallbackProfile(user);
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
    };
  }

  static UserProfile _fallbackProfile(User user) {
    return UserProfile(
      uid: user.id,
      name: (user.userMetadata?['name'] as String?) ?? 'Medical Staff',
      email: user.email ?? '',
      role: UserRole.nurse,
    );
  }

  /// Mirrors FirebaseAuthService's behavior: if a profile row doesn't exist
  /// yet for an authenticated user (e.g. the profiles insert during
  /// register() raced or failed), fall back to a default profile and write
  /// it back with upsert — self-provisioning, which `profiles_insert`'s RLS
  /// policy allows (`auth.uid() = id and role <> 'admin'`).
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
      'role': fallback.role.name,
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
    _currentUser.value = profile;
    return profile;
  }

  @override
  Future<UserProfile> register(
    String email,
    String password,
    String name,
    UserRole role,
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
      'role': profile.role.name,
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

  /// Unlike Firestore (where any authenticated client could always write a
  /// document directly, Cloud Functions or not), creating a real Supabase
  /// Auth user requires the service_role key, which must never ship in the
  /// Flutter app. There is no safe client-side fallback path here — the
  /// Firebase implementation's "fall back to a Firestore-only shadow user
  /// with a fake uid" is not just unavailable but actually impossible now:
  /// profiles.id has a foreign key to auth.users.id, so a fabricated id
  /// would fail the insert outright. If the Edge Function is unreachable or
  /// unauthorized, this throws — callers should treat that as terminal, not
  /// silently degrade.
  @override
  Future<UserProfile> createUser(UserProfile user, String password) async {
    try {
      final response = await _db.functions.invoke('create-user-account', body: {
        'email': user.email,
        'password': password,
        'name': user.name,
        'role': user.role.name,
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
      'role': user.role.name,
      'theme_mode': user.themeMode,
      'photo_url': user.photoUrl,
      'is_active': user.isActive,
      'history': user.history.map((e) => e.toMap()).toList(),
    });
    if (_currentUser.value?.uid == user.uid) {
      _currentUser.value = user;
    }
    return user;
  }

  @override
  Future<void> toggleUserActiveStatus(String uid, bool isActive) async {
    await _db.from('profiles').update({'is_active': isActive}).eq('id', uid);
    if (_currentUser.value?.uid == uid) {
      _currentUser.value = _currentUser.value!.copyWith(isActive: isActive);
    }
  }

  /// Matches FirebaseAuthService exactly: deletes only the profile row, not
  /// the underlying auth account (Firestore's deleteUser() only ever
  /// deleted the Firestore `users` doc, never called Firebase Admin to
  /// remove the actual Auth user — same limitation, faithfully preserved
  /// rather than silently "fixed" into different behavior).
  @override
  Future<void> deleteUser(String uid) async {
    await _db.from('profiles').delete().eq('id', uid);
  }

  @override
  Future<void> logout() async {
    await _db.auth.signOut();
    _currentUser.value = null;
  }

  void dispose() {
    _authSub?.cancel();
  }
}
