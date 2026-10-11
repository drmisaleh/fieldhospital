import 'dart:async';
import 'dart:math';
import 'package:get/get.dart';
import '../models/app_permissions.dart';
import '../models/audit_event.dart';
import '../models/master_data_audit_event.dart';
import '../models/role_definition.dart';
import '../models/staff_credentials.dart';
import '../models/user_profile.dart';

abstract class AuthService {
  Stream<UserProfile?> get onAuthStateChanged;
  UserProfile? get currentUser;
  Future<UserProfile> login(String email, String password);
  Future<UserProfile> updateProfile({String? name, String? photoUrl});
  Future<List<UserProfile>> getAllUsers();

  /// Every profile, re-emitted whenever any of them changes.
  ///
  /// The staff list is small and read constantly - every note, order and
  /// result on a chart is stamped with who did it - so it is held in memory
  /// and kept current from here, rather than fetched per lookup.
  Stream<List<UserProfile>> watchAllUsers();

  /// One profile by id, or null if there is no such row.
  ///
  /// For the rare id the cache has never seen. Null is an answer, not a
  /// failure: an author can refer to a name written where an id belongs, or
  /// to a record carried in from elsewhere. Staff are deactivated rather
  /// than deleted, so null does not mean someone was removed.
  Future<UserProfile?> getUserById(String uid);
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

  // --- Shared-device badge sign-in (docs/shared-device-auth-design.md) ---

  /// Access token of the current session, handed to badge-auth so it can end
  /// the outgoing person's session on the server. Null when signed out.
  String? get currentAccessToken;

  /// Replaces the current session with [session] **without signing out**, so
  /// every open chart, tab and live stream stays where it is and only the
  /// person they are attributed to changes.
  Future<UserProfile> adoptSession(BadgeSession session);

  /// The signed-in user's own badge and PIN state.
  Future<StaffCredentialStatus> getMyCredentialStatus();

  /// Sets or changes the signed-in user's PIN. [currentPin] is required to
  /// change an existing PIN unless an administrator has issued a temporary one.
  Future<void> setMyPin({String? currentPin, required String newPin});

  /// Badge and PIN state for every staff member. Needs manage_users.
  Future<List<StaffCredentialSummary>> getStaffCredentialOverview();

  /// Issues a badge, revoking the person's current one. The returned secrets
  /// exist only in memory: print them or reissue. Needs manage_users.
  Future<IssuedBadge> issueBadge(String userId, {String? label});

  Future<void> revokeBadge(String badgeId, String reason);

  /// Issues a temporary PIN and returns it once. Needs manage_users.
  Future<String> resetStaffPin(String userId);

  Future<void> unlockStaffPin(String userId);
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
      // Every permission except one. 20260922110000_therapy_roles.sql refuses
      // to apply if the seeded admin ever holds read_mhpss_note, and the
      // policies on mhpss_session_notes use has_permission_strict() precisely
      // so that role admin does not pass. A mock that granted it would let a
      // test watch an administrator read a counselling narrative and call
      // that a pass.
      permissions: AppPermissions.all
          .map((p) => p.code)
          .where((c) => c != AppPermissions.readMhpssNote)
          .toList(),
    ),
    const RoleDefinition(
      id: 'doctor',
      name: 'Medical Doctor',
      description: 'Clinical evaluation, diagnosis, prescribing, and ordering',
      isSystem: true,
      permissions: [
        AppPermissions.performUltrasound,
        AppPermissions.accessPatientDirectory,
        AppPermissions.viewPatientChart,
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
        AppPermissions.recordAllergy,
        AppPermissions.verifyAllergy,
        AppPermissions.prescribeMedication,
        AppPermissions.cosignVerbalOrder,
        AppPermissions.recordConsent,
        AppPermissions.cosignEmergencyConsent,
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
        AppPermissions.collectSpecimen,
      ],
    ),
    const RoleDefinition(
      id: 'surgeon',
      name: 'Surgeon',
      description: 'Surgical procedures, operative notes, and OT management',
      isSystem: false,
      permissions: [
        AppPermissions.performUltrasound,
        AppPermissions.accessPatientDirectory,
        AppPermissions.viewPatientChart,
        AppPermissions.createEncounter,
        AppPermissions.editEncounter,
        AppPermissions.closeEncounter,
        AppPermissions.addDiagnosis,
        AppPermissions.createClinicalPlan,
        AppPermissions.enterProgressNote,
        AppPermissions.recordAllergy,
        AppPermissions.verifyAllergy,
        AppPermissions.prescribeMedication,
        AppPermissions.cosignVerbalOrder,
        AppPermissions.recordConsent,
        AppPermissions.cosignEmergencyConsent,
        AppPermissions.modifyMedicationOrder,
        AppPermissions.accessOtPortal,
        AppPermissions.accessInpatientPortal,
        AppPermissions.scheduleSurgery,
        AppPermissions.editSurgicalChecklist,
        AppPermissions.editOperativeNote,
        AppPermissions.managePacu,
        AppPermissions.collectSpecimen,
      ],
    ),
    const RoleDefinition(
      id: 'anesthetist',
      name: 'Anesthesiologist / Anesthetist',
      description: 'Pre-op assessment, intra-op anesthesia monitoring, and PACU care',
      isSystem: false,
      permissions: [
        AppPermissions.accessPatientDirectory,
        AppPermissions.viewPatientChart,
        AppPermissions.createEncounter,
        AppPermissions.editEncounter,
        AppPermissions.recordVitals,
        AppPermissions.recordFluids,
        AppPermissions.enterProgressNote,
        AppPermissions.recordAllergy,
        AppPermissions.verifyAllergy,
        AppPermissions.prescribeMedication,
        AppPermissions.cosignVerbalOrder,
        AppPermissions.recordConsent,
        AppPermissions.cosignEmergencyConsent,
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
        AppPermissions.accessPatientDirectory,
        AppPermissions.viewPatientChart,
        AppPermissions.createEncounter,
        AppPermissions.editEncounter,
        AppPermissions.triagePatient,
        AppPermissions.recordVitals,
        AppPermissions.recordAnthropometrics,
        AppPermissions.recordFluids,
        AppPermissions.nursingCarePlans,
        AppPermissions.enterVerbalOrder,
        AppPermissions.enterProgressNote,
        AppPermissions.recordAllergy,
        AppPermissions.administerMedication,
        AppPermissions.accessErPortal,
        AppPermissions.accessOpdPortal,
        AppPermissions.accessInpatientPortal,
        AppPermissions.managePacu,
        AppPermissions.accessOtPortal,
        AppPermissions.editSurgicalChecklist,
        AppPermissions.editPerioperativeNursing,
        // Granted with the specimen states (20260917300000): the ward draws
        // and sends, the laboratory receives.
        AppPermissions.collectSpecimen,
      ],
    ),
    const RoleDefinition(
      id: 'pharmacist',
      name: 'Pharmacist',
      description: 'Medication dispensing, pharmacy inventory, and verification',
      isSystem: false,
      permissions: [
        AppPermissions.accessPatientDirectory,
        AppPermissions.viewPatientChart,
        AppPermissions.dispenseMedication,
        AppPermissions.administerMedication,
        AppPermissions.accessInpatientPortal,
        AppPermissions.accessPharmacyPortal,
        AppPermissions.verifyMedicationOrder,
        AppPermissions.recordAllergy,
        AppPermissions.verifyAllergy,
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
        AppPermissions.collectSpecimen,
        AppPermissions.manageLabCatalog,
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
        AppPermissions.manageImagingCatalog,
      ],
    ),
    // Mirrors 20260922110000_therapy_roles.sql. These had been seeded in the
    // database since the therapy referral shipped and were missing here, so
    // every widget test ran as somebody who could not record either
    // discipline -- which passes for a screen that hides its controls, and
    // silently stops testing them.
    const RoleDefinition(
      id: 'physiotherapist',
      name: 'Physiotherapist',
      description:
          'Rehabilitation assessment, treatment sessions and functional goals',
      isSystem: false,
      permissions: [
        AppPermissions.accessPatientDirectory,
        AppPermissions.viewPatientChart,
        AppPermissions.accessPhysioPortal,
        AppPermissions.recordPhysioSession,
        AppPermissions.accessInpatientPortal,
        AppPermissions.accessOpdPortal,
        AppPermissions.enterProgressNote,
        AppPermissions.createEncounter,
        AppPermissions.recordVitals,
      ],
    ),
    const RoleDefinition(
      id: 'mhpssCounsellor',
      name: 'MHPSS Counsellor',
      description:
          'Mental health and psychosocial support: contacts, risk, safety planning',
      isSystem: false,
      permissions: [
        AppPermissions.accessPatientDirectory,
        AppPermissions.viewPatientChart,
        AppPermissions.accessMhpssPortal,
        AppPermissions.recordMhpssSession,
        // The seal. The only role that holds it, here as in the seed.
        AppPermissions.readMhpssNote,
        AppPermissions.accessInpatientPortal,
        AppPermissions.accessOpdPortal,
        AppPermissions.accessErPortal,
        AppPermissions.enterProgressNote,
        AppPermissions.createEncounter,
      ],
    ),
  ];

  // Prepopulated staff roles for testing
  static final List<UserProfile> mockStaff = [
    UserProfile(
      uid: 'admin1',
      name: 'Dr. Sarah Carter (Admin)',
      email: 'admin@fieldhospital.local',
      role: AppRoles.admin,
      roleDisplayName: 'Administrator',
      isActive: true,
    ),
    UserProfile(
      uid: 'doctor1',
      name: 'Dr. James Smith',
      email: 'doctor@fieldhospital.local',
      role: 'doctor',
      roleDisplayName: 'Medical Doctor',
      isActive: true,
    ),
    UserProfile(
      uid: 'doctor2',
      name: 'Dr. Emily Watson',
      email: 'surgeon@fieldhospital.local',
      role: 'surgeon',
      roleDisplayName: 'Surgeon',
      isActive: true,
    ),
    UserProfile(
      uid: 'nurse1',
      name: 'Nurse Clara Barton',
      email: 'nurse@fieldhospital.local',
      role: 'nurse',
      roleDisplayName: 'Clinical Nurse',
      isActive: true,
    ),
    UserProfile(
      uid: 'tech1',
      name: 'Alex Rivera (X-Ray)',
      email: 'xray@fieldhospital.local',
      role: 'xrayTech',
      roleDisplayName: 'Radiology Technician',
      isActive: true,
    ),
    UserProfile(
      uid: 'tech2',
      name: 'Dana Vance (Lab)',
      email: 'lab@fieldhospital.local',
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
        'User not found. Use a valid email (admin@fieldhospital.local, doctor@fieldhospital.local, etc.)',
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
  Stream<List<UserProfile>> watchAllUsers() async* {
    yield List<UserProfile>.from(mockStaff);
    // Then stay open, as the real feed does. A stream that ended here would
    // be indistinguishable from a dropped link, and every screen built on
    // the mock would sit in the resubscribe backoff.
    await Completer<void>().future;
  }

  @override
  Future<UserProfile?> getUserById(String uid) async {
    await Future.delayed(const Duration(milliseconds: 50));
    return mockStaff.firstWhereOrNull((u) => u.uid == uid);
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

  // --- Badge + PIN: offline stand-in for staff_credentials / staff_badges ---

  final Map<String, MockStaffCredential> mockCredentials = {};
  final List<MockStaffBadge> mockBadges = [];
  int _badgeSeq = 0;
  final Random _random = Random();

  /// Matches `c_max_failures` in badge_verify_pin.
  static const int maxPinFailures = 5;

  @override
  String? get currentAccessToken =>
      _currentUser.value == null ? null : 'mock-access-${_currentUser.value!.uid}';

  @override
  Future<UserProfile> adoptSession(BadgeSession session) async {
    final found = mockStaff.firstWhereOrNull((u) => u.uid == session.userId);
    if (found == null) throw Exception('Unknown staff member.');
    if (!found.isActive) {
      throw Exception('This account has been disabled. Contact a system administrator.');
    }
    _currentUser.value = found;
    _authController.add(found);
    return found;
  }

  MockStaffBadge? _activeBadgeFor(String userId) =>
      mockBadges.firstWhereOrNull((b) => b.userId == userId && b.revokedAt == null);

  @override
  Future<StaffCredentialStatus> getMyCredentialStatus() async {
    final me = _currentUser.value;
    if (me == null) throw Exception('Not signed in.');
    final cred = mockCredentials[me.uid];
    final badge = _activeBadgeFor(me.uid);
    return StaffCredentialStatus(
      hasPin: cred != null,
      pinLength: cred?.pin.length,
      mustChangePin: cred?.mustChangePin ?? false,
      lockedUntil: cred != null && cred.isLocked ? cred.lockedUntil : null,
      badgeId: badge?.id,
      badgeNo: badge?.badgeNo,
      badgeIssuedAt: badge?.issuedAt,
    );
  }

  @override
  Future<void> setMyPin({String? currentPin, required String newPin}) async {
    final me = _currentUser.value;
    if (me == null) throw Exception('You must be signed in to set a PIN.');
    final problem = PinPolicy.validate(newPin);
    if (problem != null) throw Exception(problem);
    final existing = mockCredentials[me.uid];
    if (existing != null && !existing.mustChangePin) {
      if (currentPin != existing.pin) throw Exception('Your current PIN is incorrect.');
      if (newPin == existing.pin) {
        throw Exception('The new PIN must differ from the current one.');
      }
    }
    mockCredentials[me.uid] = MockStaffCredential(pin: newPin);
  }

  void _requireManageUsers() {
    final me = _currentUser.value;
    final role = mockRoles.firstWhereOrNull((r) => r.id == me?.role);
    final allowed = me != null &&
        (me.isAdmin || (role?.permissions.contains(AppPermissions.manageUsers) ?? false));
    if (!allowed) {
      throw Exception('You do not have permission to manage staff credentials.');
    }
  }

  @override
  Future<List<StaffCredentialSummary>> getStaffCredentialOverview() async {
    _requireManageUsers();
    return mockStaff.map((u) {
      final c = mockCredentials[u.uid];
      final b = _activeBadgeFor(u.uid);
      return StaffCredentialSummary(
        userId: u.uid,
        hasPin: c != null,
        mustChangePin: c?.mustChangePin ?? false,
        lockedUntil: c != null && c.isLocked ? c.lockedUntil : null,
        failedAttempts: c?.failedAttempts ?? 0,
        lastSuccessAt: c?.lastSuccessAt,
        badgeId: b?.id,
        badgeNo: b?.badgeNo,
        badgeIssuedAt: b?.issuedAt,
      );
    }).toList();
  }

  @override
  Future<IssuedBadge> issueBadge(String userId, {String? label}) async {
    _requireManageUsers();
    final user = mockStaff.firstWhereOrNull((u) => u.uid == userId);
    if (user == null) throw Exception('Staff member not found.');
    if (!user.isActive) throw Exception('Cannot issue a badge to a disabled account.');
    final now = DateTime.now();
    _activeBadgeFor(userId)?.revokedAt = now;
    _badgeSeq++;
    const tokenChars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
    const codeChars = ManualBadgeCredential.alphabet;
    final token = List.generate(
      43,
      (_) => tokenChars[_random.nextInt(tokenChars.length)],
    ).join();
    final code = List.generate(
      ManualBadgeCredential.codeLength,
      (_) => codeChars[_random.nextInt(codeChars.length)],
    ).join();
    final badge = MockStaffBadge(
      id: 'badge_$_badgeSeq',
      userId: userId,
      badgeNo: 'B-${_badgeSeq.toString().padLeft(4, '0')}',
      token: token,
      manualCode: code,
      issuedAt: now,
    );
    mockBadges.add(badge);
    return IssuedBadge(
      badgeId: badge.id,
      badgeNo: badge.badgeNo,
      token: token,
      manualCode: code,
      issuedAt: now,
      userId: userId,
    );
  }

  @override
  Future<void> revokeBadge(String badgeId, String reason) async {
    _requireManageUsers();
    if (reason.trim().isEmpty) throw Exception('Give a reason for revoking the badge.');
    final badge =
        mockBadges.firstWhereOrNull((b) => b.id == badgeId && b.revokedAt == null);
    if (badge == null) throw Exception('Badge not found, or already revoked.');
    badge.revokedAt = DateTime.now();
  }

  @override
  Future<String> resetStaffPin(String userId) async {
    _requireManageUsers();
    if (mockStaff.every((u) => u.uid != userId)) {
      throw Exception('Staff member not found.');
    }
    String pin;
    do {
      pin = _random.nextInt(1000000).toString().padLeft(6, '0');
    } while (PinPolicy.validate(pin) != null);
    mockCredentials[userId] = MockStaffCredential(pin: pin, mustChangePin: true);
    return pin;
  }

  @override
  Future<void> unlockStaffPin(String userId) async {
    _requireManageUsers();
    final cred = mockCredentials[userId];
    if (cred == null) throw Exception('This staff member has no PIN.');
    cred
      ..failedAttempts = 0
      ..lockouts = 0
      ..lockedUntil = null;
  }

  MockStaffBadge _findBadge(BadgeCredential credential) {
    final badge = switch (credential) {
      QrBadgeCredential(:final token) =>
        mockBadges.firstWhereOrNull((b) => b.token == token),
      ManualBadgeCredential(:final badgeNo, :final code) => mockBadges
          .firstWhereOrNull((b) => b.badgeNo == badgeNo && b.manualCode == code),
    };
    if (badge == null) {
      throw const BadgeAuthException(BadgeAuthFailure.badgeUnknown);
    }
    if (badge.revokedAt != null) {
      throw const BadgeAuthException(BadgeAuthFailure.badgeRevoked);
    }
    final user = mockStaff.firstWhereOrNull((u) => u.uid == badge.userId);
    if (user == null || !user.isActive) {
      throw const BadgeAuthException(BadgeAuthFailure.accountDisabled);
    }
    return badge;
  }

  /// Offline equivalent of `badge_resolve`.
  BadgeIdentity resolveBadge(BadgeCredential credential) {
    final badge = _findBadge(credential);
    final user = mockStaff.firstWhere((u) => u.uid == badge.userId);
    final cred = mockCredentials[user.uid];
    return BadgeIdentity(
      userId: user.uid,
      badgeNo: badge.badgeNo,
      name: user.name,
      role: user.role,
      roleName: mockRoles.firstWhereOrNull((r) => r.id == user.role)?.name ??
          user.roleDisplayName,
      photoUrl: user.photoUrl,
      hasPin: cred != null,
      pinLength: cred?.pin.length,
      mustChangePin: cred?.mustChangePin ?? false,
      lockedUntil: cred != null && cred.isLocked ? cred.lockedUntil : null,
    );
  }

  /// Offline equivalent of `badge_verify_pin` plus the edge function's
  /// session minting: same lockout rule, same failures.
  BadgeSession verifyBadgePin(BadgeCredential credential, String pin) {
    final badge = _findBadge(credential);
    final cred = mockCredentials[badge.userId];
    if (cred == null) throw const BadgeAuthException(BadgeAuthFailure.pinNotSet);
    if (cred.isLocked) {
      throw BadgeAuthException(BadgeAuthFailure.locked, lockedUntil: cred.lockedUntil);
    }
    if (pin == cred.pin) {
      cred
        ..failedAttempts = 0
        ..lockouts = 0
        ..lockedUntil = null
        ..lastSuccessAt = DateTime.now();
      return BadgeSession(
        accessToken: 'mock-access-${badge.userId}',
        refreshToken: 'mock-refresh-${badge.userId}',
        userId: badge.userId,
        badgeNo: badge.badgeNo,
        mustChangePin: cred.mustChangePin,
      );
    }
    cred.failedAttempts++;
    if (cred.failedAttempts >= maxPinFailures) {
      cred.lockouts++;
      final minutes = min(15 * (1 << (cred.lockouts - 1)), 24 * 60);
      cred
        ..failedAttempts = 0
        ..lockedUntil = DateTime.now().add(Duration(minutes: minutes));
      throw BadgeAuthException(BadgeAuthFailure.locked, lockedUntil: cred.lockedUntil);
    }
    throw BadgeAuthException(
      BadgeAuthFailure.pinIncorrect,
      attemptsLeft: maxPinFailures - cred.failedAttempts,
    );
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

/// Offline `staff_credentials` row. The mock keeps the PIN in clear; the
/// database keeps only a bcrypt hash.
class MockStaffCredential {
  String pin;
  bool mustChangePin;
  int failedAttempts = 0;
  int lockouts = 0;
  DateTime? lockedUntil;
  DateTime? lastSuccessAt;

  MockStaffCredential({required this.pin, this.mustChangePin = false});

  bool get isLocked => lockedUntil != null && lockedUntil!.isAfter(DateTime.now());
}

/// Offline `staff_badges` row. The mock keeps the secrets in clear; the
/// database keeps only their hashes.
class MockStaffBadge {
  final String id;
  final String userId;
  final String badgeNo;
  final String token;
  final String manualCode;
  final DateTime issuedAt;
  DateTime? revokedAt;

  MockStaffBadge({
    required this.id,
    required this.userId,
    required this.badgeNo,
    required this.token,
    required this.manualCode,
    required this.issuedAt,
  });
}
