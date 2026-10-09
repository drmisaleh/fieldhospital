import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/follow_up_due.dart';
import '../../../../data/models/lab_draw_schedule.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../design_system/design_system.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import 'consents/consent_gate.dart';
import 'discharge_encounter_dialog.dart';
import 'medication_action_trail_widget.dart';
import 'result_report_sheet.dart';
import 'schedule_study_dialog.dart';
import 'lab_trend_sheet.dart';
import 'order_history_sheet.dart';
import '../../radiology/widgets/imaging_findings_dialogs.dart';
import '../../radiology/widgets/imaging_referral.dart';
import 'order_reason_dialog.dart';

/// One order in the Orders & Plan tab, the same in the list of every order
/// and inside a plan: what it is and how urgent, where it stands, who ordered
/// it and how long ago, its result once there is one, and the next step on it
/// when the viewer may take that step. Tapping it opens the order where it is
/// worked on, when there is such a place the viewer may open.
class OrderRow extends StatelessWidget {
  final ClinicalAction action;

  /// The chart's patient and encounter, which the lab and imaging record
  /// pages open with.
  final Patient? patient;
  final ClinicalService? encounter;

  /// The encounter's structured lab results, each with its flag.
  final List<LabResult> labResults;

  /// Lists a medication's changes under it, as the plan view does.
  final bool showMedicationTrail;

  /// When "ago" is measured from. The clock, unless a test fixes it.
  final DateTime? now;

  /// When each standing order on the encounter is next due. A standing
  /// order with a frequency says when it was last done and is due again.
  final StandingSchedule schedule;

  /// When true, row displays a selection checkbox for batch operations.
  final bool isSelectable;

  /// Whether this row is selected in batch mode.
  final bool isSelected;

  /// Callback when the selection state changes.
  final ValueChanged<bool?>? onSelected;

  /// One dense row for scanning a long list: the order and every flag on it,
  /// one line of who, when and when due, and its result - without the
  /// sign-off trail or a medication's changes, which the full row and the
  /// order itself still show.
  final bool compact;

  /// What the list worked out about this order when its data last changed:
  /// its step, its latest lab values, where it stands. Worked out here, once
  /// a build, when the row stands on its own.
  final OrderFacts? facts;

  /// Ticks each minute, for the row's "3h ago" and "Overdue by 45m": only
  /// those lines are built again as the time passes, not the row or the
  /// list around it.
  final ValueListenable<DateTime>? clock;

  const OrderRow({
    super.key,
    required this.action,
    this.patient,
    this.encounter,
    this.labResults = const [],
    this.showMedicationTrail = false,
    this.now,
    this.schedule = StandingSchedule.none,
    this.isSelectable = false,
    this.isSelected = false,
    this.onSelected,
    this.compact = false,
    this.facts,
    this.clock,
  });

  static AuthController? get _auth =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;

  static bool _can(String permission) => _auth?.can(permission) ?? false;

  /// The step this viewer is offered: the first on the order they may take,
  /// so a nurse acknowledges a standing order where a doctor discontinues
  /// it. None when there is nothing left to do from here, or when the server
  /// would refuse them.
  static ActionStep? stepFor(ClinicalAction action) => viewerStepFor(action, _can);

  /// A follow-up offers Cancel beside Mark done, to whoever may place
  /// orders: it is closed one way or the other, and both are theirs.
  ///
  /// A draw of a repeating lab series offers Stop series beside its own
  /// step, to the same: the rest of the series is theirs to stop.
  ///
  /// A lab, an imaging study, a procedure or a consult not yet done offers
  /// Cancel, with a reason, to the same.
  static ActionStep? secondaryStepFor(ClinicalAction action) =>
      viewerSecondaryStepFor(action, _can, first: stepFor(action));

  /// The facts the list handed on, or worked out now for a row on its own.
  OrderFacts _factsOf() {
    final handed = facts;
    if (handed != null && identical(handed.action, action)) return handed;
    return OrderFacts.of(action, labResults: labResults, schedule: schedule, can: _can);
  }

  /// [build] with the time as of now: the clock's, as it ticks, when there
  /// is one; null without one, for the row's own idea of now.
  Widget _timed(Widget Function(DateTime? at) build) {
    final ticking = clock;
    if (ticking == null) return build(null);
    return ValueListenableBuilder<DateTime>(
      valueListenable: ticking,
      builder: (_, at, _) => build(_later(at)),
    );
  }

  /// The clock's time, or the schedule's when the list was worked out since
  /// the clock last ticked.
  DateTime _later(DateTime at) => at.isAfter(schedule.now) ? at : schedule.now;

  /// Whether the signed-in clinician is the doctor named on [action], who
  /// cosigns their own verbal order without a reason (cosign_order).
  static bool isNamedDoctor(ClinicalAction action) {
    final uid = _auth?.user.value?.uid;
    return uid != null && uid.isNotEmpty && action.requestedById == uid;
  }

  /// Stopping a standing order takes it off every nurse's list, so it is
  /// asked first, and why: the reason stays on the order's history. Null
  /// when the clinician keeps it.
  Future<String?> _askReason(BuildContext context, ActionStepKind kind) => showDialog<String>(
        context: context,
        builder: (_) => switch (kind) {
          ActionStepKind.cancelFollowUp => OrderReasonDialog.cancelFollowUp(orderTitle: action.title),
          ActionStepKind.completeFollowUp =>
            OrderReasonDialog.completeFollowUp(orderTitle: action.title),
          ActionStepKind.stopSeries => OrderReasonDialog.stopSeries(orderTitle: action.title),
          ActionStepKind.cancelOrder => OrderReasonDialog.cancelOrder(orderTitle: action.title),
          ActionStepKind.cosign => OrderReasonDialog.cosign(
              orderTitle: action.title,
              givenBy: _auth?.getUserName(action.requestedById, fallback: action.requestedBy) ??
                  action.requestedBy,
            ),
          _ => OrderReasonDialog.discontinue(orderTitle: action.title),
        },
      );

  /// Where tapping opens the order, or null when there is nowhere this viewer
  /// may go. A lab opens its result - values, ranges, flags, and who signed
  /// it off - and an imaging study its report and images, with the
  /// department's entry page one step on for whoever may enter results; they
  /// used to open straight onto that page, or nothing.
  VoidCallback? _opener(BuildContext context, ActionStep? step) {
    final encounterId = encounter?.id ?? action.encounterId;
    void toChartTab(EncounterTab tab) =>
        context.go(AppLinks.encounter(encounterId, tab: tab));
    Map<String, dynamic> recordExtra() => {
          'patient': patient,
          'encounter': encounter,
          'existingRequest': action,
          'isRequestingMode': false,
        };

    // An order with no screen of its own to be worked on opens its history:
    // who ordered it, took it on, carried it out or stopped it, and when.
    void history() => OrderHistorySheet.show(context, action);

    switch (action.actionCategory) {
      case ActionCategory.surgery:
        if (!_can(AppPermissions.accessOtPortal)) return null;
        return () => context.push(
              AppLinks.surgicalDossier(action.id),
              extra: action is SurgeryActionOrder ? action : null,
            );
      case ActionCategory.laboratory:
        final order = action;
        if (order is! LabActionOrder) return history;
        final mayEnter =
            _can(AppPermissions.enterLabResults) && patient != null && encounter != null;
        final review = step?.kind == ActionStepKind.review ? step : null;
        return () => LabResultSheet.show(
              context,
              order: order,
              labResults: labResults,
              onEnterResults: mayEnter
                  ? () => context.push('${Routes.LAB_PORTAL}/${order.id}', extra: recordExtra())
                  : null,
              onReview: review == null ? null : () => _takeStep(context, review),
            );
      case ActionCategory.radiology:
        final order = action;
        if (order is! RadiologyActionOrder) return history;
        final mayReport = _can(AppPermissions.uploadImaging) && patient != null && encounter != null;
        final review = step?.kind == ActionStepKind.review ? step : null;
        return () => ImagingReportSheet.show(
              context,
              order: order,
              onEnterReport: mayReport
                  ? () => context.push('${Routes.RADIOLOGY_PORTAL}/${order.id}',
                      extra: recordExtra())
                  : null,
              onReview: review == null ? null : () => _takeStep(context, review),
            );
      case ActionCategory.medication:
        if (encounterId.isEmpty) return null;
        return () => toChartTab(EncounterTab.medications);
      case ActionCategory.disposition:
      case ActionCategory.referral:
        if (encounterId.isEmpty) return null;
        return () => toChartTab(EncounterTab.disposition);
      default:
        return history;
    }
  }

  /// Executes a single status, specimen, or review step for [action].
  /// Returns true if successfully updated. A critical result is signed off
  /// with [criticalResponse], what was done about it; an imaging study is
  /// scheduled for [scheduledAt].
  static Future<bool> executeStep(
    ClinicalAction action,
    ActionStep step, {
    String? criticalResponse,
    String? reason,
    DateTime? scheduledAt,
  }) async {
    final db = Get.find<DatabaseService>();
    // Both keep the reason on the order's history.
    if (step.kind == ActionStepKind.discontinue) {
      await db.discontinueOrder(action.id, reason ?? '');
      return true;
    }
    if (step.kind == ActionStepKind.cancelOrder) {
      await db.cancelOrder(action.id, reason ?? '');
      return true;
    }
    if (step.kind == ActionStepKind.release) {
      await db.releaseOrders([action.id]);
      return true;
    }
    if (step.kind == ActionStepKind.completeFollowUp) {
      await db.completeFollowUp(action.id, note: reason);
      return true;
    }
    if (step.kind == ActionStepKind.cancelFollowUp) {
      await db.cancelFollowUp(action.id, reason ?? '');
      return true;
    }
    if (step.kind == ActionStepKind.stopSeries) {
      final series = action is LabActionOrder ? action.seriesId : null;
      if (series == null) return false;
      await db.stopLabSeries(series, reason ?? '');
      return true;
    }
    if (step.kind == ActionStepKind.cosign) {
      // The doctor named on it cosigns without one; anyone else gives a
      // reason, which cosign_order refuses to go without.
      final why = reason?.trim();
      await db.cosignOrder(action.id, reason: why == null || why.isEmpty ? null : why);
      return true;
    }
    if (step.kind == ActionStepKind.review) {
      await db.reviewResult(action.id, criticalResponse: criticalResponse);
      return true;
    }
    if (step.kind == ActionStepKind.specimen && step.toStage != null) {
      await db.advanceLabSpecimen(labRequestId: action.id, to: step.toStage!);
      return true;
    }
    if (step.kind == ActionStepKind.check) {
      await db.recordStandingOrderCheck(action.id);
      return true;
    }
    if (step.kind == ActionStepKind.acknowledge) {
      await db.acknowledgeOrders([action.id]);
      return true;
    }
    if (step.kind == ActionStepKind.status && step.toStatus != null) {
      // A procedure is not marked done without consent
      // (actions_guard_consent): ask for it here, before the server refuses.
      if (!await ConsentGate.ensure(action, step.toStatus!)) return false;
      await db.updateActionStatus(
        collectionName: action.actionCategory.collectionName,
        actionId: action.id,
        newStatus: step.toStatus!,
        scheduledAt: scheduledAt,
      );
      return true;
    }
    return false;
  }

  /// A doctor's ultrasound, reported by the doctor who performed it: it is
  /// completed with the findings, for the ordering doctor to sign off.
  Future<void> _reportImaging(BuildContext context, RadiologyActionOrder order) async {
    final report = await showDialog<UltrasoundReport>(
      context: context,
      builder: (_) => UltrasoundReportDialog(orderTitle: order.title),
    );
    if (report == null) return;
    final now = DateTime.now();
    try {
      await Get.find<DatabaseService>().updateRadiologyRequest(order.copyWith(
        status: 'completed',
        updatedAt: now,
        completedAt: now,
        reportSummary: report.findings,
        criticalFinding: report.criticalFinding,
      ));
      AppToast.success('Findings recorded', order.title);
    } catch (e) {
      AppToast.error('Findings not recorded', e is StateError ? e.message : '$e');
    }
  }

  /// A study done elsewhere: the patient is referred, with the receiving
  /// hospital and any appointment, and the letter printed to carry.
  Future<void> _referImaging(BuildContext context, RadiologyActionOrder order) async {
    final referral = await showDialog<ImagingReferral>(
      context: context,
      builder: (_) => ReferImagingDialog(order: order),
    );
    if (referral == null) return;
    final now = DateTime.now();
    try {
      await Get.find<DatabaseService>().updateRadiologyRequest(order.copyWith(
        status: 'referred',
        updatedAt: now,
        referralFacility: referral.facility,
        referredAt: now,
        appointmentAt: referral.appointmentAt,
      ));
      AppToast.success('Referred', '${order.title} to ${referral.facility}');
    } catch (e) {
      AppToast.error('Not referred', e is StateError ? e.message : '$e');
      return;
    }
    if (referral.printLetter) {
      await printImagingReferral(
        order,
        patient: patient,
        facility: referral.facility,
        appointmentAt: referral.appointmentAt,
      );
    }
  }

  /// A referred study's report from the hospital that did it, which
  /// completes it for the ordering doctor to sign off.
  Future<void> _enterOutsideReport(BuildContext context, RadiologyActionOrder order) async {
    final report = await showDialog<OutsideImagingReport>(
      context: context,
      builder: (_) => OutsideImagingReportDialog(order: order),
    );
    if (report == null) return;
    final now = DateTime.now();
    try {
      await Get.find<DatabaseService>().updateRadiologyRequest(order.copyWith(
        status: 'completed',
        updatedAt: now,
        completedAt: now,
        referralFacility: report.facility,
        outsidePerformedAt: report.performedAt,
        reportSummary: report.findings,
        criticalFinding: report.criticalFinding,
      ));
      AppToast.success('Outside report entered', order.title);
    } catch (e) {
      AppToast.error('Report not entered', e is StateError ? e.message : '$e');
    }
  }

  Future<void> _takeStep(BuildContext context, ActionStep step) async {
    switch (step.kind) {
      case ActionStepKind.dossier:
        context.push(
          AppLinks.surgicalDossier(action.id),
          extra: action is SurgeryActionOrder ? action : null,
        );
        return;
      case ActionStepKind.discharge:
        if (action case final DispositionActionOrder order) {
          await _executeDisposition(context, order);
        }
        return;
      case ActionStepKind.imagingReport:
        if (action case final RadiologyActionOrder order) {
          await _reportImaging(context, order);
        }
        return;
      case ActionStepKind.imagingReferral:
        if (action case final RadiologyActionOrder order) {
          await _referImaging(context, order);
        }
        return;
      case ActionStepKind.outsideReport:
        if (action case final RadiologyActionOrder order) {
          await _enterOutsideReport(context, order);
        }
        return;
      case ActionStepKind.specimen:
      case ActionStepKind.status:
      case ActionStepKind.review:
      case ActionStepKind.check:
      case ActionStepKind.acknowledge:
      case ActionStepKind.discontinue:
      case ActionStepKind.release:
      case ActionStepKind.cosign:
      case ActionStepKind.completeFollowUp:
      case ActionStepKind.cancelFollowUp:
      case ActionStepKind.stopSeries:
      case ActionStepKind.cancelOrder:
        break;
    }
    // A timed draw taken early - the cannula is in now - is asked about,
    // never refused: it is the 06:00 bloods at 22:00 by mistake that is not.
    if (step.kind == ActionStepKind.specimen &&
        step.toStage == LabSpecimenStage.collected &&
        isScheduledDraw(action, DateTime.now())) {
      final drawAt = (action as LabActionOrder).drawAt!;
      if (!context.mounted) return;
      final early = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('early-draw-dialog'),
          title: const Text('Draw it now?'),
          content: Text(
            '${action.title} is scheduled for '
            '${DateFormat('EEE d MMM HH:mm').format(drawAt)}. Mark it drawn now instead?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep scheduled')),
            FilledButton(
              key: const Key('confirm-early-draw'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Mark drawn now'),
            ),
          ],
        ),
      );
      if (early != true || !context.mounted) return;
    }
    // A step that closes the order is asked first: one tap on the wrong
    // row used to mark a procedure performed or a consult seen.
    if (step.closesOrder) {
      if (!context.mounted) return;
      final sure = await _confirmClosingStep(context, step);
      if (sure != true || !context.mounted) return;
    }
    final discontinuing = step.kind == ActionStepKind.discontinue;
    String? reason;
    if (discontinuing ||
        step.kind == ActionStepKind.cancelFollowUp ||
        step.kind == ActionStepKind.completeFollowUp ||
        step.kind == ActionStepKind.stopSeries ||
        step.kind == ActionStepKind.cancelOrder ||
        // Cosigning another doctor's verbal order is done with a reason.
        (step.kind == ActionStepKind.cosign && !isNamedDoctor(action))) {
      if (!context.mounted) return;
      reason = await _askReason(context, step.kind);
      if (reason == null) return;
    }
    // A study is scheduled for a time, which the ward then sees on it.
    DateTime? scheduledAt;
    if (step.schedulesStudy) {
      if (!context.mounted) return;
      scheduledAt = await ScheduleStudyDialog.show(context, orderTitle: action.title);
      if (scheduledAt == null) return;
    }
    // A critical value, or an imaging report's critical finding, is signed
    // off with what was done about it, which review_result refuses to go
    // without.
    final reviewing = step.kind == ActionStepKind.review;
    final criticalValues =
        reviewing ? _labValues().where((r) => r.isCritical).toList() : const <LabResult>[];
    final order = action;
    final criticalFinding =
        reviewing && order is RadiologyActionOrder ? order.criticalFinding : null;
    String? criticalResponse;
    if (criticalValues.isNotEmpty || criticalFinding != null) {
      if (!context.mounted) return;
      criticalResponse = await showDialog<String>(
        context: context,
        builder: (_) => _CriticalResponseDialog(
          title: action.title,
          values: criticalValues,
          finding: criticalFinding,
        ),
      );
      if (criticalResponse == null) return;
    }
    try {
      final success = await executeStep(
        action,
        step,
        criticalResponse: criticalResponse,
        reason: reason,
        scheduledAt: scheduledAt,
      );
      if (!success) return;
      if (step.kind == ActionStepKind.review) {
        AppToast.success(
          criticalResponse == null ? 'Result reviewed' : 'Critical result signed off',
          '${action.title}: signed off.',
          duration: const Duration(seconds: 2),
        );
        return;
      }
      if (discontinuing) {
        AppToast.success('Order discontinued', '${action.title} is no longer in force.',
            duration: const Duration(seconds: 2));
        return;
      }
      if (step.kind == ActionStepKind.completeFollowUp) {
        AppToast.success('Follow-up done', '${action.title} is closed.',
            duration: const Duration(seconds: 2));
        return;
      }
      if (step.kind == ActionStepKind.cancelFollowUp) {
        AppToast.success('Follow-up cancelled', '${action.title} is withdrawn.',
            duration: const Duration(seconds: 2));
        return;
      }
      if (step.kind == ActionStepKind.cancelOrder) {
        AppToast.success('Order cancelled', '${action.title} is withdrawn.',
            duration: const Duration(seconds: 2));
        return;
      }
      if (step.kind == ActionStepKind.stopSeries) {
        AppToast.success('Series stopped', '${action.title}: the draws not yet taken are cancelled.',
            duration: const Duration(seconds: 2));
        return;
      }
      if (step.kind == ActionStepKind.cosign) {
        AppToast.success('Order cosigned', '${action.title}: confirmed as given.',
            duration: const Duration(seconds: 2));
        return;
      }
      if (step.kind == ActionStepKind.release) {
        AppToast.success('Order released', '${action.title} is now in force.',
            duration: const Duration(seconds: 2));
        return;
      }
      if (step.kind == ActionStepKind.acknowledge) {
        AppToast.success('Acknowledged', '${action.title}: seen by nursing.',
            duration: const Duration(seconds: 2));
        return;
      }
      if (scheduledAt != null) {
        AppToast.success(
          'Study scheduled',
          '${action.title}: ${DateFormat('EEE d MMM HH:mm').format(scheduledAt)}.',
          duration: const Duration(seconds: 2),
        );
        return;
      }
      if (step.kind == ActionStepKind.check) {
        AppToast.success(
          'Recorded',
          '${action.title}: done at ${DateFormat.Hm().format(DateTime.now())}.',
          duration: const Duration(seconds: 2),
        );
        return;
      }
      AppToast.success(
        'Order updated',
        step.kind == ActionStepKind.specimen
            ? '${action.title}: specimen ${step.toStage!.label.toLowerCase()}.'
            : '${action.title} marked ${step.toStatus!.replaceAll('_', ' ')}.',
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      // The server's words: it knows whose step this was.
      AppToast.error('Order not updated', '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  /// Asks before a step that closes the order: what it is, and what it
  /// becomes. True when the clinician goes ahead.
  Future<bool?> _confirmClosingStep(BuildContext context, ActionStep step) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('confirm-step-dialog'),
          title: Text('${step.label}?'),
          content: Text(
            '"${action.title}" will be marked ${step.toStatus!.replaceAll('_', ' ')}. '
            'It is recorded on the order\'s history with your name.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Go back'),
            ),
            FilledButton(
              key: const Key('confirm-step'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(step.label),
            ),
          ],
        ),
      );

  /// A disposition order is carried out through the discharge dialog - the
  /// one path that runs the bedside checklist, creates the follow-up and
  /// records the discharge with it.
  Future<void> _executeDisposition(
    BuildContext context,
    DispositionActionOrder order,
  ) async {
    final chartEncounter = encounter ??
        (Get.isRegistered<DashboardController>()
            ? Get.find<DashboardController>()
                .allEncounters
                .firstWhereOrNull((e) => e.id == order.encounterId)
            : null);
    if (chartEncounter == null) {
      AppToast.snackbar(
        'Disposition order',
        "Open the patient's chart to carry this order out.",
      );
      return;
    }
    await DischargeEncounterDialog.show(
      context,
      encounter: chartEncounter,
      patientId: order.patientId,
      pendingDispositionOrder: order,
    );
  }

  String _ago(DateTime at, {DateTime? clockNow}) {
    final waited = (now ?? clockNow ?? DateTime.now()).difference(at);
    return waited.inMinutes < 1
        ? 'just now'
        : waited.inHours < 1
            ? '${waited.inMinutes}m ago'
            : waited.inDays < 1
                ? '${waited.inHours}h ago'
                : '${waited.inDays}d ago';
  }

  /// "Ordered 3h ago by Dr Haddad".
  String _orderedLine(DateTime? clockNow) {
    final by = _auth?.getUserName(action.requestedById, fallback: action.requestedBy) ??
        action.requestedBy;
    return 'Ordered ${_ago(action.createdAt, clockNow: clockNow)} by $by';
  }

  /// When a scheduled standing order was last done and is due again:
  /// "Overdue by 45m · last done 09:30 by Amal", and the first part alone
  /// for the compact row. Null for any other order.
  ///
  /// A follow-up says when it is due by: "Due by Thu 3 Oct 14:00 · in 2d",
  /// "Overdue by 6h · was due Wed 2 Oct 08:00".
  ///
  /// A scheduled imaging study says when it is booked for.
  ({String line, String when, DueState state})? _dueLine(DateTime at) {
    String clock(DateTime t) {
      final sameDay = t.year == at.year && t.month == at.month && t.day == at.day;
      return (sameDay ? DateFormat.Hm() : DateFormat('d MMM HH:mm')).format(t);
    }

    // A timed lab draw: "Draw at 06:00 · in 8h · 2 of 3".
    final draw = LabDrawDue.of(action);
    if (draw != null) {
      final state = draw.stateAt(at);
      final order = action as LabActionOrder;
      final of = order.isInSeries ? ' · ${order.seriesIndex} of ${order.seriesCount}' : '';
      final when = switch (state) {
        DueState.upcoming => 'Draw at ${clock(draw.drawAt)}',
        DueState.due => 'Draw due ${clock(draw.drawAt)}',
        DueState.overdue => 'Draw overdue by ${_span(at.difference(draw.drawAt))}',
      };
      return (
        line: state == DueState.upcoming
            ? '$when · in ${_span(draw.drawAt.difference(at))}$of'
            : '$when$of',
        when: when,
        state: state,
      );
    }

    final followUp = FollowUpDue.of(action);
    if (followUp != null) {
      final state = followUp.stateAt(at);
      final by = DateFormat('EEE d MMM HH:mm').format(followUp.dueAt);
      final when = state == DueState.overdue
          ? 'Overdue by ${_span(at.difference(followUp.dueAt))}'
          : 'Due in ${_span(followUp.dueAt.difference(at))}';
      return (
        line: state == DueState.overdue ? '$when · was due $by' : 'Due by $by · in ${_span(followUp.dueAt.difference(at))}',
        when: when,
        state: state,
      );
    }

    // A booked imaging study: "Booked for 14:30 · in 2h", then "Booked for
    // 14:30 · report awaited" once its time has come.
    if (_bookedAt case final bookedAt?) {
      final when = 'Booked for ${clock(bookedAt)}';
      final upcoming = at.isBefore(bookedAt);
      return (
        line: upcoming ? '$when · in ${_span(bookedAt.difference(at))}' : '$when · report awaited',
        when: when,
        state: upcoming ? DueState.upcoming : DueState.due,
      );
    }

    final due = schedule.dueOf(action);
    if (due == null) return null;
    final state = due.stateAt(at);

    final when = switch (state) {
      DueState.upcoming => 'Next due ${clock(due.dueAt)}',
      DueState.due => 'Due now',
      DueState.overdue => 'Overdue by ${_span(at.difference(due.dueAt))}',
    };
    final last = due.lastDoneAt;
    final done = last == null
        ? 'not yet recorded'
        : due.lastDoneBy == 'vitals'
            ? 'last vitals ${clock(last)}'
            : 'last done ${clock(last)}${due.lastDoneBy == null ? '' : ' by ${due.lastDoneBy}'}';
    return (
      line: '$when · every ${describeInterval(due.interval)} · $done',
      when: when,
      state: state,
    );
  }

  /// When a scheduled imaging study is booked for; null for any other order.
  DateTime? get _bookedAt {
    final study = action;
    return study is RadiologyActionOrder && study.status.toLowerCase() == 'scheduled'
        ? study.scheduledAt
        : null;
  }

  /// "45m", "2h", "2h 10m", "3d".
  static String _span(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) {
      final m = d.inMinutes % 60;
      return m == 0 ? '${d.inHours}h' : '${d.inHours}h ${m}m';
    }
    return '${d.inDays}d';
  }

  /// Who signed the result off, once someone has. Nothing while it waits:
  /// its badge says so.
  String? _reviewLine(DateTime? clockNow) {
    if (awaitsResultReview(action)) return null;
    final review = resultReviewOf(action);
    if (review == null) return null;
    if (review.backfilled) return 'Entered before results were signed off';
    // The name review_result stamped: who they were when they signed.
    final by = review.reviewedBy ??
        _auth?.getUserName(review.reviewedById, fallback: 'a clinician') ??
        'a clinician';
    return 'Reviewed by $by, ${_ago(review.reviewedAt, clockNow: clockNow)}';
  }

  /// A lab's values from its latest entry, each flagged against its test.
  /// Empty for anything else, and for results entered before they were saved
  /// one by one (20261005100000), which show as the order's own text.
  List<LabResult> _labValues() =>
      action is LabActionOrder ? LabResult.latestFor(action.id, labResults) : const [];

  /// The result, once the laboratory or radiology has entered one.
  String? _result() {
    final order = action;
    if (order is LabActionOrder) {
      if (order.testResults.isNotEmpty) {
        return order.testResults.entries
            .where((e) => e.value.trim().isNotEmpty)
            .map((e) => '${e.key} ${e.value.trim()}')
            .join(' · ');
      }
      final text = order.result?.trim();
      return text == null || text.isEmpty ? null : text;
    }
    if (order is RadiologyActionOrder) {
      final text = order.reportSummary?.trim();
      return text == null || text.isEmpty ? null : text;
    }
    return null;
  }

  /// The compact row's text. The category is its icon; the title runs on
  /// into the order's instructions, with every flag beside it; then one line
  /// of what kind, who ordered it and when, and when it is next due; then
  /// its result. Nothing clinical is cut short: a long line wraps.
  Widget _compactDetails(
    BuildContext context, {
    required List<Widget> flags,
    required Widget? labValueWrap,
    required String? result,
    required Color resultColor,
  }) {
    final colors = context.colors;
    final text = context.text;
    final category = action.actionCategory;
    final closed = actionStanding(action).isClosed;
    final description = action.description?.trim();
    final verbal = action.verbal;
    final by = _auth?.getUserName(action.requestedById, fallback: action.requestedBy) ??
        action.requestedBy;
    String meta(DateTime? at) => [
      category.displayName,
      '${_ago(action.createdAt, clockNow: at)} by $by',
      if (verbal != null)
        '${verbal.mode == 'telephone' ? 'Telephone' : 'Verbal'}'
            '${verbal.isCosigned ? ', cosigned' : ''}',
      if (action.protocol case final protocol?)
        'Per protocol${protocol.placedBy == null ? '' : ', placed by ${protocol.placedBy}'}',
      if (action.isHeld && action.holdUntil != null) 'Held until ${action.holdUntil}',
      if (closed && action.discontinueReason != null) 'Stopped: ${action.discontinueReason}',
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.xsPlus,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text.rich(
              key: Key('order-compact-title-${action.id}'),
              TextSpan(
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xsPlus),
                      child: Icon(
                        category.icon,
                        size: AppDimensions.iconXs,
                        color: category.color,
                        semanticLabel: category.displayName,
                      ),
                    ),
                  ),
                  TextSpan(
                    text: action.title,
                    style: text.cardTitle.copyWith(
                      decoration: closed ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (description != null && description.isNotEmpty)
                    TextSpan(
                      text: ' · $description',
                      style: text.bodySmall.copyWith(color: colors.textMuted),
                    ),
                ],
              ),
            ),
            ...flags,
            // A verbal order nobody has cosigned is a doctor's to do.
            if (verbal != null && !verbal.isCosigned)
              _Pill(label: 'Awaiting cosign', color: ActionStanding.pending.color),
            // A booked study says when beside its name, where the eye lands,
            // not at the end of the grey line under it.
            if (_bookedAt != null)
              _timed((at) {
                final booked = _dueLine(at ?? schedule.now)!;
                return AppBadge(
                  key: Key('order-booked-${action.id}'),
                  label: booked.line,
                  icon: LucideIcons.calendarClock,
                  color: booked.state == DueState.upcoming ? colors.info : booked.state.color,
                );
              }),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        _timed((at) {
          // A booked study's time is its badge, above.
          final due = _bookedAt != null ? null : _dueLine(at ?? schedule.now);
          final dueNow = due != null && due.state != DueState.upcoming;
          return Text.rich(
            key: Key('order-compact-meta-${action.id}'),
            TextSpan(
              style: text.caption,
              children: [
                TextSpan(text: meta(at)),
                if (due != null)
                  TextSpan(
                    text: ' · ${due.when}',
                    style: dueNow
                        ? TextStyle(color: due.state.color, fontWeight: FontWeight.bold)
                        : null,
                  ),
              ],
            ),
          );
        }),
        if (labValueWrap != null)
          Padding(
            key: Key('order-result-${action.id}'),
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: labValueWrap,
          ),
        if (result != null)
          Padding(
            key: Key('order-result-${action.id}'),
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(LucideIcons.fileCheck, size: AppDimensions.iconXs, color: resultColor),
                const SizedBox(width: AppSpacing.xsPlus),
                Expanded(child: Text(result, style: text.bodySmall)),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final muted = context.colors.textSecondary;
    final category = action.actionCategory;
    final f = _factsOf();
    final step = f.step;
    final onOpen = _opener(context, step);
    final labValues = f.latestResults;
    final result = labValues.isEmpty ? _result() : null;
    final critical = labValues.any((r) => r.isCritical);
    // A local, so the type check promotes it.
    final imaging = action;
    final criticalFinding = imaging is RadiologyActionOrder ? imaging.criticalFinding : null;
    final reviewLine = _reviewLine(null);
    final dueLine = _dueLine(clock == null ? schedule.now : _later(clock!.value));
    final criticalResponse =
        reviewLine == null ? null : resultReviewOf(action)?.criticalResponse?.trim();
    // A critical value is red whatever else is true of the row. Otherwise an
    // unread result is the one thing on the row still to do: amber, as the
    // badge is, until a clinician signs it off.
    final resultColor = critical || criticalFinding != null
        ? LabResultFlag.criticalHigh.color
        : awaitsResultReview(action)
            ? ActionStanding.pending.color
            : ActionStanding.done.color;
    final description = action.description?.trim();
    // A local, so the type check promotes it (a field's would not).
    final order = action;
    final outside = order is LabActionOrder && order.isExternal ? order : null;

    // What the order is flagged with, after its category: the same pills on
    // the full row and the compact one.
    final flags = <Widget>[
      // Only what is not routine is flagged: most orders are.
      if (action.priority != ActionPriority.routine)
        _Pill(label: action.priority.displayName, color: action.priority.color),
      ActionStatusBadge(action: action),
      if (action.actionCategory == ActionCategory.surgery ||
          action.actionCategory == ActionCategory.procedure)
        OrderConsentPill(action: action),
      if (outside != null)
        _Pill(
          label: (outside.externalFacility?.trim().isNotEmpty ?? false)
              ? 'Outside: ${outside.externalFacility!.trim()}'
              : 'Outside lab',
          color: category.color,
        ),
      // A study done elsewhere says so, and where it went once referred.
      if (order is RadiologyActionOrder && order.isReferral && !order.isCompleted)
        _Pill(
          key: Key('order-referral-${action.id}'),
          label: order.isReferredOut
              ? [
                  'Referred to ${order.referralFacility ?? 'another hospital'}',
                  if (order.appointmentAt case final at?) DateFormat('d MMM HH:mm').format(at),
                ].join(' · ')
              : 'Referral: not yet sent',
          color: category.color,
        ),
      if (order is RadiologyActionOrder && order.isDoctorPerformed && !order.isReferral && !order.isCompleted)
        _Pill(key: Key('order-doctor-us-${action.id}'), label: 'Doctor-performed', color: category.color),
      if (critical)
        _Pill(label: 'Critical result', color: LabResultFlag.criticalHigh.color),
      if (criticalFinding != null)
        _Pill(
          key: Key('critical-finding-${action.id}'),
          label: 'Critical finding',
          color: LabResultFlag.criticalHigh.color,
        ),
      // Nursing has not seen it yet - which the doctor needs to know
      // as much as the nurse.
      if (awaitsAcknowledgement(action))
        _Pill(
          key: Key('new-order-${action.id}'),
          label: 'New order',
          color: newOrderColor,
        ),
      if (dueLine?.state case final state? when state != DueState.upcoming)
        _Pill(
          label: state == DueState.overdue ? 'Overdue' : 'Due',
          color: state.color,
        ),
    ];

    // Each value opens its trend: this patient's results of it over time.
    final labValueWrap = Wrap(
      spacing: AppSpacing.mdPlus,
      runSpacing: AppSpacing.xs,
      children: [
        for (final value in labValues)
          InkWell(
            key: Key('lab-trend-open-${action.id}-${value.componentCode}'),
            borderRadius: const BorderRadius.all(Radius.circular(AppRadius.xs)),
            onTap: () => LabTrendSheet.show(
              context,
              patientId: action.patientId,
              componentCode: value.componentCode,
              componentName: value.componentName,
            ),
            child: _LabValue(
              key: Key('lab-value-${action.id}-${value.componentCode}'),
              result: value,
            ),
          ),
      ],
    );

    if (compact) {
      return _frame(
        context,
        step: step,
        secondary: f.secondaryStep,
        onOpen: onOpen,
        details: _compactDetails(
          context,
          flags: flags,
          labValueWrap: labValues.isEmpty ? null : labValueWrap,
          result: result,
          resultColor: resultColor,
        ),
      );
    }

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // The category once, in words beside its icon. It used to be a
            // large icon tile and the same name again.
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(category.icon, size: AppDimensions.iconXs, color: category.color),
                const SizedBox(width: AppSpacing.xs),
                // "Imaging / Radiology" wraps on a phone at a large text size.
                Flexible(
                  child: Text(
                    category.displayName,
                    style: AppTypography.label.copyWith(
                      fontWeight: FontWeight.bold,
                      color: category.color,
                    ),
                  ),
                ),
              ],
            ),
            ...flags,
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          action.title,
          style: text.cardTitle.copyWith(
            decoration: actionStanding(action).isClosed ? TextDecoration.lineThrough : null,
          ),
        ),
        const SizedBox(height: AppSpacing.xxs),
        _timed((at) => Text(_orderedLine(at), style: text.bodySmall.copyWith(color: muted))),
        if (action.protocol case final protocol?)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              [
                'Per clinic protocol${protocol.label == null ? '' : ' (${protocol.label})'}',
                if (protocol.placedBy != null) 'placed by ${protocol.placedBy}',
                'no cosign needed',
              ].join(' · '),
              key: Key('order-protocol-${action.id}'),
              style: text.caption.copyWith(color: muted),
            ),
          ),
        if (action.verbal case final verbal?)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              [
                '${verbal.mode == 'telephone' ? 'Telephone' : 'Verbal'} order, read back',
                if (verbal.enteredBy != null) 'entered by ${verbal.enteredBy}',
                verbal.isCosigned
                    ? 'cosigned${verbal.cosignedBy == null ? '' : ' by ${verbal.cosignedBy}'}'
                    : 'awaiting cosign',
              ].join(' · '),
              key: Key('order-verbal-${action.id}'),
              style: text.bodySmall.copyWith(
                color: verbal.isCosigned ? muted : ActionStanding.pending.color,
                fontWeight: verbal.isCosigned ? null : FontWeight.w600,
              ),
            ),
          ),
        if (action.isHeld)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              'Held until released${action.holdUntil == null ? '' : ': ${action.holdUntil}'}',
              key: Key('order-held-${action.id}'),
              style: text.label.copyWith(color: ActionStanding.held.color),
            ),
          ),
        // A draw of a repeating series says which, drawn or not.
        if (order case LabActionOrder(isInSeries: true) when dueLine == null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              '${LabRepeat.describeEvery(order.seriesEveryHours ?? 24)} series · '
              'draw ${order.seriesIndex} of ${order.seriesCount}',
              key: Key('order-series-${action.id}'),
              style: text.bodySmall.copyWith(color: muted),
            ),
          ),
        if (actionStanding(action).isClosed &&
            (action.cancelReason ?? action.discontinueReason) != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              action.cancelReason != null
                  ? 'Cancelled: ${action.cancelReason}'
                  : 'Stopped: ${action.discontinueReason}',
              key: Key('order-stopped-${action.id}'),
              style: text.bodySmall.copyWith(color: muted),
            ),
          ),
        if (dueLine != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: _timed((at) {
              final due = at == null ? dueLine : _dueLine(at) ?? dueLine;
              return Text(
                due.line,
                key: Key('order-due-${action.id}'),
                style: text.bodySmall.copyWith(
                  color: due.state == DueState.upcoming ? muted : due.state.color,
                  fontWeight: due.state == DueState.upcoming ? null : FontWeight.bold,
                ),
              );
            }),
          ),
        if (description != null && description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(description, style: text.body.copyWith(color: muted)),
          ),
        if (labValues.isNotEmpty)
          Container(
            key: Key('order-result-${action.id}'),
            margin: const EdgeInsets.only(top: AppSpacing.xsPlus),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smPlus,
              vertical: AppSpacing.xsPlus,
            ),
            decoration: BoxDecoration(
              color: AppColors.tint(resultColor),
              borderRadius: AppRadius.buttonAll,
            ),
            child: labValueWrap,
          ),
        if (result != null)
          Container(
            key: Key('order-result-${action.id}'),
            margin: const EdgeInsets.only(top: AppSpacing.xsPlus),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smPlus,
              vertical: AppSpacing.xsPlus,
            ),
            decoration: BoxDecoration(
              color: AppColors.tint(resultColor),
              borderRadius: AppRadius.buttonAll,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(LucideIcons.fileCheck, size: AppDimensions.iconSm, color: resultColor),
                const SizedBox(width: AppSpacing.xsPlus),
                Expanded(child: Text(result, style: text.body)),
              ],
            ),
          ),
        if (reviewLine != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: _timed((at) => Text(
                  _reviewLine(at) ?? reviewLine,
                  key: Key('order-review-${action.id}'),
                  style: text.bodySmall.copyWith(color: muted),
                )),
          ),
        if (criticalResponse != null && criticalResponse.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              'Acted on: $criticalResponse',
              key: Key('order-critical-response-${action.id}'),
              style: text.bodySmall.copyWith(color: muted, fontStyle: FontStyle.italic),
            ),
          ),
        if (showMedicationTrail && action is MedicationActionOrder)
          MedicationActionTrailWidget(action: action as MedicationActionOrder),
      ],
    );

    return _frame(
      context,
      step: step,
      secondary: f.secondaryStep,
      onOpen: onOpen,
      details: details,
    );
  }

  /// The row around its text: the batch checkbox, the tap that opens the
  /// order, and the step and chevron at its end.
  Widget _frame(
    BuildContext context, {
    required Widget details,
    required ActionStep? step,
    required ActionStep? secondary,
    required VoidCallback? onOpen,
  }) {
    final colors = context.colors;
    final beside = isSelectable ? null : secondary;
    final primaryButton = step == null || isSelectable
        ? null
        : OutlinedButton(
            key: Key('action-step-${action.id}'),
            onPressed: () => _takeStep(context, step),
            style: OutlinedButton.styleFrom(
              // A 48dp target: pressed on a ward, often gloved.
              minimumSize: const Size(64, AppDimensions.buttonMinHeight),
              tapTargetSize: MaterialTapTargetSize.padded,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.mdPlus),
            ),
            child: Text(
              step.label,
              style: AppTypography.button.copyWith(fontWeight: FontWeight.bold),
            ),
          );
    final stepButton = beside == null
        ? primaryButton
        : Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                key: Key('action-secondary-step-${action.id}'),
                onPressed: () => _takeStep(context, beside),
                child: Text(beside.label),
              ),
              ?primaryButton,
            ],
          );
    return DecoratedBox(
      decoration: BoxDecoration(color: isSelected ? colors.selected : null),
      child: InkWell(
        key: Key('order-row-${action.id}'),
        onTap: isSelectable ? () => onSelected?.call(!isSelected) : onOpen,
        child: Padding(
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xsPlus)
              : AppInsets.cardDense,
          // On a phone at a large text size the step goes under the order,
          // where it used to push the row off the screen.
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stacked = stepButton != null &&
                  constraints.maxWidth / AppDimensions.textFactor(context) < 320;
              return Row(
                // A compact row is short: its step and chevron sit level with it.
                crossAxisAlignment:
                    compact && !stacked ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                children: [
                  if (isSelectable)
                    Padding(
                      padding: EdgeInsets.only(right: AppSpacing.sm, top: compact ? 0 : AppSpacing.xs),
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: Checkbox(
                          key: Key('order-select-${action.id}'),
                          value: isSelected,
                          onChanged: onSelected,
                          activeColor: colors.accent,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(AppRadius.xs)),
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: stacked
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [details, const SizedBox(height: AppSpacing.xs), stepButton],
                          )
                        : details,
                  ),
                  if (stepButton != null && !stacked) ...[
                    const SizedBox(width: AppSpacing.sm),
                    stepButton,
                  ],
                  if (onOpen != null && !isSelectable)
                    Padding(
                      padding: EdgeInsets.only(left: AppSpacing.xs, top: compact ? 0 : AppSpacing.md),
                      child: Icon(
                        LucideIcons.chevronRight,
                        size: AppDimensions.iconMd,
                        color: colors.textSecondary,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Asks what was done about a critical result before it is signed off:
/// "Repeat K+ sent, calcium gluconate given, Dr Haddad informed". Pops the
/// answer, trimmed, or null when the clinician backs out.
class _CriticalResponseDialog extends StatefulWidget {
  final String title;
  final List<LabResult> values;

  /// An imaging report's critical finding, in the radiographer's words.
  final String? finding;

  const _CriticalResponseDialog({required this.title, required this.values, this.finding});

  @override
  State<_CriticalResponseDialog> createState() => _CriticalResponseDialogState();
}

class _CriticalResponseDialogState extends State<_CriticalResponseDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final response = _controller.text.trim();
    final critical = LabResultFlag.criticalHigh.color;
    return AppDialog(
      title: 'Sign off a critical result',
      icon: LucideIcons.triangleAlert,
      color: critical,
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('confirm-critical-review'),
          onPressed: response.isEmpty ? null : () => Navigator.of(context).pop(response),
          child: const Text('Sign off'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: context.text.cardTitle),
          const SizedBox(height: AppSpacing.xsPlus),
          for (final value in widget.values) _LabValue(result: value),
          if (widget.finding case final finding?)
            Text(
              'Critical finding: $finding',
              key: const Key('critical-response-finding'),
              style: context.text.body.copyWith(color: critical, fontWeight: FontWeight.bold),
            ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            key: const Key('critical-response-field'),
            controller: _controller,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'What was done about it',
              hintText: 'e.g. Repeat K+ sent, calcium gluconate given, surgeon informed',
            ),
          ),
        ],
      ),
    );
  }
}

/// One value, with its flag in words and an arrow as well as colour - never
/// colour alone: "Potassium 6.8 mmol/L ↑ Critical High".
class _LabValue extends StatelessWidget {
  final LabResult result;

  const _LabValue({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final flag = result.flag;
    final arrow = result.flagArrow;
    final unit = result.unit?.trim();
    return Text.rich(
      TextSpan(
        style: AppTypography.tableCell,
        children: [
          TextSpan(text: '${result.componentName} '),
          TextSpan(
            text: '${result.textValue}${unit == null || unit.isEmpty ? '' : ' $unit'}',
            style: TextStyle(fontWeight: flag.isAbnormal ? FontWeight.bold : FontWeight.w600),
          ),
          if (flag.isAbnormal)
            TextSpan(
              text: ' $arrow${result.flagLabel}',
              style: TextStyle(
                color: flag.color,
                fontWeight: flag.isCritical ? FontWeight.w900 : FontWeight.bold,
              ),
            ),
          // It may still change: say so beside the value, not elsewhere.
          if (result.isPreliminary)
            TextSpan(
              text: ' · PRELIMINARY',
              style: AppTypography.badge.copyWith(color: newOrderColor),
            ),
        ],
      ),
    );
  }
}

/// The colour of an order nursing has yet to acknowledge, on its pill and on
/// the banner that lists them.
/// The violet is also what marks a lab value as preliminary.
const newOrderColor = AppPalette.violet600;

class _Pill extends StatelessWidget {
  final String label;
  final Color color;

  const _Pill({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) => AppBadge(label: label, color: color);
}

/// An order's status in words, coloured by where it stands: amber waiting,
/// blue under way, green done, grey cancelled. It used to be green for
/// completed and amber for everything else, so a cancelled surgery looked
/// outstanding.
class ActionStatusBadge extends StatelessWidget {
  final ClinicalAction action;

  const ActionStatusBadge({super.key, required this.action});

  @override
  Widget build(BuildContext context) => AppBadge(
        key: Key('status-badge-${action.id}'),
        label: statusLabel(action),
        color: actionStanding(action).color,
      );
}
