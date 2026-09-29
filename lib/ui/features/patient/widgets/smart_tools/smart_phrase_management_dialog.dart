import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/smart_tools/smart_phrase.dart';
import 'smart_phrase_library.dart';

/// The composer's "Manage Phrases..." dialog: the [SmartPhraseLibrary],
/// with an Insert button on each phrase when opened from a note.
class SmartPhraseManagementDialog extends StatelessWidget {
  final ValueChanged<SmartPhrase>? onSelect;

  /// Whether each phrase offers Insert, which closes the dialog with it.
  final bool allowInsert;

  const SmartPhraseManagementDialog({
    super.key,
    this.onSelect,
    this.allowInsert = false,
  });

  /// Opens the library over a note; resolves to the phrase chosen for
  /// insertion, or null when the dialog is closed without one.
  static Future<SmartPhrase?> show(BuildContext context) {
    return showDialog<SmartPhrase>(
      context: context,
      barrierDismissible: true,
      builder: (context) =>
          const SmartPhraseManagementDialog(allowInsert: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final insertable = allowInsert || onSelect != null;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer.withAlpha(128),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      LucideIcons.sparkles,
                      color: theme.colorScheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SmartPhrase Library',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Your phrases, the hospital\'s, and those colleagues share',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 20),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const Divider(height: 24),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SmartPhraseLibrary(
                    onInsert: insertable
                        ? (phrase) {
                            Navigator.pop(context, phrase);
                            onSelect?.call(phrase);
                          }
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
