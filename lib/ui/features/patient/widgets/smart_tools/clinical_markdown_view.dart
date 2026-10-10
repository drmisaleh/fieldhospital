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
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;

import '../../../../../data/models/patient.dart';
import '../../../../../data/models/smart_tools/fishbone.dart';
import '../../../../../data/models/smart_tools/note_snapshot.dart';
import '../../../../../data/services/smart_tools/clinical_markdown_parser.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../controllers/patient_controller.dart';
import '../allergies/patient_allergy_panel.dart';
import 'fishbone_widget.dart';
import 'note_snapshot_widget.dart';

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

  /// Optional patient to manage allergies for. If null, resolved via [PatientScope].
  final Patient? patient;

  /// Optional encounter ID.
  final String? encounterId;

  /// Callback to open the allergies record form. If null, opens [showAllergyRecord] automatically.
  final Future<void> Function()? onUpdateAllergies;

  /// Callback to sync allergies into the active note draft. If provided, shows "Sync to Note" button.
  final VoidCallback? onSyncAllergies;

  /// Callback when allergies form is closed.
  final VoidCallback? onAllergiesUpdated;

  const ClinicalMarkdownView({
    super.key,
    required this.source,
    this.baseStyle,
    this.textDirection,
    this.collapsibleSections = false,
    this.patient,
    this.encounterId,
    this.onUpdateAllergies,
    this.onSyncAllergies,
    this.onAllergiesUpdated,
  });

  /// Resolves the semantic category accent color and icon for a section heading.
  static ({Color color, IconData icon}) getHeadingMeta(
    String title,
    bool isDark,
  ) {
    final norm = title.trim().toLowerCase();

    // Allergies
    if (norm.contains('allerg')) {
      return (color: const Color(0xFFEF4444), icon: LucideIcons.shieldAlert);
    }
    // Subjective / History / CC / HPI
    if (RegExp(
      r'\b(subjective|chief complaint|cc|hpi|history|pmh|symptom|symptoms|complaint|social|family|interval)\b',
    ).hasMatch(norm)) {
      return (
        color: const Color(0xFF0D9488),
        icon: norm.contains('history') || norm.contains('interval')
            ? LucideIcons.history
            : LucideIcons.messageSquare,
      );
    }
    // Objective / Exam / Vitals / Systems / ROS
    if (RegExp(
      r'\b(objective|physical|exam|examination|pe|vital|vitals|ros|system|systems|appearance|findings)\b',
    ).hasMatch(norm)) {
      return (
        color: const Color(0xFFD97706),
        icon: norm.contains('vital')
            ? LucideIcons.activity
            : LucideIcons.stethoscope,
      );
    }
    // Investigations / Labs / Imaging / Diagnostics
    if (RegExp(
      r'\b(investigation|investigations|lab|labs|imaging|x-ray|radiology|ct|mri|ultrasound|test|blood|diagnostic)\b',
    ).hasMatch(norm)) {
      return (color: const Color(0xFF0284C7), icon: LucideIcons.flaskConical);
    }
    // Assessment / Impression / Diagnosis / DDx
    if (RegExp(
      r'\b(assessment|impression|diagnosis|ddx|evaluation|summary|status)\b',
    ).hasMatch(norm)) {
      return (color: const Color(0xFF6366F1), icon: LucideIcons.brain);
    }
    // Plan / Orders / Disposition / Recommendations
    if (RegExp(
      r'\b(plan|order|orders|treatment|management|disposition|admission|discharge|recommendation|recommendations|follow-up)\b',
    ).hasMatch(norm)) {
      return (color: const Color(0xFF10B981), icon: LucideIcons.clipboardCheck);
    }
    // Medications / Rx
    if (RegExp(
      r'\b(medication|medications|meds|rx|prescriptions|drug|drugs)\b',
    ).hasMatch(norm)) {
      return (color: const Color(0xFF8B5CF6), icon: LucideIcons.pill);
    }
    // Nursing / Handover / Lines / Drains / Care / Wounds
    if (RegExp(
      r'\b(nurse|nursing|shift|care|handover|wound|dressing|lines|drains|drain)\b',
    ).hasMatch(norm)) {
      return (color: const Color(0xFFF43F5E), icon: LucideIcons.heartPulse);
    }
    // Consultation
    if (RegExp(
      r'\b(consult|consultation|specialist|referral)\b',
    ).hasMatch(norm)) {
      return (color: const Color(0xFF0284C7), icon: LucideIcons.userCheck);
    }
    // Procedures / Surgery
    if (RegExp(
      r'\b(procedure|procedures|operation|operative|surgery|surgical)\b',
    ).hasMatch(norm)) {
      return (color: const Color(0xFFEC4899), icon: LucideIcons.activity);
    }

    // Default / Custom heading
    return (
      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
      icon: LucideIcons.fileText,
    );
  }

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

  bool _isAllergiesHeader(String rawTitle) {
    final norm = rawTitle.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    return norm == 'allergies' || norm == 'allergy' || norm == 'knownallergies';
  }

  Widget _buildAllergiesActions(ThemeData theme, bool isDark) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          key: const Key('btn-header-update-allergies'),
          onTap: () => _handleOpenAllergies(context),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFFD97706).withValues(alpha: 0.2)
                  : const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: const Color(0xFFD97706).withValues(alpha: 0.5),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  LucideIcons.shieldAlert,
                  size: 13,
                  color: Color(0xFFD97706),
                ),
                const SizedBox(width: 4),
                Text(
                  'Update Allergies',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFFFCD34D)
                        : const Color(0xFFB45309),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.onSyncAllergies != null) ...[
          const SizedBox(width: 6),
          InkWell(
            key: const Key('btn-header-sync-allergies'),
            onTap: widget.onSyncAllergies,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0D9488).withValues(alpha: 0.2)
                    : const Color(0xFFCCFBF1),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.5),
                  width: 1,
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.refreshCw,
                    size: 12,
                    color: Color(0xFF0D9488),
                  ),
                  SizedBox(width: 4),
                  Text(
                    'Sync to Note',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0D9488),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _handleOpenAllergies(BuildContext context) async {
    if (widget.onUpdateAllergies != null) {
      await widget.onUpdateAllergies!();
      return;
    }

    Patient? patient = widget.patient;
    String? encId = widget.encounterId;

    if (patient == null && context.mounted) {
      try {
        final session = PatientScope.sessionOrFocused(context);
        patient = session.selectedPatient.value;
      } catch (_) {}
    }

    if (patient == null && context.mounted) {
      if (Get.isRegistered<PatientController>()) {
        patient = Get.find<PatientController>().selectedPatient.value;
      }
    }

    if (patient != null && context.mounted) {
      await showAllergyRecord(context, patient, encounterId: encId);
      if (context.mounted) {
        widget.onAllergiesUpdated?.call();
        widget.onSyncAllergies?.call();
      }
    }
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
    final meta = ClinicalMarkdownView.getHeadingMeta(title, isDark);
    return Container(
      margin: const EdgeInsets.only(top: 10, bottom: 4),
      decoration: BoxDecoration(
        color: meta.color.withValues(alpha: isDark ? 0.12 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: meta.color.withValues(alpha: isDark ? 0.28 : 0.2),
          width: 0.8,
        ),
      ),
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              AnimatedRotation(
                turns: isCollapsed ? 0.0 : 0.25,
                duration: const Duration(milliseconds: 150),
                child: Icon(
                  LucideIcons.chevronRight,
                  size: 14,
                  color: meta.color,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.all(3.5),
                decoration: BoxDecoration(
                  color: meta.color.withValues(alpha: isDark ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(meta.icon, size: 13, color: meta.color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: base.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: (base.fontSize ?? 14) * 1.05,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
              if (_isAllergiesHeader(title)) ...[
                const SizedBox(width: 8),
                _buildAllergiesActions(theme, isDark),
              ],
              if (isCollapsed) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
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
      onHeaderActions: (title) => _isAllergiesHeader(title)
          ? _buildAllergiesActions(theme, isDark)
          : null,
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

      final headingSectionsCount = sections
          .where((s) => s.heading != null)
          .length;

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
  final Widget? Function(String title)? onHeaderActions;

  _MarkdownBuilder({
    required this.theme,
    required this.base,
    this.onHeaderActions,
  });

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
        final level = int.parse(node.tag.substring(1));
        final title = node.textContent.trim();
        final actions = onHeaderActions?.call(title);
        final isDark = theme.brightness == Brightness.dark;
        final meta = ClinicalMarkdownView.getHeadingMeta(title, isDark);

        final headingTitleWidget = Text(
          title,
          style: base.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: (base.fontSize ?? 13) * 1.05,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
            letterSpacing: 0.2,
          ),
        );

        return Container(
          margin: EdgeInsets.only(top: level == 1 ? 16 : 12, bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: meta.color.withValues(alpha: isDark ? 0.12 : 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: meta.color.withValues(alpha: isDark ? 0.28 : 0.2),
              width: 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3.5),
                decoration: BoxDecoration(
                  color: meta.color.withValues(alpha: isDark ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(meta.icon, size: 13, color: meta.color),
              ),
              const SizedBox(width: 8),
              Expanded(child: headingTitleWidget),
              ?actions,
            ],
          ),
        );

      case 'h3':
        final title = node.textContent.trim();
        final isDark = theme.brightness == Brightness.dark;
        final meta = ClinicalMarkdownView.getHeadingMeta(title, isDark);
        return Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 3,
                height: 14,
                decoration: BoxDecoration(
                  color: meta.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: base.copyWith(
                    fontSize: (base.fontSize ?? 13) * 1.0,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFFE2E8F0)
                        : const Color(0xFF1E293B),
                  ),
                ),
              ),
            ],
          ),
        );

      case 'h4':
      case 'h5':
      case 'h6':
        final level = int.parse(node.tag.substring(1));
        final actions = onHeaderActions?.call(node.textContent);
        final headingText = Text.rich(
          TextSpan(children: _inline(node.children, _headingStyle(level))),
        );
        return Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 4),
          child: actions != null
              ? Row(
                  children: [
                    Expanded(child: headingText),
                    const SizedBox(width: 8),
                    actions,
                  ],
                )
              : headingText,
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
        // A fence whose info string names a widget draws as that widget;
        // any other fence, or a fishbone body that cannot be read, stays
        // the monospaced text the note actually holds.
        final fishbone = Fishbone.fromCodeBlock(node);
        if (fishbone != null) {
          return FishboneWidget(fishbone: fishbone, base: base);
        }
        final snapshot = NoteSnapshot.fromCodeBlock(node);
        if (snapshot != null) {
          return NoteSnapshotWidget(snapshot: snapshot, base: base);
        }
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
