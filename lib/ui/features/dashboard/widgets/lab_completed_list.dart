import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../data/models/lab_worklist.dart';

/// The laboratory's finished work, by when it finished.
///
/// A completed result used to be findable only by knowing the day it was
/// ordered. Here today's and yesterday's are open by default, the rest of the
/// week and everything earlier sit folded beneath them, and a search opens
/// whichever groups it matches - so a result from last month is one search
/// away, not a date hunt.
///
/// A sliver, laid out as it scrolls into view: the portal builds no card it
/// does not show.
class LabCompletedList extends StatefulWidget {
  const LabCompletedList({
    super.key,
    required this.groups,
    required this.query,
    required this.cardBuilder,
  });

  /// From [LabWorklist.completedGroups]: every group, newest first within.
  final Map<LabCompletedGroup, List<LabWorklistItem>> groups;

  /// The search the list was narrowed by. While there is one, every group
  /// with a match is open.
  final String query;
  final Widget Function(LabWorklistItem item) cardBuilder;

  /// Cards drawn per group before "Show more": the whole history is in
  /// memory, but drawing it all at once is not needed.
  static const pageSize = 50;

  @override
  State<LabCompletedList> createState() => _LabCompletedListState();
}

class _LabCompletedListState extends State<LabCompletedList> {
  /// What the user opened or closed by hand, since the last search change.
  final Map<LabCompletedGroup, bool> _toggled = {};
  final Map<LabCompletedGroup, int> _shown = {};

  @override
  void didUpdateWidget(covariant LabCompletedList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _toggled.clear();
      _shown.clear();
    }
  }

  bool _expanded(LabCompletedGroup g) =>
      _toggled[g] ??
      (g == LabCompletedGroup.today ||
          g == LabCompletedGroup.yesterday ||
          widget.query.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final surfaces = AppSurfaces.of(context);
    final groups = [
      for (final g in LabCompletedGroup.values)
        if ((widget.groups[g] ?? const []).isNotEmpty) g,
    ];
    return SliverList.list(
      children: [
        for (final g in groups) ..._group(g, widget.groups[g]!, surfaces),
      ],
    );
  }

  List<Widget> _group(
    LabCompletedGroup g,
    List<LabWorklistItem> items,
    AppSurfaces surfaces,
  ) {
    final expanded = _expanded(g);
    final shown = _shown[g] ?? LabCompletedList.pageSize;
    return [
      InkWell(
        key: Key('lab-completed-${g.name}'),
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => setState(() => _toggled[g] = !expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.smPlus, horizontal: AppSpacing.xs),
          child: Row(
            children: [
              Icon(
                expanded ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                size: 16,
                color: surfaces.mutedText,
              ),
              const SizedBox(width: AppSpacing.xsPlus),
              Text(
                g.label,
                style: AppTypography.tableCell.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                ' · ${items.length}',
                style: AppTypography.tableCell.copyWith(color: surfaces.mutedText),
              ),
            ],
          ),
        ),
      ),
      if (expanded) ...[
        for (final item in items.take(shown))
          // Keyed where the list can see it, so a card keeps its element
          // when others come and go above it.
          Padding(
            key: ValueKey(item.request.id),
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: widget.cardBuilder(item),
          ),
        if (items.length > shown)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: Key('lab-completed-more-${g.name}'),
              onPressed: () =>
                  setState(() => _shown[g] = shown + LabCompletedList.pageSize),
              child: Text('Show more (${items.length - shown} left)'),
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
      ],
    ];
  }
}
