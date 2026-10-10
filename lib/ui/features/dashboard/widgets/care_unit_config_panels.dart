import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/er_room.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/service_line.dart';
import '../../../../data/models/ward.dart';
import '../../patient/controllers/patient_controller.dart';
import 'master_data_audit_dialog.dart';
import 'settings_panel_parts.dart';
import '../../../../data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

export 'clinical_module_catalog_panel.dart' show ClinicalModulesConfigPanel;
export 'settings_panel_parts.dart' show careUnitPalette;

// Settings panels for the care-unit master data that is not a ward, clinic or
// theatre: service lines (Maternity…) and ER rooms (Red, Yellow…). Both are
// rows an admin creates; nothing here names a particular line or room.

/// A small badge naming a service line, in its colour, for unit rows and cards.
class ServiceLineChip extends StatelessWidget {
  final ServiceLine line;
  const ServiceLineChip({super.key, required this.line});

  @override
  Widget build(BuildContext context) {
    return AppBadge(
      label: line.name,
      color: line.displayColor ?? context.colors.accent,
      outlined: true,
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
      // A badge, whose name wraps at a large text size rather than
      // running off a narrow card.
      return AppBadge(
        icon: LucideIcons.doorOpen,
        label: room.name,
        color: room.displayColor ?? context.colors.textMuted,
        outlined: true,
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
      return Tooltip(
        message: '${line.name} patient on a ward outside ${line.name}',
        child: AppBadge(
          icon: LucideIcons.arrowRightLeft,
          label: '${line.name} • outlier',
          color: line.displayColor ?? context.colors.warning,
          outlined: true,
        ),
      );
    });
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
      padding: const EdgeInsets.only(top: AppSpacing.xsPlus),
      child: Wrap(
        spacing: AppSpacing.xsPlus,
        runSpacing: AppSpacing.xs,
        children: [
          if (line != null) ServiceLineChip(line: line),
          if (restriction != null)
            AppBadge.neutral(context, '${restriction.displayName} only', icon: LucideIcons.user),
          if (overflow.isNotEmpty)
            AppBadge.neutral(context, 'Overflow → ${overflow.join(', ')}', icon: LucideIcons.arrowRightLeft),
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
        prefixIcon: const Icon(LucideIcons.layers, size: AppDimensions.iconSm),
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

    return SettingsPanelFrame(
      title: 'Service lines',
      icon: LucideIcons.layers,
      subtitle:
          'Clinical teams that own their own OPD clinics, ER rooms and wards — e.g. Maternity. '
          'Tag units with a line in their own settings.',
      addLabel: 'Add service line',
      lockedMessage:
          'Service line configuration is locked. Contact a system administrator to manage service lines.',
      onAdd: () => _showServiceLineDialog(context, patientCtrl),
      body: () {
        final lines = patientCtrl.serviceLines.toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
        if (lines.isEmpty) {
          return const SettingsEmptyNote(
            'No service lines configured. Every unit is general until you add one.',
          );
        }
        return SettingsRowList(rows: [
          for (final line in lines) _serviceLineRow(context, patientCtrl, line),
        ]);
      },
    );
  }

  Widget _serviceLineRow(BuildContext context, PatientController ctrl, ServiceLine line) {
    final clinics = ctrl.outpatientClinics.where((c) => c.serviceLineId == line.id).length;
    final rooms = ctrl.erRooms.where((r) => r.serviceLineId == line.id).length;
    final wards = ctrl.wards.where((w) => w.serviceLineId == line.id).length;
    return SettingsUnitRow(
      key: ValueKey(line.id),
      kind: 'Service line',
      color: line.displayColor,
      name: line.name,
      isActive: line.isActive,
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
          ? () => confirmSettingsArchive(
                context,
                kind: 'Service line',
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

    showAppDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AppDialog(
          title: existing == null ? 'Add service line' : 'Edit service line',
          icon: LucideIcons.layers,
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            SettingsSaveButton(
              saving: isSaving,
              creating: existing == null,
              onPressed: () async {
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
            ),
          ],
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Name * (e.g. Maternity)'),
                  validator: _requiredText,
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(labelText: 'Code * (e.g. MAT)'),
                  validator: _requiredText,
                ),
                const SizedBox(height: AppSpacing.lgPlus),
                const SettingsFormHeading(
                  'Eligible patients',
                  hint: 'Enforced: a patient of another gender cannot be put on this line. '
                      'Select none to allow anyone.',
                ),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final g in Gender.values)
                      FilterChip(
                        label: Text(g.displayName),
                        selected: genders.contains(g),
                        onSelected: (on) => setState(() => on ? genders.add(g) : genders.remove(g)),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                TextFormField(
                  controller: minAgeCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Suggest from age'),
                  validator: _optionalAge,
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  controller: maxAgeCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Suggest up to age',
                    helperText: 'Advisory only: the age range decides when the line is suggested, '
                        'a clinician can still choose it outside the range.',
                    helperMaxLines: 3,
                  ),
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
                const SizedBox(height: AppSpacing.lgPlus),
                const SettingsFormHeading(
                  'Clinical modules',
                  hint: 'A module adds its records, order sets and charts to every '
                      'encounter on this line. A chart can still add or drop one '
                      'on its own.',
                ),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    // Switched-off modules only where the line already
                    // carries one, so it can be taken off.
                    for (final def in ClinicalModuleDefinition.all.where(
                        (d) => d.isOffered || capabilities.contains(d.module)))
                      FilterChip(
                        avatar: Icon(
                          def.icon,
                          size: AppDimensions.iconSm,
                          color: capabilities.contains(def.module)
                              ? def.accent
                              : context.colors.textMuted,
                        ),
                        label: Text('${def.displayName} • ${def.serviceScopeSummary}'),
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
                const SizedBox(height: AppSpacing.lgPlus),
                const SettingsFormHeading('Colour'),
                SettingsPaletteField(
                  value: color,
                  noneLabel: 'Default',
                  onChanged: (c) => setState(() => color = c),
                ),
                const SizedBox(height: AppSpacing.lg),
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

    return SettingsPanelFrame(
      title: 'ER rooms',
      icon: LucideIcons.siren,
      subtitle:
          'Rooms of the emergency department — e.g. Red, Yellow, Maternity ER. '
          'A room is where the patient waits; triage stays how sick they are.',
      addLabel: 'Add ER room',
      lockedMessage:
          'ER room configuration is locked. Contact a system administrator to manage ER rooms.',
      onAdd: () => _showErRoomDialog(context, patientCtrl),
      body: () {
        final rooms = patientCtrl.erRooms.toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
        if (rooms.isEmpty) {
          return const SettingsEmptyNote(
            'No ER rooms configured. The ER works as one room until you add some.',
          );
        }
        return SettingsRowList(rows: [
          for (final room in rooms) _erRoomRow(context, patientCtrl, room),
        ]);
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
    return SettingsUnitRow(
      key: ValueKey(room.id),
      kind: 'ER room',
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
          ? () => confirmSettingsArchive(
                context,
                kind: 'ER room',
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

    showAppDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AppDialog(
          title: existing == null ? 'Add ER room' : 'Edit ER room',
          icon: LucideIcons.siren,
          actions: [
            TextButton(
              onPressed: isSaving ? null : () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            SettingsSaveButton(
              saving: isSaving,
              creating: existing == null,
              onPressed: () async {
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
            ),
          ],
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Room name * (e.g. Red Room)'),
                  validator: _requiredText,
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(labelText: 'Code * (e.g. RED)'),
                  validator: _requiredText,
                ),
                const SizedBox(height: AppSpacing.lg),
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
                const SizedBox(height: AppSpacing.lg),
                DropdownButtonFormField<ErTriageLevel?>(
                  initialValue: triage,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Suggested for triage',
                    prefixIcon: Icon(LucideIcons.siren, size: AppDimensions.iconSm),
                    helperText: 'Registration pre-selects this room for that triage; it can be changed.',
                    helperMaxLines: 3,
                  ),
                  items: [
                    const DropdownMenuItem<ErTriageLevel?>(value: null, child: Text('No suggestion')),
                    for (final t in ErTriageLevel.values.where((t) => t != ErTriageLevel.deceased))
                      DropdownMenuItem<ErTriageLevel?>(value: t, child: Text(t.displayName)),
                  ],
                  onChanged: (t) => setState(() => triage = t),
                ),
                const SizedBox(height: AppSpacing.lg),
                ServiceLineDropdown(
                  lines: ctrl.serviceLines,
                  value: serviceLineId,
                  onChanged: (id) => setState(() => serviceLineId = id),
                ),
                const SizedBox(height: AppSpacing.lgPlus),
                const SettingsFormHeading('Colour'),
                SettingsPaletteField(
                  value: color,
                  noneLabel: 'Triage colour',
                  onChanged: (c) => setState(() => color = c),
                ),
                const SizedBox(height: AppSpacing.lg),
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
    );
  }
}
