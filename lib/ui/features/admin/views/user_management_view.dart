import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../widgets/attachment_section.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../dashboard/widgets/master_data_audit_dialog.dart';
import '../controllers/user_management_controller.dart';

class UserManagementTab extends StatelessWidget {
  const UserManagementTab({super.key});

  UserManagementController _getController() {
    if (!Get.isRegistered<UserManagementController>()) {
      return Get.put(UserManagementController(Get.find<AuthRepository>()));
    }
    return Get.find<UserManagementController>();
  }

  @override
  Widget build(BuildContext context) {
    final authCtrl = Get.find<AuthController>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final currentUser = authCtrl.user.value;
      if (currentUser == null || currentUser.role != UserRole.admin) {
        return _buildAccessDeniedView(context);
      }

      final controller = _getController();

      return Padding(
        padding: const EdgeInsets.all(24.0),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Title & Action Bar
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(LucideIcons.users, size: 28, color: Color(0xFF0D9488)),
                          const SizedBox(width: 10),
                          Text(
                            'User & Staff Management',
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              fontSize: 22,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Manage hospital medical staff, roles, credentials, and access statuses',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                  FilledButton.icon(
                    onPressed: () => _showAddEditUserDialog(context, controller),
                    icon: const Icon(LucideIcons.userPlus, size: 16),
                    label: const Text('Add Staff User'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9488),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // KPI Stats Row
              Row(
                children: [
                  Expanded(
                    child: _buildKpiCard(
                      context,
                      title: 'Total Users',
                      value: '${controller.totalUsersCount}',
                      icon: LucideIcons.users,
                      color: const Color(0xFF0D9488),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _buildKpiCard(
                      context,
                      title: 'Active Accounts',
                      value: '${controller.activeUsersCount}',
                      icon: LucideIcons.userCheck,
                      color: Colors.green,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _buildKpiCard(
                      context,
                      title: 'Doctors & Surgeons',
                      value: '${controller.doctorsCount}',
                      icon: LucideIcons.stethoscope,
                      color: Colors.blue,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _buildKpiCard(
                      context,
                      title: 'Disabled Accounts',
                      value: '${controller.disabledUsersCount}',
                      icon: LucideIcons.userX,
                      color: Colors.orange.shade800,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),

              // Search & Filter Toolbar
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      // Search Input
                      Expanded(
                        child: TextField(
                          onChanged: (val) => controller.searchQuery.value = val,
                          decoration: InputDecoration(
                            hintText: 'Search staff by name or email...',
                            prefixIcon: const Icon(LucideIcons.search, size: 18),
                            suffixIcon: controller.searchQuery.value.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(LucideIcons.x, size: 16),
                                    onPressed: () => controller.searchQuery.value = '',
                                  )
                                : null,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                        ),
                      ),

                      const SizedBox(width: 16),

                      // Role Filter Dropdown
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(LucideIcons.filter, size: 16, color: Colors.grey),
                            const SizedBox(width: 8),
                            DropdownButton<UserRole?>(
                              value: controller.roleFilter.value,
                              hint: const Text('All Roles', style: TextStyle(fontSize: 13)),
                              underline: const SizedBox(),
                              items: [
                                const DropdownMenuItem<UserRole?>(
                                  value: null,
                                  child: Text('All Roles (Any)', style: TextStyle(fontSize: 13)),
                                ),
                                ...UserRole.values.map(
                                  (r) => DropdownMenuItem<UserRole?>(
                                    value: r,
                                    child: Text(r.displayName, style: const TextStyle(fontSize: 13)),
                                  ),
                                ),
                              ],
                              onChanged: (val) => controller.roleFilter.value = val,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(width: 12),

                      // Status Filter Dropdown
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
                          ),
                        ),
                        child: DropdownButton<bool?>(
                          value: controller.statusFilter.value,
                          hint: const Text('All Statuses', style: TextStyle(fontSize: 13)),
                          underline: const SizedBox(),
                          items: const [
                            DropdownMenuItem<bool?>(
                              value: null,
                              child: Text('All Statuses', style: TextStyle(fontSize: 13)),
                            ),
                            DropdownMenuItem<bool?>(
                              value: true,
                              child: Text('Active Only', style: TextStyle(fontSize: 13, color: Colors.green)),
                            ),
                            DropdownMenuItem<bool?>(
                              value: false,
                              child: Text('Disabled Only', style: TextStyle(fontSize: 13, color: Colors.redAccent)),
                            ),
                          ],
                          onChanged: (val) => controller.statusFilter.value = val,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // Staff User List / Table
              controller.isLoading.value
                  ? const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : controller.filteredUsers.isEmpty
                      ? Card(
                          elevation: 0,
                          child: Padding(
                            padding: const EdgeInsets.all(40),
                            child: Center(
                              child: Column(
                                children: [
                                  const Icon(LucideIcons.userX, size: 48, color: Colors.grey),
                                  const SizedBox(height: 12),
                                  Text(
                                    'No staff members found matching search filter',
                                    style: theme.textTheme.titleMedium?.copyWith(color: Colors.grey),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : Card(
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            children: [
                              // Table Header Bar
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF1E293B) : Colors.grey.shade100,
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                                ),
                                child: const Row(
                                  children: [
                                    Expanded(flex: 3, child: Text('Staff Member', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                                    Expanded(flex: 3, child: Text('Email Address', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                                    Expanded(flex: 2, child: Text('Medical Role', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                                    Expanded(flex: 2, child: Text('Account Status', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                                    SizedBox(width: 80, child: Text('Actions', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                                  ],
                                ),
                              ),

                              // Table Item Rows
                              ListView.separated(
                                shrinkWrap: true,
                                padding: const EdgeInsets.only(top: 0),
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: controller.filteredUsers.length,
                                separatorBuilder: (c, i) => Divider(
                                  height: 1,
                                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                ),
                                itemBuilder: (context, index) {
                                  final userItem = controller.filteredUsers[index];
                                  final isCurrentUser = userItem.uid == currentUser.uid;

                                  return Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                    child: Row(
                                      children: [
                                        // Staff Name & Avatar
                                        Expanded(
                                          flex: 3,
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 40,
                                                height: 40,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                                                ),
                                                child: ClipOval(
                                                  child: userItem.photoUrl != null && userItem.photoUrl!.isNotEmpty
                                                      ? AppAttachmentImage(
                                                          url: userItem.photoUrl!,
                                                          width: 40,
                                                          height: 40,
                                                          fit: BoxFit.cover,
                                                        )
                                                      : const Icon(LucideIcons.user, size: 20, color: Color(0xFF0D9488)),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Flexible(
                                                          child: Text(
                                                            userItem.name,
                                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                                            overflow: TextOverflow.ellipsis,
                                                          ),
                                                        ),
                                                        if (isCurrentUser) ...[
                                                          const SizedBox(width: 6),
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                                            decoration: BoxDecoration(
                                                              color: Colors.blue.withValues(alpha: 0.15),
                                                              borderRadius: BorderRadius.circular(4),
                                                            ),
                                                            child: const Text('YOU', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.blue)),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    Text(
                                                      'ID: ${userItem.uid}',
                                                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),

                                        // Email
                                        Expanded(
                                          flex: 3,
                                          child: Text(
                                            userItem.email,
                                            style: const TextStyle(fontSize: 13),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),

                                        // Role Badge
                                        Expanded(
                                          flex: 2,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Text(
                                              userItem.role.displayName,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF0D9488),
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),

                                        // Account Status Badge & Switch
                                        Expanded(
                                          flex: 2,
                                          child: Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: userItem.isActive
                                                      ? Colors.green.withValues(alpha: 0.12)
                                                      : Colors.red.withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      userItem.isActive ? LucideIcons.checkCircle2 : LucideIcons.xCircle,
                                                      size: 12,
                                                      color: userItem.isActive ? Colors.green : Colors.red,
                                                    ),
                                                    const SizedBox(width: 4),
                                                    Text(
                                                      userItem.isActive ? 'Active' : 'Disabled',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.bold,
                                                        color: userItem.isActive ? Colors.green : Colors.red,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Switch(
                                                value: userItem.isActive,
                                                activeThumbColor: const Color(0xFF0D9488),
                                                onChanged: (val) {
                                                  controller.toggleUserStatus(userItem.uid, userItem.isActive);
                                                },
                                              ),
                                            ],
                                          ),
                                        ),

                                        // Actions Menu
                                        SizedBox(
                                          width: 80,
                                          child: PopupMenuButton<String>(
                                            icon: const Icon(LucideIcons.moreVertical, size: 18),
                                            onSelected: (val) {
                                              if (val == 'edit') {
                                                _showAddEditUserDialog(context, controller, existingUser: userItem);
                                              } else if (val == 'history') {
                                                MasterDataAuditDialog.show(
                                                  context,
                                                  title: userItem.name,
                                                  code: userItem.email,
                                                  isActive: userItem.isActive,
                                                  history: userItem.history,
                                                );
                                              } else if (val == 'toggle') {
                                                controller.toggleUserStatus(userItem.uid, userItem.isActive);
                                              } else if (val == 'delete') {
                                                _confirmDeleteUser(context, controller, userItem);
                                              }
                                            },
                                            itemBuilder: (ctx) => [
                                              const PopupMenuItem(
                                                value: 'edit',
                                                child: Row(
                                                  children: [
                                                    Icon(LucideIcons.pencil, size: 16),
                                                    SizedBox(width: 8),
                                                    Text('Edit Profile'),
                                                  ],
                                                ),
                                              ),
                                              const PopupMenuItem(
                                                value: 'history',
                                                child: Row(
                                                  children: [
                                                    Icon(LucideIcons.history, size: 16, color: Color(0xFF0D9488)),
                                                    SizedBox(width: 8),
                                                    Text('Audit History'),
                                                  ],
                                                ),
                                              ),
                                              PopupMenuItem(
                                                value: 'toggle',
                                                child: Row(
                                                  children: [
                                                    Icon(userItem.isActive ? LucideIcons.userX : LucideIcons.userCheck, size: 16),
                                                    const SizedBox(width: 8),
                                                    Text(userItem.isActive ? 'Disable User' : 'Activate User'),
                                                  ],
                                                ),
                                              ),
                                              const PopupMenuDivider(),
                                              const PopupMenuItem(
                                                value: 'delete',
                                                child: Row(
                                                  children: [
                                                    Icon(LucideIcons.trash2, size: 16, color: Colors.redAccent),
                                                    SizedBox(width: 8),
                                                    Text('Delete User', style: TextStyle(color: Colors.redAccent)),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildKpiCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccessDeniedView(BuildContext context) {
    return Center(
      child: Card(
        margin: const EdgeInsets.all(32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: const Padding(
          padding: EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.shieldAlert, size: 64, color: Colors.redAccent),
              SizedBox(height: 16),
              Text(
                'Access Restricted: Administrator Only',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                'User and staff management capabilities are restricted to users with System Administrator privileges.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAddEditUserDialog(
    BuildContext context,
    UserManagementController controller, {
    UserProfile? existingUser,
  }) {
    final formKey = GlobalKey<FormState>();
    final isEditing = existingUser != null;
    final nameCtrl = TextEditingController(text: existingUser?.name ?? '');
    final emailCtrl = TextEditingController(text: existingUser?.email ?? '');
    final passwordCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    UserRole selectedRole = existingUser?.role ?? UserRole.doctor;
    bool isActive = existingUser?.isActive ?? true;

    bool isSaving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(isEditing ? LucideIcons.pencil : LucideIcons.userPlus, color: const Color(0xFF0D9488)),
              const SizedBox(width: 10),
              Text(isEditing ? 'Edit Staff User' : 'Add New Staff User'),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Full Name',
                      hintText: 'e.g. Dr. Sarah Connor',
                      prefixIcon: Icon(LucideIcons.user, size: 18),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Name is required' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                      hintText: 'user@icrc-hospital.org',
                      prefixIcon: Icon(LucideIcons.mail, size: 18),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'Email is required';
                      if (!v.contains('@')) return 'Enter a valid email address';
                      return null;
                    },
                  ),
                  if (!isEditing) ...[
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: passwordCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Initial Password',
                        hintText: 'At least 6 characters',
                        prefixIcon: Icon(LucideIcons.key, size: 18),
                      ),
                      validator: (v) => (!isEditing && (v == null || v.length < 6))
                          ? 'Password must be at least 6 characters'
                          : null,
                    ),
                  ],
                  const SizedBox(height: 16),
                  DropdownButtonFormField<UserRole>(
                    initialValue: selectedRole,
                    decoration: const InputDecoration(
                      labelText: 'Medical Role & Position',
                      prefixIcon: Icon(LucideIcons.stethoscope, size: 18),
                    ),
                    items: UserRole.values
                        .map(
                          (r) => DropdownMenuItem(
                            value: r,
                            child: Text(r.displayName),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => selectedRole = val);
                      }
                    },
                  ),
                  if (isEditing) ...[
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Reason for Changes (Optional)',
                        hintText: 'e.g. Role promotion, name correction',
                        prefixIcon: Icon(LucideIcons.fileText, size: 18),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Account Active Status', style: TextStyle(fontWeight: FontWeight.w500)),
                      Switch(
                        value: isActive,
                        activeThumbColor: const Color(0xFF0D9488),
                        onChanged: (val) => setState(() => isActive = val),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: isSaving
                  ? null
                  : () async {
                      if (formKey.currentState?.validate() ?? false) {
                        setState(() => isSaving = true);
                        try {
                          if (isEditing) {
                            final updated = existingUser.copyWith(
                              name: nameCtrl.text.trim(),
                              email: emailCtrl.text.trim(),
                              role: selectedRole,
                              isActive: isActive,
                            );
                            await controller.updateUser(
                              updated,
                              reason: reasonCtrl.text.trim(),
                            );
                          } else {
                            await controller.createUser(
                              name: nameCtrl.text.trim(),
                              email: emailCtrl.text.trim(),
                              password: passwordCtrl.text,
                              role: selectedRole,
                              isActive: isActive,
                            );
                          }
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                          }
                        } finally {
                          if (ctx.mounted) {
                            setState(() => isSaving = false);
                          }
                        }
                      }
                    },
              icon: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(LucideIcons.check, size: 16),
              label: Text(isEditing ? 'Save Changes' : 'Create User'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeleteUser(
    BuildContext context,
    UserManagementController controller,
    UserProfile user,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(LucideIcons.trash2, color: Colors.redAccent),
            const SizedBox(width: 10),
            Text('Delete ${user.name}?'),
          ],
        ),
        content: Text('Are you sure you want to delete staff account "${user.name}" (${user.email})? This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              controller.deleteUser(user.uid);
              Navigator.pop(ctx);
            },
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete User Account'),
          ),
        ],
      ),
    );
  }
}
