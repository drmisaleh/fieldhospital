import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/consent.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../controllers/patient_session_registry.dart';
import '../../controllers/patient_session_controller.dart';
import 'consent_sheet_dialog.dart';

/// Asks for consent where the database will hold an order without it
/// (actions_guard_consent, 20261117100000), before the move is sent: a
/// "Consent needed" dialog that opens the consent sheet - consent, or an
/// emergency override - and lets the move go on once it is recorded.
///
/// The guard is the authority. Anything this cannot work out (no screen,
/// consents that will not load) is left to it, and its refusal reaches the
/// clinician in its own words.
abstract final class ConsentGate {
  /// Whether [order] may go from its status to [toStatus] now, having asked
  /// for consent if it was needed.
  static Future<bool> ensure(
    ClinicalAction order,
    String toStatus, {
    BuildContext? context,
  }) async {
    final category = order.actionCategory.name;
    if (!ConsentStanding.holds(category, order.status, toStatus)) return true;

    final standing = await _standing(order);
    if (standing == null || standing.coverage.allows) return true;

    final ctx = context ?? Get.context;
    if (ctx == null || !ctx.mounted) return true;
    final choice = await showAppDialog<_Choice>(
      context: ctx,
      builder: (_) => _ConsentNeededDialog(
        order: order,
        standing: standing,
        canRecord: _can(AppPermissions.recordConsent),
      ),
    );
    if (choice == null || !ctx.mounted) return false;

    final recorded = await take(
      order,
      context: ctx,
      emergency: choice == _Choice.emergency,
    );
    if (!recorded) return false;

    // The new consent comes back on the stream; give it a moment to.
    for (var i = 0; i < 10; i++) {
      final now = await _standing(order);
      if (now == null || now.coverage.allows) return true;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return false;
  }

  /// Opens the consent sheet for [order], linked to it: a consent, or with
  /// [emergency] an override. True when one was recorded.
  static Future<bool> take(
    ClinicalAction order, {
    BuildContext? context,
    bool emergency = false,
  }) async {
    final ctx = context ?? Get.context;
    if (ctx == null) return false;
    final people = await _people(order);
    if (!ctx.mounted) return false;
    if (people == null) {
      AppToast.error(
        'Consent needed',
        'The patient\'s chart could not be opened here. Record consent from '
            'the chart.',
      );
      return false;
    }
    final templates = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>().consentTemplates.toList()
        : const <ConsentTemplate>[];
    return ConsentSheetDialog.show(
      ctx,
      patient: people.$1,
      encounter: people.$2,
      templates: templates,
      orders: [order],
      initialActionId: order.id,
      emergency: emergency,
    );
  }

  static bool _can(String permission) =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(permission);

  /// Where [order] stands, from its encounter's consents; null if they
  /// cannot be read.
  static Future<ConsentStanding?> _standing(ClinicalAction order) async {
    try {
      final consents = await Get.find<DatabaseService>()
          .getEncounterConsentsStream(order.encounterId)
          .first
          .timeout(const Duration(seconds: 5));
      return ConsentStanding.of(
        actionId: order.id,
        encounterId: order.encounterId,
        category: order.actionCategory.name,
        consents: consents,
      );
    } catch (_) {
      return null;
    }
  }

  /// The patient and the encounter the order belongs to.
  static Future<(Patient, ClinicalService)?> _people(
    ClinicalAction order,
  ) async {
    if (!Get.isRegistered<PatientController>()) return null;
    final ctrl = Get.find<PatientController>();
    var patient = ctrl.patients.firstWhereOrNull(
      (p) => p.id == order.patientId,
    );
    if (patient == null) {
      try {
        final all = await Get.find<DatabaseService>().getPatientsOnce();
        patient = all.firstWhereOrNull((p) => p.id == order.patientId);
      } catch (_) {}
    }
    if (patient == null) return null;
    final encounter = ctrl.allEncounters.firstWhereOrNull(
      (e) => e.id == order.encounterId,
    );
    return (
      patient,
      encounter ??
          ClinicalService(
            id: order.encounterId,
            patientId: order.patientId,
            type: ServiceType.admission,
            timestamp: order.createdAt,
          ),
    );
  }
}

enum _Choice { consent, emergency }

class _ConsentNeededDialog extends StatelessWidget {
  final ClinicalAction order;
  final ConsentStanding standing;
  final bool canRecord;

  const _ConsentNeededDialog({
    required this.order,
    required this.standing,
    required this.canRecord,
  });

  @override
  Widget build(BuildContext context) {
    final refusal = standing.refusalFor(order.actionCategory.name) ?? '';
    return AppDialog(
      key: const Key('consent-needed'),
      title: 'Consent needed',
      subtitle: order.title,
      icon: LucideIcons.fileWarning,
      color: context.colors.dangerStrong,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (canRecord) ...[
          OutlinedButton(
            key: const Key('consent-needed-emergency'),
            onPressed: () => Navigator.of(context).pop(_Choice.emergency),
            child: const Text('Emergency override'),
          ),
          FilledButton(
            key: const Key('consent-needed-take'),
            onPressed: () => Navigator.of(context).pop(_Choice.consent),
            child: const Text('Take consent'),
          ),
        ],
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(refusal, style: context.text.body),
          if (!canRecord) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Ask a doctor who takes consent to record it on the chart.',
              style: context.text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// An order's consent as a pill: given, an override (awaiting its second
/// doctor or confirmed), refused, withdrawn, or none.
class ConsentBadge extends StatelessWidget {
  final ConsentStanding standing;

  /// Shows a given consent too, not only what needs attention.
  final bool showGiven;

  const ConsentBadge(this.standing, {super.key, this.showGiven = true});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final unconfirmed = standing.record?.awaitsCosign ?? false;
    final (String, Color, IconData)? look = switch (standing.coverage) {
      ConsentCoverage.given =>
        showGiven
            ? ('Consent given', colors.successStrong, LucideIcons.fileCheck2)
            : null,
      ConsentCoverage.emergency => (
        unconfirmed ? 'Override, unconfirmed' : 'Emergency override',
        colors.warningStrong,
        LucideIcons.siren,
      ),
      ConsentCoverage.refused => (
        'Consent refused',
        colors.dangerStrong,
        LucideIcons.ban,
      ),
      ConsentCoverage.withdrawn => (
        'Consent withdrawn',
        colors.dangerStrong,
        LucideIcons.fileX2,
      ),
      ConsentCoverage.none => (
        'No consent',
        colors.dangerStrong,
        LucideIcons.fileWarning,
      ),
    };
    if (look == null) return const SizedBox.shrink();
    final (label, color, icon) = look;
    return AppBadge(
      key: Key('consent-badge-${standing.coverage.name}'),
      label: label,
      color: color,
      icon: icon,
    );
  }
}

/// An open operation's or procedure's consent on its order row, from the
/// chart's consents. Shows nothing where the chart is not following this
/// order's encounter (a results inbox across patients), rather than
/// claiming there is no consent.
class OrderConsentPill extends StatelessWidget {
  final ClinicalAction action;

  const OrderConsentPill({super.key, required this.action});

  static const _closed = {
    'cancelled',
    'discontinued',
    'completed',
    'performed',
    'done',
  };

  @override
  Widget build(BuildContext context) {
    if (_closed.contains(action.status.toLowerCase())) {
      return const SizedBox.shrink();
    }
    final session = _chartSession(context);
    if (session == null) return const SizedBox.shrink();
    return Obx(() {
      if (session.boundConsentsEncounterId != action.encounterId) {
        return const SizedBox.shrink();
      }
      final standing = ConsentStanding.of(
        actionId: action.id,
        encounterId: action.encounterId,
        category: action.actionCategory.name,
        consents: session.selectedEncounterConsents,
      );
      return ConsentBadge(standing);
    });
  }
}


/// A notice for an order that cannot go ahead - no consent, refused,
/// withdrawn - with a way to take consent; or for an emergency override
/// still waiting for its second doctor. Nothing when consent stands.
class ConsentNotice extends StatelessWidget {
  final ClinicalAction order;
  final ConsentStanding standing;

  const ConsentNotice({super.key, required this.order, required this.standing});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final record = standing.record;
    final blocked = !standing.coverage.allows;
    final unconfirmed = record?.awaitsCosign ?? false;
    if (!blocked && !unconfirmed) return const SizedBox.shrink();
    final color = blocked ? colors.dangerStrong : colors.warningStrong;
    final canRecord = ConsentGate._can(AppPermissions.recordConsent);
    return AppCard(
      key: const Key('consent-notice'),
      borderColor: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                blocked ? LucideIcons.fileWarning : LucideIcons.siren,
                size: AppDimensions.iconMd,
                color: color,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  blocked
                      ? (standing.refusalFor(order.actionCategory.name) ?? '')
                      : '${record!.summaryLine}. A second doctor confirms '
                            'it on the chart\'s Consents card.',
                  style: context.text.body,
                ),
              ),
            ],
          ),
          if (blocked && canRecord) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                FilledButton.tonalIcon(
                  key: const Key('consent-notice-take'),
                  style: AppButtonStyles.dense(),
                  onPressed: () => ConsentGate.take(order, context: context),
                  icon: const Icon(
                    LucideIcons.fileSignature,
                    size: AppDimensions.iconSm,
                  ),
                  label: const Text('Take consent'),
                ),
                TextButton(
                  style: AppButtonStyles.dense(),
                  onPressed: () =>
                      ConsentGate.take(order, context: context, emergency: true),
                  child: const Text('Emergency override'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The encounter's emergency overrides still waiting for a second doctor,
/// in the Action Centre: who recorded each and when, overdue once past the
/// hospital's limit (hospital_settings.consent_override_confirm_hours), and
/// a Confirm for any other doctor who may confirm one.
class PendingOverridesBanner extends StatefulWidget {
  final String encounterId;

  /// When "now" is, for overdue. The clock, unless a test fixes it.
  final DateTime? now;

  const PendingOverridesBanner({
    super.key,
    required this.encounterId,
    this.now,
  });

  @override
  State<PendingOverridesBanner> createState() => _PendingOverridesBannerState();
}

class _PendingOverridesBannerState extends State<PendingOverridesBanner> {
  int _hours = 24;
  final Set<String> _confirming = {};

  @override
  void initState() {
    super.initState();
    _loadHours();
  }

  Future<void> _loadHours() async {
    try {
      final hours = await Get.find<DatabaseService>()
          .getConsentOverrideConfirmHours();
      if (mounted) setState(() => _hours = hours);
    } catch (_) {}
  }

  Future<void> _confirm(ConsentRecord r) async {
    setState(() => _confirming.add(r.id));
    try {
      await Get.find<DatabaseService>().cosignEmergencyConsent(r.id);
      AppToast.success('Override confirmed', r.reference);
    } catch (e) {
      AppToast.error('Not confirmed', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _confirming.remove(r.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _chartSession(context);
    if (session == null) return const SizedBox.shrink();
    final canCosign = ConsentGate._can(AppPermissions.cosignEmergencyConsent);
    final me = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().user.value?.uid
        : null;
    return Obx(() {
      if (session.boundConsentsEncounterId != widget.encounterId) {
        return const SizedBox.shrink();
      }
      final pending = [
        for (final c in session.selectedEncounterConsents)
          if (c.encounterId == widget.encounterId && c.awaitsCosign) c,
      ];
      if (pending.isEmpty) return const SizedBox.shrink();
      final colors = context.colors;
      final now = widget.now ?? DateTime.now();
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: AppCard(
          key: const Key('pending-overrides-banner'),
          borderColor: colors.warningStrong,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSectionHeader(
                title: pending.length == 1
                    ? '1 emergency override to confirm'
                    : '${pending.length} emergency overrides to confirm',
                icon: LucideIcons.siren,
                subtitle:
                    'Operated on without consent; a second doctor confirms '
                    'within $_hours hours',
              ),
              for (final r in pending) ...[
                Divider(height: AppSpacing.xl, color: colors.divider),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(r.procedureDescription, style: context.text.cardTitle),
                    if (r.obtainedAt != null &&
                        now.difference(r.obtainedAt!).inMinutes >= _hours * 60)
                      AppBadge(
                        key: Key('override-overdue-${r.id}'),
                        label: 'Overdue',
                        color: colors.dangerStrong,
                        icon: LucideIcons.alarmClock,
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  '${r.obtainedByName ?? 'A doctor'} · ${r.reference} · '
                  '${r.emergencyReason ?? ''}',
                  style: context.text.bodySmall,
                ),
                if (canCosign && me != null && me != r.obtainedById) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    children: [
                      FilledButton.tonal(
                        key: Key('override-confirm-${r.id}'),
                        style: AppButtonStyles.dense(),
                        onPressed: _confirming.contains(r.id)
                            ? null
                            : () => _confirm(r),
                        child: const Text('Confirm as second doctor'),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      );
    });
  }
}


/// The chart this widget sits in, or the focused one; null outside any
/// chart (a portal list, a bare test), where there is nothing to show.
PatientSessionController? _chartSession(BuildContext context) =>
    PatientScope.maybeOf(context) ??
    (Get.isRegistered<PatientSessionRegistry>()
        ? Get.find<PatientSessionRegistry>().current
        : null);
