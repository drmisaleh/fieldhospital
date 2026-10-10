import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

import '../../../../data/models/operation_theater.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/ward.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../surgery/controllers/surgery_controller.dart';
import 'care_unit_config_panels.dart';
import 'clinic_quick_orders_dialog.dart';
import 'clinic_vaccine_schedule_dialog.dart';
import 'master_data_audit_dialog.dart';
import 'settings_panel_parts.dart';

// The Settings panels for the places patients are seen in: outpatient
// clinics, wards and operation theatres. The database lets whoever may
// configure the facility write them.

String? _required(String? v) => v == null || v.trim().isEmpty ? 'Required' : null;

// ===========================================================================
// Wards
// ===========================================================================

class WardConfigPanel extends StatelessWidget {
  const WardConfigPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    return SettingsPanelFrame(
      title: 'Wards',
      icon: LucideIcons.bedDouble,
      subtitle: 'Inpatient wards, their beds, who they admit and where they overflow to.',
      addLabel: 'Add ward',
      lockedMessage: 'Ward configuration is locked. Contact a system administrator to manage hospital wards.',
      mayEdit: settingsFacilityConfigurers,
      onAdd: () => _showWardDialog(context, patientCtrl),
      body: () {
        final wards = patientCtrl.wards;
        // Read so a renamed or recoloured line redraws the rows.
        patientCtrl.serviceLines.length;
        if (wards.isEmpty) {
          return const SettingsEmptyNote('No wards configured. Add one to admit patients.');
        }
        return SettingsRowList(rows: [
          for (final ward in wards)
            SettingsUnitRow(
              key: ValueKey(ward.id),
              kind: 'Ward',
              name: ward.name,
              isActive: ward.isActive,
              subtitle: 'Code: ${ward.code} • ${ward.capacity} bed${ward.capacity == 1 ? '' : 's'}',
              details: WardCareUnitSummary(ward: ward),
              onHistory: () => MasterDataAuditDialog.show(
                context,
                title: ward.name,
                code: ward.code,
                isActive: ward.isActive,
                history: ward.history,
              ),
              onEdit: () => _showWardDialog(context, patientCtrl, existing: ward),
              onToggleActive: ward.isActive
                  ? () => confirmSettingsArchive(
                        context,
                        kind: 'Ward',
                        name: ward.name,
                        consequence: 'Past records keep it in their history, but it will no longer '
                            'be offered for new admissions.',
                        onConfirm: (reason) => patientCtrl.archiveWard(ward, reason: reason),
                      )
                  : () => patientCtrl.reactivateWard(ward),
            ),
        ]);
      },
    );
  }

  void _showWardDialog(BuildContext context, PatientController patientCtrl, {Ward? existing}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final capCtrl = TextEditingController(text: existing?.capacity.toString() ?? '');
    String? serviceLineId = existing?.serviceLineId;
    Gender? genderRestriction = existing?.genderRestriction;
    final overflowIds = <String>[...?existing?.overflowWardIds];
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;

    showAppDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AppDialog(
          title: existing == null ? 'Add ward' : 'Edit ward',
          icon: LucideIcons.bedDouble,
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
                try {
                  final name = nameCtrl.text.trim();
                  final code = codeCtrl.text.trim().toUpperCase();
                  final capacity = int.parse(capCtrl.text.trim());
                  if (existing == null) {
                    await patientCtrl.addWard(Ward(
                      id: '',
                      name: name,
                      code: code,
                      capacity: capacity,
                      createdAt: DateTime.now(),
                      serviceLineId: serviceLineId,
                      genderRestriction: genderRestriction,
                      overflowWardIds: overflowIds,
                    ));
                  } else {
                    await patientCtrl.updateWard(existing.copyWith(
                      name: name,
                      code: code,
                      capacity: capacity,
                      serviceLineId: serviceLineId,
                      genderRestriction: genderRestriction,
                      overflowWardIds: overflowIds,
                      clearServiceLineId: serviceLineId == null,
                      clearGenderRestriction: genderRestriction == null,
                    ));
                  }
                  if (context.mounted) Navigator.pop(context);
                } finally {
                  if (context.mounted) setState(() => isSaving = false);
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
                  decoration: const InputDecoration(labelText: 'Ward name (e.g. Male Medical Ward)'),
                  validator: _required,
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(labelText: 'Ward code (e.g. MMW)'),
                  validator: _required,
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  controller: capCtrl,
                  decoration: const InputDecoration(labelText: 'Beds (e.g. 20)'),
                  keyboardType: TextInputType.number,
                  validator: (val) {
                    if (val == null || val.isEmpty) return 'Required';
                    final n = int.tryParse(val);
                    return n == null || n <= 0 ? 'Must be a positive number' : null;
                  },
                ),
                const SizedBox(height: AppSpacing.lg),
                ServiceLineDropdown(
                  lines: patientCtrl.serviceLines,
                  value: serviceLineId,
                  onChanged: (id) => setState(() => serviceLineId = id),
                ),
                const SizedBox(height: AppSpacing.lg),
                DropdownButtonFormField<Gender?>(
                  initialValue: genderRestriction,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Admits',
                    prefixIcon: Icon(LucideIcons.user, size: AppDimensions.iconSm),
                    helperText: 'Enforced at admission.',
                  ),
                  items: const [
                    DropdownMenuItem<Gender?>(value: null, child: Text('All patients (mixed ward)')),
                    DropdownMenuItem<Gender?>(value: Gender.female, child: Text('Female patients only')),
                    DropdownMenuItem<Gender?>(value: Gender.male, child: Text('Male patients only')),
                  ],
                  onChanged: (g) => setState(() => genderRestriction = g),
                ),
                const SizedBox(height: AppSpacing.lgPlus),
                const SettingsFormHeading(
                  'Overflow wards',
                  hint: 'When this ward is full, its patients are offered these wards, in the order picked.',
                ),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final w in patientCtrl.wards.where(
                      (w) => w.id != existing?.id && (w.isActive || overflowIds.contains(w.id)),
                    ))
                      FilterChip(
                        label: Text(
                          overflowIds.contains(w.id) ? '${overflowIds.indexOf(w.id) + 1}. ${w.name}' : w.name,
                        ),
                        selected: overflowIds.contains(w.id),
                        onSelected: (on) => setState(() => on ? overflowIds.add(w.id) : overflowIds.remove(w.id)),
                      ),
                  ],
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
// Operation theatres
// ===========================================================================

class TheatreConfigPanel extends StatelessWidget {
  const TheatreConfigPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final surgeryCtrl = Get.find<SurgeryController>();
    return SettingsPanelFrame(
      title: 'Theatres',
      icon: LucideIcons.scissors,
      subtitle: 'Operation theatres surgery can be booked in.',
      addLabel: 'Add theatre',
      lockedMessage: 'Theatre configuration is locked. Contact a system administrator to manage operation theatres.',
      mayEdit: settingsFacilityConfigurers,
      onAdd: () => _showTheatreDialog(context, surgeryCtrl),
      body: () {
        final theatres = surgeryCtrl.operationTheaters;
        if (theatres.isEmpty) {
          return const SettingsEmptyNote('No operation theatres configured. Add one to book surgery.');
        }
        return SettingsRowList(rows: [
          for (final ot in theatres)
            SettingsUnitRow(
              key: ValueKey(ot.id),
              kind: 'Theatre',
              name: ot.name,
              isActive: ot.isActive,
              subtitle: 'Code: ${ot.code}',
              onHistory: () => MasterDataAuditDialog.show(
                context,
                title: ot.name,
                code: ot.code,
                isActive: ot.isActive,
                history: ot.history,
              ),
              onEdit: () => _showTheatreDialog(context, surgeryCtrl, existing: ot),
              onToggleActive: ot.isActive
                  ? () => confirmSettingsArchive(
                        context,
                        kind: 'Theatre',
                        name: ot.name,
                        consequence: 'Past surgery records keep it in their history, but it will no '
                            'longer be offered for new bookings.',
                        onConfirm: (reason) => surgeryCtrl.archiveOT(ot, reason: reason),
                      )
                  : () => surgeryCtrl.reactivateOT(ot),
            ),
        ]);
      },
    );
  }

  void _showTheatreDialog(BuildContext context, SurgeryController surgeryCtrl, {OperationTheater? existing}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;

    showAppDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AppDialog(
          title: existing == null ? 'Add theatre' : 'Edit theatre',
          icon: LucideIcons.scissors,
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
                try {
                  final name = nameCtrl.text.trim();
                  final code = codeCtrl.text.trim().toUpperCase();
                  if (existing == null) {
                    await surgeryCtrl.addOT(OperationTheater(
                      id: '',
                      name: name,
                      code: code,
                      createdAt: DateTime.now(),
                    ));
                  } else {
                    await surgeryCtrl.updateOT(existing.copyWith(name: name, code: code));
                  }
                  if (context.mounted) Navigator.pop(context);
                } finally {
                  if (context.mounted) setState(() => isSaving = false);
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
                  decoration: const InputDecoration(labelText: 'Theatre name (e.g. Operating Room 1)'),
                  validator: _required,
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(labelText: 'Theatre code (e.g. OT-1)'),
                  validator: _required,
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
// Outpatient clinics
// ===========================================================================

class OutpatientClinicConfigPanel extends StatelessWidget {
  const OutpatientClinicConfigPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    return SettingsPanelFrame(
      title: 'Outpatient clinics',
      icon: LucideIcons.stethoscope,
      subtitle: 'Clinics, the days and hours they run, and what their consultations offer.',
      addLabel: 'Add clinic',
      lockedMessage: 'Outpatient clinic configuration is locked. Contact a system administrator to manage clinics.',
      mayEdit: settingsFacilityConfigurers,
      onAdd: () => _showClinicDialog(context, patientCtrl),
      body: () {
        final clinics = patientCtrl.outpatientClinics;
        // Read so a renamed or recoloured line redraws the rows.
        patientCtrl.serviceLines.length;
        if (clinics.isEmpty) {
          return const SettingsEmptyNote('No outpatient clinics configured. Add one to book visits.');
        }
        return SettingsRowList(rows: [
          for (final clinic in clinics)
            SettingsUnitRow(
              key: ValueKey(clinic.id),
              kind: 'Clinic',
              name: clinic.name,
              isActive: clinic.isActive,
              subtitle: 'Code: ${clinic.code}',
              badges: [
                if (clinic.serviceLineId != null) ServiceLineChipById(id: clinic.serviceLineId!),
              ],
              details: _ClinicDetails(clinic: clinic),
              onHistory: () => MasterDataAuditDialog.show(
                context,
                title: clinic.name,
                code: clinic.code,
                isActive: clinic.isActive,
                history: clinic.history,
              ),
              onEdit: () => _showClinicDialog(context, patientCtrl, existing: clinic),
              onToggleActive: clinic.isActive
                  ? () => confirmSettingsArchive(
                        context,
                        kind: 'Clinic',
                        name: clinic.name,
                        consequence: 'Past records and appointments keep it in their history, but it '
                            'will no longer be offered for new bookings.',
                        onConfirm: (reason) => patientCtrl.archiveOutpatientClinic(clinic, reason: reason),
                      )
                  : () => patientCtrl.reactivateOutpatientClinic(clinic),
            ),
        ]);
      },
    );
  }

  /// When the board turns this clinic's waits amber and red, in minutes;
  /// blank keeps the standard (OpdWaitLimits.standard).
  Widget _waitLimitFields(
    BuildContext context,
    TextEditingController waitLong,
    TextEditingController waitTooLong,
    TextEditingController readyLong,
    TextEditingController readyTooLong,
  ) {
    const standard = OpdWaitLimits.standard;
    String? whole(String? v) {
      final t = v?.trim() ?? '';
      if (t.isEmpty) return null;
      final n = int.tryParse(t);
      return n == null || n < 1 ? 'Whole minutes, or blank' : null;
    }

    String? after(String? v, TextEditingController amber, Duration fallback) {
      final own = whole(v);
      if (own != null) return own;
      final red = int.tryParse(v?.trim() ?? '');
      if (red == null) return null;
      final from = int.tryParse(amber.text.trim()) ?? fallback.inMinutes;
      return red <= from ? 'After amber ($from min)' : null;
    }

    Widget field(String key, TextEditingController c, String label, Duration fallback,
            {String? Function(String?)? validator}) =>
        TextFormField(
          key: Key('clinic-$key'),
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: label, hintText: '${fallback.inMinutes}'),
          validator: validator ?? whole,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsFormHeading(
          'Wait colours on the board',
          hint: 'In minutes; blank for the standard.',
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: field('wait-long', waitLong, 'Waiting: amber after', standard.waitLong)),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: field('wait-too-long', waitTooLong, 'red after', standard.waitTooLong,
                  validator: (v) => after(v, waitLong, standard.waitLong)),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: field('ready-long', readyLong, 'Ready: amber after', standard.readyLong)),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: field('ready-too-long', readyTooLong, 'red after', standard.readyTooLong,
                  validator: (v) => after(v, readyLong, standard.readyLong)),
            ),
          ],
        ),
      ],
    );
  }

  void _showClinicDialog(BuildContext context, PatientController patientCtrl, {OutpatientClinic? existing}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final startCtrl = TextEditingController(text: existing?.startTime ?? '08:00');
    final endCtrl = TextEditingController(text: existing?.endTime ?? '14:00');
    final doctorCtrl = TextEditingController(text: existing?.attendingDoctor ?? '');
    final locationCtrl = TextEditingController(text: existing?.location ?? '');
    final capacityCtrl = TextEditingController(text: existing?.dailyCapacity?.toString() ?? '');
    // Its rooms, comma separated, in the order the board offers them.
    final roomsCtrl = TextEditingController(text: existing?.rooms.join(', ') ?? '');
    List<String> roomsOf(String text) => [
          for (final r in text.split(','))
            if (r.trim().isNotEmpty) r.trim(),
        ];
    // Its wait limits in minutes; blank keeps the standard ones.
    TextEditingController minutes(int? v) => TextEditingController(text: v?.toString() ?? '');
    final waitLongCtrl = minutes(existing?.waitLongMinutes);
    final waitTooLongCtrl = minutes(existing?.waitTooLongMinutes);
    final readyLongCtrl = minutes(existing?.readyLongMinutes);
    final readyTooLongCtrl = minutes(existing?.readyTooLongMinutes);
    final selectedDays = List<int>.from(existing?.availableDays ?? [1, 2, 3, 4, 5]);
    String? serviceLineId = existing?.serviceLineId;
    final formKey = GlobalKey<FormState>();
    bool isSaving = false;

    showAppDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AppDialog(
          title: existing == null ? 'Add outpatient clinic' : 'Edit outpatient clinic',
          icon: LucideIcons.stethoscope,
          maxWidth: AppDimensions.dialogLarge,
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
                if (selectedDays.isEmpty) {
                  AppToast.warning('Select a day', 'A clinic runs on at least one day of the week.');
                  return;
                }
                setState(() => isSaving = true);
                try {
                  final name = nameCtrl.text.trim();
                  final code = codeCtrl.text.trim().toUpperCase();
                  final start = startCtrl.text.trim();
                  final end = endCtrl.text.trim();
                  final doctor = doctorCtrl.text.trim().isNotEmpty ? doctorCtrl.text.trim() : null;
                  final location = locationCtrl.text.trim().isNotEmpty ? locationCtrl.text.trim() : null;
                  final capacity = int.tryParse(capacityCtrl.text.trim());
                  int? m(TextEditingController c) => int.tryParse(c.text.trim());

                  if (existing == null) {
                    await patientCtrl.addOutpatientClinic(OutpatientClinic(
                      id: '',
                      name: name,
                      code: code,
                      availableDays: selectedDays,
                      startTime: start,
                      endTime: end,
                      attendingDoctor: doctor,
                      location: location,
                      createdAt: DateTime.now(),
                      serviceLineId: serviceLineId,
                      dailyCapacity: capacity,
                      rooms: roomsOf(roomsCtrl.text),
                      waitLongMinutes: m(waitLongCtrl),
                      waitTooLongMinutes: m(waitTooLongCtrl),
                      readyLongMinutes: m(readyLongCtrl),
                      readyTooLongMinutes: m(readyTooLongCtrl),
                    ));
                  } else {
                    await patientCtrl.updateOutpatientClinic(existing.copyWith(
                      name: name,
                      code: code,
                      availableDays: selectedDays,
                      startTime: start,
                      endTime: end,
                      attendingDoctor: doctor,
                      location: location,
                      serviceLineId: serviceLineId,
                      clearServiceLineId: serviceLineId == null,
                      dailyCapacity: capacity,
                      clearDailyCapacity: capacity == null,
                      rooms: roomsOf(roomsCtrl.text),
                      clearWaitLimits: true,
                      waitLongMinutes: m(waitLongCtrl),
                      waitTooLongMinutes: m(waitTooLongCtrl),
                      readyLongMinutes: m(readyLongCtrl),
                      readyTooLongMinutes: m(readyTooLongCtrl),
                    ));
                  }
                  if (context.mounted) Navigator.pop(context);
                } finally {
                  if (context.mounted) setState(() => isSaving = false);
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
                  decoration: const InputDecoration(
                    labelText: 'Clinic name *',
                    hintText: 'e.g. Cardiology Specialty Clinic',
                  ),
                  validator: _required,
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  controller: codeCtrl,
                  decoration: const InputDecoration(labelText: 'Clinic code *', hintText: 'e.g. OPD-CARD'),
                  validator: _required,
                ),
                const SizedBox(height: AppSpacing.lgPlus),
                const SettingsFormHeading('Runs on *'),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (var idx = 0; idx < 7; idx++)
                      FilterChip(
                        label: Text(OutpatientClinic.shortDayNames[idx]),
                        // 1 = Mon .. 7 = Sun
                        selected: selectedDays.contains(idx + 1),
                        onSelected: (on) => setState(() {
                          if (!on) {
                            selectedDays.remove(idx + 1);
                          } else if (!selectedDays.contains(idx + 1)) {
                            selectedDays.add(idx + 1);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: startCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Opens',
                          hintText: '08:00',
                          prefixIcon: Icon(LucideIcons.clock, size: AppDimensions.iconSm),
                        ),
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: TextFormField(
                        controller: endCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Closes',
                          hintText: '14:00',
                          prefixIcon: Icon(LucideIcons.clock, size: AppDimensions.iconSm),
                        ),
                        validator: _required,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  controller: doctorCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Default attending doctor (optional)',
                    hintText: 'e.g. Dr. Sarah Jenkins',
                    prefixIcon: Icon(LucideIcons.userCheck, size: AppDimensions.iconSm),
                  ),
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  controller: locationCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Location (optional)',
                    hintText: 'e.g. Room 101, Main Wing',
                    prefixIcon: Icon(LucideIcons.mapPin, size: AppDimensions.iconSm),
                  ),
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  key: const Key('clinic-daily-capacity'),
                  controller: capacityCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Patients a day (optional)',
                    hintText: 'e.g. 30',
                    helperText: 'Booking past it is warned about, not refused.',
                    prefixIcon: Icon(LucideIcons.users, size: AppDimensions.iconSm),
                  ),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.isEmpty) return null;
                    final n = int.tryParse(t);
                    return n == null || n < 1 ? 'A whole number, 1 or more, or blank' : null;
                  },
                ),
                const SizedBox(height: AppSpacing.field),
                TextFormField(
                  key: const Key('clinic-rooms'),
                  controller: roomsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Rooms (optional)',
                    hintText: 'e.g. Room 1, Room 2, Dressing room',
                    helperText: 'Offered when a patient is roomed, and shown free or taken on the board.',
                    helperMaxLines: 3,
                    prefixIcon: Icon(LucideIcons.doorOpen, size: AppDimensions.iconSm),
                  ),
                ),
                const SizedBox(height: AppSpacing.lgPlus),
                _waitLimitFields(context, waitLongCtrl, waitTooLongCtrl, readyLongCtrl, readyTooLongCtrl),
                const SizedBox(height: AppSpacing.lgPlus),
                ServiceLineDropdown(
                  lines: patientCtrl.serviceLines,
                  value: serviceLineId,
                  onChanged: (id) => setState(() => serviceLineId = id),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A clinic's days, hours, doctor, capacity and place, and the setups its
/// consultations use: quick orders and the vaccine schedule.
class _ClinicDetails extends StatelessWidget {
  final OutpatientClinic clinic;
  const _ClinicDetails({required this.clinic});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget fact(IconData icon, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: AppDimensions.iconXs, color: colors.textMuted),
            const SizedBox(width: AppSpacing.xs),
            Flexible(child: Text(text, style: context.text.bodySmall.copyWith(color: colors.textMuted))),
          ],
        );
    final doctor = clinic.attendingDoctor;
    final location = clinic.location;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xsPlus),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.xs,
            children: [
              fact(LucideIcons.calendarDays, clinic.formattedDays),
              fact(LucideIcons.clock, clinic.formattedHours),
              if (doctor != null && doctor.isNotEmpty) fact(LucideIcons.userCheck, doctor),
              if (clinic.dailyCapacity != null) fact(LucideIcons.users, 'Up to ${clinic.dailyCapacity} a day'),
              if (location != null && location.isNotEmpty) fact(LucideIcons.mapPin, location),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              // The one-tap orders its consultation screen offers.
              TextButton.icon(
                key: Key('clinic-quick-orders-${clinic.id}'),
                icon: const Icon(LucideIcons.zap, size: AppDimensions.iconSm),
                label: Text('Quick orders (${clinic.quickOrders.length})'),
                onPressed: () => ClinicQuickOrdersDialog.show(context, clinic),
              ),
              // The childhood doses its care gaps check.
              TextButton.icon(
                key: Key('clinic-vaccine-schedule-${clinic.id}'),
                icon: const Icon(LucideIcons.syringe, size: AppDimensions.iconSm),
                label: Text(
                  clinic.vaccineSchedule == null
                      ? 'Vaccine schedule (WHO EPI)'
                      : 'Vaccine schedule (own, ${clinic.vaccineSchedule!.length} doses)',
                ),
                onPressed: () => ClinicVaccineScheduleDialog.show(context, clinic),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
