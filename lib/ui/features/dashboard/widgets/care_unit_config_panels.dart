import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/er_room.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/service_line.dart';
import '../../../../data/models/ward.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import 'master_data_audit_dialog.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/services/clinical_plan_templates.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

// Settings panels for the care-unit master data that is not a ward, clinic or
// theatre: service lines (Maternity…) and ER rooms (Red, Yellow…). Both are
// rows an admin creates; nothing here names a particular line or room.

/// Colours offered for a service line or room, as '#RRGGBB'.
const List<String> careUnitPalette = [
  '#DB2777', // pink
  '#EF4444', // red
  '#F59E0B', // amber
  '#10B981', // green
  '#0D9488', // teal
  '#2563EB', // blue
  '#8B5CF6', // violet
  '#64748B', // slate
];

/// A small coloured chip naming a service line, for unit rows and cards.
class ServiceLineChip extends StatelessWidget {
  final ServiceLine line;
  const ServiceLineChip({super.key, required this.line});

  @override
  Widget build(BuildContext context) {
    final color = line.displayColor ?? const Color(0xFF0D9488);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color, width: 0.8),
      ),
      child: Text(
        line.name,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }
}

/// [ServiceLineChip] for a line known only by id; nothing when it is unknown.
class ServiceLineChipById extends StatelessWidget {
  final String id;
  const ServiceLineChipById({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final line = Get.find<PatientController>().serviceLineById(id);
      return line == null ? const SizedBox.shrink() : ServiceLineChip(line: line);
    });
  }
}

/// The ER room an encounter is in, as a small chip; nothing when unknown.
class ErRoomChipById extends StatelessWidget {
  final String id;
  const ErRoomChipById({super.key, required this.id});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final room = Get.find<PatientController>().erRoomById(id);
      if (room == null) return const SizedBox.shrink();
      final color = room.displayColor ?? const Color(0xFF64748B);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.doorOpen, size: 11, color: color),
            const SizedBox(width: 4),
            Text(room.name, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      );
    });
  }
}

/// The team that owns an encounter's patient, flagged when the bed is on a
/// ward outside the team's own (an outlier). Nothing for a general patient.
class CareTeamChip extends StatelessWidget {
  final ClinicalService encounter;
  const CareTeamChip({super.key, required this.encounter});

  @override
  Widget build(BuildContext context) {
    if (encounter.serviceLineId == null) return const SizedBox.shrink();
    return Obx(() {
      final line = Get.find<PatientController>().serviceLineById(encounter.serviceLineId);
      if (line == null) return const SizedBox.shrink();
      if (!encounter.isOutlier) return ServiceLineChip(line: line);
      final color = line.displayColor ?? const Color(0xFF0D9488);
      return Tooltip(
        message: '${line.name} patient on a ward outside ${line.name}',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.amber.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color, width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.arrowRightLeft, size: 11, color: color),
              const SizedBox(width: 4),
              Text(
                '${line.name} • outlier',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _InfoChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.blueGrey.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: Colors.blueGrey),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 10, color: Colors.blueGrey)),
        ],
      ),
    );
  }
}

/// A ward's care-unit facts for its settings row: owning line, gender
/// restriction and overflow wards. Nothing for a general mixed ward.
class WardCareUnitSummary extends StatelessWidget {
  final Ward ward;
  const WardCareUnitSummary({super.key, required this.ward});

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PatientController>();
    final line = ctrl.serviceLineById(ward.serviceLineId);
    final overflow = [
      for (final id in ward.overflowWardIds)
        ctrl.wards.firstWhereOrNull((w) => w.id == id)?.name ?? 'Unknown ward',
    ];
    final restriction = ward.genderRestriction;
    if (line == null && restriction == null && overflow.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (line != null) ServiceLineChip(line: line),
          if (restriction != null)
            _InfoChip(icon: LucideIcons.user, label: '${restriction.displayName} only'),
          if (overflow.isNotEmpty)
            _InfoChip(icon: LucideIcons.arrowRightLeft, label: 'Overflow → ${overflow.join(', ')}'),
        ],
      ),
    );
  }
}

/// Picks a service line or none ('General'). Archived lines are offered only
/// when already selected, so an existing link is never silently dropped.
class ServiceLineDropdown extends StatelessWidget {
  final List<ServiceLine> lines;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String label;

  const ServiceLineDropdown({
    super.key,
    required this.lines,
    required this.value,
    required this.onChanged,
    this.label = 'Service Line',
  });

  @override
  Widget build(BuildContext context) {
    final offered = lines.where((l) => l.isActive || l.id == value).toList();
    final current = offered.any((l) => l.id == value) ? value : null;
    return DropdownButtonFormField<String?>(
      initialValue: current,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(LucideIcons.layers, size: 16),
        helperText: 'Leave as General for a unit any patient may use.',
      ),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('General (no service line)')),
        for (final l in offered)
          DropdownMenuItem<String?>(
            value: l.id,
            child: Text(l.isActive ? l.name : '${l.name} (archived)'),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

class _PaletteField extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  final String noneLabel;

  const _PaletteField({required this.value, required this.onChanged, required this.noneLabel});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ChoiceChip(
          label: Text(noneLabel, style: const TextStyle(fontSize: 12)),
          selected: value == null,
          onSelected: (_) => onChanged(null),
        ),
        for (final hex in careUnitPalette)
          Tooltip(
            message: hex,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => onChanged(hex),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: parseHexColor(hex),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: value?.toUpperCase() == hex ? Colors.black87 : Colors.transparent,
                    width: 2.5,
                  ),
                ),
                child: value?.toUpperCase() == hex
                    ? const Icon(Icons.check, size: 16, color: Colors.white)
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}

/// The shared card frame, header and admin lock of a settings panel.
class _ConfigPanelFrame extends StatelessWidget {
  final String title;
  final String subtitle;
  final String addLabel;
  final String lockedMessage;
  final VoidCallback onAdd;
  final Widget Function() body;

  const _ConfigPanelFrame({
    required this.title,
    required this.subtitle,
    required this.addLabel,
    required this.lockedMessage,
    required this.onAdd,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final authCtrl = Get.find<AuthController>();

    return Obx(() {
      final isAdmin = authCtrl.user.value?.isAdmin == true;

      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(subtitle, style: const TextStyle(fontSize: 13, color: Colors.grey)),
                    ],
                  ),
                ),
                if (isAdmin)
                  ElevatedButton.icon(
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: Text(addLabel, style: const TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    ),
                    onPressed: onAdd,
                  ),
              ],
            ),
            const Divider(height: 32),
            if (!isAdmin)
              Row(
                children: [
                  const Icon(LucideIcons.lock, size: 16, color: Colors.grey),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      lockedMessage,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.grey,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              )
            else
              body(),
          ],
        ),
      );
    });
  }
}

/// One row of a panel: colour dot, name, status, subtitle and admin actions.
class _UnitRow extends StatelessWidget {
  final Color? color;
  final String name;
  final bool isActive;
  final List<Widget> badges;
  final String subtitle;
  final VoidCallback onHistory;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;

  const _UnitRow({
    super.key,
    required this.color,
    required this.name,
    required this.isActive,
    required this.badges,
    required this.subtitle,
    required this.onHistory,
    required this.onEdit,
    required this.onToggleActive,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: isActive ? (color ?? Colors.grey) : Colors.grey.shade400,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: isActive ? null : Colors.grey,
                      decoration: isActive ? null : TextDecoration.lineThrough,
                    ),
                  ),
                  _StatusBadge(isActive: isActive),
                  ...badges,
                ],
              ),
              const SizedBox(height: 4),
              Text(subtitle, style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Audit History',
          icon: const Icon(LucideIcons.history, size: 16, color: Colors.indigo),
          onPressed: onHistory,
        ),
        IconButton(
          tooltip: 'Edit',
          icon: const Icon(LucideIcons.edit2, size: 16, color: Colors.blue),
          onPressed: onEdit,
        ),
        IconButton(
          tooltip: isActive ? 'Archive' : 'Reactivate',
          icon: Icon(
            isActive ? LucideIcons.archive : LucideIcons.archiveRestore,
            size: 16,
            color: isActive ? Colors.orange : Colors.teal,
          ),
          onPressed: onToggleActive,
        ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final bool isActive;
  const _StatusBadge({required this.isActive});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isActive ? Colors.green.withValues(alpha: 0.12) : Colors.grey.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isActive ? Colors.green : Colors.grey, width: 0.8),
      ),
      child: Text(
        isActive ? 'Active' : 'Archived',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: isActive ? Colors.green.shade800 : Colors.grey.shade800,
        ),
      ),
    );
  }
}

Future<void> _confirmArchive(
  BuildContext context, {
  required String kind,
  required String name,
  required String consequence,
  required Future<void> Function(String reason) onConfirm,
}) {
  final reasonCtrl = TextEditingController();
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Archive $kind'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Archive "$name"? $consequence'),
          const SizedBox(height: 16),
          TextField(
            controller: reasonCtrl,
            decoration: const InputDecoration(labelText: 'Reason for Archiving (Optional)'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.orange.shade800),
          onPressed: () async {
            final reason = reasonCtrl.text.trim();
            await onConfirm(reason.isEmpty ? 'Archived via administrative action' : reason);
            if (context.mounted) Navigator.pop(context);
          },
          child: Text('Archive $kind', style: const TextStyle(color: Colors.white)),
        ),
      ],
    ),
  );
}

String? _requiredText(String? v) => v == null || v.trim().isEmpty ? 'Required' : null;

String? _optionalAge(String? v) {
  if (v == null || v.trim().isEmpty) return null;
  final n = int.tryParse(v.trim());
  return n == null || n < 0 || n > 130 ? 'Enter an age from 0 to 130' : null;
}

int? _parseOptionalInt(String text) => text.trim().isEmpty ? null : int.tryParse(text.trim());

// ===========================================================================
// Service lines
// ===========================================================================

class ServiceLineConfigPanel extends StatelessWidget {
  const ServiceLineConfigPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();

    return _ConfigPanelFrame(
      title: 'Service Lines',
      subtitle:
          'Clinical teams that own their own OPD clinics, ER rooms and wards — e.g. Maternity. '
          'Tag units with a line in their own settings below.',
      addLabel: 'Add Service Line',
      lockedMessage:
          'Service line configuration is locked. Contact a system administrator to manage service lines.',
      onAdd: () => _showServiceLineDialog(context, patientCtrl),
      body: () {
        final lines = patientCtrl.serviceLines.toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
        if (lines.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'No service lines configured. Every unit is general until you add one.',
              style: TextStyle(fontSize: 13, color: Colors.grey, fontStyle: FontStyle.italic),
            ),
          );
        }
        return Column(
          children: [
            for (var i = 0; i < lines.length; i++) ...[
              _serviceLineRow(context, patientCtrl, lines[i]),
              if (i < lines.length - 1) const Divider(height: 24),
            ],
          ],
        );
      },
    );
  }

  Widget _serviceLineRow(BuildContext context, PatientController ctrl, ServiceLine line) {
    final clinics = ctrl.outpatientClinics.where((c) => c.serviceLineId == line.id).length;
    final rooms = ctrl.erRooms.where((r) => r.serviceLineId == line.id).length;
    final wards = ctrl.wards.where((w) => w.serviceLineId == line.id).length;
    return _UnitRow(
      key: ValueKey(line.id),
      color: line.displayColor,
      name: line.name,
      isActive: line.isActive,
      badges: const [],
      subtitle: 'Code: ${line.code} • ${line.eligibilitySummary} • '
          '${line.capabilities.isEmpty ? '' : '${line.capabilitySummary} • '}'
          '$clinics clinic${clinics == 1 ? '' : 's'}, '
          '$rooms ER room${rooms == 1 ? '' : 's'}, '
          '$wards ward${wards == 1 ? '' : 's'}',
      onHistory: () => MasterDataAuditDialog.show(
        context,
        title: line.name,
        code: line.code,
        isActive: line.isActive,
        history: line.history,
      ),
      onEdit: () => _showServiceLineDialog(context, ctrl, existing: line),
      onToggleActive: line.isActive
          ? () => _confirmArchive(
                context,
                kind: 'Service Line',
                name: line.name,
                consequence:
                    'Its units stay tagged and past encounters keep it, but it will no longer be '
                    'suggested for new patients.',
                onConfirm: (reason) => ctrl.setServiceLineActive(line, false, reason: reason),
              )
          : () => ctrl.setServiceLineActive(line, true),
    );
  }

  void _showServiceLineDialog(
    BuildContext context,
    PatientController ctrl, {
    ServiceLine? existing,
  }) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final minAgeCtrl = TextEditingController(text: existing?.minAge?.toString() ?? '');
    final maxAgeCtrl = TextEditingController(text: existing?.maxAge?.toString() ?? '');
    final sortCtrl = TextEditingController(text: (existing?.sortOrder ?? 0).toString());
    final genders = <Gender>{...?existing?.eligibleGenders};
    final capabilities = <ClinicalModule>{...?existing?.capabilities};
    String? color = existing?.color;
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(existing == null ? 'Add Service Line' : 'Edit Service Line'),
          content: Form(
            key: formKey,
            child: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(labelText: 'Name * (e.g. Maternity)'),
                            validator: _requiredText,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: codeCtrl,
                            decoration: const InputDecoration(labelText: 'Code * (e.g. MAT)'),
                            validator: _requiredText,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const Text('Eligible patients', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 4),
                    const Text(
                      'Enforced: a patient of another gender cannot be put on this line. '
                      'Select none to allow anyone.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final g in Gender.values)
                          FilterChip(
                            label: Text(g.displayName),
                            selected: genders.contains(g),
                            onSelected: (on) => setState(() => on ? genders.add(g) : genders.remove(g)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: minAgeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Suggest from age'),
                            validator: _optionalAge,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: maxAgeCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Suggest up to age'),
                            validator: (v) {
                              final err = _optionalAge(v);
                              if (err != null) return err;
                              final min = _parseOptionalInt(minAgeCtrl.text);
                              final max = _parseOptionalInt(v ?? '');
                              return min != null && max != null && max < min
                                  ? 'Must not be below the lower age'
                                  : null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Advisory only: the age range decides when the line is suggested, '
                      'a clinician can still choose it outside the range.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 8),
                    const Text('Clinical modules',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 4),
                    const Text(
                      'A module adds its records, order sets and charts to every '
                      'encounter on this line. A chart can still add or drop one '
                      'on its own.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        // Switched-off modules only where the line already
                        // carries one, so it can be taken off.
                        for (final def in ClinicalModuleDefinition.all.where(
                            (d) => d.isOffered || capabilities.contains(d.module)))
                          FilterChip(
                            avatar: Icon(
                              def.icon,
                              size: 16,
                              color: capabilities.contains(def.module)
                                  ? def.accent
                                  : Colors.grey,
                            ),
                            label: Text(
                              '${def.displayName} • ${def.serviceScopeSummary}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            tooltip: '${def.description}\nScope: ${def.serviceScopeSummary}',
                            selected: capabilities.contains(def.module),
                            color: AppChip.fill(context, selected: def.accent.withValues(alpha: 0.18)),
                            side: BorderSide(
                              color: capabilities.contains(def.module)
                                  ? def.accent
                                  : def.accent.withValues(alpha: 0.35),
                            ),
                            onSelected: (on) => setState(() {
                              if (on) {
                                capabilities.add(def.module);
                              } else {
                                capabilities.remove(def.module);
                              }
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text('Colour', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    _PaletteField(
                      value: color,
                      noneLabel: 'Default',
                      onChanged: (c) => setState(() => color = c),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: sortCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Display order (lower first)'),
                      validator: (v) => int.tryParse(v?.trim() ?? '') == null ? 'Enter a number' : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setState(() => isSaving = true);
                      final minAge = _parseOptionalInt(minAgeCtrl.text);
                      final maxAge = _parseOptionalInt(maxAgeCtrl.text);
                      final base = existing ??
                          ServiceLine(id: '', name: '', code: '', createdAt: DateTime.now());
                      final line = base.copyWith(
                        name: nameCtrl.text.trim(),
                        code: codeCtrl.text.trim().toUpperCase(),
                        eligibleGenders: Gender.values.where(genders.contains).toList(),
                        minAge: minAge,
                        maxAge: maxAge,
                        color: color,
                        sortOrder: int.parse(sortCtrl.text.trim()),
                        // parseList keeps keys this build cannot show, so a
                        // module unknown here is not lost by saving the line.
                        capabilities: ClinicalModule.parseList(
                            ClinicalModule.toWire(capabilities)),
                        clearMinAge: minAge == null,
                        clearMaxAge: maxAge == null,
                        clearColor: color == null,
                      );
                      final saved = await ctrl.saveServiceLine(line);
                      if (!context.mounted) return;
                      if (saved) {
                        Navigator.pop(context);
                      } else {
                        setState(() => isSaving = false);
                      }
                    },
              child: Text(existing == null ? 'Create' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// ER rooms
// ===========================================================================

class ErRoomConfigPanel extends StatelessWidget {
  const ErRoomConfigPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();

    return _ConfigPanelFrame(
      title: 'Emergency Rooms',
      subtitle:
          'Rooms of the emergency department — e.g. Red, Yellow, Maternity ER. '
          'A room is where the patient waits; triage stays how sick they are.',
      addLabel: 'Add ER Room',
      lockedMessage:
          'ER room configuration is locked. Contact a system administrator to manage ER rooms.',
      onAdd: () => _showErRoomDialog(context, patientCtrl),
      body: () {
        final rooms = patientCtrl.erRooms.toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
        if (rooms.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text(
              'No ER rooms configured. The ER works as one room until you add some.',
              style: TextStyle(fontSize: 13, color: Colors.grey, fontStyle: FontStyle.italic),
            ),
          );
        }
        return Column(
          children: [
            for (var i = 0; i < rooms.length; i++) ...[
              _erRoomRow(context, patientCtrl, rooms[i]),
              if (i < rooms.length - 1) const Divider(height: 24),
            ],
          ],
        );
      },
    );
  }

  Widget _erRoomRow(BuildContext context, PatientController ctrl, ErRoom room) {
    final line = ctrl.serviceLineById(room.serviceLineId);
    final parts = <String>[
      'Code: ${room.code}',
      room.capacity > 0 ? 'Capacity: ${room.capacity}' : 'No fixed capacity',
      if (room.defaultTriage != null) 'Suggested for ${room.defaultTriage!.shortName}',
    ];
    return _UnitRow(
      key: ValueKey(room.id),
      color: room.displayColor,
      name: room.name,
      isActive: room.isActive,
      badges: [if (line != null) ServiceLineChip(line: line)],
      subtitle: parts.join(' • '),
      onHistory: () => MasterDataAuditDialog.show(
        context,
        title: room.name,
        code: room.code,
        isActive: room.isActive,
        history: room.history,
      ),
      onEdit: () => _showErRoomDialog(context, ctrl, existing: room),
      onToggleActive: room.isActive
          ? () => _confirmArchive(
                context,
                kind: 'ER Room',
                name: room.name,
                consequence:
                    'Past ER visits keep it, but it will no longer be offered at registration.',
                onConfirm: (reason) => ctrl.setErRoomActive(room, false, reason: reason),
              )
          : () => ctrl.setErRoomActive(room, true),
    );
  }

  void _showErRoomDialog(BuildContext context, PatientController ctrl, {ErRoom? existing}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final capCtrl = TextEditingController(text: (existing?.capacity ?? 0).toString());
    final sortCtrl = TextEditingController(text: (existing?.sortOrder ?? 0).toString());
    ErTriageLevel? triage = existing?.defaultTriage;
    String? serviceLineId = existing?.serviceLineId;
    String? color = existing?.color;
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(existing == null ? 'Add ER Room' : 'Edit ER Room'),
          content: Form(
            key: formKey,
            child: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextFormField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(labelText: 'Room Name * (e.g. Red Room)'),
                            validator: _requiredText,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: codeCtrl,
                            decoration: const InputDecoration(labelText: 'Code * (e.g. RED)'),
                            validator: _requiredText,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: capCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Capacity (beds / trolleys)',
                        helperText: '0 for no fixed capacity.',
                      ),
                      validator: (v) {
                        final n = int.tryParse(v?.trim() ?? '');
                        return n == null || n < 0 ? 'Enter 0 or more' : null;
                      },
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<ErTriageLevel?>(
                      initialValue: triage,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Suggested for triage',
                        prefixIcon: Icon(LucideIcons.siren, size: 16),
                        helperText: 'Registration pre-selects this room for that triage; it can be changed.',
                      ),
                      items: [
                        const DropdownMenuItem<ErTriageLevel?>(value: null, child: Text('No suggestion')),
                        for (final t in ErTriageLevel.values.where((t) => t != ErTriageLevel.deceased))
                          DropdownMenuItem<ErTriageLevel?>(value: t, child: Text(t.displayName)),
                      ],
                      onChanged: (t) => setState(() => triage = t),
                    ),
                    const SizedBox(height: 16),
                    ServiceLineDropdown(
                      lines: ctrl.serviceLines,
                      value: serviceLineId,
                      onChanged: (id) => setState(() => serviceLineId = id),
                    ),
                    const SizedBox(height: 16),
                    const Text('Colour', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 8),
                    _PaletteField(
                      value: color,
                      noneLabel: 'Triage colour',
                      onChanged: (c) => setState(() => color = c),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: sortCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Display order (lower first)'),
                      validator: (v) => int.tryParse(v?.trim() ?? '') == null ? 'Enter a number' : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setState(() => isSaving = true);
                      final base = existing ?? ErRoom(id: '', name: '', code: '', createdAt: DateTime.now());
                      final room = base.copyWith(
                        name: nameCtrl.text.trim(),
                        code: codeCtrl.text.trim().toUpperCase(),
                        capacity: int.parse(capCtrl.text.trim()),
                        defaultTriage: triage,
                        serviceLineId: serviceLineId,
                        color: color,
                        sortOrder: int.parse(sortCtrl.text.trim()),
                        clearDefaultTriage: triage == null,
                        clearServiceLineId: serviceLineId == null,
                        clearColor: color == null,
                      );
                      final saved = await ctrl.saveErRoom(room);
                      if (!context.mounted) return;
                      if (saved) {
                        Navigator.pop(context);
                      } else {
                        setState(() => isSaving = false);
                      }
                    },
              child: Text(existing == null ? 'Create' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// Clinical modules reference panel
// ===========================================================================

class ClinicalModulesConfigPanel extends StatelessWidget {
  const ClinicalModulesConfigPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final modules = ClinicalModuleDefinition.all;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF6366F1).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  LucideIcons.blocks,
                  color: Color(0xFF6366F1),
                  size: 24,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Available Clinical Modules',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF6366F1).withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            '${modules.length} Modules',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF6366F1),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Specialized clinical documentation layers, care pathways, and order sets available in the hospital system.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Contextual Information Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(LucideIcons.info, size: 18, color: AppTheme.actionBright),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'How Clinical Modules Work',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : const Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Modules are clinical documentation capabilities enabled per Service Line (e.g. Maternity, Trauma). '
                        'They automatically enforce care service boundaries — Stoma and Stump Revision never appear in ER, '
                        'while acute Trauma and Burns are excluded from OPD consultations.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: isDark ? Colors.grey[300] : const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Modules list
          for (var i = 0; i < modules.length; i++) ...[
            _buildModuleCard(context, modules[i], isDark),
            if (i < modules.length - 1) const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _buildModuleCard(
    BuildContext context,
    ClinicalModuleDefinition def,
    bool isDark,
  ) {
    final orderSets = ClinicalPlanTemplates.getModuleOrderSets([def.module]);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: def.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: def.accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Center(
                  child: Icon(def.icon, color: def.accent, size: 20),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          def.displayName,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'wire: ${def.module.wire}',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10,
                              color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      def.description,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.grey[300] : const Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Badges: Scope, Pathway, Tab, Eligibility
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Care Service Scope Badges
              _scopeBadge(
                label: 'ER',
                icon: LucideIcons.siren,
                isActive: def.supportsService(ServiceType.er),
                activeColor: const Color(0xFFEF4444),
                isDark: isDark,
              ),
              _scopeBadge(
                label: 'OPD',
                icon: LucideIcons.stethoscope,
                isActive: def.supportsService(ServiceType.opd),
                activeColor: const Color(0xFF0D9488),
                isDark: isDark,
              ),
              _scopeBadge(
                label: 'Inpatient',
                icon: LucideIcons.bed,
                isActive: def.supportsService(ServiceType.admission),
                activeColor: const Color(0xFF3B82F6),
                isDark: isDark,
              ),

              // Chart Tab indicator
              _featureBadge(
                icon: def.tab != null ? LucideIcons.layoutTemplate : LucideIcons.fileText,
                label: def.tab != null ? 'Chart Tab: ${def.displayName}' : 'Flowsheet & Orders',
                color: def.accent,
                isDark: isDark,
              ),

              // Pathway indicator
              if (def.pathway != null)
                _featureBadge(
                  icon: LucideIcons.gitFork,
                  label: '${def.displayName} Pathway',
                  color: const Color(0xFF8B5CF6),
                  isDark: isDark,
                ),

              // Eligibility
              _featureBadge(
                icon: LucideIcons.users,
                // The module's own hard gate. Any age window belongs to
                // the lines that carry it, listed below.
                label: def.eligibilitySummary,
                color: const Color(0xFF64748B),
                isDark: isDark,
              ),
            ],
          ),

          const SizedBox(height: AppSpacing.md),
          _ModuleLinesRow(module: def.module),

          // Order Sets if any
          if (orderSets.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(LucideIcons.clipboardList, size: 13, color: def.accent),
                const SizedBox(width: 6),
                Text(
                  'Included Order Sets: ',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                  ),
                ),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final os in orderSets)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: def.accent.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: def.accent.withValues(alpha: 0.25)),
                          ),
                          child: Text(
                            os.title,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: def.accent,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _scopeBadge({
    required String label,
    required IconData icon,
    required bool isActive,
    required Color activeColor,
    required bool isDark,
  }) {
    final color = isActive
        ? activeColor
        : (isDark ? Colors.grey[700]! : Colors.grey[400]!);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isActive
            ? activeColor.withValues(alpha: 0.12)
            : (isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isActive
              ? activeColor.withValues(alpha: 0.35)
              : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 11,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
              color: color,
              decoration: isActive ? null : TextDecoration.lineThrough,
            ),
          ),
        ],
      ),
    );
  }

  Widget _featureBadge({
    required IconData icon,
    required String label,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// The service lines that bring [module] to every chart on them, each with
/// its own eligibility - which is where an age window actually lives. Answers
/// "where is this switched on?" without opening every line.
class _ModuleLinesRow extends StatelessWidget {
  final ClinicalModule module;
  const _ModuleLinesRow({required this.module});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Obx(() {
      final lines = Get.find<PatientController>()
          .serviceLines
          .where((l) => l.isActive && l.hasCapability(module))
          .toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.network,
              size: AppDimensions.iconXs, color: colors.textMuted),
          const SizedBox(width: AppSpacing.xsPlus),
          Text('Service lines: ', style: context.text.label),
          Expanded(
            child: lines.isEmpty
                ? Text(
                    'None by default - added chart by chart',
                    style: context.text.caption,
                  )
                : Wrap(
                    spacing: AppSpacing.xsPlus,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final line in lines)
                        AppBadge(
                          label: '${line.name} · ${line.eligibilitySummary}',
                          color: line.displayColor ?? colors.accent,
                        ),
                    ],
                  ),
          ),
        ],
      );
    });
  }
}
