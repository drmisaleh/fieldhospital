import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/smart_tools/smart_phrase.dart';
import 'smart_text_editing_controller.dart';

/// Floating menu displayed above or below the text field when typing a `.dotphrase`.
class SmartPhraseAutocompleteOverlay extends StatelessWidget {
  final DotTriggerMatch trigger;
  final List<SmartPhrase> phrases;
  final ValueChanged<SmartPhrase> onSelect;
  final VoidCallback onDismiss;

  const SmartPhraseAutocompleteOverlay({
    super.key,
    required this.trigger,
    required this.phrases,
    required this.onSelect,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = trigger.query.toLowerCase();

    final matches = phrases.where((p) {
      if (query.isEmpty) return true;
      return p.code.toLowerCase().contains(query) ||
          p.title.toLowerCase().contains(query) ||
          p.category.toLowerCase().contains(query);
    }).toList();

    if (matches.isEmpty) {
      return const SizedBox.shrink();
    }

    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(10),
      color: theme.colorScheme.surface,
      surfaceTintColor: theme.colorScheme.surfaceTint,
      child: Container(
        width: 380,
        constraints: const BoxConstraints(maxHeight: 280),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.08),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(9)),
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.sparkles,
                    size: 15,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'SmartPhrases (.${trigger.query})',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: onDismiss,
                    child: const Icon(LucideIcons.x, size: 14),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: matches.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final phrase = matches[index];
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color:
                            theme.colorScheme.secondary.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        phrase.trigger,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.secondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    title: Text(
                      phrase.title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      phrase.category,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.hintColor,
                        fontSize: 11,
                      ),
                    ),
                    trailing: const Icon(
                      LucideIcons.cornerDownLeft,
                      size: 14,
                    ),
                    onTap: () => onSelect(phrase),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
