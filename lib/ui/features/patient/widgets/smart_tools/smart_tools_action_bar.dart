import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/smart_tools/smart_link_token.dart';
import '../../../../../data/models/smart_tools/smart_phrase.dart';
import 'section_heading_catalog.dart';
import 'smart_phrase_management_dialog.dart';

/// A formatting action a clinician can press.
enum SmartFormat {
  bold,
  italic,
  highlight,
  subscript,
  superscript,
  bulletList,
  numberedList,
  heading,
  quote,
  table,
}

/// What the bar's Spelling menu shows and does. Null on the bar when this
/// device cannot spellcheck at all (the word lists never loaded).
class SpellingToolState {
  /// Whether misspelled words are being underlined.
  final bool enabled;
  final int misspelledCount;

  /// Selects the next misspelled word and opens its corrections: F7 for a
  /// keyboard, this for a finger.
  final VoidCallback onNext;
  final VoidCallback onToggle;

  /// Whether clinical words are offered to finish the one being typed.
  final bool completionEnabled;
  final VoidCallback? onToggleCompletion;

  const SpellingToolState({
    required this.enabled,
    required this.misspelledCount,
    required this.onNext,
    required this.onToggle,
    this.completionEnabled = false,
    this.onToggleCompletion,
  });
}

/// Compact quick-action toolbar displayed alongside or above the active section editor.
///
/// Designed especially for tablets and mobile touchscreens in field hospitals
/// where physical F2 keys are unavailable.
class SmartToolsActionBar extends StatelessWidget {
  final int unresolvedCount;
  final VoidCallback onJumpNextSmartList;
  final ValueChanged<SmartPhrase> onSelectPhrase;
  final ValueChanged<String> onInsertToken;

  /// Applies a formatting action to the field this bar belongs to.
  ///
  /// A callback rather than the controller itself: the bar stays a dumb
  /// widget, and the editor keeps deciding what a button means.
  final void Function(SmartFormat format)? onFormat;

  final String? sectionKey;
  final List<SmartPhrase>? availablePhrases;
  final VoidCallback? onManagePhrases;

  /// Adds a section heading; the offers come from [SectionHeadingCatalog],
  /// the same ones typing `##` in the field gets.
  final ValueChanged<String>? onAddSection;
  final List<SectionHeadingOffer>? sectionOffers;

  /// Optional callback to open the "What You Can Do" help guide.
  final VoidCallback? onOpenHelp;

  /// The Spelling menu; absent when there is no spellcheck to offer.
  final SpellingToolState? spelling;

  const SmartToolsActionBar({
    super.key,
    required this.unresolvedCount,
    required this.onJumpNextSmartList,
    required this.onSelectPhrase,
    required this.onInsertToken,
    this.onFormat,
    this.sectionKey,
    this.availablePhrases,
    this.onManagePhrases,
    this.onAddSection,
    this.sectionOffers,
    this.onOpenHelp,
    this.spelling,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final groupBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final groupBorder =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    Widget? typographyGroup;
    if (onFormat != null) {
      typographyGroup = Container(
        decoration: BoxDecoration(
          color: groupBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: groupBorder),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FormatButton(
                format: SmartFormat.bold,
                icon: LucideIcons.bold,
                tooltip: 'Bold (**)',
                sectionKey: sectionKey,
                onFormat: onFormat!,
              ),
              _FormatButton(
                format: SmartFormat.italic,
                icon: LucideIcons.italic,
                tooltip: 'Italic (*)',
                sectionKey: sectionKey,
                onFormat: onFormat!,
              ),
              _FormatButton(
                format: SmartFormat.highlight,
                icon: LucideIcons.highlighter,
                tooltip: 'Highlight (==)',
                sectionKey: sectionKey,
                onFormat: onFormat!,
              ),
              _FormatButton(
                format: SmartFormat.bulletList,
                icon: LucideIcons.list,
                tooltip: 'Bulleted list (- )',
                sectionKey: sectionKey,
                onFormat: onFormat!,
              ),
              Container(
                width: 1,
                height: 16,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: groupBorder,
              ),
              _MoreFormattingMenu(
                sectionKey: sectionKey,
                onFormat: onFormat!,
              ),
            ],
          ),
        ),
      );
    }

    final smartToolsGroup = Container(
      decoration: BoxDecoration(
        color: groupBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: groupBorder),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Jump to next SmartList { } button (F2)
            InkWell(
              key: Key(
                sectionKey != null
                    ? 'smart-tools-next-f2-btn-$sectionKey'
                    : 'smart-tools-next-f2-btn',
              ),
              borderRadius: BorderRadius.circular(6),
              onTap: onJumpNextSmartList,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.arrowRight,
                      size: 13,
                      color: unresolvedCount > 0
                          ? const Color(0xFFD97706)
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Next { }',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: unresolvedCount > 0
                            ? const Color(0xFFD97706)
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (unresolvedCount > 0) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$unresolvedCount',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Container(
              width: 1,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              color: groupBorder,
            ),
            // Browse SmartPhrases (.phrases)
            _buildPhrasesButton(context, theme),
            Container(
              width: 1,
              height: 16,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              color: groupBorder,
            ),
            // Insert Dynamic Token (@SmartLinks)
            _buildDataTokensButton(context, theme),
            if (spelling case final spelling?) ...[
              Container(
                width: 1,
                height: 16,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: groupBorder,
              ),
              _buildSpellingButton(theme, spelling),
            ],
            if (onOpenHelp != null) ...[
              Container(
                width: 1,
                height: 16,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: groupBorder,
              ),
              InkWell(
                key: Key(
                  sectionKey != null
                      ? 'smart-tools-guide-btn-$sectionKey'
                      : 'smart-tools-guide-btn',
                ),
                borderRadius: BorderRadius.circular(6),
                onTap: onOpenHelp,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.helpCircle,
                        size: 13,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Guide',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (typographyGroup != null) typographyGroup,
        smartToolsGroup,
      ],
    );
  }

  /// Spelling: the count of flagged words, the way to step through them
  /// without a keyboard, and the switch.
  Widget _buildSpellingButton(ThemeData theme, SpellingToolState spelling) {
    final flagged = spelling.enabled && spelling.misspelledCount > 0;
    final color =
        flagged ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant;
    return PopupMenuButton<String>(
      key: Key(
        sectionKey != null
            ? 'smart-tools-spelling-menu-$sectionKey'
            : 'smart-tools-spelling-menu',
      ),
      tooltip: 'Spelling (F7: next misspelled word)',
      padding: EdgeInsets.zero,
      onSelected: (choice) {
        if (choice == 'next') spelling.onNext();
        if (choice == 'toggle') spelling.onToggle();
        if (choice == 'completion') spelling.onToggleCompletion?.call();
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          key: const Key('smart-tools-spelling-next'),
          value: 'next',
          enabled: flagged,
          child: const Text('Next misspelled word (F7)'),
        ),
        CheckedPopupMenuItem<String>(
          key: const Key('smart-tools-spelling-toggle'),
          value: 'toggle',
          checked: spelling.enabled,
          child: const Text('Check spelling'),
        ),
        if (spelling.onToggleCompletion != null)
          CheckedPopupMenuItem<String>(
            key: const Key('smart-tools-completion-toggle'),
            value: 'completion',
            checked: spelling.completionEnabled,
            child: const Text('Suggest clinical words (Tab)'),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.spellCheck, size: 13, color: color),
            const SizedBox(width: 4),
            Text(
              'Spelling',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
            if (flagged) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: theme.colorScheme.error,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${spelling.misspelledCount}',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onError,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPhrasesButton(BuildContext context, ThemeData theme) {
    return PopupMenuButton<Object?>(
      key: Key(
        sectionKey != null
            ? 'smart-tools-phrases-menu-$sectionKey'
            : 'smart-tools-phrases-menu',
      ),
      tooltip: 'Insert SmartPhrase (.phrase)',
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.sparkles,
              size: 13,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 4),
            Text(
              '.Phrases',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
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
    );
  }

  Widget _buildDataTokensButton(BuildContext context, ThemeData theme) {
    return PopupMenuButton<String>(
      tooltip: 'Insert live patient data token (@)',
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.database,
              size: 13,
              color: theme.colorScheme.secondary,
            ),
            const SizedBox(width: 4),
            Text(
              '@Data',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.secondary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
      onSelected: onInsertToken,
      itemBuilder: (context) {
        return [
          for (final t in SmartLinkCatalog.all)
            PopupMenuItem(
              value: t.token,
              child: Text('${t.title} (${t.token})'),
            ),
        ];
      },
    );
  }

  /// Prompts for a custom section name and triggers [onAddSection].
  static Future<void> promptCustomSection(
    BuildContext context,
    ValueChanged<String> onAddSection,
  ) async {
    final controller = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Custom Section'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Section Title',
            hintText: 'e.g. Wound Care, Follow-up Details',
          ),
          onSubmitted: (val) {
            if (val.trim().isNotEmpty) Navigator.of(ctx).pop(val.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.of(ctx).pop(controller.text.trim());
              }
            },
            child: const Text('Add Section'),
          ),
        ],
      ),
    );
    if (res != null && res.trim().isNotEmpty) {
      onAddSection(res.trim());
    }
  }
}

class _FormatButton extends StatelessWidget {
  final SmartFormat format;
  final IconData icon;
  final String tooltip;
  final String? sectionKey;
  final void Function(SmartFormat) onFormat;

  const _FormatButton({
    required this.format,
    required this.icon,
    required this.tooltip,
    required this.sectionKey,
    required this.onFormat,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconButton(
      key: Key(
        sectionKey != null
            ? 'smart-tools-format-${format.name}-$sectionKey'
            : 'smart-tools-format-${format.name}',
      ),
      tooltip: tooltip,
      icon: Icon(icon, size: 15),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      color: theme.colorScheme.onSurfaceVariant,
      onPressed: () => onFormat(format),
    );
  }
}

class _MoreFormattingMenu extends StatelessWidget {
  final String? sectionKey;
  final void Function(SmartFormat) onFormat;

  const _MoreFormattingMenu({
    this.sectionKey,
    required this.onFormat,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keySuffix = sectionKey != null ? '-$sectionKey' : '';

    return PopupMenuButton<SmartFormat>(
      key: Key('smart-tools-format-more$keySuffix'),
      tooltip: 'More formatting options',
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Aa',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              LucideIcons.chevronDown,
              size: 11,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
      onSelected: onFormat,
      itemBuilder: (context) => [
        PopupMenuItem(
          key: Key('smart-tools-format-numberedList$keySuffix'),
          value: SmartFormat.numberedList,
          child: const Row(
            children: [
              Icon(LucideIcons.listOrdered, size: 15),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Numbered list (1.)',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: Key('smart-tools-format-heading$keySuffix'),
          value: SmartFormat.heading,
          child: const Row(
            children: [
              Icon(LucideIcons.heading, size: 15),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Heading (###)',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: Key('smart-tools-format-quote$keySuffix'),
          value: SmartFormat.quote,
          child: const Row(
            children: [
              Icon(LucideIcons.quote, size: 15),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Quote (>)',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: Key('smart-tools-format-table$keySuffix'),
          value: SmartFormat.table,
          child: const Row(
            children: [
              Icon(LucideIcons.table, size: 15),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Table',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          key: Key('smart-tools-format-subscript$keySuffix'),
          value: SmartFormat.subscript,
          child: const Row(
            children: [
              Icon(LucideIcons.subscript, size: 15),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Subscript (~)',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: Key('smart-tools-format-superscript$keySuffix'),
          value: SmartFormat.superscript,
          child: const Row(
            children: [
              Icon(LucideIcons.superscript, size: 15),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Superscript (^)',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

