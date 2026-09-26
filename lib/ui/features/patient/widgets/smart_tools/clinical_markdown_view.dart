/// Renders a clinical narrative's Markdown for reading and printing.
///
/// The editor styles Markdown in place, inside the TextField, because moving a
/// character there would break `.dotphrase` and `{SmartList}` offsets. Nothing
/// constrains the read path that way, so this is a real widget tree — which is
/// the only way a table can be a grid rather than a column of pipes.
///
/// On losing nothing: the parser consumes syntax markers, so rendering an
/// unhandled block by its text alone would silently drop the `>` of a
/// blockquote or the `#` of a heading. Every block type the parser can
/// actually produce is therefore handled explicitly, and the fallback exists
/// only for syntax a future version of the package might add. No clinical
/// *words* can be lost by it; at worst a marker character would be.
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../../../data/services/smart_tools/clinical_markdown_parser.dart';

class _CollapsibleGroup {
  final int index;
  final md.Element? heading;
  final List<md.Node> body;

  const _CollapsibleGroup({
    required this.index,
    required this.heading,
    required this.body,
  });
}

/// A read-only rendering of one narrative section.
class ClinicalMarkdownView extends StatefulWidget {
  final String source;
  final TextStyle? baseStyle;

  /// Arabic notes need this set from the note's language. Left null it
  /// follows the ambient [Directionality].
  final TextDirection? textDirection;

  /// Whether headings can be interactively collapsed/expanded like an accordion.
  final bool collapsibleSections;

  const ClinicalMarkdownView({
    super.key,
    required this.source,
    this.baseStyle,
    this.textDirection,
    this.collapsibleSections = false,
  });

  @override
  State<ClinicalMarkdownView> createState() => _ClinicalMarkdownViewState();
}

class _ClinicalMarkdownViewState extends State<ClinicalMarkdownView> {
  final Set<int> _collapsed = {};

  void _toggle(int index) {
    setState(() {
      if (_collapsed.contains(index)) {
        _collapsed.remove(index);
      } else {
        _collapsed.add(index);
      }
    });
  }

  void _collapseAll(int count) {
    setState(() {
      _collapsed.addAll(List.generate(count, (i) => i));
    });
  }

  void _expandAll() {
    setState(() {
      _collapsed.clear();
    });
  }

  Widget _buildCollapsibleHeader({
    required ThemeData theme,
    required bool isDark,
    required TextStyle base,
    required _CollapsibleGroup section,
    required bool isCollapsed,
    required VoidCallback onToggle,
  }) {
    final title = section.heading!.textContent;
    return Container(
      margin: const EdgeInsets.only(top: 10, bottom: 4),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1E293B).withValues(alpha: 0.6)
            : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isDark
              ? const Color(0xFF334155).withValues(alpha: 0.6)
              : const Color(0xFFE2E8F0),
          width: 0.8,
        ),
      ),
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              AnimatedRotation(
                turns: isCollapsed ? 0.0 : 0.25,
                duration: const Duration(milliseconds: 150),
                child: const Icon(
                  LucideIcons.chevronRight,
                  size: 14,
                  color: Color(0xFF0D9488),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: base.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: (base.fontSize ?? 14) * 1.15,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
              if (isCollapsed)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'collapsed',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final base =
        widget.baseStyle ??
        theme.textTheme.bodyMedium ??
        const TextStyle(fontSize: 14);

    final nodes = parseClinicalMarkdown(widget.source);
    final builder = _MarkdownBuilder(
      theme: theme,
      base: base,
    );

    Widget content;
    if (!widget.collapsibleSections) {
      final blocks = builder.blocks(nodes);
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: blocks,
      );
    } else {
      final sections = <_CollapsibleGroup>[];
      md.Element? currentHeading;
      var currentBody = <md.Node>[];

      for (final node in nodes) {
        if (node is md.Element && (node.tag == 'h1' || node.tag == 'h2')) {
          if (currentHeading != null || currentBody.isNotEmpty) {
            sections.add(
              _CollapsibleGroup(
                index: sections.length,
                heading: currentHeading,
                body: currentBody,
              ),
            );
            currentBody = [];
          }
          currentHeading = node;
        } else {
          currentBody.add(node);
        }
      }
      if (currentHeading != null || currentBody.isNotEmpty) {
        sections.add(
          _CollapsibleGroup(
            index: sections.length,
            heading: currentHeading,
            body: currentBody,
          ),
        );
      }

      final headingSectionsCount =
          sections.where((s) => s.heading != null).length;

      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (headingSectionsCount >= 2) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: _expandAll,
                    icon: const Icon(LucideIcons.chevronsUpDown, size: 12),
                    label: const Text('Expand all'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      textStyle: const TextStyle(fontSize: 11),
                    ),
                  ),
                  const SizedBox(width: 4),
                  TextButton.icon(
                    onPressed: () => _collapseAll(sections.length),
                    icon: const Icon(LucideIcons.chevronsDownUp, size: 12),
                    label: const Text('Collapse all'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      textStyle: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          ],
          for (final sec in sections) ...[
            if (sec.heading == null)
              ...builder.blocks(sec.body)
            else ...[
              _buildCollapsibleHeader(
                theme: theme,
                isDark: isDark,
                base: base,
                section: sec,
                isCollapsed: _collapsed.contains(sec.index),
                onToggle: () => _toggle(sec.index),
              ),
              if (!_collapsed.contains(sec.index))
                Padding(
                  padding: const EdgeInsets.only(left: 6, top: 2, bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: builder.blocks(sec.body),
                  ),
                ),
            ],
          ],
        ],
      );
    }

    final selectable = SelectionArea(child: content);

    return widget.textDirection == null
        ? selectable
        : Directionality(
            textDirection: widget.textDirection!,
            child: selectable,
          );
  }
}

class _MarkdownBuilder {
  final ThemeData theme;
  final TextStyle base;

  _MarkdownBuilder({required this.theme, required this.base});

  List<Widget> blocks(List<md.Node> nodes) {
    final out = <Widget>[];
    for (final node in nodes) {
      final widget = _block(node);
      if (widget != null) out.add(widget);
    }
    return out;
  }

  Widget? _block(md.Node node) {
    if (node is md.Text) {
      final text = node.textContent.trim();
      return text.isEmpty ? null : _paragraph([TextSpan(text: text)]);
    }
    if (node is! md.Element) return null;

    switch (node.tag) {
      case 'p':
        return _paragraph(_inline(node.children, base));

      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final level = int.parse(node.tag.substring(1));
        return Padding(
          padding: EdgeInsets.only(top: level <= 2 ? 16 : 12, bottom: 4),
          child: Text.rich(
            TextSpan(children: _inline(node.children, _headingStyle(level))),
          ),
        );

      case 'ul':
        return _list(node, ordered: false);
      case 'ol':
        return _list(node, ordered: true);

      case 'table':
        return _table(node);

      case 'blockquote':
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.only(left: 12),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: theme.dividerColor, width: 3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: blocks(node.children ?? const []),
          ),
        );

      case 'pre':
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(4),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              node.textContent,
              style: base.copyWith(fontFamily: 'monospace'),
            ),
          ),
        );

      case 'hr':
        return const Divider(height: 20);

      default:
        // Unknown syntax draws as its own text rather than disappearing.
        final text = node.textContent.trim();
        return text.isEmpty ? null : _paragraph([TextSpan(text: text)]);
    }
  }

  Widget _paragraph(List<InlineSpan> spans) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text.rich(TextSpan(style: base, children: spans)),
  );

  TextStyle _headingStyle(int level) => base.copyWith(
    fontWeight: FontWeight.w700,
    fontSize:
        (base.fontSize ?? 14) *
        switch (level) {
          1 => 1.45,
          2 => 1.28,
          3 => 1.15,
          _ => 1.06,
        },
  );

  Widget _list(md.Element list, {required bool ordered}) {
    final items = (list.children ?? const <md.Node>[])
        .whereType<md.Element>()
        .where((e) => e.tag == 'li')
        .toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++)
            _listItem(items[i], i, ordered),
        ],
      ),
    );
  }

  Widget _listItem(md.Element item, int index, bool ordered) {
    // A task list item carries an `input` element the list syntax inserted.
    final children = item.children ?? const <md.Node>[];
    md.Element? checkbox;
    final rest = <md.Node>[];
    for (final child in children) {
      if (checkbox == null && child is md.Element && child.tag == 'input') {
        checkbox = child;
        continue;
      }
      rest.add(child);
    }

    final Widget marker;
    if (checkbox != null) {
      final checked = checkbox.attributes['checked'] == 'true';
      marker = Icon(
        checked ? Icons.check_box_outlined : Icons.check_box_outline_blank,
        size: (base.fontSize ?? 14) + 4,
        color: checked
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      );
    } else {
      marker = Text(
        ordered ? '${index + 1}.' : '•',
        style: base.copyWith(color: theme.colorScheme.onSurfaceVariant),
      );
    }

    // A list item holds either inline content or its own blocks, depending on
    // whether the source had blank lines in it.
    final hasBlocks = rest.any((n) => n is md.Element && _isBlockTag(n.tag));

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 26, child: marker),
          Expanded(
            child: hasBlocks
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: blocks(rest),
                  )
                : Text.rich(
                    TextSpan(style: base, children: _inline(rest, base)),
                  ),
          ),
        ],
      ),
    );
  }

  static bool _isBlockTag(String tag) => const {
    'p',
    'ul',
    'ol',
    'table',
    'blockquote',
    'pre',
    'hr',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
  }.contains(tag);

  Widget _table(md.Element table) {
    final rows = <List<md.Element>>[];
    final headerRows = <int>{};

    for (final section
        in (table.children ?? const <md.Node>[]).whereType<md.Element>()) {
      final isHead = section.tag == 'thead';
      for (final tr
          in (section.children ?? const <md.Node>[]).whereType<md.Element>()) {
        if (tr.tag != 'tr') continue;
        if (isHead) headerRows.add(rows.length);
        rows.add(
          (tr.children ?? const <md.Node>[])
              .whereType<md.Element>()
              .where((c) => c.tag == 'th' || c.tag == 'td')
              .toList(),
        );
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();

    // Table demands equal-length rows; a ragged source must not throw.
    final columns = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    final border = theme.dividerColor;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      // Even a modest table is wider than a phone. Scrolling it beats
      // squeezing every column to illegibility.
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder.all(color: border, width: 0.5),
          children: [
            for (var r = 0; r < rows.length; r++)
              TableRow(
                decoration: headerRows.contains(r)
                    ? BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                      )
                    : null,
                children: [
                  for (var c = 0; c < columns; c++)
                    _cell(
                      c < rows[r].length ? rows[r][c] : null,
                      header: headerRows.contains(r),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _cell(md.Element? cell, {required bool header}) {
    final style = header ? base.copyWith(fontWeight: FontWeight.w700) : base;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Text.rich(
        TextSpan(
          style: style,
          children: cell == null ? const [] : _inline(cell.children, style),
        ),
        textAlign: _align(cell?.attributes['align']),
      ),
    );
  }

  TextAlign _align(String? value) => switch (value) {
    'center' => TextAlign.center,
    'right' => TextAlign.right,
    _ => TextAlign.start,
  };

  List<InlineSpan> _inline(List<md.Node>? nodes, TextStyle style) {
    final spans = <InlineSpan>[];
    for (final node in nodes ?? const <md.Node>[]) {
      if (node is md.Text) {
        spans.add(TextSpan(text: node.textContent, style: style));
        continue;
      }
      if (node is! md.Element) continue;

      switch (node.tag) {
        case 'strong':
          spans.addAll(
            _inline(node.children, style.copyWith(fontWeight: FontWeight.w700)),
          );
        case 'em':
          spans.addAll(
            _inline(node.children, style.copyWith(fontStyle: FontStyle.italic)),
          );
        case 'code':
          spans.add(
            TextSpan(
              text: node.textContent,
              style: style.copyWith(
                fontFamily: 'monospace',
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          );
        case 'mark':
          spans.addAll(
            _inline(
              node.children,
              style.copyWith(backgroundColor: _highlight(theme)),
            ),
          );
        case 'sup':
          spans.add(_script(node, style, raised: true));
        case 'sub':
          spans.add(_script(node, style, raised: false));
        case 'br':
          spans.add(const TextSpan(text: '\n'));
        default:
          // Same rule as blocks: draw it rather than drop it.
          spans.add(TextSpan(text: node.textContent, style: style));
      }
    }
    return spans;
  }

  /// A superscript or subscript: smaller, and set against the top or the
  /// bottom of the line. A text span cannot move off the baseline, so this
  /// is a widget in the line.
  InlineSpan _script(md.Element node, TextStyle style, {required bool raised}) {
    final small = style.copyWith(fontSize: (style.fontSize ?? 14) * 0.75);
    return WidgetSpan(
      alignment: raised
          ? PlaceholderAlignment.top
          : PlaceholderAlignment.bottom,
      child: Text.rich(
        TextSpan(style: small, children: _inline(node.children, small)),
      ),
    );
  }

  /// Marker-pen yellow, muted in the dark.
  static Color _highlight(ThemeData theme) =>
      theme.brightness == Brightness.dark
      ? const Color(0x59FFD54F)
      : const Color(0x99FFF176);
}
