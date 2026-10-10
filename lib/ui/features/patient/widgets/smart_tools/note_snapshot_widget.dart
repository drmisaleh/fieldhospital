/// Draws a stored survey or injury snapshot on screen: its title and
/// caption, then a row per line, the critical ones in the danger colour.
///
/// The lines come from the fence body in the note, never from the record:
/// this is a picture of what was inserted, and stays that way after
/// signing.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/smart_tools/note_snapshot.dart';
import '../../../../design_system/design_system.dart';

class NoteSnapshotWidget extends StatelessWidget {
  final NoteSnapshot snapshot;

  /// The narrative's text style, so the rows match the note around them.
  final TextStyle base;

  const NoteSnapshotWidget({
    super.key,
    required this.snapshot,
    required this.base,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final danger = colors.dangerStrong;
    return Container(
      key: ValueKey('note-snapshot-${snapshot.kind.language}'),
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.xsPlus),
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: colors.inset,
        borderRadius: AppRadius.insetAll,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xxs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(snapshot.kind.title, style: context.text.cardTitle),
              if (snapshot.caption.isNotEmpty)
                Text(snapshot.caption, style: context.text.caption),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final line in snapshot.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (line.critical) ...[
                    Icon(
                      LucideIcons.triangleAlert,
                      size: AppDimensions.iconXs,
                      color: danger,
                      semanticLabel: 'Critical',
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${line.label}  ',
                            style: base.copyWith(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(text: line.value),
                        ],
                      ),
                      style: base.copyWith(
                        color: line.critical ? danger : null,
                        fontWeight: line.critical ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
