part of '../inpatient_portal_view.dart';

/// The patient list: each admitted patient's card, consults and ward actions.
extension _WardPatientList on _InpatientPortalTabState {
  /// The ward's patients as a lazy list on the page's scroll: a card is
  /// built as it comes into view, not every card on the ward at once.
  Widget _patientListSliver(List<ClinicalService> admissions) {
    final shown = [
      for (final a in admissions)
        if (patientCtrl.patientsById[a.patientId] case final patient?) (admission: a, patient: patient),
    ];
    if (shown.isEmpty) {
      return SliverToBoxAdapter(
        child: AppEmptyState.card(
          icon: LucideIcons.userMinus,
          title: 'No Admitted Patients',
          message: 'There are no active patient admissions logged in this ward.',
        ),
      );
    }
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // One feed for the care prompts every patient listed still owes.
    return CarePromptsDueBuilder(
      encounterIds: [for (final s in shown) s.admission.id],
      builder: (context, due) => SliverList.separated(
        itemCount: shown.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
        itemBuilder: (context, i) => _buildAdmittedPatientCard(
          context,
          theme,
          isDark,
          shown[i].patient,
          shown[i].admission,
          carePrompts: due[shown[i].admission.id],
        ),
      ),
    );
  }

  Widget _buildAdmittedPatientCard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    Patient patient,
    ClinicalService admission, {
    CheckpointDueSummary? carePrompts,
  }) {
    final colors = context.colors;
    final admissionTime = admission.admissionDateTime ?? admission.timestamp;
    final diff = _now.difference(admissionTime);
    final stayDuration = diff.inDays > 0
        ? '${diff.inDays} ${diff.inDays == 1 ? "day" : "days"} admitted'
        : diff.inHours > 0
        ? '${diff.inHours} ${diff.inHours == 1 ? "hr" : "hrs"} admitted'
        : 'Admitted < 1 hr ago';

    final isDaycare = admission.isDaycare == true;
    final accentColor = isDaycare ? colors.accent : colors.info;

    final ward = patientCtrl.wards.firstWhereOrNull((w) => admission.isOnWard(w));
    final wardCode =
        ward?.code ??
        (admission.wardNumber != null && admission.wardNumber!.isNotEmpty ? admission.wardNumber! : 'Ward');
    final bedName = admission.bedNumber != null && admission.bedNumber!.isNotEmpty
        ? admission.bedNumber!
        : 'Unassigned';

    // Linked surgery check
    SurgeryActionOrder? surgicalRecord;
    if (Get.isRegistered<SurgeryController>()) {
      surgicalRecord = Get.find<SurgeryController>().surgeries.firstWhereOrNull((s) => s.encounterId == admission.id);
    }

    // Pending lab / radiology counts
    final pendingLabs = patientCtrl.allLabRequests
        .where((r) => r.encounterId == admission.id && !r.isCompleted && !r.isWithdrawn && !isScheduledDraw(r, _now))
        .length;
    final pendingRad = patientCtrl.allRadiologyRequests
        .where((r) => r.encounterId == admission.id && !r.isCompleted && !r.isWithdrawn)
        .length;

    // The latest vitals by when they were taken, not by where the list
    // happens to hold them.
    final latestVital = WardBoard.latestVitals(
      patientCtrl.allVitals.where((v) => v.encounterId == admission.id),
    )[admission.id];

    final procedureName = surgicalRecord?.operationName ?? surgicalRecord?.preOpDiagnosis ?? 'Surgery';
    final muted = context.text.bodySmall;

    // An inpatient's stripe in the info hue, a daycare patient's in the
    // accent; everything on the card wraps, so nothing is cut at a large
    // text size - the name and the identifiers least of all.
    return ClipRRect(
      key: Key('ward-patient-${admission.id}'),
      borderRadius: AppRadius.cardAll,
      child: AppCard(
        padding: EdgeInsets.zero,
        elevated: true,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: AppSpacing.xsPlus,
              child: ColoredBox(color: accentColor),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lgPlus, AppSpacing.lg, AppSpacing.lg, AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppBadge(icon: LucideIcons.bed, label: '$wardCode • Bed $bedName', color: accentColor),
                      if (admission.serviceLineId != null) CareTeamChip(encounter: admission),
                      MaternityStatusChip(patientId: admission.patientId),
                      AppBadge(
                        label: isDaycare ? 'Daycare' : 'Inpatient',
                        color: colors.textMuted,
                        uppercase: true,
                        outlined: true,
                      ),
                      AppBadge(icon: LucideIcons.clock, label: stayDuration, color: colors.accent, outlined: true),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.mdPlus),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: AppDimensions.iconXl,
                        backgroundColor: AppColors.tint(accentColor),
                        child: Text(
                          patient.name.isNotEmpty ? patient.name[0].toUpperCase() : 'P',
                          style: context.text.sectionTitle.copyWith(color: accentColor),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.mdPlus),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xxs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(patient.name, style: context.text.sectionTitle),
                                AppBadge(label: patient.gender.name, color: accentColor, uppercase: true),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xxs,
                              children: [
                                Text('Age: ${patient.ageString}', style: muted),
                                Text('ID: ${patient.nationalId}', style: muted.copyWith(fontWeight: FontWeight.w500)),
                                if (admission.visitId != null && admission.visitId!.isNotEmpty)
                                  Text(
                                    'Visit: ${admission.visitId}',
                                    style: muted.copyWith(color: colors.accent, fontWeight: FontWeight.bold),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        key: Key('ward-list-chart-${admission.id}'),
                        onPressed: () => context.go(AppLinks.patient(patient.id)),
                        icon: const Icon(LucideIcons.fileSpreadsheet, size: AppDimensions.iconSm),
                        label: const Text('Chart'),
                      ),
                      IconButton.filledTonal(
                        key: Key('ward-list-open-${admission.id}'),
                        icon: const Icon(LucideIcons.arrowRight, size: AppDimensions.iconMd),
                        tooltip: 'Encounter Details',
                        onPressed: () => context.go(
                          AppLinks.encounter(admission.id),
                          extra: {'patient': patient, 'encounter': admission},
                        ),
                      ),
                      _WardPatientActions(admission: admission, patient: patient),
                    ],
                  ),

                  // Vitals, the attending, consults, a linked surgery and
                  // what is pending.
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // Allergies, before the first dose.
                      AllergyBannerChip(patient: patient),

                      // The attending: the clinician the visit is under, not
                      // whoever opened it.
                      AppBadge(
                        key: Key('ward-attending-${admission.id}'),
                        icon: LucideIcons.userCheck,
                        label:
                            'Attending: ${(admission.attendingId ?? '').isEmpty ? 'not recorded' : authCtrl.getUserName(admission.attendingId, fallback: 'Unknown clinician')}',
                        color: colors.textMuted,
                        outlined: true,
                      ),

                      _WardConsults(encounterId: admission.id),

                      // The latest vitals, when they were taken, and red when
                      // they are past a critical limit.
                      if (latestVital == null)
                        AppBadge(
                          icon: LucideIcons.activity,
                          label: 'No vitals yet',
                          color: colors.warning,
                          outlined: true,
                        )
                      else
                        AppBadge(
                          key: Key('ward-vitals-${admission.id}'),
                          icon: LucideIcons.activity,
                          label: [
                            DateFormat('HH:mm').format(onHospitalClock(latestVital.timestamp, _offset)),
                            if ((latestVital.bloodPressure ?? '').isNotEmpty) 'BP ${latestVital.bloodPressure}',
                            if (latestVital.heartRate != null) 'HR ${latestVital.heartRate}',
                            if (latestVital.respiratoryRate != null) 'RR ${latestVital.respiratoryRate}',
                            if (latestVital.spo2 != null) 'SpO2 ${latestVital.spo2}%',
                            if (latestVital.temperature != null) '${latestVital.temperature}°C',
                          ].join(' · '),
                          color: VitalCriticality.isCritical(latestVital) ? colors.danger : colors.success,
                        ),

                      if (surgicalRecord != null)
                        AppBadge(icon: LucideIcons.scissors, label: 'Surgery: $procedureName', color: colors.warning),

                      OrderSignalsChips(encounterId: admission.id),
                      WardCareChips(encounterId: admission.id),
                      if (carePrompts != null) CarePromptsDueChip(summary: carePrompts, now: _now),

                      if (pendingLabs > 0)
                        AppBadge(
                          icon: LucideIcons.flaskConical,
                          label: '$pendingLabs Labs Pending',
                          color: colors.info,
                        ),
                      if (pendingRad > 0)
                        AppBadge(icon: LucideIcons.scan, label: '$pendingRad Imaging Pending', color: colors.info),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The open consults on a ward patient, from the ward's orders feed: which
/// teams have been asked to see them, and how far each has got.
class _WardConsults extends StatelessWidget {
  final String encounterId;

  const _WardConsults({required this.encounterId});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<WardOrderSignalsController>()) return const SizedBox.shrink();
    final ctrl = Get.find<WardOrderSignalsController>();
    return Obx(() {
      final open = [
        for (final a in ctrl.actionsFor(encounterId))
          if (a is ConsultationActionOrder && isOpenConsult(a)) a,
      ];
      if (open.isEmpty) return const SizedBox.shrink();
      return Wrap(
        key: Key('ward-consults-$encounterId'),
        spacing: AppSpacing.xsPlus,
        runSpacing: AppSpacing.xs,
        children: [
          for (final c in open)
            AppBadge(
              icon: LucideIcons.messagesSquare,
              label: 'Consult: ${ConsultSpecialty.labelFor(c.specialty)}',
              color: context.colors.info,
              outlined: true,
            ),
        ],
      );
    });
  }
}

/// What may be done for a ward patient from the list, each for whoever the
/// database lets do it: record vitals (record_vitals), move the bed
/// (edit_encounter, move_bed), and discharge - the one way there is,
/// carrying out the disposition order or ordering it first.
class _WardPatientActions extends StatelessWidget {
  final ClinicalService admission;
  final Patient patient;

  const _WardPatientActions({required this.admission, required this.patient});

  @override
  Widget build(BuildContext context) {
    final auth = Get.find<AuthController>();
    final mayDischarge =
        auth.can(AppPermissions.createClinicalPlan) ||
        auth.can(AppPermissions.nursingCarePlans) ||
        auth.can(AppPermissions.closeEncounter);
    return Wrap(
      key: Key('ward-actions-${admission.id}'),
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        if (auth.can(AppPermissions.recordVitals))
          TextButton.icon(
            key: Key('ward-action-vitals-${admission.id}'),
            icon: const Icon(LucideIcons.activity, size: AppDimensions.iconXs),
            label: const Text('Record vitals'),
            onPressed: () =>
                context.go(AppLinks.encounterVitals(admission.id), extra: {'patient': patient, 'encounter': admission}),
          ),
        if (auth.can(AppPermissions.editEncounter))
          TextButton.icon(
            key: Key('ward-action-move-${admission.id}'),
            icon: const Icon(LucideIcons.arrowLeftRight, size: AppDimensions.iconXs),
            label: const Text('Move bed'),
            onPressed: () => showMoveBedDialog(context, admission),
          ),
        if (mayDischarge)
          TextButton.icon(
            key: Key('ward-action-discharge-${admission.id}'),
            icon: const Icon(LucideIcons.doorOpen, size: AppDimensions.iconXs),
            label: const Text('Discharge'),
            onPressed: () => DischargeEncounterDialog.begin(context, encounter: admission, patient: patient),
          ),
      ],
    );
  }
}
