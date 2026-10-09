import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../follow_up_decisions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/opd_quick_order.dart';
import 'package:icrc_fieldhospital/data/models/order_repeat.dart' show heldUntil;
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import '../discharge_encounter_dialog.dart';
import '../../../radiology/widgets/imaging_study_picker.dart';
import 'visit_summary_print.dart';
import '../../../../../data/models/patient_history.dart';
import '../../controllers/patient_history_feed.dart';

/// Preset outpatient follow-up intervals
enum OpdFollowUpInterval {
  oneWeek(label: '1 Week', days: 7),
  twoWeeks(label: '2 Weeks', days: 14),
  fourWeeks(label: '4 Weeks', days: 28),
  sixWeeks(label: '6 Weeks', days: 42),
  threeMonths(label: '3 Months', days: 90),
  prn(label: 'PRN (As Needed)', days: null),
  discharge(label: 'Discharge / Finished', days: null);

  final String label;
  final int? days;

  const OpdFollowUpInterval({required this.label, required this.days});
}

/// Outpatient Consultation Disposition, Scheduling, & Sign-Off Bar.
///
/// Provides 1-tap follow-up interval chips, specific date picker,
/// escalation to inpatient ward/OR transfer, and final sign-off.
class OpdDispositionSchedulingBar extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final VoidCallback? onConsultationCompleted;

  /// Whether a clinician's note on this visit has been signed.
  final bool hasSignedNote;

  /// Notes on this visit still in draft: signing off over one leaves it
  /// unsigned on a closed visit, so sign-off waits for it.
  final int unsignedDraftCount;

  /// The visit's diagnoses, by name: asked about at sign-off when there are
  /// none, and carried to the follow-up visit as its reason.
  final List<String> diagnoses;

  const OpdDispositionSchedulingBar({
    super.key,
    required this.encounter,
    required this.patient,
    this.onConsultationCompleted,
    this.hasSignedNote = false,
    this.unsignedDraftCount = 0,
    this.diagnoses = const [],
  });

  @override
  State<OpdDispositionSchedulingBar> createState() =>
      _OpdDispositionSchedulingBarState();
}

class _OpdDispositionSchedulingBarState
    extends State<OpdDispositionSchedulingBar> {
  /// Nothing until the clinician chooses. A preselected "2 Weeks" booked a
  /// return for everyone who signed off without looking at the chips.
  OpdFollowUpInterval? _selectedInterval;
  DateTime? _customFollowUpDate;
  final TextEditingController _followUpNotesCtrl = TextEditingController();

  /// The clinic's quick orders chosen for the next visit, by id.
  final Set<String> _nextVisit = {};
  bool _isSubmitting = false;

  @override
  void dispose() {
    _followUpNotesCtrl.dispose();
    super.dispose();
  }

  /// The visit's clinic, when it is one the hospital runs.
  OutpatientClinic? get _clinic {
    final id = widget.encounter.clinicId;
    if (id == null || !Get.isRegistered<PatientController>()) return null;
    return Get.find<PatientController>()
        .outpatientClinics
        .firstWhereOrNull((c) => c.id == id);
  }

  /// The clinic's tests and imaging that can be ordered for the return
  /// visit, there once a return is chosen.
  List<OpdQuickOrder> get _nextVisitOptions {
    final interval = _selectedInterval;
    if (interval == null || interval.days == null || _customFollowUpDate == null) return const [];
    return [
      for (final q in _clinic?.quickOrders ?? const <OpdQuickOrder>[])
        if (q.kind != OpdQuickOrderKind.medication) q,
    ];
  }

  /// "For the next visit": tests to have done when the patient comes back,
  /// held on the return visit and started as it is checked in.
  Widget _nextVisitChoices(BuildContext context) {
    final options = _nextVisitOptions;
    if (options.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Wrap(
        key: const Key('opd-next-visit-orders'),
        spacing: AppSpacing.xsPlus,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('For the next visit:', style: context.text.label),
          for (final q in options)
            FilterChip(
              key: Key('opd-next-visit-${q.id}'),
              label: Text(q.label),
              selected: _nextVisit.contains(q.id),
              onSelected: (on) => setState(() => on ? _nextVisit.add(q.id) : _nextVisit.remove(q.id)),
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }

  /// The chosen next-visit tests as orders held for the visit's arrival.
  List<ClinicalAction> _nextVisitOrders(DateTime? returnDate, String uid, String name) {
    if (returnDate == null) return const [];
    final now = DateTime.now();
    final chosen = [
      for (final q in _nextVisitOptions)
        if (_nextVisit.contains(q.id)) q,
    ];
    final orders = <ClinicalAction>[
      for (final q in chosen)
        if (q.kind == OpdQuickOrderKind.laboratory)
          LabActionOrder(
            id: '',
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            planId: '',
            requestedBy: name,
            requestedById: uid,
            createdAt: now,
            updatedAt: now,
            tests: q.tests.isEmpty ? [q.label] : List.of(q.tests),
            clinicalNotes: q.detail.trim().isEmpty ? null : q.detail.trim(),
          )
        else if (q.imagingStudyIn(imagingCatalogNow()) case final study?)
          RadiologyActionOrder.fromStudy(
            study,
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            requestedBy: name,
            requestedById: uid,
            createdAt: now,
            laterality: q.laterality,
            clinicalIndication: q.detail,
          )
        else
          RadiologyActionOrder(
            id: '',
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            planId: '',
            requestedBy: name,
            requestedById: uid,
            createdAt: now,
            updatedAt: now,
            modality: q.modality ?? 'Radiology',
            bodySite: q.bodySite ?? q.label,
            clinicalIndication: q.detail.trim().isEmpty ? null : q.detail.trim(),
          ),
    ];
    return heldUntil(orders, 'Arrival for the visit on ${DateFormat('EEE d MMM').format(returnDate)}');
  }

  /// A warning when the clinic is already full on the return day, with the
  /// next day that has space. The return can still be booked on a full day.
  Widget _returnDayLoad(BuildContext context) {
    final clinic = _clinic;
    final day = _customFollowUpDate;
    final cap = clinic?.dailyCapacity;
    if (clinic == null || day == null || cap == null || !Get.isRegistered<PatientController>()) {
      return const SizedBox.shrink();
    }
    final encounters = Get.find<PatientController>().allEncounters.toList();
    final booked = clinic.visitsOn(day, encounters);
    if (booked < cap) return const SizedBox.shrink();
    final next = clinic.nextDayWithSpace(DateTime(day.year, day.month, day.day + 1), encounters);
    final hue = context.colors.warningStrong;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Wrap(
        key: const Key('opd-return-day-full'),
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(LucideIcons.triangleAlert, size: AppDimensions.iconSm, color: hue),
          Text(
            '${clinic.name} is full on ${DateFormat('EEE d MMM').format(day)}: $booked of $cap booked.',
            style: context.text.caption.copyWith(color: hue),
          ),
          if (next != null)
            TextButton(
              key: const Key('opd-return-next-day-with-space'),
              style: AppButtonStyles.dense(),
              onPressed: () => setState(() => _customFollowUpDate = next),
              child: Text('Use ${DateFormat('EEE d MMM').format(next)}'),
            ),
        ],
      ),
    );
  }

  /// When a return on [day] is booked for: the clinic's next session from
  /// that day, at its opening time. Without a clinic, [day] as it is.
  DateTime _returnOn(DateTime day) => _clinic?.nextSessionFrom(day) ?? day;

  void _choose(OpdFollowUpInterval interval) {
    setState(() {
      _selectedInterval = interval;
      final days = interval.days;
      _customFollowUpDate = days == null
          ? null
          : _returnOn(DateUtils.dateOnly(DateTime.now()).add(Duration(days: days)));
    });
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    final clinic = _clinic;
    final first = DateUtils.dateOnly(now);
    final picked = await showDatePicker(
      context: context,
      initialDate: DateUtils.dateOnly(
        _customFollowUpDate ?? _returnOn(first.add(const Duration(days: 14))),
      ),
      firstDate: first,
      lastDate: first.add(const Duration(days: 365)),
      // Only the days the clinic runs.
      selectableDayPredicate: clinic?.operatesOn,
      helpText: clinic == null
          ? 'Select Next Follow-Up Date'
          : 'Next Follow-Up (${clinic.name}: ${clinic.formattedDays})',
    );
    if (picked != null) {
      setState(() {
        _customFollowUpDate = _returnOn(picked);
      });
    }
  }

  /// Places [order] among the encounter's orders outside a plan
  /// (place_orders) and returns it as placed, to be carried out.
  Future<DispositionActionOrder> _placeDisposition(
    DatabaseService db,
    DispositionActionOrder order,
  ) async {
    await db.placeOrders(
      patientId: widget.patient.id,
      encounterId: widget.encounter.id,
      actions: [order],
    );
    final placed =
        ((await db.getActionsForEncounterStream(widget.encounter.id).first)
                .whereType<DispositionActionOrder>()
                .where((o) => o.isOpen)
                .toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
            .firstOrNull;
    if (placed == null) {
      throw StateError(
        'The disposition order was not found after it was placed.',
      );
    }
    return placed;
  }

  /// Escalates the visit beyond the clinic - admission, theatre, another
  /// hospital - as every encounter is ended: the clinician orders the
  /// disposition here, and it is carried out in the discharge dialog, which
  /// asks for the ward and bed, or the receiving facility, the bedside
  /// checklist and what becomes of the visit's open follow-ups. It used to
  /// write the disposition straight onto the encounter, which
  /// guard_encounter_transitions refuses.
  Future<void> _handleEscalate() async {
    final authCtrl = Get.find<AuthController>();
    final currentUid = authCtrl.user.value?.uid ?? 'unknown';

    final picked = await showDialog<(EncounterDisposition, String)>(
      context: context,
      builder: (_) => const _EscalateDialog(),
    );
    if (picked == null || !mounted) return;
    final (selectedEscalation, reason) = picked;

    setState(() => _isSubmitting = true);
    final db = Get.find<DatabaseService>();
    final user = authCtrl.user.value;
    final at = DateTime.now();
    DispositionActionOrder? order;
    try {
      // 1. The order: where the patient goes, and why.
      order = await _placeDisposition(
        db,
        DispositionActionOrder(
          id: '',
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          planId: '',
          requestedById: currentUid,
          requestedBy: user?.name ?? 'Clinician',
          createdAt: at,
          updatedAt: at,
          priority: ActionPriority.urgent,
          disposition: selectedEscalation,
          isImmediate:
              selectedEscalation == EncounterDisposition.inpatientAdmission
              ? true
              : null,
          transferReason: reason.isEmpty ? null : reason,
        ),
      );
    } catch (e) {
      // The server's words: a missing permission, an allergy refusal.
      AppToast.error('Escalation Error', '$e'.replaceFirst('Bad state: ', ''));
      if (mounted) setState(() => _isSubmitting = false);
      return;
    }

    // The reason is on the order already; the note puts it among the
    // visit's notes. The order stands without it, so a failure here is not
    // a failed escalation - the patient still has to be moved.
    if (reason.isNotEmpty) {
      try {
        await db.addClinicalEntry(
          ClinicalEntry(
            id: '',
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            type: ClinicalEntryType.genericNote,
            authorId: currentUid,
            authorName: user?.name ?? 'Clinician',
            authorRole: user?.roleDisplayName ?? 'Clinician',
            createdAt: at,
            genericNote: GenericNoteData(
              title:
                  'OPD Consultation Escalated: ${selectedEscalation.displayName}',
              content: 'Escalation Reason: $reason',
              category: 'OPD Escalation',
            ),
          ),
        );
      } catch (_) {
        AppToast.warning(
          'Escalation ordered',
          'The reason is on the order but could not be added to the notes.',
        );
      }
    }
    if (!mounted) return;
    setState(() => _isSubmitting = false);

    // 2. Carried out where every disposition is: ward and bed, or the
    // receiving hospital, the checklist, and the visit's open follow-ups.
    // Closed without carrying it out, the order waits on the Disposition tab.
    await DischargeEncounterDialog.show(
      context,
      encounter: widget.encounter,
      patientId: widget.patient.id,
      pendingDispositionOrder: order,
      onDischargeComplete: widget.onConsultationCompleted,
    );
  }

  /// Signs the visit off the way every encounter ends: a disposition order
  /// (place_orders), carried out at once (execute_encounter_discharge) with a
  /// decision for each follow-up the visit ordered that is still open. It
  /// used to write the discharge straight onto the encounter, which
  /// guard_encounter_transitions refuses.
  Future<void> _handleSignOff() async {
    final interval = _selectedInterval;
    if (interval == null) return;

    // A draft left behind would stay unsigned on a visit nobody reopens.
    if (widget.unsignedDraftCount > 0) {
      AppToast.warning(
        'Sign the note first',
        widget.unsignedDraftCount == 1
            ? 'This visit has a note still in draft. Sign it, or discard it, before signing off.'
            : 'This visit has ${widget.unsignedDraftCount} notes still in draft. Sign or discard them before signing off.',
      );
      return;
    }

    // Every visit is signed off with what was found: a visit with nothing
    // to say was opened in error, and is closed as one.
    if (widget.diagnoses.isEmpty) {
      AppToast.warning(
        'Add a diagnosis first',
        'A visit is signed off with its diagnosis. Add one beside the note, '
            'or close the visit as opened in error.',
      );
      return;
    }

    final authCtrl = Get.find<AuthController>();
    final currentUid = authCtrl.user.value?.uid ?? 'unknown';
    final db = Get.find<DatabaseService>();
    final encounterId = widget.encounter.id;

    List<FollowUpActionOrder> openFollowUps;
    try {
      openFollowUps =
          (await db.getOpenFollowUpsForPatientStream(widget.patient.id).first)
              .where((f) => f.encounterId == encounterId)
              .toList();
    } catch (_) {
      // The server still refuses an undecided discharge, and says why.
      openFollowUps = const [];
    }
    // History sections past their review interval: said, not held
    // (20261229100000).
    Set<HistorySection> historyDue;
    try {
      historyDue = await PatientHistoryFeed.dueOnce(db, widget.patient);
    } catch (_) {
      historyDue = const {};
    }
    if (!mounted) return;

    final goesHome =
        interval == OpdFollowUpInterval.discharge ||
        interval == OpdFollowUpInterval.prn;
    final returnDate = goesHome ? null : _customFollowUpDate;

    final decisionList = await showDialog<List<FollowUpDecision>>(
      context: context,
      builder: (_) => _SignOffDialog(
        patientName: widget.patient.name,
        summary: switch (interval) {
          OpdFollowUpInterval.discharge =>
            'Disposition: Completed & Discharged from Outpatient Clinic.',
          OpdFollowUpInterval.prn =>
            'Disposition: Outpatient Care as needed (PRN).',
          _ =>
            returnDate == null
                ? 'Disposition: OPD follow-up.'
                : 'Scheduled Follow-up: ${DateFormat('EEE, MMM d, yyyy').format(returnDate)} (${interval.label})',
        },
        discharged: interval == OpdFollowUpInterval.discharge,
        openFollowUps: openFollowUps,
        mayCancel: authCtrl.can(AppPermissions.createClinicalPlan),
        missing: [
          if (!widget.hasSignedNote) 'No signed consultation note',
          if (historyDue.isNotEmpty)
            'History not reviewed: ${[for (final s in HistorySection.values) if (historyDue.contains(s)) s.label].join(', ')}',
        ],
      ),
    );
    if (decisionList == null || !mounted) return;
    // This bar goes once the visit is signed off, possibly before the
    // summary is offered; the navigator stays.
    final host = Navigator.of(context).context;
    var signedOff = false;
    setState(() => _isSubmitting = true);
    try {
      final disp = goesHome
          ? EncounterDisposition.dischargeHome
          : EncounterDisposition.scheduleOpd;
      final notes = _followUpNotesCtrl.text.trim();
      final at = DateTime.now();
      final user = authCtrl.user.value;

      // What the clinician decided, as every discharge has, and the plan
      // given to the patient as the visit's summary.
      final summary = [
        'Follow-up: ${interval.label}'
            '${returnDate == null ? '' : ' (${DateFormat('MMM d, yyyy').format(returnDate)})'}',
        if (notes.isNotEmpty) 'Instructions: $notes',
      ].join('\n');

      // The order placed and carried out together (sign_off_opd_visit),
      // with what becomes of each open follow-up. It was two requests, and
      // a refused discharge left an open disposition order behind, which a
      // second attempt doubled.
      await db.signOffOpdVisit(
        encounterId: encounterId,
        patientId: widget.patient.id,
        order: DispositionActionOrder(
          id: '',
          patientId: widget.patient.id,
          encounterId: encounterId,
          planId: '',
          requestedById: currentUid,
          requestedBy: user?.name ?? 'Clinician',
          createdAt: at,
          updatedAt: at,
          disposition: disp,
          scheduledDate: returnDate,
          followUpDate: returnDate,
          targetClinicId: widget.encounter.clinicId,
          targetClinicName: widget.encounter.clinicName,
          instructions: notes.isEmpty ? null : notes,
        ),
        dischargeDateTime: at,
        dischargeSummary: summary,
        clinicId: widget.encounter.clinicId,
        clinicName: widget.encounter.clinicName,
        opdFollowUpDate: returnDate,
        // Why the patient comes back, which the next visit opens with: the
        // conditions followed up, not the instructions they were given.
        opdReason: goesHome || widget.diagnoses.isEmpty
            ? null
            : 'Follow-up: ${widget.diagnoses.join(', ')}',
        execution: DispositionExecution(
          instructions: notes.isEmpty ? null : notes,
          followUpDecisions: decisionList,
        ),
        executedById: currentUid,
        nextVisitOrders: goesHome
            ? const []
            : _nextVisitOrders(returnDate, currentUid, user?.name ?? 'Clinician'),
      );

      AppToast.success(
        'Consultation Complete',
        'Consultation signed off successfully',
      );
      signedOff = true;
    } catch (e) {
      // The server's words: an undecided follow-up, a missing permission.
      AppToast.error('Sign-Off Error', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
    if (!signedOff) return;
    // The patient leaves with the paper: offered while they are still in
    // the room, before the screen closes.
    if (host.mounted) await _offerVisitSummary(host);
    // Leaving the screen is the caller's: popping here as well took the
    // clinician back two screens.
    widget.onConsultationCompleted?.call();
  }

  /// Closes a visit opened by mistake - the wrong patient, a duplicate - as
  /// cancelled, not signed off: no disposition, no return visit. The server
  /// allows it only while nothing clinical is on the visit
  /// (set_opd_visit_state, 20261124100000).
  Future<void> _handleOpenedInError() async {
    if (widget.unsignedDraftCount > 0) {
      AppToast.warning(
        'Discard the draft first',
        'A note in draft would be left on a closed visit. Discard it, then close the visit.',
      );
      return;
    }
    final close = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Opened in Error',
        subtitle: 'Closes this visit as one that did not happen: no disposition, '
            'no return visit, no summary.',
        icon: LucideIcons.fileX,
        color: ctx.colors.dangerStrong,
        maxWidth: AppDimensions.dialogSmall,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Visit'),
          ),
          FilledButton(
            key: const Key('opd-opened-in-error-confirm'),
            style: AppButtonStyles.destructive(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Close Visit'),
          ),
        ],
        child: Text(
          'Only a visit with no orders, signed note or diagnosis on it can be '
          'closed this way; one with any of those is signed off.',
          style: ctx.text.caption,
        ),
      ),
    );
    if (close != true || !mounted) return;
    setState(() => _isSubmitting = true);
    var closed = false;
    try {
      await Get.find<PatientController>().patientRepo.setOpdVisitState(
            widget.encounter.id,
            OpdVisitState.cancelled,
            reason: 'Opened in error',
            expected: widget.encounter.opdState,
          );
      closed = true;
      AppToast.success('Visit closed', 'Closed as opened in error.');
    } catch (e) {
      AppToast.error('Visit not closed', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
    if (closed) widget.onConsultationCompleted?.call();
  }

  /// Asks whether to print the visit summary for the patient, and prints it.
  Future<void> _offerVisitSummary(BuildContext host) async {
    final print = await showAppDialog<bool>(
      context: host,
      builder: (ctx) => AppDialog(
        title: 'Visit Summary',
        subtitle: 'The return visit, allergies, diagnoses, medicines with how '
            'to take them, tests and instructions, in English and Arabic.',
        icon: LucideIcons.printer,
        maxWidth: AppDimensions.dialogSmall,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not Now'),
          ),
          FilledButton.icon(
            key: const Key('opd-print-visit-summary'),
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(LucideIcons.printer, size: AppDimensions.iconSm),
            label: const Text('Print for the Patient'),
          ),
        ],
        child: Text(
          'It can be printed again from the visit later.',
          style: ctx.text.caption,
        ),
      ),
    );
    if (print != true) return;
    try {
      await printOpdVisitSummary(
        patient: widget.patient,
        encounterId: widget.encounter.id,
        diagnoses: widget.diagnoses,
      );
    } catch (e) {
      AppToast.error('Not Printed', '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final chosen = _selectedInterval;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.card,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Follow-up interval chips and the date they give.
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.calendarClock,
                      size: AppDimensions.iconSm,
                      color: colors.accent,
                    ),
                    const SizedBox(width: AppSpacing.xsPlus),
                    Text('Follow-up:', style: context.text.cardTitle),
                  ],
                ),
                ...OpdFollowUpInterval.values.map((interval) {
                  return ChoiceChip(
                    label: Text(interval.label),
                    selected: chosen == interval,
                    onSelected: (selected) {
                      if (selected) _choose(interval);
                    },
                  );
                }),
                if (_customFollowUpDate != null)
                  ActionChip(
                    key: const Key('opd-follow-up-date'),
                    avatar: const Icon(
                      LucideIcons.calendar,
                      size: AppDimensions.iconXs,
                    ),
                    label: Text(
                      DateFormat(
                        _clinic == null ? 'EEE, MMM d, yyyy' : 'EEE, MMM d, yyyy · HH:mm',
                      ).format(_customFollowUpDate!),
                    ),
                    tooltip: 'Change the date',
                    onPressed: _pickCustomDate,
                  ),
                if (chosen == null)
                  Text(
                    'Choose when the patient returns to sign off.',
                    key: const Key('opd-follow-up-required'),
                    style: context.text.caption.copyWith(
                      color: colors.warningStrong,
                    ),
                  ),
              ],
            ),
            _returnDayLoad(context),
            _nextVisitChoices(context),
            const SizedBox(height: AppSpacing.smPlus),

            // Instructions, escalation and sign-off.
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppDimensions.formMaxWidth,
                  ),
                  child: TextField(
                    controller: _followUpNotesCtrl,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText:
                          'Discharge/Follow-up instructions (e.g. return if fever > 38.5, keep dressing dry)...',
                    ),
                  ),
                ),
                TextButton.icon(
                  key: const Key('opd-opened-in-error'),
                  onPressed: _isSubmitting ? null : _handleOpenedInError,
                  icon: const Icon(LucideIcons.fileX, size: AppDimensions.iconSm),
                  label: const Text('Opened in Error'),
                ),
                OutlinedButton.icon(
                  onPressed: _isSubmitting ? null : _handleEscalate,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.warningStrong,
                    side: BorderSide(color: colors.warningStrong),
                  ),
                  icon: const Icon(
                    LucideIcons.triangleAlert,
                    size: AppDimensions.iconSm,
                  ),
                  label: const Text('Escalate'),
                ),
                FilledButton.icon(
                  onPressed: _isSubmitting || chosen == null
                      ? null
                      : _handleSignOff,
                  style: AppButtonStyles.filledIn(colors.success),
                  icon: _isSubmitting
                      ? SizedBox.square(
                          dimension: AppDimensions.iconSm,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.onAccent,
                          ),
                        )
                      : const Icon(
                          LucideIcons.circleCheck,
                          size: AppDimensions.iconSm,
                        ),
                  label: const Text('Complete & Sign Off'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Where an OPD visit escalates to, and why. Pops the destination and the
/// reason, or null when the clinician backs out.
class _EscalateDialog extends StatefulWidget {
  const _EscalateDialog();

  @override
  State<_EscalateDialog> createState() => _EscalateDialogState();
}

class _EscalateDialogState extends State<_EscalateDialog> {
  EncounterDisposition _selected = EncounterDisposition.inpatientAdmission;
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hue = colors.warningStrong;
    return AlertDialog(
      title: Row(
        children: [
          Icon(
            LucideIcons.triangleAlert,
            color: hue,
            size: AppDimensions.iconXl,
          ),
          const SizedBox(width: AppSpacing.sm),
          const Flexible(child: Text('Escalate OPD Consultation')),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppDimensions.dialogMedium),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Patient requires immediate escalation beyond routine outpatient care. Choose destination:',
                style: context.text.bodySmall,
              ),
              const SizedBox(height: AppSpacing.lg),
              ...[
                (
                  EncounterDisposition.inpatientAdmission,
                  'Inpatient Ward Admission',
                  'Admit to hospital bed for continuous management',
                  LucideIcons.hotel,
                ),
                (
                  EncounterDisposition.internalTransfer,
                  'Internal Transfer / OR',
                  'Direct emergency transfer to Operating Theatre / Resus',
                  LucideIcons.arrowRightLeft,
                ),
                (
                  EncounterDisposition.referToHospital,
                  'External Hospital Referral',
                  'Tertiary transfer to specialized center',
                  LucideIcons.landmark,
                ),
              ].map((dest) {
                final isSelected = _selected == dest.$1;
                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: InkWell(
                    key: Key('opd-escalate-${dest.$1.name}'),
                    borderRadius: AppRadius.buttonAll,
                    onTap: () => setState(() => _selected = dest.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.smPlus,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected ? AppColors.tint(hue) : null,
                        borderRadius: AppRadius.buttonAll,
                        border: Border.all(
                          color: isSelected ? hue : colors.border,
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            dest.$4,
                            size: AppDimensions.iconMd,
                            color: isSelected ? hue : colors.textMuted,
                          ),
                          const SizedBox(width: AppSpacing.smPlus),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  dest.$2,
                                  style: context.text.cardTitle.copyWith(
                                    color: isSelected ? hue : null,
                                  ),
                                ),
                                Text(dest.$3, style: context.text.caption),
                              ],
                            ),
                          ),
                          if (isSelected)
                            Icon(
                              LucideIcons.check,
                              size: AppDimensions.iconSm,
                              color: hue,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('opd-escalate-reason'),
                controller: _reason,
                decoration: const InputDecoration(
                  labelText: 'Reason for Escalation / Transfer Notes',
                  hintText:
                      'e.g. Sepsis from infected wound, acute obstruction...',
                ),
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const Key('opd-escalate-confirm'),
          onPressed: () =>
              Navigator.pop(context, (_selected, _reason.text.trim())),
          style: AppButtonStyles.destructive(context),
          icon: const Icon(
            LucideIcons.arrowUpRight,
            size: AppDimensions.iconSm,
          ),
          label: const Text('Order Escalation'),
        ),
      ],
    );
  }
}

/// Confirms an OPD sign-off, with a decision for each of the visit's open
/// follow-ups. Pops the decisions, or null when the visit is kept open.
class _SignOffDialog extends StatefulWidget {
  final String patientName;
  final String summary;
  final bool discharged;
  final List<FollowUpActionOrder> openFollowUps;
  final bool mayCancel;

  /// What a complete visit would have and this one does not. Signed off
  /// only once the clinician says they mean it.
  final List<String> missing;

  const _SignOffDialog({
    required this.patientName,
    required this.summary,
    required this.discharged,
    required this.openFollowUps,
    required this.mayCancel,
    this.missing = const [],
  });

  @override
  State<_SignOffDialog> createState() => _SignOffDialogState();
}

class _SignOffDialogState extends State<_SignOffDialog> {
  final _formKey = GlobalKey<FormState>();
  final _decisions = FollowUpDecisionsController();
  bool _acknowledged = false;

  @override
  void dispose() {
    _decisions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AlertDialog(
      title: Row(
        children: [
          Icon(
            LucideIcons.circleCheck,
            color: colors.success,
            size: AppDimensions.iconXl,
          ),
          const SizedBox(width: AppSpacing.sm),
          const Flexible(child: Text('Sign-Off Outpatient Visit')),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppDimensions.dialogMedium),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Complete consultation for ${widget.patientName}?',
                  style: context.text.cardTitle,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  widget.summary,
                  style: context.text.bodySmall.copyWith(
                    color: widget.discharged ? colors.success : colors.accent,
                  ),
                ),
                if (widget.missing.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  AppInset(
                    key: const Key('opd-sign-off-missing'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final m in widget.missing)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.xs,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  LucideIcons.triangleAlert,
                                  size: AppDimensions.iconSm,
                                  color: colors.warningStrong,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(m, style: context.text.body),
                                ),
                              ],
                            ),
                          ),
                        // Its own Material: the inset's fill would hide the tile's ink.
                        Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                            key: const Key('opd-sign-off-acknowledge'),
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _acknowledged,
                            onChanged: (v) =>
                                setState(() => _acknowledged = v ?? false),
                            title: Text(
                              'Sign off without them',
                              style: context.text.body,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (widget.openFollowUps.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.lg),
                  FollowUpDecisionsSection(
                    followUps: widget.openFollowUps,
                    controller: _decisions,
                    mayCancel: widget.mayCancel,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep Open'),
        ),
        FilledButton.icon(
          key: const Key('opd-sign-off-confirm'),
          onPressed: widget.missing.isNotEmpty && !_acknowledged
              ? null
              : () {
                  if (_formKey.currentState?.validate() ?? true) {
                    Navigator.pop(
                      context,
                      _decisions.decisionsFor(widget.openFollowUps),
                    );
                  }
                },
          icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
          label: const Text('Sign Off & Complete'),
        ),
      ],
    );
  }
}
