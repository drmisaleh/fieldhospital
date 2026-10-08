part of '../inpatient_portal_view.dart';

/// Nursing tasks: vitals due, doses owed, draws and pin care.
extension _WardTasks on _InpatientPortalTabState {
  // -------------------------------------------------------------
  // TAB 2: NURSING TASKS & MAR (Vitals Due, Running IVs, Meds)
  // -------------------------------------------------------------
  Widget _buildWardTasksAndMarTab(ThemeData theme, bool isDark, Ward ward, List<ClinicalService> admissions) {
    // 1. When each patient's vitals are owed, by their own vital-signs
    // order - overdue first, then due, then the rest by when they are next
    // due; a patient with no obs ordered last.
    final latestVitals = WardBoard.latestVitals(patientCtrl.allVitals);
    final rows =
        [for (final adm in admissions) (adm: adm, due: _vitalsDueOf(adm, latestVitals), latest: latestVitals[adm.id])]
          ..sort((a, b) {
            final rank = (b.due.state?.index ?? -1).compareTo(a.due.state?.index ?? -1);
            if (rank != 0) return rank;
            return (a.due.dueAt ?? DateTime(9999)).compareTo(b.due.dueAt ?? DateTime(9999));
          });
    final overdueList = rows.where((r) => r.due.isOverdue).toList();
    final dueList = rows.where((r) => r.due.isDue).toList();
    final unordered = rows.where((r) => !r.due.isOrdered).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // KPI summary
        _StatTiles(
          tiles: [
            AppStatCard(
              title: 'Vitals Overdue',
              value: '${overdueList.length}',
              subtitle: 'Past their ordered time',
              icon: LucideIcons.alertCircle,
              color: overdueList.isNotEmpty ? context.colors.danger : context.colors.success,
            ),
            AppStatCard(
              title: 'Vitals Due Now',
              value: '${dueList.length}',
              subtitle: unordered > 0 ? '$unordered with no obs ordered' : 'Within their ordered time',
              icon: LucideIcons.clock,
              color: dueList.isNotEmpty ? context.colors.warning : context.colors.success,
            ),
            AppStatCard(
              title: 'Ward Inpatients',
              value: '${admissions.length}',
              subtitle: 'Active admitted patients',
              icon: LucideIcons.users,
              color: context.colors.info,
            ),
          ],
        ),

        const SizedBox(height: AppSpacing.xl),

        // The round's timed lab draws, every patient on the ward together.
        if (Get.isRegistered<WardOrderSignalsController>())
          Obx(() {
            final ids = {for (final a in admissions) a.id};
            final byId = {for (final a in admissions) a.id: a};
            final rounds = drawRounds(
              Get.find<WardOrderSignalsController>().wardActions.where((a) => ids.contains(a.encounterId)),
              now: DateTime.now(),
            );
            return WardDrawsDueCard(
              rounds: rounds,
              offset: _offset,
              patientOf: (d) =>
                  patientCtrl.patients.firstWhereOrNull((p) => p.id == d.patientId)?.name ?? 'Unknown patient',
              bedOf: (d) => byId[d.encounterId]?.bedNumber,
              onOpen: (d) => context.go(
                AppLinks.encounter(d.encounterId),
                extra: {
                  'patient': patientCtrl.patients.firstWhereOrNull((p) => p.id == d.patientId),
                  'encounter': byId[d.encounterId],
                },
              ),
            );
          }),
        if (Get.isRegistered<WardOrderSignalsController>()) const SizedBox(height: AppSpacing.xl),

        // Pin-site care by device, every pinned limb on the ward together.
        // Only on a ward that has one: most wards never will.
        Obx(() {
          final byPatient = {for (final a in admissions) a.patientId: a};
          final onWard = [
            for (final x in patientCtrl.pinnedFixations)
              if (byPatient.containsKey(x.patientId)) x,
          ];
          if (onWard.isEmpty) return const SizedBox.shrink();
          final items = pinCareDue(onWard, patientCtrl.openFractures, now: DateTime.now());
          String nameOf(String patientId) =>
              patientCtrl.patients.firstWhereOrNull((p) => p.id == patientId)?.name ?? 'Unknown patient';
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xl),
            child: WardPinCareDueCard(
              items: items,
              offset: _offset,
              patientOf: (i) => nameOf(i.fixation.patientId),
              bedOf: (i) => byPatient[i.fixation.patientId]?.bedNumber,
              encounterOf: (i) => byPatient[i.fixation.patientId]?.id,
              onOpen: (i) {
                final adm = byPatient[i.fixation.patientId];
                if (adm == null) return;
                context.go(
                  AppLinks.encounterModule(adm.id, ClinicalModule.orthopaedics),
                  extra: {
                    'patient': patientCtrl.patients.firstWhereOrNull((p) => p.id == adm.patientId),
                    'encounter': adm,
                  },
                );
              },
            ),
          );
        }),

        // The ward's doses due now or overdue, as each chart works them out;
        // given from the patient's medication chart, with all its checks.
        if (Get.isRegistered<WardOrderSignalsController>())
          Obx(() {
            final ctrl = Get.find<WardOrderSignalsController>();
            final due = [
              for (final r in rows)
                for (final slot in ctrl.dueDoses(r.adm.id)) (adm: r.adm, slot: slot),
            ]..sort((a, b) => a.slot.scheduledTime.compareTo(b.slot.scheduledTime));
            return _WardDosesDue(due: due, patientsById: patientCtrl.patientsById, offset: _offset);
          }),
        const SizedBox(height: AppSpacing.lg),

        // Section A: Vitals Due / Overdue
        Text('Vitals Monitoring Schedule', style: context.text.sectionTitle),
        const SizedBox(height: AppSpacing.md),

        if (rows.isEmpty) ...[
          AppEmptyState.card(
            icon: LucideIcons.checkCircle2,
            title: 'No Patients Admitted',
            message: 'There are no active patients requiring nursing tasks.',
          ),
        ] else ...[
          if (overdueList.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: AppCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                color: AppColors.tint(context.colors.danger),
                borderColor: AppColors.tintBorder(context.colors.danger),
                child: Row(
                  children: [
                    Icon(LucideIcons.alertTriangle, color: context.colors.dangerStrong, size: AppDimensions.iconMd),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        '${overdueList.length} inpatient(s) past their ordered vitals.',
                        style: context.text.cardTitle.copyWith(color: context.colors.dangerStrong),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          for (final r in rows)
            _buildVitalTaskRow(theme, isDark, r.adm, patientCtrl.patientsById[r.adm.patientId], r.latest, r.due),
        ],
      ],
    );
  }

  Widget _buildVitalTaskRow(
    ThemeData theme,
    bool isDark,
    ClinicalService adm,
    Patient? patient,
    VitalEntry? latestVital,
    VitalsDue due,
  ) {
    final colors = context.colors;
    final time = DateFormat('HH:mm');
    // When the vitals are owed, by the order: not hours since the last set
    // called "overdue".
    final (label, color) = switch (due.state) {
      null => ('No obs ordered', colors.textMuted),
      DueState.overdue => ('Overdue · due ${time.format(due.dueAt!)}', colors.danger),
      DueState.due => ('Due now', colors.warning),
      DueState.upcoming => ('Next due ${time.format(due.dueAt!)}', colors.success),
    };
    final critical = latestVital != null && VitalCriticality.isCritical(latestVital);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
        key: Key('ward-vitals-row-${adm.id}'),
        borderColor: due.isOverdue ? AppColors.tintBorder(colors.danger) : null,
        child: Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppBadge(
                  icon: LucideIcons.bed,
                  label: switch (WardBoard.normaliseBed(adm.bedNumber)) {
                    null => 'No bed',
                    WardBoard.overflow => 'Overflow',
                    final bed => 'Bed $bed',
                  },
                  color: color,
                ),
                Text(patient?.name ?? 'Unknown patient', style: context.text.cardTitle),
                AppBadge(label: label, color: color, outlined: true),
                Text(
                  latestVital == null
                      ? 'No vitals taken yet'
                      : 'Last ${time.format(latestVital.timestamp)}: '
                            'BP ${latestVital.bloodPressure ?? '-'} · HR ${latestVital.heartRate ?? '-'} · '
                            'RR ${latestVital.respiratoryRate ?? '-'} · SpO2 ${latestVital.spo2 ?? '-'}% · '
                            'T ${latestVital.temperature ?? '-'}°C',
                  style: context.text.bodySmall.copyWith(color: critical ? colors.danger : null),
                ),
              ],
            ),
            FilledButton.icon(
              key: Key('ward-record-vitals-${adm.id}'),
              // Straight to the chart's vitals, not its overview.
              onPressed: () =>
                  context.go(AppLinks.encounterVitals(adm.id), extra: {'patient': patient, 'encounter': adm}),
              icon: const Icon(LucideIcons.activity, size: AppDimensions.iconXs),
              label: Text(due.isOverdue || due.isDue ? 'Record Vitals' : 'View Vitals'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The ward's doses due now or overdue and not yet charted, soonest first.
/// A dose is given from the patient's medication chart, which asks every
/// question a dose needs - the hold, the allergy record, the PRN limits.
class _WardDosesDue extends StatelessWidget {
  final List<({ClinicalService adm, MedicationChartSlot slot})> due;
  final Map<String, Patient> patientsById;
  final Duration? offset;

  const _WardDosesDue({required this.due, required this.patientsById, required this.offset});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final mayGive = Get.find<AuthController>().can(AppPermissions.administerMedication);
    final overdue = due.where((d) => d.slot.isOverdue).length;
    return AppCard(
      key: const Key('ward-doses-due'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(LucideIcons.pill, size: AppDimensions.iconSm, color: colors.accent),
              Text('Doses due', style: context.text.cardTitle),
              AppBadge(
                label: due.isEmpty ? 'None due now' : '${due.length} due${overdue > 0 ? ', $overdue overdue' : ''}',
                color: overdue > 0 ? colors.danger : (due.isEmpty ? colors.success : colors.warning),
              ),
            ],
          ),
          for (final d in due) ...[
            const SizedBox(height: AppSpacing.sm),
            AppInset(
              key: Key('ward-dose-${d.slot.occurrence.id}'),
              child: Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        DateFormat('HH:mm').format(onHospitalClock(d.slot.scheduledTime, offset)),
                        style: context.text.cardTitle,
                      ),
                      AppBadge(
                        label: d.slot.isOverdue ? 'Overdue' : 'Due',
                        color: d.slot.isOverdue ? colors.danger : colors.warning,
                      ),
                      Text(
                        '${d.slot.order.medicationName} ${d.slot.occurrence.dose} ${d.slot.occurrence.doseUnit} '
                        '${d.slot.occurrence.route}',
                        style: context.text.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${patientsById[d.adm.patientId]?.name ?? 'Unknown patient'}'
                        '${switch (WardBoard.normaliseBed(d.adm.bedNumber)) {
                          null => '',
                          WardBoard.overflow => ' · Overflow',
                          final bed => ' · Bed $bed',
                        }}',
                        style: context.text.caption,
                      ),
                    ],
                  ),
                  if (mayGive)
                    TextButton.icon(
                      key: Key('ward-give-${d.slot.occurrence.id}'),
                      icon: const Icon(LucideIcons.pill, size: AppDimensions.iconXs),
                      label: const Text('Give'),
                      onPressed: () => context.go(
                        AppLinks.encounter(d.adm.id, tab: EncounterTab.medications),
                        extra: {'patient': patientsById[d.adm.patientId], 'encounter': d.adm},
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
