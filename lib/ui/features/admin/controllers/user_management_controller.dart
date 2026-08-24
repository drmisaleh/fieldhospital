import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../../data/models/master_data_audit_event.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/services/auth_service.dart';

class UserManagementController extends GetxController {
  final AuthRepository _authRepo;

  final RxList<UserProfile> users = <UserProfile>[].obs;
  final RxBool isLoading = false.obs;
  final RxString searchQuery = ''.obs;
  final Rxn<UserRole> roleFilter = Rxn<UserRole>();
  final RxnBool statusFilter = RxnBool(); // null = all, true = active, false = disabled

  UserManagementController(this._authRepo);

  @override
  void onInit() {
    super.onInit();
    fetchUsers();
  }

  Future<void> fetchUsers() async {
    try {
      isLoading.value = true;
      final result = await _authRepo.getAllUsers();
      users.assignAll(result);
    } catch (e) {
      Get.snackbar(
        'Error Loading Users',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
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
  int get doctorsCount => users.where((u) => u.role == UserRole.doctor).length;

  UserProfile? get _currentActor =>
      Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;

  Future<void> createUser({
    required String name,
    required String email,
    required String password,
    required UserRole role,
    bool isActive = true,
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
      );
      final created = await _authRepo.createUser(newUser, password);
      users.add(created);
      Get.snackbar(
        'User Created',
        'Staff user ${created.name} (${created.role.displayName}) created successfully.',
        backgroundColor: const Color(0xFF0D9488),
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    } catch (e) {
      Get.snackbar(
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
            'from': oldUser.role.displayName,
            'to': updatedUser.role.displayName,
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
      Get.snackbar(
        'User Updated',
        'Staff account ${updated.name} has been updated.',
        backgroundColor: const Color(0xFF0D9488),
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    } catch (e) {
      Get.snackbar(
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

        Get.snackbar(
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
      Get.snackbar(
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
      Get.snackbar(
        'User Deleted',
        'Staff profile deleted successfully.',
        backgroundColor: Colors.red.shade700,
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
    } catch (e) {
      Get.snackbar(
        'Delete Failed',
        e.toString().replaceAll('Exception: ', ''),
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }
}
