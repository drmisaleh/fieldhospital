import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../common/widgets/app_toast.dart';
import '../../../../../app/theme/app_theme.dart';

/// Categories of clinical note capabilities.
enum HelpCategory {
  all('All Features', LucideIcons.layoutGrid),
  smartTools('SmartTools', LucideIcons.sparkles),
  smartLists('SmartLists', LucideIcons.listCheck),
  markdown('Markdown', LucideIcons.type),
  workflow('Workflow', LucideIcons.workflow),
  shortcuts('Shortcuts', LucideIcons.keyboard);

  final String label;
  final IconData icon;
  const HelpCategory(this.label, this.icon);
}

/// An individual help entry showing what clinicians can do.
class HelpItem {
  final String id;
  final String title;
  final HelpCategory category;
  final String description;
  final String? syntax;
  final String? snippetToInsert;
  final String? explanation;
  final IconData icon;
  final Color accentColor;
  final List<String> tags;

  const HelpItem({
    required this.id,
    required this.title,
    required this.category,
    required this.description,
    this.syntax,
    this.snippetToInsert,
    this.explanation,
    required this.icon,
    this.accentColor = const Color(0xFF2563EB),
    this.tags = const [],
  });
}

/// Predefined catalog of all clinical documentation features and capabilities.
class ClinicalHelpCatalog {
  static const List<HelpItem> items = [
    // --- SMARTTOOLS ---
    HelpItem(
      id: 'dot_phrases',
      title: 'Expand Clinical Templates (Dot Phrases)',
      category: HelpCategory.smartTools,
      description:
          'Type a dot "." anywhere in the note to view and expand standard medical templates.',
      syntax: '.soap  or  .mci  or  .vitals  or  .discharge',
      snippetToInsert: '.soap',
      explanation:
          'Automatically replaces the trigger with the complete structured template and positions the cursor at the first picklist.',
      icon: LucideIcons.fileText,
      accentColor: Color(0xFF2563EB),
      tags: ['dot', 'phrase', 'soap', 'mci', 'template', 'catalog'],
    ),
    HelpItem(
      id: 'smart_links',
      title: 'Pull Live Patient Data (@ Tokens)',
      category: HelpCategory.smartTools,
      description:
          'Type "@" to pull real-time patient demographics, vitals, allergies, or medications directly from the chart.',
      syntax: '@name, @age, @gender, @mrn, @vitals, @allergies, @meds',
      snippetToInsert:
          '@name is a @age @gender with MRN @mrn.\nVitals: @vitals\nAllergies: @allergies',
      explanation:
          'No manual copy-pasting required; values update dynamically to reflect the latest charted data.',
      icon: LucideIcons.atSign,
      accentColor: Color(0xFF0D9488),
      tags: ['token', 'at', 'vitals', 'allergies', 'patient', 'live', 'data'],
    ),

    // --- SMARTLISTS ---
    HelpItem(
      id: 'smart_list_single',
      title: 'Single-Choice Picklists',
      category: HelpCategory.smartLists,
      description:
          'Create fast interactive choice menus delimited by pipe "|" characters inside curly braces.',
      syntax: '{Option 1|Option 2|Option 3}',
      snippetToInsert:
          'Lungs are {clear bilaterally|wheezing throughout|crackles at bases}.',
      explanation:
          'Tap or press 1–9 to pick an option. It replaces the bracket and automatically jumps to the next list.',
      icon: LucideIcons.listFilter,
      accentColor: Color(0xFFD97706),
      tags: ['list', 'picklist', 'choice', 'brackets', 'f2'],
    ),
    HelpItem(
      id: 'smart_list_multi',
      title: 'Multi-Select Lists with Grammar Joining',
      category: HelpCategory.smartLists,
      description:
          'Prefix with ";" to select multiple symptoms or findings with checkboxes.',
      syntax: '{;Fever|Cough|Chills|Dyspnea}',
      snippetToInsert:
          'Patient reports {;fever|chills|cough|shortness of breath|fatigue}.',
      explanation:
          'Selected items are naturally combined with Oxford comma grammar (e.g. "fever, cough, and dyspnea").',
      icon: LucideIcons.checkSquare,
      accentColor: Color(0xFF7C3AED),
      tags: ['multi', 'checkbox', 'grammar', 'symptoms', 'semicolon'],
    ),
    HelpItem(
      id: 'smart_list_defaults',
      title: 'Default Values & 1-Tap "Accept Normals"',
      category: HelpCategory.smartLists,
      description:
          'Mark standard normal findings with an asterisk "*". Batch-fill all normals with one click.',
      syntax: '{*Normal|Abnormal}  or  {default:Normal|Abnormal}',
      snippetToInsert:
          'Abdomen: {*soft, non-tender|tender|distended}.\nPupils: {*equal and reactive|sluggish|fixed}.',
      explanation:
          'The floating HUD displays an "Accept Normals" button to resolve all default findings simultaneously.',
      icon: LucideIcons.checkCheck,
      accentColor: Color(0xFF059669),
      tags: ['default', 'normals', 'batch', 'asterisk', 'hud'],
    ),
    HelpItem(
      id: 'smart_list_nested',
      title: 'Nested / Cascading Picklists',
      category: HelpCategory.smartLists,
      description:
          'Nest brackets inside an option to progressively drill down into specific sub-choices.',
      syntax: '{Pain {Mild|Moderate|Severe}|No pain}',
      snippetToInsert:
          'Patient reports {Pain: {Mild (1-3)|Moderate (4-6)|Severe (7-10)}|No pain}.',
      explanation:
          'Selecting the parent option expands the sub-choices inline for immediate refinement.',
      icon: LucideIcons.gitBranch,
      accentColor: Color(0xFFEA580C),
      tags: ['nested', 'sublist', 'drilldown', 'cascading'],
    ),

    // --- MARKDOWN FORMATTING ---
    HelpItem(
      id: 'md_headings',
      title: 'Section Headings & Top Outline Navigation',
      category: HelpCategory.markdown,
      description:
          'Use "### " or "## " to structure notes into clinical sections.',
      syntax: '### SUBJECTIVE\n### OBJECTIVE\n### ASSESSMENT\n### PLAN',
      snippetToInsert:
          '### SUBJECTIVE\nChief complaint and history of present illness.\n\n### OBJECTIVE\nPhysical exam findings.',
      explanation:
          'Headings automatically appear in the top navigation strip for quick jumping and drag-to-reorder.',
      icon: LucideIcons.heading,
      accentColor: Color(0xFF2563EB),
      tags: ['heading', 'section', 'h2', 'h3', 'outline', 'soap'],
    ),
    HelpItem(
      id: 'md_highlights',
      title: 'Safety Warnings & Highlight Tags',
      category: HelpCategory.markdown,
      description:
          'Surround text with "==" to highlight critical alerts, red flags, or severe allergies.',
      syntax: '==CRITICAL ALERT==',
      snippetToInsert: '==PENICILLIN ALLERGY - RISK OF ANAPHYLAXIS==',
      explanation:
          'Renders with a high-contrast yellow background in both editor and printed PDF.',
      icon: LucideIcons.highlighter,
      accentColor: Color(0xFFCA8A04),
      tags: ['highlight', 'allergy', 'alert', 'warning', 'danger'],
    ),
    HelpItem(
      id: 'md_tasks',
      title: 'Interactive Order & Task Checklists',
      category: HelpCategory.markdown,
      description:
          'Track pending orders, nursing interventions, or bedside tasks with checkable boxes.',
      syntax: '- [ ] Pending task\n- [x] Completed task',
      snippetToInsert:
          '- [ ] Send STAT type & crossmatch 2 units\n- [ ] 18G IV line right antecubital\n- [x] Administer Ceftriaxone 1g IV',
      explanation:
          'Clinicians can tap checkboxes directly in preview mode or print them as nursing checklists.',
      icon: LucideIcons.checkSquare2,
      accentColor: Color(0xFF16A34A),
      tags: ['task', 'todo', 'order', 'checklist', 'checkbox'],
    ),
    HelpItem(
      id: 'md_tables',
      title: 'Lab & Clinical Result Tables',
      category: HelpCategory.markdown,
      description:
          'Create clear clinical grids for lab panels, vitals series, or fluid balance.',
      syntax:
          '| Test | Result | Ref Range |\n|---|---|---|\n| Hb | 11.2 | 12-16 |',
      snippetToInsert:
          '| Lab Test | Value | Units | Reference |\n|---|---|---|---|\n| Hemoglobin | 11.4 | g/dL | 12.0 - 16.0 |\n| WBC | 14.8 | x10^9/L | 4.0 - 11.0 |\n| Platelets | 225 | x10^9/L | 150 - 450 |',
      explanation:
          'Neatly renders into bordered hospital data tables in preview and PDF exports.',
      icon: LucideIcons.table,
      accentColor: Color(0xFF0284C7),
      tags: ['table', 'lab', 'grid', 'values', 'results'],
    ),
    HelpItem(
      id: 'md_callouts',
      title: 'Handover & Clinical Alert Callouts',
      category: HelpCategory.markdown,
      description:
          'Prefix a line with "> " to create an accented callout block.',
      syntax: '> Important clinical notice or handover instruction',
      snippetToInsert:
          '> **Handover Alert:** Patient is NPO after midnight for scheduled OR debridement tomorrow at 08:00.',
      explanation:
          'Visual left accent border draws immediate attention during ward rounds and handovers.',
      icon: LucideIcons.quote,
      accentColor: Color(0xFF475569),
      tags: ['quote', 'callout', 'handover', 'alert', 'notice'],
    ),
    HelpItem(
      id: 'md_emphasis',
      title: 'Bold & Italic Formatting',
      category: HelpCategory.markdown,
      description:
          'Surround text with "**" for bold and "*" for italic emphasis.',
      syntax: '**bold text**  and  *italic text*',
      snippetToInsert:
          'Patient is **alert and oriented x 3**; *per family at bedside*.',
      explanation: 'Use keyboard shortcuts Cmd/Ctrl+B and Cmd/Ctrl+I directly on selected text.',
      icon: LucideIcons.bold,
      accentColor: Color(0xFF334155),
      tags: ['bold', 'italic', 'emphasis', 'style'],
    ),

    // --- WORKFLOW ---
    HelpItem(
      id: 'wf_reorder',
      title: 'Reorder Note Sections via Top Bar',
      category: HelpCategory.workflow,
      description:
          'Drag and drop section chips in the top navigation bar to rearrange paragraphs automatically.',
      explanation:
          'The editor automatically moves the section text and preamble without requiring manual copy/paste.',
      icon: LucideIcons.gripVertical,
      accentColor: Color(0xFF8B5CF6),
      tags: ['reorder', 'drag', 'sections', 'outline', 'organize'],
    ),
    HelpItem(
      id: 'wf_copy_forward',
      title: 'Copy Forward Previous Encounter Notes',
      category: HelpCategory.workflow,
      description:
          'Safely import findings from previous notes (H&E, triage, prior progress notes) into your current draft.',
      explanation:
          'Stale vitals and lab numbers are withheld for medical safety, and copied exams are highlighted for review.',
      icon: LucideIcons.copy,
      accentColor: Color(0xFF0284C7),
      tags: ['copy', 'forward', 'history', 'previous', 'encounter'],
    ),
    HelpItem(
      id: 'wf_preview_pdf',
      title: 'Live Preview & Official PDF Export',
      category: HelpCategory.workflow,
      description:
          'Toggle the Eye icon to view formatted markdown. Export to PDF with QR code verification and signature lines.',
      explanation:
          'Produces an official ICRC field hospital clinical note ready for archiving, printing, or handover.',
      icon: LucideIcons.printer,
      accentColor: Color(0xFF059669),
      tags: ['preview', 'pdf', 'export', 'print', 'qr'],
    ),
  ];
}

/// Keyboard shortcuts table entries.
class ShortcutEntry {
  final List<String> keys;
  final String action;
  final String context;

  const ShortcutEntry({
    required this.keys,
    required this.action,
    required this.context,
  });
}

const List<ShortcutEntry> kKeyboardShortcuts = [
  ShortcutEntry(
    keys: ['F2'],
    action: 'Jump to Next SmartList { }',
    context: 'Anywhere in note editor',
  ),
  ShortcutEntry(
    keys: ['Shift', 'F2'],
    action: 'Jump to Previous SmartList { }',
    context: 'Anywhere in note editor',
  ),
  ShortcutEntry(
    keys: ['1', '–', '9'],
    action: 'Instantly select option',
    context: 'When SmartList popover is open',
  ),
  ShortcutEntry(
    keys: ['Esc'],
    action: 'Dismiss popover or autocomplete',
    context: 'When popover or menu is open',
  ),
  ShortcutEntry(
    keys: ['Cmd / Ctrl', 'B'],
    action: 'Toggle Bold **text**',
    context: 'On selected text',
  ),
  ShortcutEntry(
    keys: ['Cmd / Ctrl', 'I'],
    action: 'Toggle Italic *text*',
    context: 'On selected text',
  ),
  ShortcutEntry(
    keys: ['.'],
    action: 'Trigger Dot Phrase autocomplete',
    context: 'Type dot at cursor',
  ),
  ShortcutEntry(
    keys: ['@'],
    action: 'Trigger SmartLink patient token menu',
    context: 'Type @ at cursor',
  ),
];

/// Modal guide dialog explaining what clinicians can do in the note composer.
class ClinicalNoteHelpDialog extends StatefulWidget {
  final ValueChanged<String>? onInsertSnippet;

  const ClinicalNoteHelpDialog({
    super.key,
    this.onInsertSnippet,
  });

  /// Opens the guide modal dialog.
  static Future<void> show({
    required BuildContext context,
    ValueChanged<String>? onInsertSnippet,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820, maxHeight: 800),
          child: ClinicalNoteHelpDialog(onInsertSnippet: onInsertSnippet),
        ),
      ),
    );
  }

  @override
  State<ClinicalNoteHelpDialog> createState() => _ClinicalNoteHelpDialogState();
}

class _ClinicalNoteHelpDialogState extends State<ClinicalNoteHelpDialog> {
  HelpCategory _selectedCategory = HelpCategory.all;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<HelpItem> get _filteredItems {
    final query = _searchQuery.trim().toLowerCase();
    return ClinicalHelpCatalog.items.where((item) {
      // Category filter
      if (_selectedCategory != HelpCategory.all &&
          item.category != _selectedCategory) {
        return false;
      }
      // Search filter
      if (query.isEmpty) return true;
      return item.title.toLowerCase().contains(query) ||
          item.description.toLowerCase().contains(query) ||
          (item.syntax?.toLowerCase().contains(query) ?? false) ||
          item.tags.any((t) => t.toLowerCase().contains(query));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final headerBg =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final borderColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 16),
            decoration: BoxDecoration(
              color: headerBg,
              border: Border(bottom: BorderSide(color: borderColor)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.action.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        LucideIcons.bookOpen,
                        color: AppTheme.action,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'What You Can Do in Clinical Notes',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Quick-reference guide for SmartTools, templates, picklists, and clinical formatting',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close guide',
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Search Bar
                TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  decoration: InputDecoration(
                    hintText: 'Search features, triggers (e.g. "vitals", "f2", "multi", "table")...',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.xCircle, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    filled: true,
                    fillColor: isDark
                        ? const Color(0xFF0F172A)
                        : Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: borderColor),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(
                        color: AppTheme.action,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Category Chips
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: HelpCategory.values.map((cat) {
                      final isSelected = _selectedCategory == cat;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          avatar: Icon(
                            cat.icon,
                            size: 13,
                            color: isSelected
                                ? Colors.white
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          label: Text(
                            cat.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  isSelected ? FontWeight.w600 : FontWeight.w500,
                              color: isSelected
                                  ? Colors.white
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                          selected: isSelected,
                          selectedColor: AppTheme.action,
                          backgroundColor: isDark
                              ? const Color(0xFF0F172A)
                              : Colors.white,
                          side: BorderSide(
                            color: isSelected
                                ? AppTheme.action
                                : borderColor,
                          ),
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setState(() => _selectedCategory = cat),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),

          // Content Area
          Expanded(
            child: _selectedCategory == HelpCategory.shortcuts &&
                    _searchQuery.isEmpty
                ? _buildShortcutsView(theme, isDark, borderColor)
                : _buildCardListView(theme, isDark, borderColor),
          ),
        ],
      ),
    );
  }

  Widget _buildCardListView(ThemeData theme, bool isDark, Color borderColor) {
    final items = _filteredItems;

    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.searchX,
              size: 40,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              'No features found for "$_searchQuery"',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Try searching for "vitals", "headings", "lists", or "defaults"',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = items[index];
        return _buildFeatureCard(item, theme, isDark, borderColor);
      },
    );
  }

  Widget _buildFeatureCard(
    HelpItem item,
    ThemeData theme,
    bool isDark,
    Color borderColor,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Title Row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: item.accentColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  item.icon,
                  size: 16,
                  color: item.accentColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              // Category tag
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  item.category.label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Description
          Text(
            item.description,
            style: TextStyle(
              fontSize: 13,
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.35,
            ),
          ),

          // Syntax Block (if present)
          if (item.syntax != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                ),
              ),
              child: Row(
                children: [
                  const Text(
                    'Syntax: ',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      item.syntax!,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Explanation / Behavior note
          if (item.explanation != null) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  LucideIcons.info,
                  size: 13,
                  color: AppTheme.actionBright,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.explanation!,
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ],
            ),
          ],

          // Action Buttons
          if (item.snippetToInsert != null || item.syntax != null) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Copy syntax
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.copy, size: 12),
                  label: const Text('Copy Syntax', style: TextStyle(fontSize: 11)),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                  onPressed: () {
                    final textToCopy = item.syntax ?? item.snippetToInsert ?? '';
                    Clipboard.setData(ClipboardData(text: textToCopy));
                    AppToast.success('Copied', 'Copied syntax to clipboard');
                  },
                ),
                if (widget.onInsertSnippet != null &&
                    item.snippetToInsert != null) ...[
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    icon: const Icon(LucideIcons.plusCircle, size: 12),
                    label: const Text(
                      'Insert into Note',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.action,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                    ),
                    onPressed: () {
                      widget.onInsertSnippet!(item.snippetToInsert!);
                      Navigator.of(context).pop();
                    },
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildShortcutsView(ThemeData theme, bool isDark, Color borderColor) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    LucideIcons.keyboard,
                    size: 18,
                    color: AppTheme.action,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Speed Shortcuts (Physical Keyboard & iPad)',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final sc in kKeyboardShortcuts) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      // Keys badges
                      Wrap(
                        spacing: 4,
                        children: sc.keys.map((k) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF475569)
                                    : const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Text(
                              k,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sc.action,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              sc.context,
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (sc != kKeyboardShortcuts.last)
                  Divider(height: 1, color: borderColor),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
