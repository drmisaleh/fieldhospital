import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/audit_event.dart';
import '../../../../data/models/master_data_audit_event.dart';
import '../../../../data/models/role_definition.dart';
import '../../../../data/models/staff_credentials.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/services/auth_service.dart';
import '../../auth/controllers/auth_controller.dart';

class UserManagementController extends GetxController {
  final AuthRepository _authRepo;

  final RxList<UserProfile> users = <UserProfile>[].obs;
  final RxList<RoleDefinition> roles = <RoleDefinition>[].obs;
  final RxBool isLoading = false.obs;
  final RxBool isRolesLoading = false.obs;
  final RxString searchQuery = ''.obs;
  final RxnString roleFilter = RxnString();
  final RxnBool statusFilter = RxnBool(); // null = all, true = active, false = disabled
  final RxInt selectedAdminTab = 0.obs; // 0 = Staff, 1 = Roles, 2 = Audit Log

  // --- Audit log ---
  final RxList<AuditEvent> auditEvents = <AuditEvent>[].obs;
  final RxBool isAuditLoading = false.obs;
  final RxnString auditEntityFilter = RxnString();
  final RxnString auditActionFilter = RxnString();
  final RxString auditSearch = ''.obs;

  // --- Badges & PINs (docs/shared-device-auth-design.md §6.6) ---
  final RxMap<String, StaffCredentialSummary> credentials =
      <String, StaffCredentialSummary>{}.obs;
  final RxBool isCredentialsLoading = false.obs;

  UserManagementController(this._authRepo);

  @override
  void onInit() {
    super.onInit();
    fetchUsers();
    fetchRoles();
    // RLS returns an empty set without view_audit_logs, so skipping the call
    // for unauthorized users is a courtesy to the network, not the guard.
    if (_canViewAudit) fetchAuditEvents();
    if (_canManageUsers) fetchCredentials();
  }

  bool get _canManageUsers =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.manageUsers);

  Future<void> fetchCredentials() async {
    try {
      isCredentialsLoading.value = true;
      final list = await _authRepo.getStaffCredentialOverview();
      credentials.assignAll({for (final c in list) c.userId: c});
    } catch (e) {
      // The directory is still usable without the badge column; say why it
      // is empty in the log rather than interrupting with a snackbar.
      debugPrint('Badge overview unavailable: $e');
    } finally {
      isCredentialsLoading.value = false;
    }
  }

  /// Active staff who have no badge yet.
  List<UserProfile> get staffWithoutBadge => users
      .where((u) => u.isActive && !(credentials[u.uid]?.hasBadge ?? false))
      .toList()
    ..sort((a, b) => a.name.compareTo(b.name));

  Future<void> _afterCredentialChange() async {
    await fetchCredentials();
    if (_canViewAudit) await fetchAuditEvents();
  }

  void _credentialError(String title, Object e) {
    AppToast.snackbar(
      title,
      e.toString().replaceAll('Exception: ', ''),
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  /// Issues (or reissues) a badge. The result carries secrets that exist
  /// only until printed.
  Future<IssuedBadge?> issueBadge(UserProfile user) async {
    try {
      final badge = await _authRepo.issueBadge(user.uid);
      await _afterCredentialChange();
      return badge;
    } catch (e) {
      _credentialError('Could Not Issue Badge', e);
      return null;
    }
  }

  /// Issues badges to every active staff member without one.
  Future<List<(UserProfile, IssuedBadge)>> issueMissingBadges() async {
    final issued = <(UserProfile, IssuedBadge)>[];
    try {
      for (final user in staffWithoutBadge) {
        issued.add((user, await _authRepo.issueBadge(user.uid)));
      }
    } catch (e) {
      _credentialError('Some Badges Were Not Issued', e);
    }
    await _afterCredentialChange();
    return issued;
  }

  Future<bool> revokeBadge(UserProfile user, String reason) async {
    final badgeId = credentials[user.uid]?.badgeId;
    if (badgeId == null) return false;
    try {
      await _authRepo.revokeBadge(badgeId, reason);
      await _afterCredentialChange();
      return true;
    } catch (e) {
      _credentialError('Could Not Revoke Badge', e);
      return false;
    }
  }

  /// A temporary PIN to hand over in person, or null on failure.
  Future<String?> resetPin(UserProfile user) async {
    try {
      final pin = await _authRepo.resetStaffPin(user.uid);
      await _afterCredentialChange();
      return pin;
    } catch (e) {
      _credentialError('Could Not Reset PIN', e);
      return null;
    }
  }

  Future<bool> unlockPin(UserProfile user) async {
    try {
      await _authRepo.unlockStaffPin(user.uid);
      await _afterCredentialChange();
      return true;
    } catch (e) {
      _credentialError('Could Not Unlock PIN', e);
      return false;
    }
  }

  bool get _canViewAudit =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.viewAuditLogs);

  Future<void> fetchAuditEvents() async {
    try {
      isAuditLoading.value = true;
      auditEvents.assignAll(await _authRepo.getAuditEvents());
    } catch (e) {
      AppToast.snackbar(
        'Error Loading Audit Log',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isAuditLoading.value = false;
    }
  }

  /// Entity types actually present in the loaded trail, for the filter chips.
  List<String> get auditEntityTypes =>
      auditEvents.map((e) => e.entityType).toSet().toList()..sort();

  List<String> get auditActions =>
      auditEvents.map((e) => e.action).toSet().toList()..sort();

  List<AuditEvent> get filteredAuditEvents {
    final q = auditSearch.value.toLowerCase().trim();
    return auditEvents.where((e) {
      final matchesEntity =
          auditEntityFilter.value == null || e.entityType == auditEntityFilter.value;
      final matchesAction =
          auditActionFilter.value == null || e.action == auditActionFilter.value;
      final matchesSearch = q.isEmpty ||
          e.userName.toLowerCase().contains(q) ||
          (e.reason ?? '').toLowerCase().contains(q) ||
          e.entityLabel.toLowerCase().contains(q) ||
          e.action.toLowerCase().contains(q);
      return matchesEntity && matchesAction && matchesSearch;
    }).toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
  }

  Future<void> fetchUsers() async {
    try {
      isLoading.value = true;
      final result = await _authRepo.getAllUsers();
      users.assignAll(result);
    } catch (e) {
      AppToast.snackbar(
        'Error Loading Users',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> fetchRoles() async {
    try {
      isRolesLoading.value = true;
      final result = await _authRepo.getRoles();
      roles.assignAll(result);
      if (Get.isRegistered<AuthController>()) {
        Get.find<AuthController>().loadRolesCache();
      }
    } catch (e) {
      AppToast.snackbar(
        'Error Loading Roles',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isRolesLoading.value = false;
    }
  }

  List<UserProfile> get filteredUsers {
    return users.where((u) {
      final query = searchQuery.value.toLowerCase().trim();
      final matchesSearch = query.isEmpty ||
          u.name.toLowerCase().contains(query) ||
          u.email.toLowerCase().contains(query);

      final matchesRole = roleFilter.value == null || u.role == roleFilter.value;
      final matchesStatus = statusFilter.value == null || u.isActive == statusFilter.value;

      return matchesSearch && matchesRole && matchesStatus;
    }).toList();
  }

  int get totalUsersCount => users.length;
  int get activeUsersCount => users.where((u) => u.isActive).length;
  int get disabledUsersCount => users.where((u) => !u.isActive).length;
  int get doctorsCount => users.where((u) => u.isDoctor).length;

  UserProfile? get _currentActor =>
      Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;

  String getRoleDisplayName(String roleId) {
    final r = roles.firstWhereOrNull((element) => element.id == roleId);
    if (r != null) return r.name;
    return roleId.substring(0, 1).toUpperCase() + roleId.substring(1);
  }

  Future<void> createUser({
    required String name,
    required String email,
    required String password,
    required String role,
    bool isActive = true,
    List<String> assignedWardIds = const [],
  }) async {
    try {
      isLoading.value = true;
      final actor = _currentActor;
      final initialAudit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: actor?.uid ?? 'system',
        userName: actor?.name ?? 'System Admin',
        action: 'create',
        reason: 'Staff user created',
      );

      final newUser = UserProfile(
        uid: '',
        name: name,
        email: email,
        role: role,
        isActive: isActive,
        createdAt: DateTime.now(),
        history: [initialAudit],
        assignedWardIds: assignedWardIds,
      );
      final created = await _authRepo.createUser(newUser, password);
      users.add(created);
      AppToast.snackbar(
        'User Created',
        'Staff user ${created.name} (${getRoleDisplayName(created.role)}) created successfully.',
        backgroundColor: const Color(0xFF0D9488),
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    } catch (e) {
      AppToast.snackbar(
        'Creation Failed',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateUser(
    UserProfile updatedUser, {
    String? reason,
  }) async {
    try {
      isLoading.value = true;
      final actor = _currentActor;
      final idx = users.indexWhere((u) => u.uid == updatedUser.uid);
      final oldUser = idx != -1 ? users[idx] : null;

      // Compute field-level change deltas
      final Map<String, dynamic> changes = {};
      if (oldUser != null) {
        if (oldUser.name != updatedUser.name) {
          changes['name'] = {'from': oldUser.name, 'to': updatedUser.name};
        }
        if (oldUser.email != updatedUser.email) {
          changes['email'] = {'from': oldUser.email, 'to': updatedUser.email};
        }
        if (oldUser.role != updatedUser.role) {
          changes['role'] = {
            'from': getRoleDisplayName(oldUser.role),
            'to': getRoleDisplayName(updatedUser.role),
          };
        }
        if (oldUser.isActive != updatedUser.isActive) {
          changes['status'] = {
            'from': oldUser.isActive ? 'Active' : 'Disabled',
            'to': updatedUser.isActive ? 'Active' : 'Disabled',
          };
        }
      }

      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: actor?.uid ?? 'system',
        userName: actor?.name ?? 'System Admin',
        action: 'update',
        reason: reason?.trim().isNotEmpty == true
            ? reason!.trim()
            : 'Staff profile details updated',
        changes: changes.isNotEmpty ? changes : null,
      );

      final userWithAudit = updatedUser.copyWith(
        history: [...(oldUser?.history ?? updatedUser.history), audit],
      );

      final updated = await _authRepo.updateUser(userWithAudit);
      if (idx != -1) {
        users[idx] = updated;
      }
      AppToast.snackbar(
        'User Updated',
        'Staff account ${updated.name} has been updated.',
        backgroundColor: const Color(0xFF0D9488),
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    } catch (e) {
      AppToast.snackbar(
        'Update Failed',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> toggleUserStatus(
    String uid,
    bool currentStatus, {
    String? reason,
  }) async {
    try {
      final newStatus = !currentStatus;
      final idx = users.indexWhere((u) => u.uid == uid);
      if (idx != -1) {
        final existing = users[idx];
        final actor = _currentActor;
        final audit = MasterDataAuditEvent(
          eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
          timestamp: DateTime.now(),
          userId: actor?.uid ?? 'system',
          userName: actor?.name ?? 'System Admin',
          action: newStatus ? 'reactivate' : 'archive',
          reason: reason?.trim().isNotEmpty == true
              ? reason!.trim()
              : (newStatus ? 'Account activated' : 'Account disabled'),
          changes: {
            'status': {
              'from': currentStatus ? 'Active' : 'Disabled',
              'to': newStatus ? 'Active' : 'Disabled',
            }
          },
        );

        final updatedUser = existing.copyWith(
          isActive: newStatus,
          history: [...existing.history, audit],
        );

        final saved = await _authRepo.updateUser(updatedUser);
        users[idx] = saved;

        AppToast.snackbar(
          newStatus ? 'Account Activated' : 'Account Disabled',
          'User account has been ${newStatus ? 'activated' : 'disabled'}.',
          backgroundColor: newStatus ? const Color(0xFF0D9488) : Colors.orange.shade800,
          colorText: Colors.white,
          snackPosition: SnackPosition.TOP,
        );
      } else {
        await _authRepo.toggleUserActiveStatus(uid, newStatus);
      }
    } catch (e) {
      AppToast.snackbar(
        'Action Failed',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> deleteUser(String uid) async {
    try {
      await _authRepo.deleteUser(uid);
      users.removeWhere((u) => u.uid == uid);
      AppToast.snackbar(
        'User Deleted',
        'Staff profile deleted successfully.',
        backgroundColor: Colors.red.shade700,
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    } catch (e) {
      AppToast.snackbar(
        'Delete Failed',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  // --- Dynamic Role Management Methods ---

  Future<void> createRole(RoleDefinition role) async {
    try {
      isLoading.value = true;
      final created = await _authRepo.createRole(role);
      roles.add(created);
      if (Get.isRegistered<AuthController>()) {
        await Get.find<AuthController>().loadRolesCache();
      }
      AppToast.snackbar(
        'Role Created',
        'Role "${created.name}" created with ${created.permissions.length} permissions.',
        backgroundColor: const Color(0xFF0D9488),
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    } catch (e) {
      AppToast.snackbar(
        'Failed to Create Role',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateRole(RoleDefinition role) async {
    try {
      isLoading.value = true;
      final updated = await _authRepo.updateRole(role);
      final idx = roles.indexWhere((r) => r.id == role.id);
      if (idx != -1) {
        roles[idx] = updated;
      }
      if (Get.isRegistered<AuthController>()) {
        await Get.find<AuthController>().loadRolesCache();
      }
      AppToast.snackbar(
        'Role Updated',
        'Role "${updated.name}" updated successfully.',
        backgroundColor: const Color(0xFF0D9488),
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    } catch (e) {
      AppToast.snackbar(
        'Failed to Update Role',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteRole(String roleId) async {
    try {
      final target = roles.firstWhereOrNull((r) => r.id == roleId);
      if (target?.isSystem == true) {
        AppToast.snackbar(
          'Protected System Role',
          'System roles cannot be deleted.',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }

      // Check if any user is currently assigned to this role
      final assignedCount = users.where((u) => u.role == roleId).length;
      if (assignedCount > 0) {
        AppToast.snackbar(
          'Role In Use',
          'Cannot delete role: $assignedCount staff member(s) are currently assigned to it.',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }

      await _authRepo.deleteRole(roleId);
      roles.removeWhere((r) => r.id == roleId);
      if (Get.isRegistered<AuthController>()) {
        await Get.find<AuthController>().loadRolesCache();
      }
      AppToast.snackbar(
        'Role Deleted',
        'Custom role deleted.',
        backgroundColor: Colors.red.shade700,
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    } catch (e) {
      AppToast.snackbar(
        'Delete Failed',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }
}
