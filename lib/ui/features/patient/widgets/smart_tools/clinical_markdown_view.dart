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
import 'package:markdown/markdown.dart' as md;

/// Parses the narrative subset the record accepts.
///
/// An [md.ExtensionSet] can only *add* syntaxes — the parser always applies a
/// standard set including raw HTML and autolinks, and there is no way to
/// subtract from it. So the whitelist is not enforced here; it is enforced by
/// what [_MarkdownBuilder] agrees to draw, which fails closed to plain text.
///
/// Built per call rather than shared: a [md.Document] accumulates link
/// reference definitions, and one note's definitions must not leak into
/// another's.
List<md.Node> _parse(String source) {
  return md.Document(
    encodeHtml: false,
    extensionSet: md.ExtensionSet(<md.BlockSyntax>[
      const md.TableSyntax(),
      const md.UnorderedListWithCheckboxSyntax(),
      const md.OrderedListWithCheckboxSyntax(),
    ], const <md.InlineSyntax>[]),
  ).parseLines(source.split(_lineEnding));
}

/// Any line ending, so a note pasted from a Windows machine still parses.
final RegExp _lineEnding = RegExp(r'\r\n|\r|\n');

/// A read-only rendering of one narrative section.
class ClinicalMarkdownView extends StatelessWidget {
  final String source;
  final TextStyle? baseStyle;

  /// Arabic notes need this set from the note's language. Left null it
  /// follows the ambient [Directionality].
  final TextDirection? textDirection;

  const ClinicalMarkdownView({
    super.key,
    required this.source,
    this.baseStyle,
    this.textDirection,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base =
        baseStyle ??
        theme.textTheme.bodyMedium ??
        const TextStyle(fontSize: 14);

    final builder = _MarkdownBuilder(theme: theme, base: base);
    final blocks = builder.blocks(_parse(source));

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: blocks,
    );

    // Clinicians copy out of notes constantly — a handover, a referral. A
    // disabled TextField gave them that for free; a widget tree has to ask.
    final selectable = SelectionArea(child: content);

    return textDirection == null
        ? selectable
        : Directionality(textDirection: textDirection!, child: selectable);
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
        case 'br':
          spans.add(const TextSpan(text: '\n'));
        default:
          // Same rule as blocks: draw it rather than drop it.
          spans.add(TextSpan(text: node.textContent, style: style));
      }
    }
    return spans;
  }
}
