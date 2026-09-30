/// The one definition of what Markdown a clinical narrative is.
///
/// Three things read a note and they must agree: the editor styles it in
/// place, the reader renders it as widgets, and print turns it into a PDF. If
/// each built its own parser they would drift, and a note would mean one thing
/// on screen and another on the page a surgeon is holding.
library;

import 'package:markdown/markdown.dart' as md;

/// Any line ending, so a note pasted from a Windows machine still parses.
final RegExp _lineEnding = RegExp(r'\r\n|\r|\n');

/// The marks a narrative has beyond CommonMark, and what each is typed as:
/// `==highlight==`, `H~2~O` for a subscript, `m^2^` for a superscript.
///
/// The same flanking rule as emphasis: the opening mark must be followed by
/// something other than a space and the closing one preceded by it, so
/// `~5 mg` and `~10 mg` in one sentence stay two approximations rather than
/// becoming a subscript between them.
final List<md.InlineSyntax> clinicalInlineSyntaxes = [
  md.DelimiterSyntax(
    '=+',
    requiresDelimiterRun: true,
    allowIntraWord: true,
    startCharacter: '='.codeUnitAt(0),
    tags: [md.DelimiterTag('mark', 2)],
  ),
  md.DelimiterSyntax(
    '~+',
    requiresDelimiterRun: true,
    allowIntraWord: true,
    startCharacter: '~'.codeUnitAt(0),
    tags: [md.DelimiterTag('sub', 1)],
  ),
  md.DelimiterSyntax(
    r'\^+',
    requiresDelimiterRun: true,
    allowIntraWord: true,
    startCharacter: '^'.codeUnitAt(0),
    tags: [md.DelimiterTag('sup', 1)],
  ),
];

/// Parses [source] into the document tree the renderers walk.
///
/// The extension set adds tables, task lists, fenced code blocks and the
/// inline marks in [clinicalInlineSyntaxes]. Fences matter because they are
/// how a note carries a widget: a fence whose info string names one (see
/// `Fishbone`) is drawn by the reader and the PDF and shown as text by
/// everything else. It cannot *remove* anything:
/// the parser always applies a standard set that includes raw HTML blocks and
/// autolinks, and there is no subtract. So the narrative whitelist is not
/// enforced here — it is enforced by what each renderer agrees to draw, which
/// falls back to plain text rather than dropping a node.
///
/// A [md.Document] accumulates link reference definitions as it parses, so one
/// is built per call: one note's definitions must not leak into another's.
List<md.Node> parseClinicalMarkdown(String source) {
  return md.Document(
    encodeHtml: false,
    extensionSet: md.ExtensionSet(<md.BlockSyntax>[
      const md.TableSyntax(),
      const md.FencedCodeBlockSyntax(),
      const md.UnorderedListWithCheckboxSyntax(),
      const md.OrderedListWithCheckboxSyntax(),
    ], clinicalInlineSyntaxes),
  ).parseLines(source.split(_lineEnding));
}
