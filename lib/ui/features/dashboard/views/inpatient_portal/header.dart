part of '../inpatient_portal_view.dart';

/// The portal's header: title, service-line scope, the line's outliers and the ward picker.
extension _PortalHeader on _InpatientPortalTabState {
  Widget _buildTopHeader(ThemeData theme, bool isDark, bool canViewAll, int accessibleCount) {
    final colors = context.colors;
    // The design system's header and search, which wrap at any text size;
    // the hand-built row ran off a narrow screen.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPageHeader(
          title: 'Inpatient Portal',
          subtitle: canViewAll
              ? 'Hospital-wide census, capacity tracking, and ward station oversight.'
              : 'Clinical bedside station for assigned inpatient ward(s).',
          icon: LucideIcons.hotel,
          titleTrailing: AppBadge(
            icon: canViewAll ? LucideIcons.shieldCheck : LucideIcons.lock,
            label: canViewAll ? 'Supervisor Access' : 'Assigned Ward ($accessibleCount)',
            color: canViewAll ? colors.accent : colors.info,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSearchField(
          controller: _searchCtrl,
          hintText: 'Search patient, Visit ID or bed',
          onChanged: (val) {
            portalMemory.search = val;
            setState(() => _searchQuery = val.trim());
          },
        ),
      ],
    );
  }

  /// Service-line chips leading the scope bar; none until lines exist.
  List<Widget> _buildLineScopeChips(bool isDark) {
    final lines = patientCtrl.serviceLines.where((l) => l.isActive).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    if (lines.isEmpty) return const [];

    Widget chip(String label, String? value, Color? color) {
      final selected = _lineFilter == value;
      final colors = context.colors;
      return ChoiceChip(
        avatar: color == null
            ? null
            : Container(
                width: AppSpacing.sm,
                height: AppSpacing.sm,
                decoration: BoxDecoration(color: selected ? colors.onAccent : color, shape: BoxShape.circle),
              ),
        label: Text(label),
        selected: selected,
        color: AppChip.fill(context, selected: color ?? colors.accent),
        labelStyle: TextStyle(
          color: selected ? colors.onAccent : colors.textBody,
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        ),
        onSelected: (_) {
          setState(() => _lineFilter = value);
          _updateUrl();
        },
      );
    }

    return [
      chip('All Lines', null, null),
      chip('General', 'general', null),
      for (final l in lines) chip(l.name, l.id, l.displayColor),
      const SizedBox(
        height: AppSpacing.xl,
        child: VerticalDivider(thickness: 1, width: AppSpacing.lg),
      ),
    ];
  }

  /// A service line's patients lying on wards outside it, so the team keeps
  /// sight of them while the line's wards are full.
  Widget _buildOutlierStrip(bool isDark, List<Ward> lineWards) {
    final lineId = _lineFilter;
    if (lineId == null || lineId == 'general') return const SizedBox.shrink();
    final line = patientCtrl.serviceLineById(lineId);
    if (line == null) return const SizedBox.shrink();
    final outliers = dashCtrl.allEncounters
        .where((e) => WardBoard.inBed(e) && e.serviceLineId == lineId && (e.isOutlier || !lineWards.any(e.isOnWard)))
        .toList();
    if (outliers.isEmpty) return const SizedBox.shrink();

    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: AppCard(
        padding: const EdgeInsets.all(AppSpacing.md),
        color: AppColors.tint(colors.warning),
        borderColor: AppColors.tintBorder(colors.warning),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.arrowRightLeft, size: AppDimensions.iconSm, color: colors.warningStrong),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    '${outliers.length} ${line.name} patient${outliers.length == 1 ? '' : 's'} '
                    'on other wards',
                    style: context.text.cardTitle.copyWith(color: colors.warningStrong),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xsPlus,
              children: [
                for (final e in outliers)
                  Builder(
                    builder: (context) {
                      final patient = patientCtrl.patientsById[e.patientId];
                      final ward = patientCtrl.wards.firstWhereOrNull(e.isOnWard);
                      return Chip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(LucideIcons.bedDouble, size: AppDimensions.iconXs),
                        label: Text(
                          '${patient?.name ?? 'Unknown patient'} — ${ward?.name ?? e.wardNumber ?? 'ward unknown'}'
                          '${e.bedNumber != null && e.bedNumber!.isNotEmpty ? ', bed ${e.bedNumber}' : ''}',
                          style: context.text.bodySmall,
                        ),
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWardScopeBar(
    ThemeData theme,
    bool isDark,
    bool canViewAll,
    List<Ward> accessibleWards,
    bool inAllWardsMode,
    String? currentWardId,
  ) {
    final colors = context.colors;
    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ..._buildLineScopeChips(isDark),
          if (canViewAll) ...[
            ChoiceChip(
              avatar: Icon(
                LucideIcons.layoutGrid,
                size: AppDimensions.iconSm,
                color: inAllWardsMode ? colors.onAccent : colors.textBody,
              ),
              label: const Text('All Wards (Hospital Census)'),
              selected: inAllWardsMode,
              color: AppChip.fill(context, selected: colors.accent),
              labelStyle: TextStyle(
                color: inAllWardsMode ? colors.onAccent : colors.textBody,
                fontWeight: inAllWardsMode ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    isAllWardsMode = true;
                  });
                  _updateUrl();
                }
              },
            ),
            const SizedBox(
              height: AppSpacing.xl,
              child: VerticalDivider(thickness: 1, width: AppSpacing.lg),
            ),
          ],
          ...accessibleWards.map((w) {
            final isSelected = !inAllWardsMode && w.id == currentWardId;
            return ChoiceChip(
              avatar: Icon(
                LucideIcons.hotel,
                size: AppDimensions.iconSm,
                color: isSelected ? colors.onAccent : colors.textBody,
              ),
              label: Text('${w.name} (${w.code})'),
              selected: isSelected,
              color: AppChip.fill(context, selected: colors.accent),
              labelStyle: TextStyle(
                color: isSelected ? colors.onAccent : colors.textBody,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    isAllWardsMode = false;
                    selectedWardId = w.id;
                  });
                  _updateUrl();
                }
              },
            );
          }),
        ],
      ),
    );
  }
}
