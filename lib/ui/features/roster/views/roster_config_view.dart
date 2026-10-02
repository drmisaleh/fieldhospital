import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/roster_models.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/roster_repository.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/roster_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

const _accent = Color(0xFF0D9488);
const _danger = Color(0xFFEF4444);

/// The roster's vocabulary: departments, duty roles, and what each department
/// normally staffs.
///
/// Kept separate from the roster screens on purpose. Editing a template changes
/// every roster built from it afterwards, which is a different kind of decision
/// from filling in this week's shifts — and it is gated on its own permission.
class RosterConfigView extends StatefulWidget {
  const RosterConfigView({super.key});

  @override
  State<RosterConfigView> createState() => _RosterConfigViewState();
}

class _RosterConfigViewState extends State<RosterConfigView> {
  late final RosterController controller;
  final RxInt _tab = 0.obs;

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<RosterController>()
        ? Get.find<RosterController>()
        : Get.put(
            RosterController(
              RosterRepository(Get.find<DatabaseService>()),
              Get.find<AuthRepository>(),
            ),
            permanent: true,
          );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF020617) : const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(LucideIcons.settings2, size: 26, color: _accent),
                const SizedBox(width: 10),
                Text(
                  'Roster Configuration',
                  style: theme.textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.bold, fontSize: 22),
                ),
              ]),
              const SizedBox(height: 4),
              Text(
                'Departments, duty roles, and the roles each department '
                'normally staffs',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              Obx(() => Container(
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF1E293B)
                          : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : Colors.grey.shade300,
                      ),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      _tabButton(0, 'Departments', LucideIcons.building2),
                      const SizedBox(width: 4),
                      _tabButton(1, 'Duty Roles', LucideIcons.idCard),
                      const SizedBox(width: 4),
                      _tabButton(2, 'Templates', LucideIcons.layoutTemplate),
                    ]),
                  )),
              const SizedBox(height: 18),
              Expanded(child: Obx(() => switch (_tab.value) {
                    0 => _DepartmentsTab(controller: controller),
                    1 => _DutyRolesTab(controller: controller),
                    _ => _TemplatesTab(controller: controller),
                  })),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabButton(int index, String title, IconData icon) {
    final selected = _tab.value == index;
    return InkWell(
      onTap: () => _tab.value = index,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? _accent : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: selected ? Colors.white : Colors.grey),
          const SizedBox(width: 8),
          Text(title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : Colors.grey.shade600,
              )),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class _DepartmentsTab extends StatelessWidget {
  final RosterController controller;

  const _DepartmentsTab({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (controller.canConfigure)
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => _edit(context, null),
            icon: const Icon(LucideIcons.plus, size: 15),
            label: const Text('New Department'),
            style: FilledButton.styleFrom(backgroundColor: _accent),
          ),
        ),
      const SizedBox(height: 12),
      Expanded(child: Obx(() {
        final rows = controller.departments;
        if (rows.isEmpty) {
          return const Center(child: Text('No departments configured.'));
        }
        return ListView.separated(
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final d = rows[i];
            final roleCount = controller.templateFor(d.id).length;
            return _Card(
              child: Row(children: [
                Icon(LucideIcons.building2,
                    size: 18,
                    color: d.isActive ? _accent : Colors.grey),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Text(d.name,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600)),
                        if (!d.isActive)
                          const Padding(
                            padding: EdgeInsets.only(left: 8),
                            child: Text('Archived',
                                style: TextStyle(
                                    fontSize: 11, color: Colors.grey)),
                          ),
                      ]),
                      const SizedBox(height: 2),
                      Text(
                        '${d.code} · ${d.kind.displayName} · '
                        '$roleCount template role${roleCount == 1 ? '' : 's'}'
                        '${d.unitType != null ? ' · linked to a ${d.unitType!.replaceAll('_', ' ')}' : ''}',
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                if (controller.canConfigure) ...[
                  IconButton(
                    icon: const Icon(LucideIcons.pencil, size: 15),
                    onPressed: () => _edit(context, d),
                  ),
                  if (d.isActive)
                    IconButton(
                      tooltip: 'Archive',
                      icon: const Icon(LucideIcons.archive, size: 15),
                      color: _danger,
                      onPressed: () => controller.archiveDepartment(d.id),
                    ),
                ],
              ]),
            );
          },
        );
      })),
    ]);
  }

  Future<void> _edit(BuildContext context, Department? existing) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    var kind = existing?.kind ?? DepartmentKind.other;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(existing == null ? 'New Department' : 'Edit Department'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: codeCtrl,
                decoration: const InputDecoration(labelText: 'Code'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<DepartmentKind>(
                initialValue: kind,
                decoration: const InputDecoration(labelText: 'Kind'),
                items: DepartmentKind.values
                    .map((k) => DropdownMenuItem(
                        value: k, child: Text(k.displayName)))
                    .toList(),
                onChanged: (v) => setState(() => kind = v ?? kind),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(backgroundColor: _accent),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) return;
    final name = nameCtrl.text.trim();
    final code = codeCtrl.text.trim();
    if (name.isEmpty || code.isEmpty) return;

    if (existing == null) {
      await controller.addDepartment(Department(
        id: '',
        name: name,
        code: code,
        kind: kind,
        sortOrder: controller.departments.length * 10,
        createdAt: DateTime.now(),
      ));
    } else {
      await controller.updateDepartment(
          existing.copyWith(name: name, code: code, kind: kind));
    }
  }
}

// ---------------------------------------------------------------------------

class _DutyRolesTab extends StatelessWidget {
  final RosterController controller;

  const _DutyRolesTab({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (controller.canConfigure)
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => _edit(context, null),
            icon: const Icon(LucideIcons.plus, size: 15),
            label: const Text('New Duty Role'),
            style: FilledButton.styleFrom(backgroundColor: _accent),
          ),
        ),
      const SizedBox(height: 12),
      Expanded(child: Obx(() {
        final rows = controller.dutyRoles;
        if (rows.isEmpty) {
          return const Center(child: Text('No duty roles configured.'));
        }
        return ListView.separated(
          itemCount: rows.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final r = rows[i];
            return _Card(
              child: Row(children: [
                Icon(LucideIcons.idCard,
                    size: 18, color: r.isActive ? _accent : Colors.grey),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.name,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                      if (r.description != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(r.description!,
                              style: const TextStyle(
                                  fontSize: 11.5, color: Colors.grey)),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        r.eligibleRoleIds.isEmpty
                            ? 'Open to any active staff member'
                            : 'Eligible: ${r.eligibleRoleIds.join(', ')}',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                if (controller.canConfigure) ...[
                  IconButton(
                    icon: const Icon(LucideIcons.pencil, size: 15),
                    onPressed: () => _edit(context, r),
                  ),
                  if (r.isActive)
                    IconButton(
                      tooltip: 'Archive',
                      icon: const Icon(LucideIcons.archive, size: 15),
                      color: _danger,
                      onPressed: () => controller.archiveDutyRole(r.id),
                    ),
                ],
              ]),
            );
          },
        );
      })),
    ]);
  }

  Future<void> _edit(BuildContext context, DutyRole? existing) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final selected = <String>{...(existing?.eligibleRoleIds ?? const [])};

    // Eligibility is expressed in terms of the RBAC roles that already exist,
    // so the picker offers exactly those rather than free text.
    final rbacRoles = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().rolesMap.values.toList()
        : const [];

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(existing == null ? 'New Duty Role' : 'Edit Duty Role'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Name', hintText: 'e.g. Scrub Nurse'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 16),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Eligible staff roles',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 4),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Leave empty to allow any active staff member.',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: rbacRoles.map((role) {
                    final on = selected.contains(role.id);
                    return FilterChip(
                      selected: on,
                      label: Text(role.name,
                          style: const TextStyle(fontSize: 11.5)),
                      color: AppChip.fill(context, selected: _accent),
                      labelStyle:
                          TextStyle(color: on ? Colors.white : null),
                      onSelected: (v) => setState(() {
                        v ? selected.add(role.id) : selected.remove(role.id);
                      }),
                    );
                  }).toList(),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(backgroundColor: _accent),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved != true) return;
    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final description =
        descCtrl.text.trim().isEmpty ? null : descCtrl.text.trim();

    if (existing == null) {
      await controller.addDutyRole(DutyRole(
        id: '',
        name: name,
        description: description,
        eligibleRoleIds: selected.toList(),
        createdAt: DateTime.now(),
      ));
    } else {
      await controller.updateDutyRole(existing.copyWith(
        name: name,
        description: description,
        eligibleRoleIds: selected.toList(),
      ));
    }
  }
}

// ---------------------------------------------------------------------------

/// What each department normally staffs. Editing here shapes future rosters;
/// rosters already created keep whatever they were built with.
class _TemplatesTab extends StatefulWidget {
  final RosterController controller;

  const _TemplatesTab({required this.controller});

  @override
  State<_TemplatesTab> createState() => _TemplatesTabState();
}

class _TemplatesTabState extends State<_TemplatesTab> {
  String? _departmentId;

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;

    return Obx(() {
      final departments =
          controller.departments.where((d) => d.isActive).toList();
      if (departments.isEmpty) {
        return const Center(child: Text('Add a department first.'));
      }
      final selectedId = _departmentId ?? departments.first.id;
      final template = controller.templateFor(selectedId);

      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          SizedBox(
            width: 280,
            child: DropdownButtonFormField<String>(
              initialValue: selectedId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Department',
                isDense: true,
              ),
              items: departments
                  .map((d) =>
                      DropdownMenuItem(value: d.id, child: Text(d.name)))
                  .toList(),
              onChanged: (v) => setState(() => _departmentId = v),
            ),
          ),
          const SizedBox(width: 12),
          if (controller.canConfigure)
            FilledButton.icon(
              onPressed: () => _addRole(context, selectedId),
              icon: const Icon(LucideIcons.plus, size: 15),
              label: const Text('Add Role'),
              style: FilledButton.styleFrom(backgroundColor: _accent),
            ),
        ]),
        const SizedBox(height: 8),
        Text(
          'Rosters created after a change use the new template. Existing '
          'rosters are not altered.',
          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: template.isEmpty
              ? const Center(
                  child: Text('This department has no template roles yet.'))
              : ListView.separated(
                  itemCount: template.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final row = template[i];
                    final role = controller.dutyRoleById(row.dutyRoleId);
                    return _Card(
                      child: Row(children: [
                        Expanded(
                          child: Text(role?.name ?? 'Unknown role',
                              style: const TextStyle(
                                  fontSize: 14, fontWeight: FontWeight.w600)),
                        ),
                        _Toggle(
                          label: 'Required',
                          value: row.isRequired,
                          enabled: controller.canConfigure,
                          onChanged: (v) => controller.updateDepartmentRole(
                              row.copyWith(isRequired: v)),
                        ),
                        const SizedBox(width: 16),
                        _Toggle(
                          label: 'Multiple',
                          value: row.allowMultiple,
                          enabled: controller.canConfigure,
                          onChanged: (v) => controller.updateDepartmentRole(
                              row.copyWith(allowMultiple: v, minStaff: v ? row.minStaff : 1)),
                        ),
                        if (row.allowMultiple) ...[
                          const SizedBox(width: 16),
                          SizedBox(
                            width: 92,
                            child: Row(children: [
                              const Text('Min',
                                  style: TextStyle(
                                      fontSize: 11, color: Colors.grey)),
                              IconButton(
                                icon: const Icon(LucideIcons.minus, size: 13),
                                visualDensity: VisualDensity.compact,
                                onPressed: (!controller.canConfigure ||
                                        row.minStaff <= 1)
                                    ? null
                                    : () => controller.updateDepartmentRole(
                                        row.copyWith(
                                            minStaff: row.minStaff - 1)),
                              ),
                              Text('${row.minStaff}',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600)),
                              IconButton(
                                icon: const Icon(LucideIcons.plus, size: 13),
                                visualDensity: VisualDensity.compact,
                                onPressed: !controller.canConfigure
                                    ? null
                                    : () => controller.updateDepartmentRole(
                                        row.copyWith(
                                            minStaff: row.minStaff + 1)),
                              ),
                            ]),
                          ),
                        ],
                        if (controller.canConfigure)
                          IconButton(
                            tooltip: 'Remove from template',
                            icon: const Icon(LucideIcons.trash2, size: 15),
                            color: _danger,
                            onPressed: () =>
                                controller.deleteDepartmentRole(row.id),
                          ),
                      ]),
                    );
                  },
                ),
        ),
      ]);
    });
  }

  Future<void> _addRole(BuildContext context, String departmentId) async {
    final controller = widget.controller;
    final present =
        controller.templateFor(departmentId).map((t) => t.dutyRoleId).toSet();
    final available = controller.dutyRoles
        .where((r) => r.isActive && !present.contains(r.id))
        .toList();
    if (available.isEmpty) {
      AppToast.snackbar('Nothing to add',
          'Every duty role is already in this department\'s template.',
          snackPosition: SnackPosition.BOTTOM);
      return;
    }
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add Template Role'),
        children: available
            .map((r) => SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(r.id),
                  child: Text(r.name),
                ))
            .toList(),
      ),
    );
    if (picked == null) return;
    await controller.addDepartmentRole(DepartmentRole(
      id: '',
      departmentId: departmentId,
      dutyRoleId: picked,
      sortOrder: present.length,
    ));
  }
}

// ---------------------------------------------------------------------------

class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
        ),
      ),
      child: child,
    );
  }
}

class _Toggle extends StatelessWidget {
  final String label;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _Toggle({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
      const SizedBox(width: 4),
      Switch(
        value: value,
        activeThumbColor: _accent,
        onChanged: enabled ? onChanged : null,
      ),
    ]);
  }
}
