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

/// Parses [source] into the document tree the renderers walk.
///
/// The extension set adds tables and task lists. It cannot *remove* anything:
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
      const md.UnorderedListWithCheckboxSyntax(),
      const md.OrderedListWithCheckboxSyntax(),
    ], const <md.InlineSyntax>[]),
  ).parseLines(source.split(_lineEnding));
}
