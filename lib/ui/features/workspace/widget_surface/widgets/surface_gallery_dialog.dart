import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../controllers/surface_layout_controller.dart';
import '../models/surface_widget.dart';
import 'surface_grid.dart' show surfaceWidgetIsPermitted;
import '../../../../../app/theme/app_theme.dart';

/// Where a clinician gets a card back, or finds one they have never used.
///
/// A dialog rather than a side panel: the chart already has a hero header, a tab
/// bar and a width cap, and a panel would steal width from the very thing being
/// rearranged.
///
/// **No widget body is ever built here.** Same reason as the drag chip: a body
/// rendered inside a dialog sits under the root navigator, above the shell, with
/// no `PatientScope` ancestor — so the encounter bodies would fail or resolve to
/// a different patient's session. A gallery of live previews would be nicer and
/// is not available. See §5.4 of docs/customisable-widget-surfaces-design.md.
Future<void> showSurfaceGallery<A>({
  required BuildContext context,
  required SurfaceRegistry<A> registry,
  required SurfaceLayoutController controller,
  required A args,
  String? currentRoleId,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _SurfaceGalleryDialog<A>(
      registry: registry,
      controller: controller,
      args: args,
      currentRoleId: currentRoleId,
    ),
  );
}

class _SurfaceGalleryDialog<A> extends StatefulWidget {
  final SurfaceRegistry<A> registry;
  final SurfaceLayoutController controller;
  final A args;
  final String? currentRoleId;

  const _SurfaceGalleryDialog({
    required this.registry,
    required this.controller,
    required this.args,
    this.currentRoleId,
  });

  @override
  State<_SurfaceGalleryDialog<A>> createState() =>
      _SurfaceGalleryDialogState<A>();
}

class _SurfaceGalleryDialogState<A> extends State<_SurfaceGalleryDialog<A>> {
  String _query = '';

  /// Candidates the signed-in user may see, in gallery order.
  ///
  /// Recommended-for-role first, then the rest — and within each group the
  /// registry's own order, so the list does not reshuffle between visits.
  List<SurfaceWidget<A>> get _candidates {
    final query = _query.trim().toLowerCase();
    final visible = widget.registry.widgets
        // Permission-denied widgets are omitted rather than greyed, matching
        // `Authorized`: offering something the server will refuse teaches a
        // clinician to distrust the screen.
        .where(surfaceWidgetIsPermitted)
        .where((w) =>
            query.isEmpty ||
            w.title.toLowerCase().contains(query) ||
            w.subtitle.toLowerCase().contains(query))
        .toList();

    final role = widget.currentRoleId;
    bool suits(SurfaceWidget<A> w) =>
        role != null && (w.suitsRoles?.contains(role) ?? false);

    return [
      ...visible.where(suits),
      ...visible.where((w) => !suits(w)),
    ];
  }

  void _add(SurfaceWidget<A> w) {
    widget.controller.add(w.id);
    // Closed rather than left open: the point of adding was to get back to the
    // surface and see where it landed.
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final candidates = _candidates;

    return AlertDialog(
      title: Text('Add to ${widget.registry.displayName}'),
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      content: SizedBox(
        width: 560,
        height: 480,
        child: Column(
          children: [
            TextField(
              key: const ValueKey('surface_gallery_search'),
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(LucideIcons.search, size: 18),
                hintText: 'Search widgets',
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: candidates.isEmpty
                  ? Center(
                      child: Text(
                        _query.isEmpty
                            ? 'Nothing available to add.'
                            : 'No widget matches "$_query".',
                        style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                      ),
                    )
                  : ListView.separated(
                      itemCount: candidates.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) =>
                          _row(candidates[i], isDark: isDark),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }

  Widget _row(SurfaceWidget<A> w, {required bool isDark}) {
    const accent = AppTheme.action;
    final placed = widget.controller.isPlaced(w.id);
    // A repeatable widget can always be added again, however many are already
    // there; a singleton cannot.
    final addable = w.repeatable || !placed;
    final role = widget.currentRoleId;
    final recommended = role != null && (w.suitsRoles?.contains(role) ?? false);
    // Something with nothing in it right now is still worth placing: arranging
    // for a discharge that has not happened yet is a reasonable thing to do.
    final emptyForNow = w.visibleWhen != null && !w.visibleWhen!(widget.args);

    return ListTile(
      key: ValueKey('surface_gallery_${w.id}'),
      dense: true,
      leading: Icon(w.icon, size: 18, color: addable ? accent : Colors.grey),
      title: Row(
        children: [
          Flexible(
            child: Text(
              w.title,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: addable ? null : Colors.grey[600],
              ),
            ),
          ),
          if (recommended) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'Recommended for you',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: accent,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        placed && !w.repeatable
            ? 'Already on this view'
            : emptyForNow
                ? 'Nothing to show yet — it will appear when there is'
                : w.subtitle,
        style: TextStyle(fontSize: 11, color: Colors.grey[isDark ? 400 : 600]),
      ),
      trailing: addable
          ? FilledButton(
              key: ValueKey('surface_gallery_add_${w.id}'),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                backgroundColor: accent,
              ),
              onPressed: () => _add(w),
              child: const Text('Add', style: TextStyle(fontSize: 12)),
            )
          : Icon(LucideIcons.check, size: 16, color: Colors.grey[500]),
    );
  }
}
