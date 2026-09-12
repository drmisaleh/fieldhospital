import 'dart:async';
import 'package:get/get.dart';
import '../models/app_permissions.dart';
import '../models/audit_event.dart';
import '../models/master_data_audit_event.dart';
import '../models/role_definition.dart';
import '../models/user_profile.dart';

abstract class AuthService {
  Stream<UserProfile?> get onAuthStateChanged;
  UserProfile? get currentUser;
  Future<UserProfile> login(String email, String password);
  Future<UserProfile> register(
    String email,
    String password,
    String name,
    String role,
  );
  Future<UserProfile> updateProfile({String? name, String? photoUrl});
  Future<List<UserProfile>> getAllUsers();
  Future<UserProfile> createUser(UserProfile user, String password);
  Future<UserProfile> updateUser(UserProfile user);
  Future<void> toggleUserActiveStatus(String uid, bool isActive);
  Future<void> deleteUser(String uid);
  Future<void> logout();

  /// Administrative audit trail. RLS returns nothing without view_audit_logs,
  /// so an unauthorized caller sees an empty list rather than an error.
  Future<List<AuditEvent>> getAuditEvents({
    String? entityType,
    String? entityId,
    int limit = 200,
  });

  // Dynamic Role Management
  Future<List<RoleDefinition>> getRoles();
  Future<RoleDefinition> createRole(RoleDefinition role);
  Future<RoleDefinition> updateRole(RoleDefinition role);
  Future<void> deleteRole(String roleId);
}

class MockAuthService implements AuthService {
  final _currentUser = Rxn<UserProfile>();
  final _authController = StreamController<UserProfile?>.broadcast();

  /// Offline stand-in for `public.roles`, which is the real permission matrix.
  ///
  /// This list is NOT authoritative and does not mirror the deployed one: the
  /// database also defines `anesthetist` (which owns `edit_anesthesia_record`)
  /// and `pharmacist`. Change grants in a migration against `public.roles`
  /// first, and treat anything inferred from this list about who may do what
  /// as a guess.
  static final List<RoleDefinition> mockRoles = [
    RoleDefinition(
      id: AppRoles.admin,
      name: 'Administrator',
      description: 'Full system access and user/role administration',
      isSystem: true,
      permissions: AppPermissions.all.map((p) => p.code).toList(),
    ),
    const RoleDefinition(
      id: 'doctor',
      name: 'Medical Doctor',
      description: 'Clinical evaluation, diagnosis, prescribing, and ordering',
      isSystem: true,
      permissions: [
        AppPermissions.createEncounter,
        AppPermissions.editEncounter,
        AppPermissions.closeEncounter,
        AppPermissions.triagePatient,
        AppPermissions.recordVitals,
        AppPermissions.recordAnthropometrics,
        AppPermissions.recordFluids,
        AppPermissions.addDiagnosis,
        AppPermissions.createClinicalPlan,
        AppPermissions.enterProgressNote,
        AppPermissions.prescribeMedication,
        AppPermissions.modifyMedicationOrder,
        AppPermissions.administerMedication,
        AppPermissions.accessErPortal,
        AppPermissions.accessOpdPortal,
        AppPermissions.accessInpatientPortal,
        AppPermissions.accessOtPortal,
        AppPermissions.scheduleSurgery,
        AppPermissions.editSurgicalChecklist,
        AppPermissions.editOperativeNote,
        AppPermissions.managePacu,
      ],
    ),
    const RoleDefinition(
      id: 'surgeon',
      name: 'Surgeon',
      description: 'Surgical procedures, operative notes, and OT management',
      isSystem: false,
      permissions: [
        AppPermissions.createEncounter,
        AppPermissions.editEncounter,
        AppPermissions.closeEncounter,
        AppPermissions.addDiagnosis,
        AppPermissions.createClinicalPlan,
        AppPermissions.enterProgressNote,
        AppPermissions.prescribeMedication,
        AppPermissions.modifyMedicationOrder,
        AppPermissions.accessOtPortal,
        AppPermissions.accessInpatientPortal,
        AppPermissions.scheduleSurgery,
        AppPermissions.editSurgicalChecklist,
        AppPermissions.editOperativeNote,
        AppPermissions.managePacu,
      ],
    ),
    const RoleDefinition(
      id: 'anesthetist',
      name: 'Anesthesiologist / Anesthetist',
      description: 'Pre-op assessment, intra-op anesthesia monitoring, and PACU care',
      isSystem: false,
      permissions: [
        AppPermissions.createEncounter,
        AppPermissions.editEncounter,
        AppPermissions.recordVitals,
        AppPermissions.recordFluids,
        AppPermissions.enterProgressNote,
        AppPermissions.prescribeMedication,
        AppPermissions.administerMedication,
        AppPermissions.accessOtPortal,
        AppPermissions.editSurgicalChecklist,
        AppPermissions.editAnesthesiaRecord,
        AppPermissions.managePacu,
      ],
    ),
    const RoleDefinition(
      id: 'nurse',
      name: 'Clinical Nurse',
      description: 'Vitals, bedside interventions, MAR medication administration, and intake',
      isSystem: true,
      permissions: [
        AppPermissions.createEncounter,
        AppPermissions.editEncounter,
        AppPermissions.triagePatient,
        AppPermissions.recordVitals,
        AppPermissions.recordAnthropometrics,
        AppPermissions.recordFluids,
        AppPermissions.nursingCarePlans,
        AppPermissions.enterProgressNote,
        AppPermissions.administerMedication,
        AppPermissions.accessErPortal,
        AppPermissions.accessOpdPortal,
        AppPermissions.accessInpatientPortal,
        AppPermissions.managePacu,
        AppPermissions.accessOtPortal,
        AppPermissions.editSurgicalChecklist,
        AppPermissions.editPerioperativeNursing,
      ],
    ),
    const RoleDefinition(
      id: 'pharmacist',
      name: 'Pharmacist',
      description: 'Medication dispensing, pharmacy inventory, and verification',
      isSystem: false,
      permissions: [
        AppPermissions.dispenseMedication,
        AppPermissions.administerMedication,
        AppPermissions.accessInpatientPortal,
        AppPermissions.accessPharmacyPortal,
        AppPermissions.verifyMedicationOrder,
        AppPermissions.manageStock,
      ],
    ),
    const RoleDefinition(
      id: 'labTech',
      name: 'Laboratory Technician',
      description: 'Lab queue, specimen management, and test results entry',
      isSystem: true,
      permissions: [
        AppPermissions.accessLabPortal,
        AppPermissions.enterLabResults,
      ],
    ),
    const RoleDefinition(
      id: 'xrayTech',
      name: 'Radiology Technician',
      description: 'Radiology queue and imaging completion',
      isSystem: true,
      permissions: [
        AppPermissions.accessRadiologyPortal,
        AppPermissions.uploadImaging,
      ],
    ),
  ];

  // Prepopulated staff roles for testing
  static final List<UserProfile> mockStaff = [
    UserProfile(
      uid: 'admin1',
      name: 'Dr. Sarah Carter (Admin)',
      email: 'admin@icrc-hospital.org',
      role: AppRoles.admin,
      roleDisplayName: 'Administrator',
      isActive: true,
    ),
    UserProfile(
      uid: 'doctor1',
      name: 'Dr. James Smith',
      email: 'doctor@icrc-hospital.org',
      role: 'doctor',
      roleDisplayName: 'Medical Doctor',
      isActive: true,
    ),
    UserProfile(
      uid: 'doctor2',
      name: 'Dr. Emily Watson',
      email: 'surgeon@icrc-hospital.org',
      role: 'surgeon',
      roleDisplayName: 'Surgeon',
      isActive: true,
    ),
    UserProfile(
      uid: 'nurse1',
      name: 'Nurse Clara Barton',
      email: 'nurse@icrc-hospital.org',
      role: 'nurse',
      roleDisplayName: 'Clinical Nurse',
      isActive: true,
    ),
    UserProfile(
      uid: 'tech1',
      name: 'Alex Rivera (X-Ray)',
      email: 'xray@icrc-hospital.org',
      role: 'xrayTech',
      roleDisplayName: 'Radiology Technician',
      isActive: true,
    ),
    UserProfile(
      uid: 'tech2',
      name: 'Dana Vance (Lab)',
      email: 'lab@icrc-hospital.org',
      role: 'labTech',
      roleDisplayName: 'Laboratory Technician',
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
    await Future.delayed(const Duration(milliseconds: 600));

    final found = mockStaff.firstWhere(
      (u) => u.email.toLowerCase() == email.toLowerCase().trim(),
      orElse: () => throw Exception(
        'User not found. Use a valid email (admin@icrc-hospital.org, doctor@icrc-hospital.org, etc.)',
      ),
    );

    if (!found.isActive) {
      throw Exception(
        'This account has been disabled. Contact a system administrator.',
      );
    }

    _currentUser.value = found;
    _authController.add(found);
    return found;
  }

  @override
  Future<UserProfile> register(
    String email,
    String password,
    String name,
    String role,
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

  /// Synthetic trail so the admin screen is usable without a backend.
  static final List<AuditEvent> mockAuditEvents = [
    AuditEvent(
      id: 'ae1',
      entityType: 'profiles',
      entityId: 'tech2',
      eventId: 'audit_1',
      occurredAt: DateTime.now().subtract(const Duration(hours: 3)),
      userId: 'admin1',
      userName: 'Dr. Sarah Carter (Admin)',
      action: 'archive',
      reason: 'Staff account disabled',
      changes: {
        'status': {'from': 'Active', 'to': 'Disabled'},
      },
    ),
    AuditEvent(
      id: 'ae2',
      entityType: 'profiles',
      entityId: 'nurse1',
      eventId: 'audit_2',
      occurredAt: DateTime.now().subtract(const Duration(days: 1)),
      userId: 'admin1',
      userName: 'Dr. Sarah Carter (Admin)',
      action: 'update',
      reason: 'Role corrected after handover',
      changes: {
        'role': {'from': 'Clinical Nurse', 'to': 'Medical Doctor'},
      },
    ),
    AuditEvent(
      id: 'ae3',
      entityType: 'wards',
      entityId: 'ward-a',
      eventId: 'audit_3',
      occurredAt: DateTime.now().subtract(const Duration(days: 2)),
      userId: 'admin1',
      userName: 'Dr. Sarah Carter (Admin)',
      action: 'create',
      reason: 'Ward created',
    ),
  ];

  @override
  Future<List<AuditEvent>> getAuditEvents({
    String? entityType,
    String? entityId,
    int limit = 200,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));
    return mockAuditEvents
        .where((e) =>
            (entityType == null || e.entityType == entityType) &&
            (entityId == null || e.entityId == entityId))
        .take(limit)
        .toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
  }

  @override
  Future<List<RoleDefinition>> getRoles() async {
    await Future.delayed(const Duration(milliseconds: 150));
    return List<RoleDefinition>.from(mockRoles);
  }

  @override
  Future<RoleDefinition> createRole(RoleDefinition role) async {
    await Future.delayed(const Duration(milliseconds: 200));
    mockRoles.add(role);
    return role;
  }

  @override
  Future<RoleDefinition> updateRole(RoleDefinition role) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = mockRoles.indexWhere((r) => r.id == role.id);
    if (idx != -1) {
      mockRoles[idx] = role;
    } else {
      mockRoles.add(role);
    }
    return role;
  }

  @override
  Future<void> deleteRole(String roleId) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final target = mockRoles.firstWhereOrNull((r) => r.id == roleId);
    if (target?.isSystem == true) {
      throw Exception('System roles cannot be deleted');
    }
    mockRoles.removeWhere((r) => r.id == roleId);
  }

  void switchRole(String roleId) {
    final staffWithRole = mockStaff.firstWhere(
      (element) => element.role == roleId,
      orElse: () => mockStaff.first,
    );
    _currentUser.value = staffWithRole;
    _authController.add(staffWithRole);
  }
}
