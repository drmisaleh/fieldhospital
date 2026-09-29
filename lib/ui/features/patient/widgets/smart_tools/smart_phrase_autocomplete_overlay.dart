import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'smart_text_editing_controller.dart';

/// One row of the menu: what is shown, and what choosing it means.
///
/// The menu does not know phrases from tokens; the composer maps each into
/// a row and gets [value] back when it is chosen.
class SmartAutocompleteEntry {
  /// The short code in the chip, e.g. `.soap` or `@NAME@`.
  final String chip;
  final String title;
  final String category;

  /// One line under the title: a description, or the start of the text.
  final String detail;

  /// What the row stands for: a phrase or a token.
  final Object value;

  const SmartAutocompleteEntry({
    required this.chip,
    required this.title,
    required this.category,
    required this.detail,
    required this.value,
  });
}

/// Floating menu anchored to the `.phrase` or `@token` being typed, the
/// SmartList the cursor is in, or a misspelled word's corrections.
///
/// [entries] are already narrowed to the query; the menu shows them, marks
/// the selected one, and highlights where the query matched each title.
class SmartAutocompleteOverlay extends StatefulWidget {
  final DotTriggerMatch trigger;
  final List<SmartAutocompleteEntry> entries;
  final ValueChanged<SmartAutocompleteEntry> onSelect;
  final VoidCallback onDismiss;
  final int selectedIndex;
  final bool showUp;

  /// Keys beyond the three every menu has, e.g. `1-9` to pick a choice.
  final List<({String key, String action})> extraHints;

  /// When set, a box under the rows takes a value none of them offers.
  final ValueChanged<String>? onCustomValue;
  final String customHint;

  /// The focus node the box's own hangs under, so that typing in the box
  /// still counts as being in the field the menu belongs to.
  final FocusNode? customFocusParent;

  /// A button in the header, where it is always in view however long the
  /// list: e.g. applying what a multi-choice list has ticked.
  final ({String label, VoidCallback onPressed})? headerAction;

  const SmartAutocompleteOverlay({
    super.key,
    required this.trigger,
    required this.entries,
    required this.onSelect,
    required this.onDismiss,
    this.selectedIndex = 0,
    this.showUp = false,
    this.extraHints = const [],
    this.onCustomValue,
    this.customHint = 'Custom value…',
    this.customFocusParent,
    this.headerAction,
  });

  @override
  State<SmartAutocompleteOverlay> createState() =>
      _SmartAutocompleteOverlayState();
}

class _SmartAutocompleteOverlayState extends State<SmartAutocompleteOverlay> {
  late final ScrollController _scrollController;
  final TextEditingController _custom = TextEditingController();

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  void _submitCustom() {
    final value = _custom.text.trim();
    if (value.isEmpty) return;
    widget.onCustomValue?.call(value);
  }

  @override
  void didUpdateWidget(covariant SmartAutocompleteOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != oldWidget.selectedIndex &&
        _scrollController.hasClients) {
      // Estimated item height is ~50px
      final target = (widget.selectedIndex * 50.0).clamp(
        0.0,
        _scrollController.position.maxScrollExtent,
      );
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 80),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _custom.dispose();
    super.dispose();
  }

  /// A value the rows do not offer, typed and applied.
  Widget _customRow(bool isDark) {
    final field = TextField(
      key: const Key('smart-menu-custom-input'),
      controller: _custom,
      style: const TextStyle(fontSize: 12),
      decoration: InputDecoration(
        hintText: widget.customHint,
        hintStyle: TextStyle(
          fontSize: 12,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
      ),
      onSubmitted: (_) => _submitCustom(),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: isDark
                ? const Color(0xFF334155).withValues(alpha: 0.5)
                : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 32,
              child: widget.customFocusParent == null
                  ? field
                  : Focus(parentNode: widget.customFocusParent, child: field),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton(
            key: const Key('smart-menu-custom-apply'),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            onPressed: _submitCustom,
            child: const Text('Apply', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  Widget _highlightMatch(
    String text,
    String query,
    TextStyle normalStyle,
    TextStyle matchStyle,
  ) {
    if (query.isEmpty) {
      return Text(
        text,
        style: normalStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    final lower = text.toLowerCase();
    final q = query.toLowerCase();
    final index = lower.indexOf(q);
    if (index < 0) {
      return Text(
        text,
        style: normalStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final spans = <TextSpan>[];
    if (index > 0) {
      spans.add(TextSpan(text: text.substring(0, index), style: normalStyle));
    }
    spans.add(
      TextSpan(
        text: text.substring(index, index + q.length),
        style: matchStyle,
      ),
    );
    if (index + q.length < text.length) {
      spans.add(
        TextSpan(text: text.substring(index + q.length), style: normalStyle),
      );
    }
    return RichText(
      text: TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final matches = widget.entries;
    if (matches.isEmpty) {
      return const SizedBox.shrink();
    }
    final isToken = widget.trigger.isToken;
    final isHeading = widget.trigger.isHeading;
    final isSmartList = widget.trigger.isSmartList;
    final isSpelling = widget.trigger.isSpelling;
    // Word completion takes Tab, never Enter: Enter at the end of a line is
    // a new line, and must not quietly become a different word.
    final isWord = widget.trigger.isWord;
    final acceptKey = isWord ? '⇥ Tab' : '↵ Enter';

    final effectiveIndex = widget.selectedIndex.clamp(0, matches.length - 1);
    final surfaceColor = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFE2E8F0);
    const accentColor = Color(0xFF0D9488);

    return Material(
      elevation: 0,
      color: Colors.transparent,
      child: Container(
        width: 390,
        constraints: const BoxConstraints(maxHeight: 290),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
              blurRadius: 20,
              spreadRadius: 1,
              offset: Offset(0, widget.showUp ? -6 : 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Modern Header Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                border: Border(
                  bottom: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155).withValues(alpha: 0.6)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isWord
                        ? LucideIcons.wholeWord
                        : isSpelling
                        ? LucideIcons.spellCheck
                        : isSmartList
                        ? LucideIcons.listFilter
                        : isHeading
                        ? LucideIcons.heading
                        : isToken
                        ? LucideIcons.database
                        : LucideIcons.sparkles,
                    size: 14,
                    color: accentColor,
                  ),
                  const SizedBox(width: 6),
                  // Gives way first when the header has a button to fit.
                  Flexible(
                    child: Text(
                      isWord
                          ? 'Words'
                          : isSpelling
                          ? 'Spelling'
                          : isSmartList
                          ? 'SmartList'
                          : isHeading
                          ? 'Sections'
                          : isToken
                          ? 'SmartLinks'
                          : 'SmartPhrases',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : const Color(0xFF1E293B),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      widget.trigger.typed,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: accentColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${matches.length} found',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  const Spacer(),
                  if (widget.headerAction case final action?) ...[
                    FilledButton(
                      key: const Key('smart-menu-header-action'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        minimumSize: const Size(0, 26),
                        textStyle: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: action.onPressed,
                      child: Text(action.label),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Tooltip(
                    message: 'Dismiss (ESC)',
                    child: InkWell(
                      onTap: widget.onDismiss,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          LucideIcons.x,
                          size: 13,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Results List
            Flexible(
              child: ListView.separated(
                controller: _scrollController,
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: matches.length,
                separatorBuilder: (context, index) => Divider(
                  height: 1,
                  thickness: 0.5,
                  color: isDark
                      ? const Color(0xFF334155).withValues(alpha: 0.4)
                      : const Color(0xFFE2E8F0),
                ),
                itemBuilder: (context, index) {
                  final entry = matches[index];
                  final isSelected = index == effectiveIndex;

                  final normalTitleStyle = TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  );
                  const matchTitleStyle = TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: accentColor,
                  );

                  return InkWell(
                    onTap: () => widget.onSelect(entry),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? accentColor.withValues(
                                alpha: isDark ? 0.16 : 0.08,
                              )
                            : Colors.transparent,
                        border: isSelected
                            ? const Border(
                                left: BorderSide(color: accentColor, width: 3),
                              )
                            : null,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // Trigger code chip
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: isSelected
                                    ? accentColor.withValues(alpha: 0.4)
                                    : (isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFCBD5E1)),
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              entry.chip,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.bold,
                                color: isSelected
                                    ? accentColor
                                    : (isDark
                                          ? const Color(0xFFCBD5E1)
                                          : const Color(0xFF334155)),
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          // Title, category, and template snippet
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: _highlightMatch(
                                        entry.title,
                                        // The flagged word is not a search.
                                        isSpelling ? '' : widget.trigger.query,
                                        normalTitleStyle,
                                        matchTitleStyle,
                                      ),
                                    ),
                                    if (entry.category.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(
                                                0xFF334155,
                                              ).withValues(alpha: 0.5)
                                            : const Color(0xFFE2E8F0),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                      child: Text(
                                        entry.category,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF64748B),
                                        ),
                                      ),
                                    ),
                                    ],
                                  ],
                                ),
                                if (entry.detail.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    entry.detail,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? const Color(
                                              0xFF94A3B8,
                                            ).withValues(alpha: 0.8)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Enter indicator
                          if (isSelected)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accentColor.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    acceptKey,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: accentColor,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Icon(
                              LucideIcons.cornerDownLeft,
                              size: 13,
                              color: isDark
                                  ? const Color(0xFF64748B)
                                  : const Color(0xFF94A3B8),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (widget.onCustomValue != null) _customRow(isDark),
            // Keyboard hints footer
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                border: Border(
                  top: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155).withValues(alpha: 0.5)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
              ),
              // Wraps rather than overflows when a menu adds hints of its own.
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 10,
                runSpacing: 4,
                children: [
                  _hintTag(isDark, '↑↓', 'navigate'),
                  _hintTag(isDark, isWord ? 'Tab' : '↵', 'insert'),
                  for (final h in widget.extraHints)
                    _hintTag(isDark, h.key, h.action),
                  _hintTag(isDark, 'ESC', 'dismiss'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hintTag(bool isDark, String keyName, String action) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(
            keyName,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
              color: isDark ? Colors.white : const Color(0xFF1E293B),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          action,
          style: TextStyle(
            fontSize: 10,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
      ],
    );
  }
}
