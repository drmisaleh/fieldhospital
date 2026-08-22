import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';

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

  Future<void> createUser({
    required String name,
    required String email,
    required String password,
    required UserRole role,
    bool isActive = true,
  }) async {
    try {
      isLoading.value = true;
      final newUser = UserProfile(
        uid: '',
        name: name,
        email: email,
        role: role,
        isActive: isActive,
        createdAt: DateTime.now(),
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

  Future<void> updateUser(UserProfile updatedUser) async {
    try {
      isLoading.value = true;
      final updated = await _authRepo.updateUser(updatedUser);
      final idx = users.indexWhere((u) => u.uid == updated.uid);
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

  Future<void> toggleUserStatus(String uid, bool currentStatus) async {
    try {
      final newStatus = !currentStatus;
      await _authRepo.toggleUserActiveStatus(uid, newStatus);
      final idx = users.indexWhere((u) => u.uid == uid);
      if (idx != -1) {
        users[idx] = users[idx].copyWith(isActive: newStatus);
      }
      Get.snackbar(
        newStatus ? 'Account Activated' : 'Account Disabled',
        'User account has been ${newStatus ? 'activated' : 'disabled'}.',
        backgroundColor: newStatus ? const Color(0xFF0D9488) : Colors.orange.shade800,
        colorText: Colors.white,
        snackPosition: SnackPosition.TOP,
      );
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
