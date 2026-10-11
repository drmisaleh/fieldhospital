import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design_system/design_system.dart';

import '../../../../app/utils/app_datetime_utils.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/care_order_kind.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/imaging_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import 'standing_frequency_hint.dart';
import 'care_order_fields.dart';
import '../../radiology/widgets/imaging_study_picker.dart';

/// The orders the ward takes by voice or telephone (enter_verbal_order):
/// what it carries out or requests. A medication, a surgery or a
/// disposition is written by the doctor.
const verbalOrderCategories = [
  ActionCategory.laboratory,
  ActionCategory.radiology,
  ActionCategory.procedure,
  ActionCategory.bedsideIntervention,
  ActionCategory.monitoring,
  ActionCategory.nursingInstruction,
  ActionCategory.consultation,
];

/// Enters an order a doctor gave by voice or telephone on [encounterId]:
/// who gave it, what it is, and that it was read back. Returns whether it
/// was entered.
///
/// The dialog names the patient - [patient], with the visit's visit number
/// from [encounter] - at its head, as a telephone order is read back
/// against the patient's name. With no patient it does not open: an order
/// entered on nobody would reach no chart.
Future<bool> enterVerbalOrderDialog(
  BuildContext context, {
  required String encounterId,
  required String patientId,
  Patient? patient,
  ClinicalService? encounter,
}) async {
  if (patientId.trim().isEmpty || encounterId.trim().isEmpty) {
    AppToast.error(
      'No patient',
      'This chart has no patient loaded, so a verbal order cannot be entered on it. '
          'Reopen the patient\'s chart and try again.',
    );
    return false;
  }
  final entered = await showDialog<(ClinicalAction, String, UserProfile)>(
    context: context,
    builder: (_) => _VerbalOrderDialog(
      encounterId: encounterId,
      patientId: patientId,
      patient: patient,
      visitId: encounter?.visitId,
    ),
  );
  if (entered == null) return false;
  final (order, mode, doctor) = entered;
  try {
    await Get.find<DatabaseService>().enterVerbalOrder(
      encounterId: encounterId,
      order: order,
      mode: mode,
      orderedById: doctor.uid,
    );
    AppToast.success(
      'Order entered',
      '${order.title}: ${doctor.name} is asked to cosign it.',
      duration: const Duration(seconds: 3),
    );
    return true;
  } catch (e) {
    AppToast.error('Order not entered', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

class _VerbalOrderDialog extends StatefulWidget {
  final String encounterId;
  final String patientId;
  final Patient? patient;
  final String? visitId;

  const _VerbalOrderDialog({
    required this.encounterId,
    required this.patientId,
    this.patient,
    this.visitId,
  });

  @override
  State<_VerbalOrderDialog> createState() => _VerbalOrderDialogState();
}

class _VerbalOrderDialogState extends State<_VerbalOrderDialog> {
  String _mode = 'verbal';
  UserProfile? _doctor;
  ActionCategory _category = ActionCategory.laboratory;
  /// The imaging study said, from the catalog, and what it still needs.
  ImagingStudy? _study;
  String? _side;
  bool _portable = false;
  bool _contrast = false;
  final _facility = TextEditingController();
  final _studyFocus = FocusNode();
  // Routine unless the doctor said otherwise: most orders are.
  ActionPriority _priority = ActionPriority.routine;
  bool _readBack = false;
  final _what = TextEditingController();
  final _frequency = TextEditingController();

  /// A care order given by telephone - "keep him nil by mouth from
  /// midnight", "he's DNR" - is entered as what it is, not as free text.
  CareOrderKind? _careKind;
  CareSpec? _careSpec;

  /// Anything read back changes: the read-back no longer covers it, and is
  /// ticked again once the new order has been read back.
  void _changed(VoidCallback change) => setState(() {
        change();
        _readBack = false;
      });

  CareSpec? get _care =>
      _category == ActionCategory.nursingInstruction && _careKind != null
          ? (_careSpec ?? CareSpec(_careKind!))
          : null;

  @override
  void dispose() {
    _what.dispose();
    _frequency.dispose();
    _facility.dispose();
    _studyFocus.dispose();
    super.dispose();
  }

  /// Everyone who may give a verbal order, by name: the doctors, the
  /// specialists who prescribe among them (cosign_verbal_order).
  List<UserProfile> get _doctors {
    if (!Get.isRegistered<AuthController>()) return const [];
    final auth = Get.find<AuthController>();
    return auth.userCache.values
        .where((u) =>
            u.isActive &&
            (auth.rolesMap[u.role]?.hasPermission(AppPermissions.cosignVerbalOrder) ?? false))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  bool get _standing =>
      _category == ActionCategory.monitoring || _category == ActionCategory.nursingInstruction;

  String get _whatLabel => switch (_category) {
        ActionCategory.laboratory => 'Tests (separate with commas)',
        ActionCategory.radiology => 'Study',
        ActionCategory.procedure => 'Procedure',
        ActionCategory.bedsideIntervention => 'Intervention',
        ActionCategory.monitoring => 'What to monitor',
        ActionCategory.nursingInstruction => 'Instruction',
        ActionCategory.consultation => 'Specialty and reason',
        _ => 'Order',
      };

  /// The study picked, while the field still names it.
  ImagingStudy? get _pickedStudy =>
      _study != null && _what.text.trim() == _study!.name ? _study : null;

  bool get _studyReady {
    final study = _pickedStudy;
    return study != null && (!study.requiresLaterality || _side != null);
  }

  ClinicalAction _order() {
    final what = _what.text.trim();
    final frequency = _frequency.text.trim();
    final care = _care;
    if (care != null) {
      return careOrder(
        care,
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        requestedById: _doctor?.uid,
        requestedBy: _doctor?.name,
        priority: _priority,
        frequency: frequency.isEmpty ? null : frequency,
      );
    }
    final study = _study;
    if (_category == ActionCategory.radiology && study != null) {
      return RadiologyActionOrder.fromStudy(
        study,
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        requestedById: _doctor?.uid,
        requestedBy: _doctor?.name,
        createdAt: DateTime.now(),
        priority: _priority,
        contrast: _contrast,
        portable: _portable,
        laterality: study.requiresLaterality ? _side : null,
        referralFacility: _facility.text,
      );
    }
    final now = AppDateTimeUtils.toUtcIsoRequired(DateTime.now());
    return parseClinicalActionFromMap({
      'id': '',
      'patientId': widget.patientId,
      'encounterId': widget.encounterId,
      'planId': '',
      'actionCategory': _category.name,
      'priority': _priority.name,
      'requestedById': _doctor?.uid,
      'requestedBy': _doctor?.name,
      'createdAt': now,
      'updatedAt': now,
      ...switch (_category) {
        ActionCategory.laboratory => {
            'tests': [
              for (final t in what.split(','))
                if (t.trim().isNotEmpty) t.trim(),
            ],
          },
        ActionCategory.procedure => {'procedureName': what},
        ActionCategory.bedsideIntervention => {'interventionName': what},
        ActionCategory.monitoring => {
            'parameter': what,
            'frequency': frequency.isEmpty ? 'continuous' : frequency,
          },
        ActionCategory.nursingInstruction => {
            'instruction': what,
            if (frequency.isNotEmpty) 'frequency': frequency,
          },
        ActionCategory.consultation => {'specialty': what, 'reason': what},
        _ => const <String, dynamic>{},
      },
    });
  }

  /// Whose order this is, first: the name and the numbers it is checked
  /// against when it is read back.
  Widget _patientBanner(BuildContext context) {
    final patient = widget.patient;
    final ids = [
      if (patient != null) ...[
        'Born ${DateFormat('d MMM yyyy').format(patient.dateOfBirth)}'
            '${patient.dobIsEstimated ? ' (estimated)' : ''} · ${patient.ageString}',
        patient.gender.displayName,
        if (patient.nationalId.trim().isNotEmpty) 'ID ${patient.nationalId.trim()}',
      ],
      if (widget.visitId?.trim().isNotEmpty ?? false) 'Visit ${widget.visitId!.trim()}',
      if (patient == null) 'Patient record ${widget.patientId}',
    ];
    return AppInset(
      key: const Key('verbal-patient'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.user, size: AppDimensions.iconMd, color: context.colors.accent),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  patient?.displayIdentifier ?? 'Patient',
                  key: const Key('verbal-patient-name'),
                  style: context.text.sectionTitle,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  ids.join(' · '),
                  key: const Key('verbal-patient-ids'),
                  style: context.text.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final doctors = _doctors;
    final care = _care;
    final ready = widget.patientId.trim().isNotEmpty &&
        _doctor != null &&
        _readBack &&
        (care != null
            ? care.missing.isEmpty
            : _category == ActionCategory.radiology
                ? _studyReady
                : _what.text.trim().isNotEmpty);
    const gap = SizedBox(height: AppSpacing.md);
    // The app's form dialog, its fields the theme's: it was a bare
    // AlertDialog 480 wide - past a phone's edge - with outlined fields
    // unlike every other form.
    return AppDialog(
      title: 'Verbal or telephone order',
      subtitle: 'Entered for the doctor who gave it, who is asked to cosign it.',
      icon: LucideIcons.phoneCall,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          key: const Key('confirm-verbal-order'),
          onPressed: !ready ? null : () => Navigator.of(context).pop((_order(), _mode, _doctor!)),
          icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
          label: const Text('Enter order'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _patientBanner(context),
          const SizedBox(height: AppSpacing.lg),
          SegmentedButton<String>(
            key: const Key('verbal-mode'),
            segments: const [
              ButtonSegment(
                value: 'verbal',
                icon: Icon(LucideIcons.messageSquare, size: AppDimensions.iconSm),
                label: Text('Verbal'),
              ),
              ButtonSegment(
                value: 'telephone',
                icon: Icon(LucideIcons.phone, size: AppDimensions.iconSm),
                label: Text('Telephone'),
              ),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: AppSpacing.lg),
          DropdownButtonFormField<UserProfile>(
            key: const Key('verbal-doctor'),
            initialValue: _doctor,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Given by'),
            items: [
              for (final d in doctors)
                DropdownMenuItem(value: d, child: Text(d.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (d) => setState(() => _doctor = d),
          ),
          gap,
          DropdownButtonFormField<ActionCategory>(
            key: const Key('verbal-category'),
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Order type'),
            items: [
              for (final c in verbalOrderCategories)
                DropdownMenuItem(value: c, child: Text(c.displayName)),
            ],
            onChanged: (c) => _changed(() => _category = c ?? _category),
          ),
          if (_category == ActionCategory.nursingInstruction) ...[
            gap,
            CareKindChips(
              kind: _careKind,
              onChanged: (k) => _changed(() {
                _careKind = k;
                _careSpec = k == null ? null : CareSpec(k);
              }),
            ),
          ],
          gap,
          if (care != null)
            CareOrderFields(
              key: ValueKey(care.kind),
              spec: care,
              onChanged: (spec) => _changed(() => _careSpec = spec),
            )
          else if (_category == ActionCategory.radiology) ...[
            ImagingStudyPicker(
              controller: _what,
              focusNode: _studyFocus,
              fieldKey: const Key('verbal-what'),
              onChanged: (_) => _changed(() {}),
              onPicked: (study) => _changed(() {
                _study = study;
                _side = null;
                _portable = false;
                _contrast = false;
                _facility.text = study.referralFacility ?? '';
              }),
            ),
            if (_pickedStudy case final study?) ...[
              gap,
              ImagingStudyOptions(
                study: study,
                laterality: _side,
                onLaterality: (side) => _changed(() => _side = side),
                portable: _portable,
                onPortable: (v) => _changed(() => _portable = v),
                contrast: _contrast,
                onContrast: (v) => _changed(() => _contrast = v),
                facilityController: _facility,
              ),
            ],
          ] else
            TextField(
              key: const Key('verbal-what'),
              controller: _what,
              onChanged: (_) => _changed(() {}),
              decoration: InputDecoration(labelText: _whatLabel),
            ),
          if (_standing) ...[
            gap,
            TextField(
              key: const Key('verbal-frequency'),
              controller: _frequency,
              onChanged: (_) => _changed(() {}),
              decoration: const InputDecoration(labelText: 'Frequency (e.g. q15m, q1h)'),
            ),
            StandingFrequencyHint(controller: _frequency),
          ],
          gap,
          Text('Priority', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in const [
                ActionPriority.routine,
                ActionPriority.urgent,
                ActionPriority.emergency,
              ])
                ChoiceChip(
                  label: Text(p.displayName),
                  selected: _priority == p,
                  onSelected: (_) => _changed(() => _priority = p),
                ),
            ],
          ),
          gap,
          // What makes it a verbal order rather than a rumour: set apart, so
          // it is not ticked in passing.
          Material(
            color: context.colors.inset,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadius.insetAll,
              side: BorderSide(color: context.colors.border),
            ),
            child: CheckboxListTile(
              key: const Key('verbal-read-back'),
              subtitle: Text(
                'Ticked again after any change to the order.',
                style: context.text.caption,
              ),
              value: _readBack,
              onChanged: (v) => setState(() => _readBack = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text('Read back to the doctor, and confirmed', style: context.text.body),
            ),
          ),
        ],
      ),
    );
  }
}
