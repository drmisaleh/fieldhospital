part of '../inpatient_portal_view.dart';

/// The hospital census across every ward: occupancy, capacity and load.
extension _HospitalCensus on _InpatientPortalTabState {
  Widget _buildHospitalCensusView(ThemeData theme, bool isDark, List<Ward> wards, WardCensus census) {
    final colors = context.colors;
    final totalCapacity = census.capacity;
    final totalAdmitted = census.occupied + census.unplaced;
    final overallOccupancyRate = census.occupancy.clamp(0.0, 1.0);
    final highOccupancyCount = census.highLoadWards;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatTiles(
          tiles: [
            AppStatCard(
              title: 'Total Inpatients',
              value: '$totalAdmitted',
              subtitle: census.unplaced > 0
                  ? '${census.unplaced} on no ward listed here'
                  : 'Currently admitted patients',
              icon: LucideIcons.users,
              color: colors.accent,
            ),
            AppStatCard(
              title: 'Hospital Capacity',
              value: '$totalCapacity Beds',
              subtitle: '${wards.length} Active wards configured',
              icon: LucideIcons.bedDouble,
              color: colors.info,
            ),
            AppStatCard(
              title: 'Overall Occupancy',
              value: '${(overallOccupancyRate * 100).toStringAsFixed(0)}%',
              subtitle: census.overCapacity > 0
                  ? '${census.available} beds free · ${census.overCapacity} over capacity'
                  : '${census.available} beds free hospital-wide',
              icon: LucideIcons.pieChart,
              color: overallOccupancyRate >= WardBoard.highLoad ? colors.warning : colors.success,
            ),
            AppStatCard(
              title: 'High Load Wards',
              value: '$highOccupancyCount',
              subtitle: 'Wards at ≥ 85% bed capacity',
              icon: LucideIcons.alertTriangle,
              color: highOccupancyCount > 0 ? colors.danger : colors.textMuted,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxl),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xs,
          children: [
            Text('Ward Capacity & Occupancy Matrix', style: context.text.sectionTitle),
            Text('${wards.length} Wards Listed', style: context.text.caption),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),

        // The wards' cards, as many across as fit; each as tall as it needs
        // at any text size.
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / AppDimensions.textFactor(context);
            final columns = width > 1000 ? 3 : (width > 650 ? 2 : 1);
            final cardWidth = (constraints.maxWidth - AppSpacing.lg * (columns - 1)) / columns;
            return Wrap(
              spacing: AppSpacing.lg,
              runSpacing: AppSpacing.lg,
              children: [
                for (var i = 0; i < wards.length; i++)
                  SizedBox(width: cardWidth, child: _censusWardCard(wards[i], census.wards[i])),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _censusWardCard(Ward ward, WardCount count) {
    final colors = context.colors;
    final occRate = count.occupancy.clamp(0.0, 1.0);
    final barColor = occRate >= 1.0
        ? colors.danger
        : count.isHighLoad
        ? colors.warning
        : colors.accent;
    return AppCard(
      key: Key('census-ward-${ward.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ward.name, style: context.text.cardTitle),
                    const SizedBox(height: AppSpacing.xxs),
                    Text('Code: ${ward.code} • Capacity: ${ward.capacity}', style: context.text.caption),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppBadge(label: '${(occRate * 100).toStringAsFixed(0)}%', color: barColor),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xxs,
            children: [
              Text(
                '${count.occupied} Occupied / ${ward.capacity} Beds',
                style: context.text.bodySmall.copyWith(fontWeight: FontWeight.w600, color: colors.textPrimary),
              ),
              Text(
                count.overCapacity > 0 ? '${count.overCapacity} over' : '${count.available} Avail',
                style: context.text.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: AppRadius.badgeAll,
            child: LinearProgressIndicator(
              value: occRate,
              minHeight: AppSpacing.sm,
              backgroundColor: colors.border,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton.icon(
            key: Key('census-open-${ward.id}'),
            onPressed: () {
              setState(() {
                isAllWardsMode = false;
                selectedWardId = ward.id;
              });
              _updateUrl();
            },
            icon: const Icon(LucideIcons.arrowRight, size: AppDimensions.iconXs),
            label: const Text('Open Ward Station'),
          ),
        ],
      ),
    );
  }
}
