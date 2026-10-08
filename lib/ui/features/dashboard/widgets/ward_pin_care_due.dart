import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/lab_draw_schedule.dart' show onHospitalClock;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/fracture.dart';
import '../../../../data/models/standing_order_schedule.dart' show DueState;
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/orthopaedics/orthopaedics_dialogs.dart';

/// The ward's pinned devices - external fixators, skeletal traction,
/// K-wires - whose pin sites fall due for care, overdue first, so the nurse
/// doing the morning round cleans every fixator in one pass rather than
/// finding them chart by chart. Each is recorded from here.
///
/// Mirrors the draws list: due from two hours before, overdue after.
class WardPinCareDueCard extends StatelessWidget {
  final List<PinCareDue> items;

  /// The patient's name, and their bed, for a device.
  final String Function(PinCareDue item) patientOf;
  final String? Function(PinCareDue item) bedOf;

  /// The admission care recorded from here is filed under.
  final String? Function(PinCareDue item) encounterOf;

  /// Opens the patient's Orthopaedics page.
  final void Function(PinCareDue item)? onOpen;

  /// When due is measured from. The clock, unless a test fixes it.
  final DateTime? now;

  /// The hospital's UTC offset: a due time is shown on the hospital's
  /// clock, not the device's. Null: the device's own.
  final Duration? offset;

  const WardPinCareDueCard({
    super.key,
    required this.items,
    required this.patientOf,
    required this.bedOf,
    required this.encounterOf,
    this.onOpen,
    this.now,
    this.offset,
  });

  static bool get _mayRecord {
    if (!Get.isRegistered<AuthController>()) return false;
    final auth = Get.find<AuthController>();
    return auth.can(AppPermissions.recordVitals) ||
        auth.can(AppPermissions.enterProgressNote);
  }

  Future<void> _record(BuildContext context, PinCareDue item) async {
    final encounterId = encounterOf(item);
    if (encounterId == null) return;
    final auth =
        Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final o = await FractureObservationDialog.show(
      context,
      kind: FractureObservationKind.pinSite,
      fracture: item.fracture,
      devices: [item.fixation],
      device: item.fixation,
      encounterId: encounterId,
      recordedByName: auth?.user.value?.name,
    );
    if (o == null) return;
    try {
      await Get.find<PatientController>()
          .patientRepo
          .addFractureObservation(o);
      AppToast.success(
        'Pin-site care recorded',
        '${patientOf(item)}: ${item.fracture.label}',
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      AppToast.error(
          'Pin-site care not saved', '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final at = now ?? DateTime.now();
    final mayRecord = _mayRecord;
    final open = items.where((i) => i.stateAt(at) != DueState.upcoming).length;

    return AppCard(
      key: const Key('ward-pin-care-due'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            title: 'Pin-site care due',
            icon: LucideIcons.syringe,
            color: DueState.due.color,
            subtitle: 'Fixators, skeletal traction and K-wires: due from two '
                'hours before, overdue after',
          ),
          if (open > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(children: [
              AppBadge(
                  label: '$open to care for now', color: DueState.due.color),
            ]),
          ],
          if (items.isEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text('No pin-site care due in the next 12 hours.',
                style: context.text.bodySmall),
          ],
          for (final item in items) ...[
            const SizedBox(height: AppSpacing.sm),
            _row(context, item, at, mayRecord),
          ],
        ],
      ),
    );
  }

  Widget _row(
      BuildContext context, PinCareDue item, DateTime at, bool mayRecord) {
    final state = item.stateAt(at);
    final when = switch (state) {
      DueState.upcoming => 'in ${_span(item.dueAt.difference(at))}',
      DueState.due => 'due ${DateFormat('HH:mm').format(onHospitalClock(item.dueAt, offset))}',
      DueState.overdue => 'overdue by ${_span(at.difference(item.dueAt))}',
    };
    final x = item.fixation;
    final last = x.lastPinCareAt == null
        ? 'not cared for since it went on'
        : 'last ${_span(at.difference(x.lastPinCareAt!))} ago'
            '${x.lastPinSiteGrade == null ? '' : ', grade ${x.lastPinSiteGrade}'}';
    final bed = bedOf(item);
    final canRecord = mayRecord && encounterOf(item) != null;

    return AppInset(
      key: Key('pin-care-${x.id}'),
      child: InkWell(
        borderRadius: AppRadius.buttonAll,
        onTap: onOpen == null ? null : () => onOpen!(item),
        child: LayoutBuilder(builder: (context, constraints) {
          final who = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    bed == null || bed.isEmpty
                        ? patientOf(item)
                        : '${patientOf(item)} · Bed $bed',
                    style: context.text.cardTitle,
                  ),
                  AppBadge(label: when, color: state.color),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text('${item.fracture.label} · ${x.summary}',
                  style: context.text.body),
              Text(last, style: context.text.caption),
            ],
          );
          final button = canRecord
              ? OutlinedButton(
                  key: Key('pin-care-record-${x.id}'),
                  onPressed: () => _record(context, item),
                  child: const Text('Record care'),
                )
              : null;
          if (button == null) return who;
          // On a phone at a large text size the button goes under the name,
          // as in the draws list.
          if (constraints.maxWidth / AppDimensions.textFactor(context) < 320) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [who, const SizedBox(height: AppSpacing.xs), button],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: who),
              const SizedBox(width: AppSpacing.sm),
              button,
            ],
          );
        }),
      ),
    );
  }

  /// "45m", "2h", "2h 10m", "3d".
  static String _span(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours >= 48) return '${d.inDays}d';
    final m = d.inMinutes % 60;
    return m == 0 ? '${d.inHours}h' : '${d.inHours}h ${m}m';
  }
}
