import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/checkpoint_form.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_value_interpretation.dart';
import '../../../../data/models/er_board.dart';
import '../../../../data/models/patient.dart';
import '../../../design_system/design_system.dart';
import '../../../widgets/allergy_banner_chip.dart';
import '../../../widgets/edit_triage_dialog.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/widgets/checkpoint_forms/care_prompts_due_chip.dart';
import '../../patient/widgets/profile/identify_patient_dialogs.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/discharge_encounter_dialog.dart';
import '../../patient/widgets/encounter/disposition/encounter_discharge_card.dart'
    show confirmEncounterDischargeRevert;
import '../../patient/widgets/maternity/maternity_views.dart';
import '../controllers/dashboard_controller.dart';
import '../controllers/ward_order_signals_controller.dart';
import 'care_unit_config_panels.dart';
import 'er_move_room_dialog.dart';
import 'order_signals_chips.dart';
import '../../patient/widgets/trauma/primary_survey_age.dart';
import '../../../../data/models/primary_survey.dart';

/// One ER visit on the board: who, how sick, why they came, how long they
/// have been here and who has seen them; what waits on their orders and
/// vitals; and the actions the signed-in user may take on it. A visit that
/// has ended says how it ended.
///
/// Built from the design system, with everything in wrapping rows so the
/// card holds at the largest text size: no line runs off a narrow card and
/// no clinical value is cut short.
class ErVisitCard extends StatelessWidget {
  final ClinicalService visit;
  final Patient? patient;
  final bool isMobile;

  /// The board's clock, which moves each minute; the card's own when null.
  final DateTime? now;

  /// What the visit still owes in care prompts, from the board's one feed;
  /// nothing shown when null.
  final CheckpointDueSummary? carePrompts;

  /// The visit's latest primary survey, from the board's one feed: how long
  /// ago, and whether it was critical. Nothing shown when null.
  final PrimarySurvey? latestSurvey;

  const ErVisitCard({
    super.key,
    required this.visit,
    required this.patient,
    required this.isMobile,
    this.now,
    this.carePrompts,
    this.latestSurvey,
  });

  bool get _isUnidentified =>
      patient?.isUnidentified == true || (visit.casualtyTag ?? '').trim().isNotEmpty;

  void _open(BuildContext context) {
    if (patient == null) return;
    context.go(AppLinks.encounter(visit.id), extra: {'patient': patient, 'encounter': visit});
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final open = visit.isOpen;
    final clock = now ?? DateTime.now();
    final stay = ErBoard.stay(visit, clock);
    final triage = visit.triageLevel;
    final stripe = triage?.color ??
        (open ? (_isUnidentified ? colors.warning : colors.danger) : colors.success);

    // A card with a coloured edge: the triage colour, or the visit's state
    // when nobody has triaged it.
    return RepaintBoundary(
      key: ValueKey(visit.id),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: AppRadius.cardAll,
          border: Border.all(color: open ? AppColors.tintBorder(colors.danger) : colors.border),
        ),
        child: ClipRRect(
          borderRadius: AppRadius.cardAll,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: stripe, width: AppSpacing.xs)),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => _open(context),
                child: Padding(
                  padding: EdgeInsets.all(isMobile ? AppSpacing.md : AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _header(context, open),
                      if ((visit.chiefComplaint ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        // Why the patient came, said before anything else
                        // about the visit.
                        Text(
                          visit.chiefComplaint!.trim(),
                          key: Key('er-complaint-${visit.id}'),
                          style: context.text.body.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      _times(context, open, stay, clock),
                      if (open) ...[
                        const SizedBox(height: AppSpacing.sm),
                        _ErCardSignals(visit: visit, now: clock),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      open ? _openActions(context) : _ended(context),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The patient, and every badge about the visit, wrapping as it must.
  Widget _header(BuildContext context, bool open) {
    final colors = context.colors;
    final triage = visit.triageLevel;
    final name = patient?.name ?? 'Unknown patient';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppIconTile(
          icon: _isUnidentified ? LucideIcons.userX : LucideIcons.user,
          color: triage?.color ?? (_isUnidentified ? colors.warning : colors.accent),
          size: isMobile ? AppIconTileSize.small : AppIconTileSize.medium,
          circle: true,
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: context.text.cardTitle),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xsPlus,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (triage != null)
                    AppBadge(label: triage.shortName, icon: triage.icon, color: triage.color),
                  AppBadge(
                    label: open ? 'In progress' : 'Ended',
                    color: open ? colors.danger : colors.success,
                    outlined: true,
                  ),
                  if (_isUnidentified) _unidentifiedBadge(context),
                  if (visit.erRoomId != null) ErRoomChipById(id: visit.erRoomId!),
                  CareTeamChip(encounter: visit),
                  MaternityStatusChip(patientId: visit.patientId),
                  if ((visit.visitId ?? '').isNotEmpty)
                    AppBadge(label: 'Visit ${visit.visitId}', color: colors.accent),
                  // Every patient, not only those with an allergy: in the ER
                  // "not asked yet" is the one to see before the first dose.
                  if (patient != null) AllergyBannerChip(patient: patient!),
                  if (carePrompts != null) CarePromptsDueChip(summary: carePrompts, now: now),
                  if (latestSurvey != null) PrimarySurveyAgeChip(survey: latestSurvey, now: now),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _unidentifiedBadge(BuildContext context) {
    final tag = (visit.casualtyTag ?? '').trim().isNotEmpty
        ? visit.casualtyTag!.trim()
        : (patient?.nationalId ?? '');
    final desc = patient?.unidentifiedLabel?.trim();
    return AppBadge(
      icon: LucideIcons.userX,
      label: [
        tag.isNotEmpty ? 'Unidentified · #$tag' : 'Unidentified',
        if (desc != null && desc.isNotEmpty) '($desc)',
      ].join(' '),
      color: context.colors.warning,
    );
  }

  /// How long the patient has been in the ER, on the board's minute clock
  /// (the canvas's bands); when they came and who opened the visit; and
  /// who saw them, or that nobody has yet.
  Widget _times(BuildContext context, bool open, Duration stay, DateTime clock) {
    final colors = context.colors;
    final authCtrl = Get.find<AuthController>();
    final arrivedToday = visit.timestamp.year == clock.year &&
        visit.timestamp.month == clock.month &&
        visit.timestamp.day == clock.day;
    return AppInset(
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppBadge(
            key: Key('er-stay-${visit.id}'),
            icon: LucideIcons.clock,
            label: '${open ? 'In the ER' : 'Stayed'} ${ErBoard.formatStay(stay)}',
            color: open
                ? switch (ErBoard.stayBand(stay)) {
                    ErStayBand.overLimit => colors.danger,
                    ErStayBand.long => colors.warning,
                    ErStayBand.short => colors.success,
                  }
                : colors.textMuted,
          ),
          Text(
            'Arrived ${DateFormat(arrivedToday ? 'HH:mm' : 'd MMM, HH:mm').format(visit.timestamp)}',
            style: context.text.caption,
          ),
          Text('By ${authCtrl.getUserName(visit.createdBy)}', style: context.text.caption),
          // Door to doctor: who saw the patient and how long after arrival.
          if (visit.seenAt != null)
            Text(
              // With its day when not today, as the arrival has: "Seen
              // 06:08" under "Arrived 5 Oct, 06:09" read as seen first.
              'Seen ${DateFormat(DateUtils.isSameDay(visit.seenAt!, clock) ? 'HH:mm' : 'd MMM, HH:mm').format(visit.seenAt!)}'
              '${visit.seenByName == null ? '' : ' by ${visit.seenByName}'}'
              ' · ${ErBoard.formatStay(ErBoard.doorToDoctor(visit)!)} after arrival',
              key: Key('er-seen-line-${visit.id}'),
              style: context.text.caption,
            )
          else if (open)
            AppBadge(
              key: Key('er-not-seen-${visit.id}'),
              label: 'Not yet seen',
              icon: LucideIcons.stethoscope,
              color: colors.warning,
              outlined: true,
            ),
        ],
      ),
    );
  }

  /// Each action for whoever the database lets take it: ending the visit is
  /// not editing it, so a nurse who may end one sees End Visit without edit
  /// rights.
  Widget _openActions(BuildContext context) {
    final authCtrl = Get.find<AuthController>();
    final patientCtrl = Get.find<PatientController>();
    final canEdit = authCtrl.can(AppPermissions.editEncounter);
    final mayEnd = authCtrl.can(AppPermissions.createClinicalPlan) ||
        authCtrl.can(AppPermissions.nursingCarePlans) ||
        authCtrl.can(AppPermissions.closeEncounter);
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          icon: const Icon(LucideIcons.eye, size: AppDimensions.iconXs),
          label: const Text('View Record'),
          onPressed: () => _open(context),
        ),
        // The clinician who sees the patient says so: the door-to-doctor
        // time.
        if (visit.seenAt == null && authCtrl.can(AppPermissions.createClinicalPlan))
          TextButton.icon(
            key: Key('er-seen-${visit.id}'),
            icon: const Icon(LucideIcons.stethoscope, size: AppDimensions.iconXs),
            label: const Text('Seen'),
            onPressed: () => patientCtrl.markErSeen(visit.id).catchError((Object _) {}),
          ),
        if (authCtrl.can(AppPermissions.triagePatient))
          TextButton.icon(
            key: Key('er-retriage-${visit.id}'),
            icon: Icon(visit.triageLevel?.icon ?? LucideIcons.circleHelp, size: AppDimensions.iconXs),
            label: Text(visit.triageLevel == null ? 'Triage' : 'Re-triage'),
            onPressed: () => showEditTriageDialog(context, visit),
          ),
        if (canEdit)
          TextButton.icon(
            icon: const Icon(LucideIcons.pencil, size: AppDimensions.iconXs),
            label: const Text('Edit Details'),
            onPressed: () => context.push(AppLinks.editEncounter(visit.id)),
          ),
        if (canEdit)
          TextButton.icon(
            key: Key('er-move-room-${visit.id}'),
            icon: const Icon(LucideIcons.doorOpen, size: AppDimensions.iconXs),
            label: const Text('Move room'),
            onPressed: () => showErMoveRoomDialog(context, visit),
          ),
        if (canEdit && patient?.isUnidentified == true) _identifyButton(context),
        // Ends the visit the one way there is: carry out its disposition
        // order, or order it first. With one already ordered the button says
        // which: "End Visit" beside "Admission ordered, not yet carried out"
        // read as closing the visit over the admission.
        if (mayEnd) _endVisitButton(context),
      ],
    );
  }

  Widget _endVisitButton(BuildContext context) {
    final signals = Get.isRegistered<WardOrderSignalsController>()
        ? Get.find<WardOrderSignalsController>()
        : null;
    Widget button() {
      final awaiting = signals
          ?.actionsFor(visit.id)
          .whereType<DispositionActionOrder>()
          .where((o) => o.isOpen)
          .firstOrNull;
      return FilledButton.icon(
        key: Key('er-end-visit-${visit.id}'),
        icon: Icon(
          awaiting == null ? LucideIcons.doorOpen : LucideIcons.circleArrowRight,
          size: AppDimensions.iconXs,
        ),
        label: Text(
          awaiting == null ? 'End Visit' : 'Carry out: ${awaiting.disposition.displayName}',
        ),
        onPressed: () => DischargeEncounterDialog.begin(context, encounter: visit, patient: patient),
      );
    }

    return signals == null ? button() : Obx(button);
  }

  Widget _identifyButton(BuildContext context) => OutlinedButton.icon(
        icon: const Icon(LucideIcons.userCheck, size: AppDimensions.iconXs),
        label: const Text('Identify Patient'),
        style: OutlinedButton.styleFrom(
          foregroundColor: context.colors.warning,
          side: BorderSide(color: context.colors.warning),
        ),
        // Entering who they are; a second person confirms it. Someone who
        // already has a record here is merged from the same dialog.
        onPressed: () => showIdentifyPatientDialog(context, patient!),
      );

  /// How a visit that has ended ended, and what may still be done to it.
  Widget _ended(BuildContext context) {
    final authCtrl = Get.find<AuthController>();
    final (label, icon, color) = _departure(context);
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        AppBadge(key: Key('er-departure-${visit.id}'), label: label, icon: icon, color: color),
        if (patient?.isUnidentified == true) _identifyButton(context),
        if (authCtrl.can(AppPermissions.closeEncounter) && visit.cancelledAt == null)
          IconButton(
            tooltip: 'Cancel Visit End (Admin)',
            icon: Icon(LucideIcons.undo2, size: AppDimensions.iconSm, color: context.colors.danger),
            // The shared revert: asks for the reason the server requires.
            onPressed: () => confirmEncounterDischargeRevert(
              context,
              visit,
              Get.find<PatientController>(),
            ),
          ),
      ],
    );
  }

  /// The way out, from the disposition carried out - or, for a visit closed
  /// before dispositions were recorded, from its follow-up visit.
  (String, IconData, Color) _departure(BuildContext context) {
    final colors = context.colors;
    if (visit.cancelledAt != null) {
      // Closed as opened in error: the patient did not leave by any way.
      return ('Opened in error', LucideIcons.fileX, colors.textMuted);
    }
    final followUp = Get.find<DashboardController>()
        .allEncounters
        .firstWhereOrNull((e) => e.parentEncounterId == visit.id);
    switch (visit.disposition) {
      case EncounterDisposition.referToHospital:
        final where = visit.referredHospitalName;
        return (
          (where ?? '').isNotEmpty ? 'Referred to $where' : EncounterDisposition.referToHospital.displayName,
          LucideIcons.landmark,
          colors.warning,
        );
      case EncounterDisposition.scheduleOpd:
        return (EncounterDisposition.scheduleOpd.displayName, LucideIcons.clipboardList, colors.accent);
      case EncounterDisposition.inpatientAdmission:
        if (followUp?.isDaycare == true) {
          return (
            followUp?.isAdmissionScheduled == true ? 'Daycare admission scheduled' : 'Daycare admission',
            LucideIcons.scissors,
            colors.info,
          );
        }
        return (EncounterDisposition.inpatientAdmission.displayName, LucideIcons.hotel, colors.info);
      case EncounterDisposition.internalTransfer:
        return ('Internal transfer (${visit.wardNumber ?? 'inpatient'})', LucideIcons.arrowRightLeft, colors.info);
      case EncounterDisposition.dischargeHome:
        return (EncounterDisposition.dischargeHome.displayName, LucideIcons.house, colors.success);
      case EncounterDisposition.leftAgainstMedicalAdvice:
        return (EncounterDisposition.leftAgainstMedicalAdvice.displayName, LucideIcons.octagonAlert, colors.warning);
      case EncounterDisposition.deceased:
        return (EncounterDisposition.deceased.displayName, LucideIcons.heartCrack, colors.textMuted);
      case null:
        if (followUp?.type == ServiceType.opd) {
          return ('OPD follow-up booked', LucideIcons.clipboardList, colors.accent);
        }
        if (followUp?.type == ServiceType.admission) {
          return (
            followUp?.isDaycare == true ? 'Daycare admission' : 'Admitted to hospital',
            followUp?.isDaycare == true ? LucideIcons.scissors : LucideIcons.hotel,
            colors.info,
          );
        }
        return ('Discharged home', LucideIcons.house, colors.success);
    }
  }
}

/// What waits on an open ER visit, from the board's live feeds: its orders'
/// new results, unseen orders and overdue ones; a disposition ordered and
/// not yet carried out (the patient is waiting for a bed, a transfer, or
/// to go); and its vitals - how long ago they were taken, and whether the
/// latest are critical. Nothing for a feed the board has not opened.
class _ErCardSignals extends StatelessWidget {
  final ClinicalService visit;
  final DateTime now;

  const _ErCardSignals({required this.visit, required this.now});

  /// "X-ray Chest · 14:30 · in 2 h", then "· report awaited" once its time
  /// has come, as the order row says it.
  Widget _bookedBadge(BuildContext context, RadiologyActionOrder study) {
    final colors = context.colors;
    final at = study.scheduledAt!;
    final sameDay = at.year == now.year && at.month == now.month && at.day == now.day;
    final clock = (sameDay ? DateFormat.Hm() : DateFormat('d MMM HH:mm')).format(at);
    final ahead = at.difference(now);
    final upcoming = !ahead.isNegative;
    return AppBadge(
      key: Key('er-booked-${study.id}'),
      icon: LucideIcons.calendarClock,
      label: '${study.title} · $clock · '
          '${upcoming ? 'in ${ErBoard.formatStay(ahead)}' : 'report awaited'}',
      color: upcoming ? colors.info : colors.warning,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final signals = Get.isRegistered<WardOrderSignalsController>()
        ? Get.find<WardOrderSignalsController>()
        : null;
    final patients = Get.find<PatientController>();
    return Obx(() {
      final awaiting = signals
          ?.actionsFor(visit.id)
          .whereType<DispositionActionOrder>()
          .where((o) => o.isOpen)
          .firstOrNull;
      VitalEntry? latest;
      for (final v in patients.allVitals) {
        if (v.encounterId != visit.id) continue;
        if (latest == null || v.timestamp.isAfter(latest.timestamp)) latest = v;
      }
      final critical = latest != null && VitalCriticality.isCritical(latest);
      final age = latest == null ? null : now.difference(latest.timestamp);
      // Imaging booked for a time, the soonest first: the patient may have
      // to be ready, or be away from the bay, then.
      final booked = [
        for (final a in signals?.actionsFor(visit.id) ?? const <ClinicalAction>[])
          if (a is RadiologyActionOrder &&
              a.status.toLowerCase() == 'scheduled' &&
              a.scheduledAt != null)
            a,
      ]..sort((a, b) => a.scheduledAt!.compareTo(b.scheduledAt!));
      return Wrap(
        key: Key('er-signals-${visit.id}'),
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (awaiting != null)
            AppBadge(
              key: Key('er-awaiting-${visit.id}'),
              icon: LucideIcons.doorOpen,
              label: 'Ordered: ${awaiting.summary}, not yet carried out',
              color: colors.info,
            ),
          for (final study in booked) _bookedBadge(context, study),
          if (critical)
            AppBadge(
              key: Key('er-critical-vitals-${visit.id}'),
              icon: LucideIcons.triangleAlert,
              label: 'Critical vitals: ${VitalCriticality.summarise(latest) ?? ''}'.trim(),
              color: colors.danger,
            ),
          if (age == null)
            AppBadge(
              key: Key('er-no-vitals-${visit.id}'),
              icon: LucideIcons.heartPulse,
              label: 'No vitals yet',
              color: colors.warning,
              outlined: true,
            )
          else
            Text(
              'Vitals ${ErBoard.formatStay(age.isNegative ? Duration.zero : age)} ago',
              style: context.text.caption,
            ),
          OrderSignalsChips(encounterId: visit.id),
        ],
      );
    });
  }
}
