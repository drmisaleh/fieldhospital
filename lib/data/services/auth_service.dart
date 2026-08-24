import 'dart:async';
import 'package:get/get.dart';
import '../models/master_data_audit_event.dart';
import '../models/user_profile.dart';

abstract class AuthService {
  Stream<UserProfile?> get onAuthStateChanged;
  UserProfile? get currentUser;
  Future<UserProfile> login(String email, String password);
  Future<UserProfile> register(
    String email,
    String password,
    String name,
    UserRole role,
  );
  Future<UserProfile> updateProfile({String? name, String? photoUrl});
  Future<List<UserProfile>> getAllUsers();
  Future<UserProfile> createUser(UserProfile user, String password);
  Future<UserProfile> updateUser(UserProfile user);
  Future<void> toggleUserActiveStatus(String uid, bool isActive);
  Future<void> deleteUser(String uid);
  Future<void> logout();
}

class MockAuthService implements AuthService {
  final _currentUser = Rxn<UserProfile>();
  final _authController = StreamController<UserProfile?>.broadcast();

  // Prepopulated staff roles for testing
  static final List<UserProfile> mockStaff = [
    UserProfile(
      uid: 'admin1',
      name: 'Dr. Sarah Carter (Admin)',
      email: 'admin@icrc-hospital.org',
      role: UserRole.admin,
      isActive: true,
    ),
    UserProfile(
      uid: 'doctor1',
      name: 'Dr. James Smith',
      email: 'doctor@icrc-hospital.org',
      role: UserRole.doctor,
      isActive: true,
    ),
    UserProfile(
      uid: 'doctor2',
      name: 'Dr. Emily Watson',
      email: 'surgeon@icrc-hospital.org',
      role: UserRole.doctor,
      isActive: true,
    ),
    UserProfile(
      uid: 'nurse1',
      name: 'Nurse Clara Barton',
      email: 'nurse@icrc-hospital.org',
      role: UserRole.nurse,
      isActive: true,
    ),
    UserProfile(
      uid: 'tech1',
      name: 'Alex Rivera (X-Ray)',
      email: 'xray@icrc-hospital.org',
      role: UserRole.xrayTech,
      isActive: true,
    ),
    UserProfile(
      uid: 'tech2',
      name: 'Dana Vance (Lab)',
      email: 'lab@icrc-hospital.org',
      role: UserRole.labTech,
      isActive: false,
    ),
  ];

  MockAuthService() {
    // Default logged in user is Admin to allow user management
    _currentUser.value = mockStaff[0];
    _authController.add(_currentUser.value);
  }

  @override
  Stream<UserProfile?> get onAuthStateChanged => _authController.stream;

  @override
  UserProfile? get currentUser => _currentUser.value;

  @override
  Future<UserProfile> login(String email, String password) async {
    await Future.delayed(const Duration(milliseconds: 600)); // Simulate delay

    final found = mockStaff.firstWhere(
      (u) => u.email.toLowerCase() == email.toLowerCase().trim(),
      orElse: () => throw Exception(
        'User not found. Use a valid mock email (doctor@icrc-hospital.org, nurse@icrc-hospital.org, etc.)',
      ),
    );

    _currentUser.value = found;
    _authController.add(found);
    return found;
  }

  @override
  Future<UserProfile> register(
    String email,
    String password,
    String name,
    UserRole role,
  ) async {
    await Future.delayed(const Duration(milliseconds: 800));

    final newUser = UserProfile(
      uid: 'user_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      email: email,
      role: role,
      isActive: true,
      createdAt: DateTime.now(),
    );

    mockStaff.add(newUser);
    _currentUser.value = newUser;
    _authController.add(newUser);
    return newUser;
  }

  @override
  Future<UserProfile> updateProfile({String? name, String? photoUrl}) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final current = _currentUser.value;
    if (current != null) {
      final updated = current.copyWith(
        name: (name != null && name.isNotEmpty) ? name : current.name,
        photoUrl: photoUrl ?? current.photoUrl,
      );
      _currentUser.value = updated;
      _authController.add(updated);

      // Update in mockStaff array too
      final idx = mockStaff.indexWhere((u) => u.uid == updated.uid);
      if (idx != -1) {
        mockStaff[idx] = updated;
      }
      return updated;
    }
    throw Exception('No active user logged in');
  }

  @override
  Future<List<UserProfile>> getAllUsers() async {
    await Future.delayed(const Duration(milliseconds: 200));
    return List<UserProfile>.from(mockStaff);
  }

  @override
  Future<UserProfile> createUser(UserProfile user, String password) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final uid = 'user_${DateTime.now().millisecondsSinceEpoch}';
    final newUser = user.copyWith(
      uid: uid,
      createdAt: DateTime.now(),
      history: user.history.isNotEmpty
          ? user.history
          : [
              MasterDataAuditEvent(
                eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
                timestamp: DateTime.now(),
                userId: _currentUser.value?.uid ?? 'system',
                userName: _currentUser.value?.name ?? 'System Admin',
                action: 'create',
                reason: 'Staff user created',
              ),
            ],
    );
    mockStaff.add(newUser);
    return newUser;
  }

  @override
  Future<UserProfile> updateUser(UserProfile user) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = mockStaff.indexWhere((u) => u.uid == user.uid);
    if (idx != -1) {
      mockStaff[idx] = user;
    } else {
      mockStaff.add(user);
    }
    if (_currentUser.value?.uid == user.uid) {
      _currentUser.value = user;
      _authController.add(user);
    }
    return user;
  }

  @override
  Future<void> toggleUserActiveStatus(String uid, bool isActive) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = mockStaff.indexWhere((u) => u.uid == uid);
    if (idx != -1) {
      final current = mockStaff[idx];
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: _currentUser.value?.uid ?? 'system',
        userName: _currentUser.value?.name ?? 'System Admin',
        action: isActive ? 'reactivate' : 'archive',
        reason: isActive ? 'Staff account reactivated' : 'Staff account disabled',
      );
      final updated = current.copyWith(
        isActive: isActive,
        history: [...current.history, audit],
      );
      mockStaff[idx] = updated;
      if (_currentUser.value?.uid == uid) {
        _currentUser.value = updated;
        _authController.add(updated);
      }
    }
  }

  @override
  Future<void> deleteUser(String uid) async {
    await Future.delayed(const Duration(milliseconds: 200));
    mockStaff.removeWhere((u) => u.uid == uid);
  }

  @override
  Future<void> logout() async {
    await Future.delayed(const Duration(milliseconds: 300));
    _currentUser.value = null;
    _authController.add(null);
  }

  void switchRole(UserRole role) {
    final staffWithRole = mockStaff.firstWhere(
      (element) => element.role == role,
    );
    _currentUser.value = staffWithRole;
    _authController.add(staffWithRole);
  }
}
