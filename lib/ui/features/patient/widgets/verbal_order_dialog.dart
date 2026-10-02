import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design_system/design_system.dart';

import '../../../../app/utils/app_datetime_utils.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/care_order_kind.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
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
            onChanged: (c) => setState(() => _category = c ?? _category),
          ),
          if (_category == ActionCategory.radiology) ...[
            gap,
            DropdownButtonFormField<String>(
              initialValue: _modality,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Modality'),
              items: [
                for (final m in const ['X-ray', 'Ultrasound', 'CT'])
                  DropdownMenuItem(value: m, child: Text(m)),
              ],
              onChanged: (m) => setState(() => _modality = m ?? _modality),
            ),
          ],
          if (_category == ActionCategory.nursingInstruction) ...[
            gap,
            CareKindChips(
              kind: _careKind,
              onChanged: (k) => setState(() {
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
              onChanged: (spec) => setState(() => _careSpec = spec),
            )
          else
            TextField(
              key: const Key('verbal-what'),
              controller: _what,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: _whatLabel),
            ),
          if (_standing) ...[
            gap,
            TextField(
              key: const Key('verbal-frequency'),
              controller: _frequency,
              onChanged: (_) => setState(() {}),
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
                  onSelected: (_) => setState(() => _priority = p),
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
