import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../app/utils/app_datetime_utils.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/care_order_kind.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_toast.dart';
import 'standing_frequency_hint.dart';
import 'care_order_fields.dart';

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
Future<bool> enterVerbalOrderDialog(
  BuildContext context, {
  required String encounterId,
  required String patientId,
}) async {
  final entered = await showDialog<(ClinicalAction, String, UserProfile)>(
    context: context,
    builder: (_) => _VerbalOrderDialog(encounterId: encounterId, patientId: patientId),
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

  const _VerbalOrderDialog({required this.encounterId, required this.patientId});

  @override
  State<_VerbalOrderDialog> createState() => _VerbalOrderDialogState();
}

class _VerbalOrderDialogState extends State<_VerbalOrderDialog> {
  String _mode = 'verbal';
  UserProfile? _doctor;
  ActionCategory _category = ActionCategory.laboratory;
  String _modality = 'X-ray';
  ActionPriority _priority = ActionPriority.urgent;
  bool _readBack = false;
  final _what = TextEditingController();
  final _frequency = TextEditingController();

  /// A care order given by telephone - "keep him nil by mouth from
  /// midnight", "he's DNR" - is entered as what it is, not as free text.
  CareOrderKind? _careKind;
  CareSpec? _careSpec;

  CareSpec? get _care =>
      _category == ActionCategory.nursingInstruction && _careKind != null
          ? (_careSpec ?? CareSpec(_careKind!))
          : null;

  @override
  void dispose() {
    _what.dispose();
    _frequency.dispose();
    super.dispose();
  }

  /// Everyone who may place orders, by name.
  List<UserProfile> get _doctors {
    if (!Get.isRegistered<AuthController>()) return const [];
    final auth = Get.find<AuthController>();
    return auth.userCache.values
        .where((u) =>
            u.isActive &&
            (auth.rolesMap[u.role]?.hasPermission(AppPermissions.createClinicalPlan) ?? false))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  bool get _standing =>
      _category == ActionCategory.monitoring || _category == ActionCategory.nursingInstruction;

  String get _whatLabel => switch (_category) {
        ActionCategory.laboratory => 'Tests (separate with commas)',
        ActionCategory.radiology => 'Body site (e.g. Chest)',
        ActionCategory.procedure => 'Procedure',
        ActionCategory.bedsideIntervention => 'Intervention',
        ActionCategory.monitoring => 'What to monitor',
        ActionCategory.nursingInstruction => 'Instruction',
        ActionCategory.consultation => 'Specialty and reason',
        _ => 'Order',
      };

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
        ActionCategory.radiology => {'modality': _modality, 'bodySite': what},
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

  @override
  Widget build(BuildContext context) {
    final doctors = _doctors;
    final care = _care;
    final ready = _doctor != null &&
        _readBack &&
        (care != null ? care.missing.isEmpty : _what.text.trim().isNotEmpty);
    return AlertDialog(
      title: const Text('Verbal or telephone order'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<String>(
                key: const Key('verbal-mode'),
                segments: const [
                  ButtonSegment(value: 'verbal', label: Text('Verbal')),
                  ButtonSegment(value: 'telephone', label: Text('Telephone')),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<UserProfile>(
                key: const Key('verbal-doctor'),
                initialValue: _doctor,
                decoration: const InputDecoration(
                  labelText: 'Given by',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final d in doctors) DropdownMenuItem(value: d, child: Text(d.name)),
                ],
                onChanged: (d) => setState(() => _doctor = d),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ActionCategory>(
                key: const Key('verbal-category'),
                initialValue: _category,
                decoration: const InputDecoration(
                  labelText: 'Order type',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final c in verbalOrderCategories)
                    DropdownMenuItem(value: c, child: Text(c.displayName)),
                ],
                onChanged: (c) => setState(() => _category = c ?? _category),
              ),
              if (_category == ActionCategory.radiology) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _modality,
                  decoration: const InputDecoration(
                    labelText: 'Modality',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final m in const ['X-ray', 'Ultrasound', 'CT'])
                      DropdownMenuItem(value: m, child: Text(m)),
                  ],
                  onChanged: (m) => setState(() => _modality = m ?? _modality),
                ),
              ],
              if (_category == ActionCategory.nursingInstruction) ...[
                const SizedBox(height: 12),
                CareKindChips(
                  kind: _careKind,
                  onChanged: (k) => setState(() {
                    _careKind = k;
                    _careSpec = k == null ? null : CareSpec(k);
                  }),
                ),
              ],
              const SizedBox(height: 12),
              if (care != null)
                CareOrderFields(
                  key: ValueKey(care.kind),
                  spec: care,
                  onChanged: (spec) => setState(() => _careSpec = spec),
                )
              else
                TextField(
                  key: const Key('verbal-what'),
                  controller: _what,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: _whatLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
              if (_standing) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('verbal-frequency'),
                  controller: _frequency,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Frequency (e.g. q15m, q1h)',
                    border: OutlineInputBorder(),
                  ),
                ),
                StandingFrequencyHint(controller: _frequency),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final p in const [
                    ActionPriority.routine,
                    ActionPriority.urgent,
                    ActionPriority.emergency,
                  ])
                    ChoiceChip(
                      label: Text(p.displayName),
                      selected: _priority == p,
                      onSelected: (_) => setState(() => _priority = p),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                key: const Key('verbal-read-back'),
                value: _readBack,
                onChanged: (v) => setState(() => _readBack = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Read back to the doctor, and confirmed'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('confirm-verbal-order'),
          onPressed: !ready ? null : () => Navigator.of(context).pop((_order(), _mode, _doctor!)),
          child: const Text('Enter order'),
        ),
      ],
    );
  }
}
