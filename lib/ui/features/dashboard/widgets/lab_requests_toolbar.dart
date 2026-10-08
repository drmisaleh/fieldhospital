import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// Every way of narrowing the Requests tab, in one place and once each.
///
/// The tab had a date button and day tiles that both chose the day, KPI tiles
/// that were secretly filters, a "Blood bank" chip and a Blood Bank bench
/// that tested the same thing, and chip counts taken before the bench,
/// location and search had narrowed the list. Here the view switch chooses
/// open or completed work, one search, one bench and one location narrow
/// both, and in the open view the triage chips count exactly the cards
/// beneath them.
///
/// The page owns the state; this only draws it and reports changes.
class LabRequestsToolbar extends StatelessWidget {
  const LabRequestsToolbar({
    super.key,
    required this.query,
    required this.search,
    required this.onChanged,
    required this.onSearch,
    this.viewCounts,
    this.triageCounts,
    this.onBenchSheet,
  });

  final LabWorklistQuery query;

  /// The search field's controller, which the page keeps so a URL-restored
  /// query shows in the field.
  final TextEditingController search;
  final ValueChanged<LabWorklistQuery> onChanged;
  final ValueChanged<String> onSearch;

  /// The open and completed counts for the view switch; null hides it (batch
  /// entry, which only ever works on open orders).
  final Map<LabWorklistView, int>? viewCounts;

  /// How many open cards each triage chip would keep; null hides the chips.
  final Map<LabWorklistFilter, int>? triageCounts;

  /// Prints the open list for the bench; null hides the button.
  final VoidCallback? onBenchSheet;

  @override
  Widget build(BuildContext context) {
    final surfaces = AppSurfaces.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final action = dark ? AppTheme.actionBright : AppTheme.action;
    final phone = MediaQuery.sizeOf(context).width < AppBreakpoints.phone;

    final searchField = TextField(
      key: const Key('lab-search'),
      controller: search,
      onChanged: onSearch,
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Search by patient, ICRC ID or test',
        prefixIcon: Icon(
          LucideIcons.search,
          size: 16,
          color: surfaces.mutedText,
        ),
        suffixIcon: query.query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: Icon(LucideIcons.x, size: 16, color: surfaces.mutedText),
                onPressed: () {
                  search.clear();
                  onSearch('');
                },
              ),
      ),
    );

    final bench = _menu<LabBenchCategory>(
      key: const Key('lab-bench'),
      itemKey: (b) => Key('lab-bench-${b.name}'),
      label: 'Bench',
      values: LabBenchCategory.values,
      selected: query.bench,
      isDefault: query.bench == LabBenchCategory.all,
      text: (b) => b.label,
      onSelected: (b) => onChanged(query.copyWith(bench: b)),
      surfaces: surfaces,
      action: action,
    );
    final location = _menu<LabLocationFilter>(
      key: const Key('lab-loc'),
      itemKey: (l) => Key('lab-loc-${l.name}'),
      label: 'Location',
      values: LabLocationFilter.values,
      selected: query.location,
      isDefault: query.location == LabLocationFilter.all,
      text: (l) => l.label,
      onSelected: (l) => onChanged(query.copyWith(location: l)),
      surfaces: surfaces,
      action: action,
    );
    final sheet = onBenchSheet == null
        ? null
        : OutlinedButton.icon(
            key: const Key('lab-bench-sheet-btn'),
            onPressed: onBenchSheet,
            icon: const Icon(LucideIcons.sheet, size: 15),
            label: const Text('Bench sheet'),
            style: OutlinedButton.styleFrom(
              foregroundColor: surfaces.insetText,
              side: BorderSide(color: surfaces.border),
              shape: const StadiumBorder(),
              visualDensity: VisualDensity.compact,
              textStyle: AppTypography.tableCell.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          );

    final counts = viewCounts;
    final viewSwitch = counts == null
        ? null
        : SizedBox(
            width: phone ? double.infinity : 300,
            child: AppTabBar<LabWorklistView>(
              tabKey: const Key('lab-view'),
              selectedValue: query.view,
              items: [
                for (final v in LabWorklistView.values)
                  AppTabItem(
                    value: v,
                    label: v.label,
                    customTab: Text(
                      '${v.label} · ${counts[v] ?? 0}',
                      key: Key('lab-view-${v.name}'),
                    ),
                  ),
              ],
              onSelected: (v) => onChanged(query.copyWith(view: v)),
            ),
          );

    final controls = [
      ?viewSwitch,
      SizedBox(width: phone ? double.infinity : 320, child: searchField),
      bench,
      location,
      ?sheet,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: controls,
        ),
        if (triageCounts != null) ...[
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in LabWorklistFilter.triage)
                _triageChip(
                  context,
                  f,
                  triageCounts![f] ?? 0,
                  surfaces,
                  action,
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _triageChip(
    BuildContext context,
    LabWorklistFilter f,
    int count,
    AppSurfaces surfaces,
    Color action,
  ) {
    final selected = query.filter == f;
    return ChoiceChip(
      key: Key('lab-filter-${f.name}'),
      label: Text('${f.label} · $count'),
      selected: selected,
      showCheckmark: false,
      // Tapping the chosen chip again lets it go: there is no "All" chip.
      onSelected: (_) => onChanged(
        query.copyWith(filter: selected ? LabWorklistFilter.all : f),
      ),
      labelStyle: AppTypography.bodySmall.copyWith(
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        color: selected ? action : surfaces.insetText,
      ),
      color: AppChip.fill(
        context,
        selected: action.withValues(alpha: 0.12),
        unselected: surfaces.card,
      ),
      side: BorderSide(color: selected ? action : surfaces.border),
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _menu<T>({
    required Key key,
    required Key Function(T) itemKey,
    required String label,
    required List<T> values,
    required T selected,
    required bool isDefault,
    required String Function(T) text,
    required ValueChanged<T> onSelected,
    required AppSurfaces surfaces,
    required Color action,
  }) {
    final color = isDefault ? surfaces.insetText : action;
    return PopupMenuButton<T>(
      key: key,
      tooltip: label,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final v in values)
          PopupMenuItem<T>(
            key: itemKey(v),
            value: v,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 22,
                  child: v == selected
                      ? Icon(LucideIcons.check, size: 15, color: action)
                      : null,
                ),
                Flexible(
                  child: Text(
                    text(v),
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.tableCell,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: ShapeDecoration(
          color: isDefault ? surfaces.card : action.withValues(alpha: 0.08),
          shape: StadiumBorder(
            side: BorderSide(color: isDefault ? surfaces.border : action),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                isDefault ? text(selected) : '$label: ${text(selected)}',
                style: AppTypography.tableCell.copyWith(
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(LucideIcons.chevronDown, size: 14, color: color),
          ],
        ),
      ),
    );
  }
}
