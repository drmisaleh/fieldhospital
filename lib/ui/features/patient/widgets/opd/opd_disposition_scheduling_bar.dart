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

  const OpdDispositionSchedulingBar({
    super.key,
    required this.encounter,
    required this.patient,
    this.onConsultationCompleted,
  });

  @override
  State<OpdDispositionSchedulingBar> createState() =>
      _OpdDispositionSchedulingBarState();
}

class _OpdDispositionSchedulingBarState
    extends State<OpdDispositionSchedulingBar> {
  OpdFollowUpInterval _selectedInterval = OpdFollowUpInterval.twoWeeks;
  DateTime? _customFollowUpDate;
  final TextEditingController _followUpNotesCtrl = TextEditingController();
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _recomputeFollowUpDate();
  }

  @override
  void dispose() {
    _followUpNotesCtrl.dispose();
    super.dispose();
  }

  void _recomputeFollowUpDate() {
    if (_selectedInterval.days != null) {
      _customFollowUpDate =
          DateTime.now().add(Duration(days: _selectedInterval.days!));
    } else {
      _customFollowUpDate = null;
    }
  }

  Future<void> _pickCustomDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _customFollowUpDate ?? now.add(const Duration(days: 14)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Select Next Follow-Up Date',
    );
    if (picked != null) {
      setState(() {
        _customFollowUpDate = picked;
      });
    }
  }

  Future<void> _handleEscalate() async {
    final authCtrl = Get.find<AuthController>();
    final currentUid = authCtrl.user.value?.uid ?? 'unknown';

    EncounterDisposition selectedEscalation =
        EncounterDisposition.inpatientAdmission;
    final escalationReasonCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: const Row(
                children: [
                  Icon(LucideIcons.triangleAlert,
                      color: Color(0xFFD97706), size: 24),
                  SizedBox(width: 8),
                  Text('Escalate OPD Consultation',
                      style: TextStyle(fontSize: 18)),
                ],
              ),
              content: SizedBox(
                width: 480,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Patient requires immediate escalation beyond routine outpatient care. Choose destination:',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),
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
                      final isSelected = selectedEscalation == dest.$1;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setDialogState(() => selectedEscalation = dest.$1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFD97706).withValues(alpha: 0.1)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFFD97706)
                                    : Theme.of(ctx).colorScheme.outlineVariant,
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(dest.$4,
                                    size: 18,
                                    color: isSelected
                                        ? const Color(0xFFD97706)
                                        : Colors.grey),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        dest.$2,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                          color: isSelected
                                              ? const Color(0xFFD97706)
                                              : null,
                                        ),
                                      ),
                                      Text(
                                        dest.$3,
                                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isSelected)
                                  const Icon(LucideIcons.check, size: 16, color: Color(0xFFD97706)),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 12),
                    TextField(
                      controller: escalationReasonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Reason for Escalation / Transfer Notes',
                        border: OutlineInputBorder(),
                        hintText:
                            'e.g. Sepsis from infected wound, acute obstruction...',
                      ),
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                  ),
                  icon: const Icon(LucideIcons.arrowUpRight, size: 16),
                  label: const Text('Confirm Escalation'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed == true && mounted) {
      setState(() => _isSubmitting = true);
      try {
        final db = Get.find<DatabaseService>();
        final reason = escalationReasonCtrl.text.trim();
        final updatedEncounter = widget.encounter.copyWith(
          disposition: selectedEscalation,
          dischargeDateTime: DateTime.now(),
          dischargedById: currentUid,
        );

        await db.updateEncounter(updatedEncounter);

        if (reason.isNotEmpty) {
          final entry = ClinicalEntry(
            id: '',
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            type: ClinicalEntryType.genericNote,
            authorId: currentUid,
            authorName: authCtrl.user.value?.name ?? 'Clinician',
            authorRole: authCtrl.user.value?.roleDisplayName ?? 'Clinician',
            createdAt: DateTime.now(),
            genericNote: GenericNoteData(
              title: 'OPD Consultation Escalated: ${selectedEscalation.displayName}',
              content: 'Escalation Reason: $reason',
              category: 'OPD Escalation',
            ),
          );
          await db.addClinicalEntry(entry);
        }

        AppToast.snackbar(
          'Encounter Escalated',
          'Escalated to ${selectedEscalation.displayName}',
          backgroundColor: const Color(0xFFD97706),
          colorText: Colors.white,
        );
        widget.onConsultationCompleted?.call();
        if (mounted) Navigator.of(context).maybePop();
      } catch (e) {
        AppToast.snackbar(
          'Escalation Error',
          'Failed to escalate encounter: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }
    }
  }

  /// Signs the visit off the way every encounter ends: a disposition order
  /// (place_orders), carried out at once (execute_encounter_discharge) with a
  /// decision for each follow-up the visit ordered that is still open. It
  /// used to write the discharge straight onto the encounter, which
  /// guard_encounter_transitions refuses.
  Future<void> _handleSignOff() async {
    final authCtrl = Get.find<AuthController>();
    final currentUid = authCtrl.user.value?.uid ?? 'unknown';
    final db = Get.find<DatabaseService>();
    final encounterId = widget.encounter.id;

    List<FollowUpActionOrder> openFollowUps;
    try {
      openFollowUps = (await db.getOpenFollowUpsForPatientStream(widget.patient.id).first)
          .where((f) => f.encounterId == encounterId)
          .toList();
    } catch (_) {
      // The server still refuses an undecided discharge, and says why.
      openFollowUps = const [];
    }
    if (!mounted) return;

    final decisions = FollowUpDecisionsController();
    final formKey = GlobalKey<FormState>();
    final goesHome = _selectedInterval == OpdFollowUpInterval.discharge ||
        _selectedInterval == OpdFollowUpInterval.prn;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final colors = ctx.colors;
        return AlertDialog(
          title: Row(
            children: [
              Icon(LucideIcons.circleCheck, color: colors.success, size: AppDimensions.iconXl),
              const SizedBox(width: AppSpacing.sm),
              const Flexible(child: Text('Sign-Off Outpatient Visit')),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: AppDimensions.dialogMedium),
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Complete consultation for ${widget.patient.name}?',
                      style: ctx.text.cardTitle,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      switch (_selectedInterval) {
                        OpdFollowUpInterval.discharge =>
                          'Disposition: Completed & Discharged from Outpatient Clinic.',
                        OpdFollowUpInterval.prn => 'Disposition: Outpatient Care as needed (PRN).',
                        _ => _customFollowUpDate == null
                            ? 'Disposition: OPD follow-up.'
                            : 'Scheduled Follow-up: ${DateFormat('EEE, MMM d, yyyy').format(_customFollowUpDate!)} (${_selectedInterval.label})',
                      },
                      style: ctx.text.bodySmall.copyWith(
                        color: _selectedInterval == OpdFollowUpInterval.discharge
                            ? colors.success
                            : colors.accent,
                      ),
                    ),
                    if (openFollowUps.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.lg),
                      FollowUpDecisionsSection(
                        followUps: openFollowUps,
                        controller: decisions,
                        mayCancel: authCtrl.can(AppPermissions.createClinicalPlan),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep Open'),
            ),
            FilledButton.icon(
              key: const Key('opd-sign-off-confirm'),
              onPressed: () {
                if (formKey.currentState?.validate() ?? true) Navigator.pop(ctx, true);
              },
              icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
              label: const Text('Sign Off & Complete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      decisions.dispose();
      return;
    }
    setState(() => _isSubmitting = true);
    try {
      final disp = goesHome ? EncounterDisposition.dischargeHome : EncounterDisposition.scheduleOpd;
      final notes = _followUpNotesCtrl.text.trim();
      final at = DateTime.now();
      final user = authCtrl.user.value;

      // 1. The order: what the clinician decided, as every discharge has.
      await db.placeOrders(
        patientId: widget.patient.id,
        encounterId: encounterId,
        actions: [
          DispositionActionOrder(
            id: '',
            patientId: widget.patient.id,
            encounterId: encounterId,
            planId: '',
            requestedById: currentUid,
            requestedBy: user?.name ?? 'Clinician',
            createdAt: at,
            updatedAt: at,
            disposition: disp,
            scheduledDate: goesHome ? null : _customFollowUpDate,
            followUpDate: goesHome ? null : _customFollowUpDate,
            targetClinicId: widget.encounter.clinicId,
            targetClinicName: widget.encounter.clinicName,
            instructions: notes.isEmpty ? null : notes,
          ),
        ],
      );
      final order = ((await db.getActionsForEncounterStream(encounterId).first)
              .whereType<DispositionActionOrder>()
              .where((o) => o.isOpen)
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
          .firstOrNull;
      if (order == null) {
        throw StateError('The disposition order was not found after it was placed.');
      }

      // 2. Carried out at once, with what becomes of each open follow-up.
      await db.executeEncounterDischarge(
        encounterId: encounterId,
        patientId: widget.patient.id,
        dispositionOrderId: order.id,
        disposition: disp,
        dischargeDateTime: at,
        clinicId: widget.encounter.clinicId,
        clinicName: widget.encounter.clinicName,
        opdFollowUpDate: goesHome ? null : _customFollowUpDate,
        opdReason: notes.isEmpty ? null : notes,
        execution: DispositionExecution(
          instructions: notes.isEmpty ? null : notes,
          followUpDecisions: decisions.decisionsFor(openFollowUps),
        ),
        executedById: currentUid,
      );

      // Record scheduling note if any notes or intervals specified
      final dateStr = _customFollowUpDate != null
          ? DateFormat('MMM d, yyyy').format(_customFollowUpDate!)
          : 'PRN';

      final entry = ClinicalEntry(
        id: '',
        patientId: widget.patient.id,
        encounterId: encounterId,
        type: ClinicalEntryType.genericNote,
        authorId: currentUid,
        authorName: user?.name ?? 'Clinician',
        authorRole: user?.roleDisplayName ?? 'Clinician',
        createdAt: at,
        genericNote: GenericNoteData(
          title: 'OPD Consultation Disposition & Plan',
          content:
              'Follow-up: ${_selectedInterval.label} ($dateStr)\n${notes.isNotEmpty ? 'Instructions: $notes' : ''}',
          category: 'OPD Disposition',
        ),
      );
      await db.addClinicalEntry(entry);

      AppToast.success('Consultation Complete', 'Consultation signed off successfully');
      widget.onConsultationCompleted?.call();
      if (mounted) Navigator.of(context).maybePop();
    } catch (e) {
      // The server's words: an undecided follow-up, a missing permission.
      AppToast.error('Sign-Off Error', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      decisions.dispose();
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Follow-Up Interval Chips & Date Display
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.calendarClock,
                        size: 16, color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    const Text(
                      'Follow-up:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ],
                ),
                ...OpdFollowUpInterval.values.map((interval) {
                  final isSelected = _selectedInterval == interval;
                  return ChoiceChip(
                    label: Text(interval.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              isSelected ? FontWeight.bold : FontWeight.normal,
                        )),
                    selected: isSelected,
                    color: AppChip.fill(context, selected: theme.colorScheme.primary.withValues(alpha: 0.15)),
                    onSelected: (selected) {
                      if (selected) {
                        setState(() {
                          _selectedInterval = interval;
                          _recomputeFollowUpDate();
                        });
                      }
                    },
                  );
                }),
                if (_customFollowUpDate != null)
                  InkWell(
                    onTap: _pickCustomDate,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        border: Border.all(
                            color: theme.colorScheme.outlineVariant),
                        borderRadius: BorderRadius.circular(8),
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.3),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.calendar,
                              size: 14, color: theme.colorScheme.primary),
                          const SizedBox(width: 6),
                          Text(
                            DateFormat('EEE, MMM d, yyyy')
                                .format(_customFollowUpDate!),
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(width: 4),
                          const Icon(LucideIcons.pencil,
                              size: 12, color: Colors.grey),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),

            // Bottom Row: Notes + Escalation Button + Sign-off Button
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _followUpNotesCtrl,
                    style: const TextStyle(fontSize: 12),
                    decoration: InputDecoration(
                      // 38px at 100%; taller, not clipped, as the text grows.
                      constraints: const BoxConstraints(minHeight: 38),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      hintText:
                          'Discharge/Follow-up instructions (e.g. return if fever > 38.5, keep dressing dry)...',
                      hintStyle: TextStyle(
                          fontSize: 12, color: theme.hintColor),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(
                            color: theme.colorScheme.outlineVariant),
                      ),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _isSubmitting ? null : _handleEscalate,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFD97706),
                    side: const BorderSide(color: Color(0xFFD97706)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(LucideIcons.triangleAlert, size: 16),
                  label: const Text('Escalate',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _isSubmitting ? null : _handleSignOff,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(LucideIcons.circleCheck, size: 16),
                  label: const Text('Complete & Sign Off',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
