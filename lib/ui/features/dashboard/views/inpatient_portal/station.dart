part of '../inpatient_portal_view.dart';

/// One ward's station: its counts, expected admissions and the four tabs.
extension _WardStation on _InpatientPortalTabState {
  Widget _buildWardStation(
    ThemeData theme,
    bool isDark,
    Ward ward,
    List<ClinicalService> admissions, {
    required List<ClinicalService> listed,
    required List<ClinicalService> expected,
  }) {
    final count = WardCount(ward: ward, occupied: admissions.length);
    // Vitals overdue by each patient's own vital-signs order.
    final latestVitals = WardBoard.latestVitals(patientCtrl.allVitals);
    final overdueVitalsCount = admissions.where((a) => _vitalsDueOf(a, latestVitals).isOverdue).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Ward Station Header Card
        Builder(
          builder: (context) {
            final colors = context.colors;
            final occRate = count.occupancy.clamp(0.0, 1.0);
            return AppCard(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.lg,
                runSpacing: AppSpacing.md,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(ward.name, style: context.text.pageTitleCompact),
                          AppBadge(label: ward.code, color: colors.accent),
                          if (count.isHighLoad) AppBadge(label: 'High Occupancy', color: colors.danger),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xsPlus),
                      Text(
                        '${admissions.length} Occupied of ${ward.capacity} Beds (${(occRate * 100).toStringAsFixed(0)}% Occupancy) • '
                        '${count.overCapacity > 0 ? '${count.overCapacity} over capacity' : '${count.available} Available'}'
                        '${expected.isEmpty ? '' : ' • ${expected.length} expected'}',
                        style: context.text.bodySmall,
                      ),
                    ],
                  ),
                  AppBadge(
                    icon: LucideIcons.activity,
                    label: overdueVitalsCount > 0 ? '$overdueVitalsCount Vitals Overdue' : 'All Vitals Current',
                    color: overdueVitalsCount > 0 ? colors.warning : colors.success,
                  ),
                ],
              ),
            );
          },
        ),

        const SizedBox(height: AppSpacing.lgPlus),

        // 2. The ward's four tabs; a count rides in the label.
        AppTabBar<WardStationTab>(
          tabKey: const Key('ward-station-tabs'),
          items: [
            AppTabItem(
              value: WardStationTab.bedMatrix,
              label: '1. Bed Matrix (${admissions.length}/${ward.capacity})',
              icon: LucideIcons.layoutGrid,
            ),
            AppTabItem(
              value: WardStationTab.tasksAndMar,
              label: overdueVitalsCount > 0
                  ? '2. Nursing Tasks & MAR ($overdueVitalsCount due)'
                  : '2. Nursing Tasks & MAR',
              icon: LucideIcons.checkSquare,
            ),
            const AppTabItem(value: WardStationTab.wardStock, label: '3. Ward Stock', icon: LucideIcons.package),
            const AppTabItem(
              value: WardStationTab.handover,
              label: '4. Shift Handover',
              icon: LucideIcons.clipboardList,
            ),
          ],
          selectedValue: _currentWardTab,
          onSelected: (tab) {
            setState(() => _currentWardTab = tab);
            _updateUrl();
          },
        ),

        const SizedBox(height: AppSpacing.xl),

        if (expected.isNotEmpty) ...[
          _ExpectedAdmissions(expected: expected, patientsById: patientCtrl.patientsById),
          const SizedBox(height: AppSpacing.lg),
        ],

        // 3. Render Active Tab View. Every bed is drawn whatever the search;
        // the lists show the patients it finds.
        switch (_currentWardTab) {
          WardStationTab.bedMatrix => _buildBedMatrixTab(theme, isDark, ward, admissions, listed),
          WardStationTab.tasksAndMar => _buildWardTasksAndMarTab(theme, isDark, ward, listed),
          WardStationTab.wardStock => _buildWardStockTab(theme, isDark, ward),
          WardStationTab.handover => _buildShiftHandoverTab(theme, isDark, ward, listed),
        },
      ],
    );
  }
}

/// The admissions booked for a ward and not yet arrived, soonest first: they
/// hold no bed until the patient comes.
class _ExpectedAdmissions extends StatelessWidget {
  final List<ClinicalService> expected;
  final Map<String, Patient> patientsById;

  const _ExpectedAdmissions({required this.expected, required this.patientsById});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const Key('ward-expected'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Expected admissions · ${expected.length}', style: context.text.cardTitle),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final e in expected)
                ActionChip(
                  key: Key('ward-expected-${e.id}'),
                  avatar: const Icon(LucideIcons.calendarClock, size: AppDimensions.iconXs),
                  label: Text(
                    '${patientsById[e.patientId]?.name ?? 'Unknown patient'} · '
                    '${DateFormat('d MMM, HH:mm').format(WardBoard.plannedFor(e))}',
                  ),
                  // Whoever edits encounters checks the patient in, into a
                  // bed; anybody else opens the chart.
                  onPressed: Get.find<AuthController>().can(AppPermissions.editEncounter)
                      ? () => showCheckInAdmissionDialog(context, e)
                      : () => context.go(
                          AppLinks.encounter(e.id),
                          extra: {'patient': patientsById[e.patientId], 'encounter': e},
                        ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
