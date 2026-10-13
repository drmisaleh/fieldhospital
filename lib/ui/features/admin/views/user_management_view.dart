import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/utils/app_datetime_utils.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/role_definition.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../widgets/authorized.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../data/models/staff_credentials.dart';
import '../controllers/user_management_controller.dart';
import '../widgets/badge_print_dialog.dart';
import '../../patient/controllers/patient_controller.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';

class UserManagementView extends StatelessWidget {
  const UserManagementView({super.key});

  UserManagementController _getController() {
    if (Get.isRegistered<UserManagementController>()) {
      return Get.find<UserManagementController>();
    }
    return Get.put(UserManagementController(Get.find<AuthRepository>()));
  }

  @override
  Widget build(BuildContext context) {
    final controller = _getController();
    final authCtrl = Get.find<AuthController>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final currentUser = authCtrl.user.value;
      // Gate on the permission, not on the literal admin role: the router
      // admits anyone holding manage_users (_sectionPermissions), and the
      // database lets them change staff roles, so demanding isAdmin here sent
      // a legitimately-permissioned user to Access Denied.
      if (currentUser == null || !authCtrl.can(AppPermissions.manageUsers)) {
        return _buildAccessDeniedView(context);
      }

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
                          const Icon(LucideIcons.shieldCheck, size: 28, color: Color(0xFF0D9488)),
                          const SizedBox(width: 10),
                          Text(
                            'Access Control & Staff Management',
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              fontSize: 22,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Manage hospital staff accounts, dynamic roles, and granular capability matrices',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      if (controller.selectedAdminTab.value == 0) ...[
                        OutlinedButton.icon(
                          onPressed: () => _showBulkBadgeDialog(context, controller),
                          icon: const Icon(LucideIcons.printer, size: 16),
                          label: const Text('Issue Missing Badges'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      if (controller.selectedAdminTab.value == 0)
                        FilledButton.icon(
                          onPressed: () => _showAddEditUserDialog(context, controller),
                          icon: const Icon(LucideIcons.userPlus, size: 16),
                          label: const Text('Add Staff User'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                          ),
                        )
                      else
                        FilledButton.icon(
                          onPressed: () => _showAddEditRoleDialog(context, controller),
                          icon: const Icon(LucideIcons.plusCircle, size: 16),
                          label: const Text('New Custom Role'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                          ),
                        ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 20),

              // Tab Switcher
              Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
                  ),
                ),
                padding: const EdgeInsets.all(4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTabButton(
                      context,
                      title: 'Staff Directory',
                      icon: LucideIcons.users,
                      isSelected: controller.selectedAdminTab.value == 0,
                      badgeCount: controller.users.length,
                      onTap: () => controller.selectedAdminTab.value = 0,
                    ),
                    const SizedBox(width: 4),
                    _buildTabButton(
                      context,
                      title: 'Roles & Permissions',
                      icon: LucideIcons.key,
                      isSelected: controller.selectedAdminTab.value == 1,
                      badgeCount: controller.roles.length,
                      onTap: () => controller.selectedAdminTab.value = 1,
                    ),
                    Authorized(
                      permission: AppPermissions.viewAuditLogs,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(width: 4),
                          _buildTabButton(
                            context,
                            title: 'Audit Log',
                            icon: LucideIcons.scrollText,
                            isSelected: controller.selectedAdminTab.value == 2,
                            badgeCount: controller.auditEvents.length,
                            onTap: () {
                              controller.selectedAdminTab.value = 2;
                              if (controller.auditEvents.isEmpty) {
                                controller.fetchAuditEvents();
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              if (controller.selectedAdminTab.value == 0) ...[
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
                        color: Colors.green.shade600,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _buildKpiCard(
                        context,
                        title: 'Disabled / Inactive',
                        value: '${controller.disabledUsersCount}',
                        icon: LucideIcons.userX,
                        color: Colors.orange.shade700,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _buildKpiCard(
                        context,
                        title: 'Clinicians / Doctors',
                        value: '${controller.doctorsCount}',
                        icon: LucideIcons.stethoscope,
                        color: Colors.blue.shade600,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                // Filters & Search Bar
                _buildStaffFilterBar(context, controller, isDark),

                const SizedBox(height: 16),

                // User Table View
                _buildUsersTable(context, controller, isDark),
              ] else if (controller.selectedAdminTab.value == 1) ...[
                // Roles & Permissions Tab View
                _buildRolesManagementView(context, controller, isDark),
              ] else ...[
                // Audit Log Tab View. Gated again here, not only on the tab
                // button: the tab index survives a permission change.
                Authorized(
                  permission: AppPermissions.viewAuditLogs,
                  child: _buildAuditLogView(context, controller, isDark),
                ),
              ],
            ],
          ),
        ),
      );
    });
  }

  Widget _buildTabButton(
    BuildContext context, {
    required String title,
    required IconData icon,
    required bool isSelected,
    required int badgeCount,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF0D9488) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected ? Colors.white : Colors.grey.shade600,
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? Colors.white : Colors.grey.shade700,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: isSelected ? Colors.white24 : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$badgeCount',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? Colors.white : Colors.grey.shade800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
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

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : Colors.grey.shade200,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey.shade600),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  fontSize: 22,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStaffFilterBar(
    BuildContext context,
    UserManagementController controller,
    bool isDark,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : Colors.grey.shade200,
        ),
      ),
      child: Row(
        children: [
          // Search box
          Expanded(
            child: TextField(
              onChanged: (val) => controller.searchQuery.value = val,
              decoration: InputDecoration(
                hintText: 'Search by staff name or email address...',
                prefixIcon: const Icon(LucideIcons.search, size: 18),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(
                    color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              ),
            ),
          ),
          const SizedBox(width: 16),

          // Dynamic Role filter dropdown
          Obx(() {
            return DropdownButton<String?>(
              value: controller.roleFilter.value,
              hint: const Text('All Roles'),
              underline: const SizedBox(),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('All Roles'),
                ),
                ...controller.roles.map(
                  (r) => DropdownMenuItem<String?>(
                    value: r.id,
                    child: Text(r.name),
                  ),
                ),
              ],
              onChanged: (val) => controller.roleFilter.value = val,
            );
          }),

          const SizedBox(width: 16),

          // Status filter
          Obx(() {
            return DropdownButton<bool?>(
              value: controller.statusFilter.value,
              hint: const Text('All Statuses'),
              underline: const SizedBox(),
              items: const [
                DropdownMenuItem<bool?>(value: null, child: Text('All Statuses')),
                DropdownMenuItem<bool?>(value: true, child: Text('Active Only')),
                DropdownMenuItem<bool?>(value: false, child: Text('Disabled Only')),
              ],
              onChanged: (val) => controller.statusFilter.value = val,
            );
          }),

          const SizedBox(width: 12),
          IconButton(
            onPressed: () {
              controller.searchQuery.value = '';
              controller.roleFilter.value = null;
              controller.statusFilter.value = null;
              controller.fetchUsers();
            },
            icon: const Icon(LucideIcons.rotateCcw, size: 18),
            tooltip: 'Reset Filters & Refresh',
          ),
        ],
      ),
    );
  }

  Widget _buildUsersTable(
    BuildContext context,
    UserManagementController controller,
    bool isDark,
  ) {
    return Obx(() {
      if (controller.isLoading.value) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(48.0),
            child: CircularProgressIndicator(),
          ),
        );
      }

      final list = controller.filteredUsers;
      if (list.isEmpty) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(48),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : Colors.grey.shade200,
            ),
          ),
          child: Column(
            children: [
              Icon(LucideIcons.userX, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              Text(
                'No staff members match the selected filters',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
              ),
            ],
          ),
        );
      }

      return Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : Colors.grey.shade200,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: DataTable(
            headingRowColor: WidgetStateProperty.all(
              isDark ? const Color(0xFF0F172A) : Colors.grey.shade50,
            ),
            columns: const [
              DataColumn(label: Text('Staff Member')),
              DataColumn(label: Text('Role')),
              DataColumn(label: Text('Status')),
              DataColumn(label: Text('Badge & PIN')),
              DataColumn(label: Text('Created At')),
              DataColumn(label: Text('Actions')),
            ],
            rows: list.map((user) {
              return DataRow(
                cells: [
                  DataCell(
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: const Color(0xFF0D9488).withValues(alpha: 0.15),
                          child: Text(
                            user.name.isNotEmpty ? user.name[0].toUpperCase() : '?',
                            style: const TextStyle(
                              color: Color(0xFF0D9488),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(user.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(user.email, style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
                            if (user.assignedWardIds.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Wrap(
                                spacing: 4,
                                children: user.assignedWardIds.map((wid) {
                                  final patientCtrl = Get.isRegistered<PatientController>()
                                      ? Get.find<PatientController>()
                                      : null;
                                  final ward = patientCtrl?.wards.firstWhereOrNull((w) => w.id == wid);
                                  final label = ward?.code ?? 'Ward';
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: const Color(0xFF0D9488).withValues(alpha: 0.25),
                                        width: 0.5,
                                      ),
                                    ),
                                    child: Text(
                                      label,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF0D9488),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  DataCell(
                    _buildRoleBadge(controller.getRoleDisplayName(user.role)),
                  ),
                  DataCell(
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: user.isActive
                            ? Colors.green.shade50
                            : Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        user.isActive ? 'Active' : 'Disabled',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: user.isActive ? Colors.green.shade700 : Colors.orange.shade800,
                        ),
                      ),
                    ),
                  ),
                  DataCell(_buildCredentialCell(controller, user)),
                  DataCell(
                    Text(
                      user.createdAt != null
                          ? (AppDateTimeUtils.toDateOnlyIso(user.createdAt) ?? 'N/A')
                          : 'N/A',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildBadgeMenu(context, controller, user),
                        IconButton(
                          icon: const Icon(LucideIcons.pencil, size: 16),
                          tooltip: 'Edit User',
                          onPressed: () => _showAddEditUserDialog(
                            context,
                            controller,
                            existingUser: user,
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            user.isActive ? LucideIcons.userX : LucideIcons.userCheck,
                            size: 16,
                            color: user.isActive ? Colors.orange.shade700 : Colors.green.shade700,
                          ),
                          tooltip: user.isActive ? 'Disable Account' : 'Reactivate Account',
                          onPressed: () => _showToggleStatusDialog(context, controller, user),
                        ),
                        IconButton(
                          icon: Icon(LucideIcons.trash2, size: 16, color: Colors.red.shade600),
                          tooltip: 'Delete Profile',
                          onPressed: () => _showDeleteConfirmDialog(context, controller, user),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      );
    });
  }

  // --- Badges & PINs ---

  Widget _credentialChip(String label, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildCredentialCell(UserManagementController controller, UserProfile user) {
    return Obx(() {
      final c = controller.credentials[user.uid];
      if (c == null) {
        return Text(
          controller.isCredentialsLoading.value ? '…' : '—',
          style: TextStyle(color: Colors.grey.shade500),
        );
      }
      final grey = Colors.grey.shade600;
      return Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          _credentialChip(
            c.hasBadge ? c.badgeNo! : 'No badge',
            c.hasBadge ? const Color(0xFF0D9488) : grey,
            LucideIcons.idCard,
          ),
          if (c.isLocked)
            _credentialChip('PIN locked', Colors.red.shade700, LucideIcons.lockKeyhole)
          else if (c.mustChangePin)
            _credentialChip('Temporary PIN', Colors.orange.shade800, LucideIcons.keyRound)
          else
            _credentialChip(
              c.hasPin ? 'PIN set' : 'No PIN',
              c.hasPin ? Colors.green.shade700 : grey,
              LucideIcons.keyRound,
            ),
        ],
      );
    });
  }

  Widget _buildBadgeMenu(
    BuildContext context,
    UserManagementController controller,
    UserProfile user,
  ) {
    return Obx(() {
      final c = controller.credentials[user.uid];
      final hasBadge = c?.hasBadge ?? false;
      PopupMenuItem<String> item(String value, IconData icon, String label, {bool enabled = true}) =>
          PopupMenuItem<String>(
            value: value,
            enabled: enabled,
            child: Row(
              children: [
                Icon(icon, size: 16),
                const SizedBox(width: 10),
                Text(label),
              ],
            ),
          );
      return PopupMenuButton<String>(
        tooltip: 'Badge & PIN',
        icon: const Icon(LucideIcons.idCard, size: 16),
        onSelected: (value) {
          switch (value) {
            case 'issue':
              _issueBadge(context, controller, user, replacing: c?.badgeNo);
            case 'revoke':
              _showRevokeBadgeDialog(context, controller, user, c?.badgeNo ?? '');
            case 'reset':
              _showResetPinDialog(context, controller, user);
            case 'unlock':
              controller.unlockPin(user);
          }
        },
        itemBuilder: (_) => [
          item(
            'issue',
            LucideIcons.printer,
            hasBadge ? 'Reissue and print badge' : 'Issue and print badge',
            enabled: user.isActive,
          ),
          if (hasBadge) item('revoke', LucideIcons.shieldAlert, 'Revoke badge'),
          item('reset', LucideIcons.keyRound, 'Issue temporary PIN'),
          if (c?.isLocked ?? false) item('unlock', LucideIcons.lockOpen, 'Unlock PIN'),
        ],
      );
    });
  }

  PrintableBadge _printable(UserManagementController controller, UserProfile user, IssuedBadge badge) =>
      PrintableBadge(badge: badge, name: user.name, role: controller.getRoleDisplayName(user.role));

  Future<void> _issueBadge(
    BuildContext context,
    UserManagementController controller,
    UserProfile user, {
    String? replacing,
  }) async {
    if (replacing != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Reissue badge?'),
          content: Text(
            'This replaces $replacing for ${user.name}. The old card stops '
            'working immediately.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Reissue')),
          ],
        ),
      );
      if (ok != true) return;
    }
    final badge = await controller.issueBadge(user);
    if (badge == null || !context.mounted) return;
    await BadgePrintDialog.show(context, [_printable(controller, user, badge)]);
  }

  /// Deleting a role cannot be undone, so it asks first, the same as
  /// deleting a user.
  Future<void> _confirmDeleteRole(
    BuildContext context,
    UserManagementController controller,
    RoleDefinition role,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete the ${role.name} role?'),
        content: const Text(
          'Its permissions are removed for good. A role still held by staff '
          'cannot be deleted.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: AppButtonStyles.destructive(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete role'),
          ),
        ],
      ),
    );
    if (ok == true) await controller.deleteRole(role.id);
  }

  Future<void> _showBulkBadgeDialog(
    BuildContext context,
    UserManagementController controller,
  ) async {
    final missing = controller.staffWithoutBadge;
    if (missing.isEmpty) {
      AppToast.snackbar(
        'Nothing to Issue',
        'Every active staff member already has a badge.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    final names = missing.take(8).map((u) => u.name).join(', ');
    final more = missing.length > 8 ? ' and ${missing.length - 8} more' : '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Issue ${missing.length} badge${missing.length == 1 ? '' : 's'}?'),
        content: Text(
          'For active staff without a badge: $names$more.\n\nPrint them straight '
          'away. Their codes cannot be shown again.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Issue and print')),
        ],
      ),
    );
    if (ok != true) return;
    final issued = await controller.issueMissingBadges();
    if (issued.isEmpty || !context.mounted) return;
    await BadgePrintDialog.show(context, [
      for (final (user, badge) in issued) _printable(controller, user, badge),
    ]);
  }

  Future<void> _showRevokeBadgeDialog(
    BuildContext context,
    UserManagementController controller,
    UserProfile user,
    String badgeNo,
  ) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: Text('Revoke $badgeNo?'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${user.name} will not be able to sign in with this card. '
                  'Their PIN stays; issue a new badge when they need one.',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: reasonCtrl,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Reason',
                    hintText: 'Lost, left the mission, damaged…',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
              onPressed: reasonCtrl.text.trim().isEmpty
                  ? null
                  : () => Navigator.of(ctx).pop(reasonCtrl.text.trim()),
              child: const Text('Revoke'),
            ),
          ],
        ),
      ),
    );
    reasonCtrl.dispose();
    if (reason == null) return;
    await controller.revokeBadge(user, reason);
  }

  Future<void> _showResetPinDialog(
    BuildContext context,
    UserManagementController controller,
    UserProfile user,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Issue a temporary PIN?'),
        content: Text(
          '${user.name}\'s current PIN stops working. They sign in with the '
          'temporary one and then choose their own.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Issue PIN')),
        ],
      ),
    );
    if (ok != true) return;
    final pin = await controller.resetPin(user);
    if (pin == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('Temporary PIN for ${user.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SelectableText(
              pin.split('').join(' '),
              style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold, letterSpacing: 4),
            ),
            const SizedBox(height: 12),
            const Text(
              'Give it to them in person. It is shown only once.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Done')),
        ],
      ),
    );
  }

  Widget _buildRoleBadge(String displayName) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF0D9488).withValues(alpha: 0.25)),
      ),
      child: Text(
        displayName,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Color(0xFF0D9488),
        ),
      ),
    );
  }

  // --- Audit Log Tab View ---

  static const Map<String, Color> _auditActionColors = {
    'create': Color(0xFF16A34A),
    'update': Color(0xFF2563EB),
    'archive': Color(0xFFEA580C),
    'reactivate': Color(0xFF0D9488),
    'delete': Color(0xFFDC2626),
  };

  Widget _buildAuditLogView(
    BuildContext context,
    UserManagementController controller,
    bool isDark,
  ) {
    return Obx(() {
      final list = controller.filteredAuditEvents;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.scrollText, color: Color(0xFF0D9488)),
              const SizedBox(width: 10),
              Text(
                'Administrative Audit Trail',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Staff accounts, wards, theaters and clinics. Recorded by the '
                  'database and read-only.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton.icon(
                onPressed: controller.fetchAuditEvents,
                icon: const Icon(LucideIcons.refreshCw, size: 15),
                label: const Text('Refresh'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildAuditFilterBar(context, controller, isDark),
          const SizedBox(height: 16),
          if (controller.isAuditLoading.value)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(48.0),
                child: CircularProgressIndicator(),
              ),
            )
          else if (list.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(48),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : Colors.grey.shade200,
                ),
              ),
              child: Column(
                children: [
                  Icon(LucideIcons.fileSearch, size: 48, color: Colors.grey.shade400),
                  const SizedBox(height: 12),
                  Text(
                    controller.auditEvents.isEmpty
                        ? 'No audit events recorded yet'
                        : 'No audit events match the selected filters',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 16),
                  ),
                ],
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : Colors.grey.shade200,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(
                      isDark ? const Color(0xFF0F172A) : Colors.grey.shade50,
                    ),
                    columns: const [
                      DataColumn(label: Text('When')),
                      DataColumn(label: Text('Record')),
                      DataColumn(label: Text('Action')),
                      DataColumn(label: Text('By')),
                      DataColumn(label: Text('Reason')),
                      DataColumn(label: Text('Changes')),
                    ],
                    rows: list.map((event) {
                      final color = _auditActionColors[event.action] ??
                          Colors.grey.shade600;
                      return DataRow(
                        cells: [
                          DataCell(
                            Text(
                              DateFormat('d MMM yyyy, HH:mm')
                                  .format(event.occurredAt),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          DataCell(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  event.entityLabel,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  _resolveEntityName(event.entityType, event.entityId,
                                      controller),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          DataCell(
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: color.withValues(alpha: 0.4)),
                              ),
                              child: Text(
                                event.action,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: color,
                                ),
                              ),
                            ),
                          ),
                          DataCell(
                            Text(
                              event.userName.isNotEmpty
                                  ? event.userName
                                  : (event.userId.isNotEmpty ? event.userId : 'System'),
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          DataCell(
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 240),
                              child: Text(
                                event.reason ?? '—',
                                style: const TextStyle(fontSize: 12),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          DataCell(
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 300),
                              child: Text(
                                event.changeSummaries.isEmpty
                                    ? '—'
                                    : event.changeSummaries.join(',  '),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey.shade600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }

  /// Staff rows carry a profile id; show the person's name when we have it
  /// cached, falling back to a shortened id for master-data rows.
  String _resolveEntityName(
    String entityType,
    String entityId,
    UserManagementController controller,
  ) {
    if (entityType == 'profiles') {
      final match = controller.users.firstWhereOrNull((u) => u.uid == entityId);
      if (match != null) return match.name;
    }
    return entityId.length > 12 ? '${entityId.substring(0, 8)}…' : entityId;
  }

  Widget _buildAuditFilterBar(
    BuildContext context,
    UserManagementController controller,
    bool isDark,
  ) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            onChanged: (v) => controller.auditSearch.value = v,
            decoration: InputDecoration(
              hintText: 'Search by staff member, action, or reason…',
              prefixIcon: const Icon(LucideIcons.search, size: 18),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        DropdownButton<String?>(
          value: controller.auditEntityFilter.value,
          hint: const Text('All Records'),
          underline: const SizedBox.shrink(),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('All Records'),
            ),
            ...controller.auditEntityTypes.map(
              (t) => DropdownMenuItem<String?>(
                value: t,
                child: Text(_entityTypeLabel(t)),
              ),
            ),
          ],
          onChanged: (v) => controller.auditEntityFilter.value = v,
        ),
        const SizedBox(width: 12),
        DropdownButton<String?>(
          value: controller.auditActionFilter.value,
          hint: const Text('All Actions'),
          underline: const SizedBox.shrink(),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('All Actions'),
            ),
            ...controller.auditActions.map(
              (a) => DropdownMenuItem<String?>(value: a, child: Text(a)),
            ),
          ],
          onChanged: (v) => controller.auditActionFilter.value = v,
        ),
      ],
    );
  }

  String _entityTypeLabel(String entityType) {
    switch (entityType) {
      case 'profiles':
        return 'Staff Accounts';
      case 'wards':
        return 'Wards';
      case 'operation_theaters':
        return 'Operation Theaters';
      case 'outpatient_clinics':
        return 'Outpatient Clinics';
      case 'staff_credentials':
        return 'Badges & PINs';
      default:
        return entityType;
    }
  }

  // --- Roles & Permissions Tab View ---

  Widget _buildRolesManagementView(
    BuildContext context,
    UserManagementController controller,
    bool isDark,
  ) {
    return Obx(() {
      if (controller.isRolesLoading.value) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(48.0),
            child: CircularProgressIndicator(),
          ),
        );
      }

      final roles = controller.roles;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Dynamic Hospital Roles',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : Colors.grey.shade900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Configure granular capabilities per role. Custom roles can be tailored for specialized field deployments.',
            style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
          ),
          const SizedBox(height: 16),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              // A ratio fixes the height from the width; the text grows.
              childAspectRatio: 1.6 / AppDimensions.textFactor(context),
            ),
            itemCount: roles.length,
            itemBuilder: (ctx, index) {
              final role = roles[index];
              final staffAssigned = controller.users.where((u) => u.role == role.id).length;

              return Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : Colors.grey.shade200,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            role.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (role.isSystem)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'SYSTEM',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Colors.blue.shade700,
                              ),
                            ),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.purple.shade50,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'CUSTOM',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Colors.purple.shade700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Text(
                        role.description ?? 'No description provided',
                        style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${role.id == AppRoles.admin ? 'All' : role.permissions.length} Permissions',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              '$staffAssigned staff member(s)',
                              style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(LucideIcons.sliders, size: 16),
                              tooltip: 'Configure Permissions',
                              onPressed: () => _showAddEditRoleDialog(
                                context,
                                controller,
                                existingRole: role,
                              ),
                            ),
                            if (!role.isSystem)
                              IconButton(
                                icon: Icon(LucideIcons.trash2, size: 16, color: Colors.red.shade600),
                                tooltip: 'Delete Role',
                                onPressed: () => _confirmDeleteRole(context, controller, role),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      );
    });
  }

  // --- Add/Edit User Dialog with Dynamic Roles ---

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

    // Default to existing role, or first available role
    String selectedRole = existingUser?.role ??
        (controller.roles.isNotEmpty ? controller.roles.first.id : 'doctor');
    bool isActive = existingUser?.isActive ?? true;

    final patientCtrl = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>()
        : null;
    final allWards = patientCtrl?.wards ?? [];
    List<String> selectedWardIds =
        List<String>.from(existingUser?.assignedWardIds ?? []);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(
                isEditing ? LucideIcons.pencil : LucideIcons.userPlus,
                color: const Color(0xFF0D9488),
              ),
              const SizedBox(width: 10),
              Text(isEditing ? 'Edit Staff User' : 'Add New Staff User'),
            ],
          ),
          content: SizedBox(
            width: 460,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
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
                        hintText: 'user@fieldhospital.local',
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
                    DropdownButtonFormField<String>(
                      value: controller.roles.any((r) => r.id == selectedRole)
                          ? selectedRole
                          : (controller.roles.isNotEmpty ? controller.roles.first.id : null),
                      decoration: const InputDecoration(
                        labelText: 'Assigned Role',
                        prefixIcon: Icon(LucideIcons.shield, size: 18),
                      ),
                      items: controller.roles
                          .map(
                            (r) => DropdownMenuItem(
                              value: r.id,
                              child: Text(r.name),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => selectedRole = val);
                        }
                      },
                    ),
                    if (allWards.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Row(
                          children: [
                            const Icon(LucideIcons.hotel, size: 16, color: Color(0xFF0D9488)),
                            const SizedBox(width: 6),
                            Text(
                              'Assigned Inpatient Wards',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Theme.of(context).dividerColor.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: allWards.map((ward) {
                            final isAssigned = selectedWardIds.contains(ward.id);
                            return FilterChip(
                              label: Text('${ward.name} (${ward.code})'),
                              selected: isAssigned,
                              color: AppChip.fill(context, selected: const Color(0xFF0D9488).withValues(alpha: 0.2)),
                              checkmarkColor: const Color(0xFF0D9488),
                              onSelected: (selected) {
                                setState(() {
                                  if (selected) {
                                    selectedWardIds.add(ward.id);
                                  } else {
                                    selectedWardIds.remove(ward.id);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SwitchListTile(
                      title: const Text('Account Active'),
                      subtitle: Text(
                        isActive
                            ? 'User can authenticate and perform assigned duties'
                            : 'Account is disabled; user cannot log in',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                      value: isActive,
                      activeColor: const Color(0xFF0D9488),
                      onChanged: (v) => setState(() => isActive = v),
                      contentPadding: EdgeInsets.zero,
                    ),
                    if (isEditing) ...[
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: reasonCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Reason for Modification (Audit Log)',
                          hintText: 'e.g. Promoted to Senior Clinician',
                          prefixIcon: Icon(LucideIcons.fileText, size: 18),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0D9488)),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                Navigator.of(ctx).pop();

                if (isEditing) {
                  final updated = existingUser.copyWith(
                    name: nameCtrl.text.trim(),
                    email: emailCtrl.text.trim(),
                    role: selectedRole,
                    isActive: isActive,
                    assignedWardIds: selectedWardIds,
                  );
                  await controller.updateUser(
                    updated,
                    reason: reasonCtrl.text.trim().isNotEmpty ? reasonCtrl.text.trim() : null,
                  );
                } else {
                  await controller.createUser(
                    name: nameCtrl.text.trim(),
                    email: emailCtrl.text.trim(),
                    password: passwordCtrl.text,
                    role: selectedRole,
                    isActive: isActive,
                    assignedWardIds: selectedWardIds,
                  );
                }
              },
              child: Text(isEditing ? 'Save Changes' : 'Create User'),
            ),
          ],
        ),
      ),
    );
  }

  // --- Add/Edit Dynamic Role Dialog with Categorized Permissions ---

  void _showAddEditRoleDialog(
    BuildContext context,
    UserManagementController controller, {
    RoleDefinition? existingRole,
  }) {
    final isEditing = existingRole != null;
    final formKey = GlobalKey<FormState>();
    final idCtrl = TextEditingController(text: existingRole?.id ?? '');
    final nameCtrl = TextEditingController(text: existingRole?.name ?? '');
    final descCtrl = TextEditingController(text: existingRole?.description ?? '');
    final selectedPermissions = Set<String>.from(existingRole?.permissions ?? []);

    final groupedPermissions = AppPermissions.groupedByCategory;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              const Icon(LucideIcons.shieldAlert, color: Color(0xFF0D9488)),
              const SizedBox(width: 10),
              Text(isEditing ? 'Configure Role: ${existingRole.name}' : 'Create Custom Hospital Role'),
            ],
          ),
          content: SizedBox(
            width: 640,
            height: 520,
            child: Form(
              key: formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (!isEditing)
                        Expanded(
                          child: TextFormField(
                            controller: idCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Role Code ID',
                              hintText: 'e.g. triageNurse',
                              prefixIcon: Icon(LucideIcons.tag, size: 16),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) return 'ID is required';
                              if (controller.roles.any((r) => r.id == v.trim())) {
                                return 'ID already in use';
                              }
                              return null;
                            },
                          ),
                        ),
                      if (!isEditing) const SizedBox(width: 14),
                      Expanded(
                        child: TextFormField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Role Title',
                            hintText: 'e.g. Triage Specialist',
                            prefixIcon: Icon(LucideIcons.type, size: 16),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Title is required' : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Role Description',
                      hintText: 'Operational scope and responsibilities',
                      prefixIcon: Icon(LucideIcons.fileText, size: 16),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Granted Capabilities & Permissions',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            if (selectedPermissions.length == AppPermissions.all.length) {
                              selectedPermissions.clear();
                            } else {
                              selectedPermissions.addAll(AppPermissions.all.map((p) => p.code));
                            }
                          });
                        },
                        child: Text(
                          selectedPermissions.length == AppPermissions.all.length
                              ? 'Deselect All'
                              : 'Select All',
                        ),
                      ),
                    ],
                  ),
                  const Divider(),
                  Expanded(
                    child: ListView(
                      children: groupedPermissions.entries.map((entry) {
                        final category = entry.key;
                        final items = entry.value;

                        return ExpansionTile(
                          title: Text(
                            category,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          subtitle: Text(
                            '${items.where((i) => selectedPermissions.contains(i.code)).length} of ${items.length} selected',
                            style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                          ),
                          initiallyExpanded: true,
                          children: items.map((perm) {
                            final checked = selectedPermissions.contains(perm.code);
                            return CheckboxListTile(
                              title: Text(perm.label, style: const TextStyle(fontSize: 13)),
                              subtitle: Text(perm.description, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                              value: checked,
                              dense: true,
                              activeColor: const Color(0xFF0D9488),
                              onChanged: (val) {
                                setState(() {
                                  if (val == true) {
                                    selectedPermissions.add(perm.code);
                                  } else {
                                    selectedPermissions.remove(perm.code);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF0D9488)),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                Navigator.of(ctx).pop();

                if (isEditing) {
                  final updatedRole = existingRole.copyWith(
                    name: nameCtrl.text.trim(),
                    description: descCtrl.text.trim(),
                    permissions: selectedPermissions.toList(),
                  );
                  await controller.updateRole(updatedRole);
                } else {
                  final newRole = RoleDefinition(
                    id: idCtrl.text.trim(),
                    name: nameCtrl.text.trim(),
                    description: descCtrl.text.trim(),
                    isSystem: false,
                    permissions: selectedPermissions.toList(),
                    createdAt: DateTime.now(),
                  );
                  await controller.createRole(newRole);
                }
              },
              child: Text(isEditing ? 'Save Role' : 'Create Role'),
            ),
          ],
        ),
      ),
    );
  }

  void _showToggleStatusDialog(
    BuildContext context,
    UserManagementController controller,
    UserProfile user,
  ) {
    final reasonCtrl = TextEditingController();
    final actionName = user.isActive ? 'Disable' : 'Reactivate';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$actionName Account: ${user.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              user.isActive
                  ? 'Disabling this account prevents the user from logging in. All historical audit logs and authored records will remain preserved.'
                  : 'Reactivating will restore full access according to their assigned role.',
            ),
            const SizedBox(height: 14),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Reason for Action (Audit Trail)',
                hintText: 'e.g. Rotated off deployment or shift change',
                prefixIcon: Icon(LucideIcons.messageSquare, size: 16),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: user.isActive ? Colors.orange.shade800 : const Color(0xFF0D9488),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              controller.toggleUserStatus(
                user.uid,
                user.isActive,
                reason: reasonCtrl.text.trim().isNotEmpty ? reasonCtrl.text.trim() : null,
              );
            },
            child: Text(actionName),
          ),
        ],
      ),
    );
  }

  void _showDeleteConfirmDialog(
    BuildContext context,
    UserManagementController controller,
    UserProfile user,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete Staff Profile: ${user.name}'),
        content: const Text(
          'Are you sure you want to delete this staff profile? This cannot be undone. To retain history, consider disabling the account instead.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () {
              Navigator.of(ctx).pop();
              controller.deleteUser(user.uid);
            },
            child: const Text('Delete Profile'),
          ),
        ],
      ),
    );
  }

  Widget _buildAccessDeniedView(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(48.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(LucideIcons.shieldAlert, size: 64, color: Colors.red.shade400),
            const SizedBox(height: 16),
            const Text(
              'Administrator Access Required',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              'Only hospital system administrators are authorized to manage user accounts and security roles.',
              style: TextStyle(color: Colors.grey.shade600),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
