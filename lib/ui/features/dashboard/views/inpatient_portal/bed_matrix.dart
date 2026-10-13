part of '../inpatient_portal_view.dart';

/// The bed matrix: each bed's patient, alerts and care, or that it is free.
extension _BedMatrix on _InpatientPortalTabState {
  // -------------------------------------------------------------
  // TAB 1: BED MATRIX (Visual Grid with Acuity & Diagnosis)
  // -------------------------------------------------------------
  Widget _buildBedMatrixTab(
    ThemeData theme,
    bool isDark,
    Ward ward,
    List<ClinicalService> admissions,
    List<ClinicalService> listed,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Sub-bar: View toggle (Bed Grid vs Patient List) + Legend
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          children: [
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              children: [
                _buildLegendItem('Critical vitals or result', context.colors.danger),
                _buildLegendItem('No alert', context.colors.textMuted),
                _buildLegendItem('Available', context.colors.success),
              ],
            ),
            AppTabBar<bool>(
              fitContent: true,
              selectedValue: isBedGridView,
              items: const [
                AppTabItem<bool>(value: true, label: 'Bed Grid', icon: LucideIcons.layoutGrid),
                AppTabItem<bool>(value: false, label: 'Patient List', icon: LucideIcons.list),
              ],
              onSelected: (val) {
                setState(() {
                  isBedGridView = val;
                });
              },
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        // The list is a lazy sliver of its own (_patientListSliver), under
        // this bar on the page's scroll.
        if (isBedGridView) _buildBedGrid(theme, isDark, ward, admissions, listed.toSet()),
      ],
    );
  }

  Widget _buildBedGrid(
    ThemeData theme,
    bool isDark,
    Ward ward,
    List<ClinicalService> admissions,
    Set<ClinicalService> listed,
  ) {
    // A ward with no beds set up shows its patients as unplaced; it used to
    // invent a bed for each, and free ones beside them.
    final capacity = ward.capacity;

    // Map admissions to numeric bed slots (1..capacity)
    final slotToAdmission = <int, ClinicalService>{};
    final unassigned = <ClinicalService>[];

    for (final adm in admissions) {
      // The bed as the database keeps it: "A3" is no bed 3.
      final slotNum = WardBoard.bedOf(adm);
      if (slotNum != null && slotNum >= 1 && slotNum <= capacity && !slotToAdmission.containsKey(slotNum)) {
        slotToAdmission[slotNum] = adm;
      } else {
        unassigned.add(adm);
      }
    }

    // An admission whose bed is not a number in 1..capacity, or is a
    // duplicate, is shown as unplaced, not slotted into the next free bed:
    // the board would then show a bed number nobody recorded.

    final totalSlots = capacity + unassigned.length;
    // Once for the ward, not per bed.
    final latest = WardBoard.latestVitals(patientCtrl.allVitals);
    final labs = dashCtrl.allLabRequests.toList();

    // Tiles in a wrap, as tall as their content: a fixed tile height cut
    // the diagnosis and the alerts short.
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = AppSpacing.mdPlus;
        // A tile is 300 wide at 100% text and widens with it.
        final perRow = (constraints.maxWidth / (AppDimensions.scaled(context, 300) + gap)).floor().clamp(1, 6);
        final width = (constraints.maxWidth - gap * (perRow - 1)) / perRow;
        Widget tile(int index, Map<String, CheckpointDueSummary> due) {
          final bedNumber = index + 1;
          final isOverflow = bedNumber > capacity;
          final admission = bedNumber <= capacity ? slotToAdmission[bedNumber] : unassigned[bedNumber - capacity - 1];

          if (admission != null) {
            // A bed the search does not find is drawn faint, never free.
            return Opacity(
              opacity: listed.contains(admission) ? 1 : 0.35,
              child: _buildOccupiedBedCard(
                theme,
                isDark,
                bedNumber,
                admission,
                isOverflow,
                WardBoard.alertsFor(admission, latestVitals: latest[admission.id], labs: labs),
                carePrompts: due[admission.id],
              ),
            );
          } else {
            return _buildAvailableBedCard(theme, isDark, bedNumber);
          }
        }

        // One feed for the care prompts every bed's patient still owes.
        return CarePromptsDueBuilder(
          encounterIds: [for (final a in admissions) a.id],
          builder: (context, due) => Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [for (var i = 0; i < totalSlots; i++) SizedBox(width: width, child: tile(i, due))],
          ),
        );
      },
    );
  }

  /// The visit's primary diagnosis, from the ward's diagnoses feed, or
  /// that none is recorded.
  String _diagnosisOf(ClinicalService admission) {
    if (!Get.isRegistered<WardOrderSignalsController>()) return 'No diagnosis recorded';
    final dx = WardBoard.primaryDiagnosis(Get.find<WardOrderSignalsController>().diagnosesFor(admission.id));
    return dx?.diagnosisName ?? 'No diagnosis recorded';
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.circle, size: AppSpacing.smPlus, color: color),
        const SizedBox(width: AppSpacing.xs),
        Flexible(child: Text(label, style: context.text.caption)),
      ],
    );
  }

  Widget _buildOccupiedBedCard(
    ThemeData theme,
    bool isDark,
    int bedNumber,
    ClinicalService admission,
    bool isOverflow,
    List<WardAlert> alerts, {
    CheckpointDueSummary? carePrompts,
  }) {
    final colors = context.colors;
    // By the admission's patient id only: matching the Visit ID against
    // national IDs could put another patient's name on this bed.
    final patient = patientCtrl.patientsById[admission.patientId];
    final isDaycare = admission.isDaycare == true;
    final admissionTime = admission.admissionDateTime ?? admission.timestamp;
    final diff = _now.difference(admissionTime);
    final stayDuration = diff.inDays > 0 ? '${diff.inDays}d' : (diff.inHours > 0 ? '${diff.inHours}h' : '<1h');

    // 1. What needs eyes now (WardBoard.alertsFor): critical vitals or an
    // unsigned critical result. Nothing is called "stable" without them.
    final acuityColor = alerts.isNotEmpty ? colors.danger : colors.textMuted;
    // Only what is there to see: a "NO ALERT" pill on every quiet bed was
    // noise the stripe already says.
    final acuityLabel = alerts.isNotEmpty
        ? alerts.map((a) => a.label).join(' · ')
        : (isDaycare ? 'Daycare' : null);

    // 2. The visit's primary diagnosis (WardBoard.primaryDiagnosis).
    final displayDiagnosis = _diagnosisOf(admission);

    // The alert's stripe down the tile's edge, in a card that grows with
    // what it holds; the actions wrap rather than run off a narrow tile.
    return ClipRRect(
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
              width: AppSpacing.xs,
              child: ColoredBox(color: acuityColor),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.mdPlus, AppSpacing.md, AppSpacing.md, AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.xsPlus,
                    runSpacing: AppSpacing.xs,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.xsPlus,
                        runSpacing: AppSpacing.xs,
                        children: [
                          Icon(LucideIcons.bedDouble, size: AppDimensions.iconSm, color: acuityColor),
                          Text(
                            isOverflow
                                ? switch (WardBoard.normaliseBed(admission.bedNumber)) {
                                    null => 'No bed yet',
                                    WardBoard.overflow => 'Overflow',
                                    final bed => 'Bed $bed · not a bed here',
                                  }
                                : 'Bed $bedNumber',
                            style: context.text.cardTitle,
                          ),
                          if (acuityLabel != null) AppBadge(label: acuityLabel, color: acuityColor, uppercase: true),
                        ],
                      ),
                      Wrap(
                        spacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (patient != null) AllergyBannerChip(patient: patient, compact: true),
                          Text(stayDuration, style: context.text.caption.copyWith(fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(patient?.name ?? 'Unknown Patient', style: context.text.cardTitle),
                  const SizedBox(height: AppSpacing.xxs),
                  // The record number and the visit's own ID: this line said
                  // "Visit:" before the patient's national ID.
                  Text(
                    [
                      if (patient != null) patient.mrnLabel,
                      if (admission.visitId != null) 'Visit ${admission.visitId}',
                      '${patient?.age ?? "-"}y ${patient?.gender != null ? patient!.gender.name.capitalizeFirst : ""}'.trim(),
                    ].join(' · '),
                    style: context.text.caption,
                  ),
                  if (admission.serviceLineId != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    CareTeamChip(encounter: admission),
                  ],
                  MaternityStatusChip(
                    patientId: admission.patientId,
                    padding: const EdgeInsets.only(top: AppSpacing.xxs),
                  ),
                  // Code status and isolation: what whoever walks up to
                  // the bed must know first.
                  WardCareChips(encounterId: admission.id),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xxs),
                        child: Icon(LucideIcons.stethoscope, size: AppDimensions.iconXs, color: colors.accent),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          'Dx: $displayDiagnosis',
                          style: context.text.bodySmall.copyWith(color: colors.accent, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.icon(
                        key: Key('ward-tile-chart-${admission.id}'),
                        style: AppButtonStyles.dense(),
                        onPressed: patient != null ? () => context.go(AppLinks.patient(patient.id)) : null,
                        icon: const Icon(LucideIcons.fileSpreadsheet, size: AppDimensions.iconXs),
                        label: const Text('Chart'),
                      ),
                      OrderSignalsChips(encounterId: admission.id, compact: true),
                      if (carePrompts != null) CarePromptsDueChip(summary: carePrompts, now: _now),
                      // A bed or ward changes only by a move, which is
                      // kept (move_bed); an unplaced patient is given a
                      // bed from here.
                      if (authCtrl.can(AppPermissions.recordVitals))
                        IconButton(
                          key: Key('ward-tile-vitals-${admission.id}'),
                          tooltip: 'Record vitals',
                          icon: const Icon(LucideIcons.activity, size: AppDimensions.iconSm),
                          onPressed: () => context.go(
                            AppLinks.encounterVitals(admission.id),
                            extra: {'patient': patient, 'encounter': admission},
                          ),
                        ),
                      if (_mayDischarge)
                        IconButton(
                          key: Key('ward-tile-discharge-${admission.id}'),
                          tooltip: 'Discharge',
                          icon: const Icon(LucideIcons.doorOpen, size: AppDimensions.iconSm),
                          onPressed: () =>
                              DischargeEncounterDialog.begin(context, encounter: admission, patient: patient),
                        ),
                      if (authCtrl.can(AppPermissions.editEncounter))
                        IconButton(
                          key: Key('ward-move-bed-${admission.id}'),
                          tooltip: isOverflow ? 'Give a bed' : 'Move bed',
                          icon: Icon(
                            isOverflow ? LucideIcons.bedSingle : LucideIcons.arrowLeftRight,
                            size: AppDimensions.iconSm,
                          ),
                          onPressed: () => showMoveBedDialog(context, admission),
                        ),
                      IconButton.filledTonal(
                        key: Key('ward-tile-open-${admission.id}'),
                        icon: const Icon(LucideIcons.arrowRight, size: AppDimensions.iconSm),
                        tooltip: 'Encounter Details',
                        onPressed: () => context.go(
                          AppLinks.encounter(admission.id),
                          extra: {'patient': patient, 'encounter': admission},
                        ),
                      ),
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

  Widget _buildAvailableBedCard(ThemeData theme, bool isDark, int bedNumber) {
    final colors = context.colors;
    return AppCard(
      key: Key('ward-bed-free-$bedNumber'),
      color: colors.inset,
      padding: const EdgeInsets.all(AppSpacing.mdPlus),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              Wrap(
                spacing: AppSpacing.xsPlus,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(LucideIcons.bed, size: AppDimensions.iconSm, color: colors.iconFaint),
                  Text('Bed $bedNumber', style: context.text.cardTitle.copyWith(color: colors.textBody)),
                ],
              ),
              AppBadge(label: 'Available', color: colors.success, uppercase: true),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Icon(LucideIcons.checkCircle2, size: AppDimensions.iconXl, color: colors.success),
          const SizedBox(height: AppSpacing.xs),
          Text('Ready for Admission', textAlign: TextAlign.center, style: context.text.caption),
        ],
      ),
    );
  }
}
