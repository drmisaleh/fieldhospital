import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/services/smart_tools/smart_list_parser.dart';

/// Modal / popup picker allowing clinicians to resolve a `{Option 1|Option 2}` SmartList.
///
/// Supports 1-tap chip selection, numbered keyboard shortcuts (1, 2, 3...),
/// and custom write-in input if standard options do not fit.
class SmartListPickerSheet extends StatefulWidget {
  final SmartListMatch match;

  const SmartListPickerSheet({super.key, required this.match});

  /// Displays the picker dialog and returns the selected string, or null if cancelled.
  static Future<String?> show(BuildContext context, SmartListMatch match) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => SmartListPickerSheet(match: match),
    );
  }

  @override
  State<SmartListPickerSheet> createState() => _SmartListPickerSheetState();
}

class _SmartListPickerSheetState extends State<SmartListPickerSheet> {
  late final TextEditingController _customController;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _customController = TextEditingController();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _customController.dispose();
    super.dispose();
  }

  void _onKey(KeyEvent event) {
    if (event is KeyDownEvent) {
      final label = event.logicalKey.keyLabel;
      final digit = int.tryParse(label);
      if (digit != null && digit >= 1 && digit <= widget.match.options.length) {
        Navigator.of(context).pop(widget.match.options[digit - 1]);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final options = widget.match.options;

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(
                          alpha: 0.12,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        LucideIcons.listFilter,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Select Template Option',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Press 1-${options.length} or tap to select',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.hintColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: 'Cancel',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (int i = 0; i < options.length; i++)
                      ActionChip(
                        avatar: CircleAvatar(
                          radius: 10,
                          backgroundColor: theme.colorScheme.primary.withValues(
                            alpha: 0.2,
                          ),
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(options[i]),
                            if (options[i].contains('{')) ...[
                              const SizedBox(width: 4),
                              Icon(
                                LucideIcons.chevronRight,
                                size: 13,
                                color: theme.colorScheme.primary,
                              ),
                            ],
                          ],
                        ),
                        onPressed: () => Navigator.of(context).pop(options[i]),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 8),
                Text(
                  'Or enter custom value:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _customController,
                        decoration: const InputDecoration(
                          hintText: 'Type custom response...',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (value) {
                          if (value.trim().isNotEmpty) {
                            Navigator.of(context).pop(value.trim());
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final val = _customController.text.trim();
                        if (val.isNotEmpty) {
                          Navigator.of(context).pop(val);
                        }
                      },
                      child: const Text('Apply'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
