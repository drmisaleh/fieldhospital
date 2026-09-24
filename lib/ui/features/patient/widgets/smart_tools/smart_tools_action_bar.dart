import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/smart_tools/smart_phrase.dart';
import 'smart_phrase_management_dialog.dart';

/// Compact quick-action toolbar displayed alongside or above the active section editor.
///
/// Designed especially for tablets and mobile touchscreens in field hospitals
/// where physical F2 keys are unavailable.
class SmartToolsActionBar extends StatelessWidget {
  final int unresolvedCount;
  final VoidCallback onJumpNextSmartList;
  final ValueChanged<SmartPhrase> onSelectPhrase;
  final ValueChanged<String> onInsertToken;

  final String? sectionKey;
  final List<SmartPhrase>? availablePhrases;
  final VoidCallback? onManagePhrases;

  const SmartToolsActionBar({
    super.key,
    required this.unresolvedCount,
    required this.onJumpNextSmartList,
    required this.onSelectPhrase,
    required this.onInsertToken,
    this.sectionKey,
    this.availablePhrases,
    this.onManagePhrases,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.5)),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Jump to next SmartList { } button (F2)
          OutlinedButton.icon(
            key: Key(
              sectionKey != null
                  ? 'smart-tools-next-f2-btn-$sectionKey'
                  : 'smart-tools-next-f2-btn',
            ),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              foregroundColor: unresolvedCount > 0
                  ? Colors.amber.shade900
                  : theme.colorScheme.onSurfaceVariant,
              side: BorderSide(
                color: unresolvedCount > 0
                    ? Colors.amber.shade700
                    : theme.dividerColor,
              ),
            ),
            icon: const Icon(LucideIcons.arrowRight, size: 14),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Next { } (F2)'),
                if (unresolvedCount > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade200,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$unresolvedCount',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.amber.shade900,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            onPressed: onJumpNextSmartList,
          ),

          // Browse SmartPhrases (.dotphrases)
          PopupMenuButton<Object?>(
            key: Key(
              sectionKey != null
                  ? 'smart-tools-phrases-menu-$sectionKey'
                  : 'smart-tools-phrases-menu',
            ),
            tooltip: 'Insert SmartPhrase (.phrase)',
            icon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.sparkles,
                  size: 14,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 4),
                Text(
                  '.Phrases',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            onSelected: (val) {
              if (val is SmartPhrase) {
                onSelectPhrase(val);
              } else if (val == 'manage') {
                if (onManagePhrases != null) {
                  onManagePhrases!();
                } else {
                  SmartPhraseManagementDialog.show(context).then((selected) {
                    if (selected != null) {
                      onSelectPhrase(selected);
                    }
                  });
                }
              }
            },
            itemBuilder: (context) {
              final phrases = availablePhrases ?? SmartPhraseCatalog.defaults;
              return [
                for (final phrase in phrases)
                  PopupMenuItem<Object?>(
                    value: phrase,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          phrase.trigger,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            phrase.title,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                const PopupMenuDivider(),
                const PopupMenuItem<Object?>(
                  key: Key('smart-tools-manage-phrases-item'),
                  value: 'manage',
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.settings, size: 16),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Manage Phrases...',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ];
            },
          ),

          // Insert Dynamic Token (@SmartLinks)
          PopupMenuButton<String>(
            tooltip: 'Insert live patient data token (@)',
            icon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.database,
                  size: 14,
                  color: theme.colorScheme.secondary,
                ),
                const SizedBox(width: 4),
                Text(
                  '@Data',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.secondary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            onSelected: onInsertToken,
            itemBuilder: (context) {
              return const [
                PopupMenuItem(
                  value: '@VITALS@',
                  child: Text('Latest Vitals (@VITALS@)'),
                ),
                // Generated rather than typed: these are values the record
                // already holds, and retyping them is how a note ends up
                // asserting yesterday's numbers as today's.
                PopupMenuItem(
                  value: '@VITALS_TABLE@',
                  child: Text('Recent Vitals table (@VITALS_TABLE@)'),
                ),
                PopupMenuItem(
                  value: '@LABS_TABLE@',
                  child: Text('Recent Labs table (@LABS_TABLE@)'),
                ),
                PopupMenuItem(
                  value: '@NAME@',
                  child: Text('Patient Name (@NAME@)'),
                ),
                PopupMenuItem(
                  value: '@AGE@',
                  child: Text('Patient Age (@AGE@)'),
                ),
                PopupMenuItem(
                  value: '@ALLERGIES@',
                  child: Text('Allergies (@ALLERGIES@)'),
                ),
                PopupMenuItem(
                  value: '@MEDS@',
                  child: Text('Active Medications (@MEDS@)'),
                ),
                PopupMenuItem(
                  value: '@TRIAGE@',
                  child: Text('Triage Category (@TRIAGE@)'),
                ),
              ];
            },
          ),
        ],
      ),
    );
  }
}
