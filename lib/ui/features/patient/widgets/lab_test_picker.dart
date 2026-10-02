import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../design_system/design_system.dart';

/// One test the laboratory offers, as the picker lists it.
class LabTestOption {
  final String name;
  final String category;

  /// Processed at another laboratory, so slower to come back.
  final bool isSendOut;

  const LabTestOption({required this.name, required this.category, this.isSendOut = false});
}

/// Choosing the tests for a lab order: one search over the catalogue that
/// also adds a test it does not list, what is chosen so far (each removable),
/// and the catalogue a category at a time. It used to be every test in the
/// catalogue at once, in small print, with a separate field for a test not
/// listed whose choice then showed nowhere.
class LabTestPicker extends StatefulWidget {
  final List<LabTestOption> options;

  /// The tests chosen, catalogue or not, in the order they were chosen.
  final List<String> selected;

  /// Adds [name] when it is not chosen, removes it when it is.
  final ValueChanged<String> onToggle;

  const LabTestPicker({
    super.key,
    required this.options,
    required this.selected,
    required this.onToggle,
  });

  @override
  State<LabTestPicker> createState() => _LabTestPickerState();
}

class _LabTestPickerState extends State<LabTestPicker> {
  final _search = TextEditingController();
  String _query = '';

  /// The category shown; null for every test.
  String? _category;

  @override
  void initState() {
    super.initState();
    _category = _categories.firstOrNull;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The catalogue's categories, in the order it lists them.
  List<String> get _categories {
    final seen = <String>{};
    return [
      for (final o in widget.options)
        if (seen.add(o.category)) o.category,
    ];
  }

  bool _chosen(String name) => widget.selected.contains(name);

  /// A test not in the catalogue, from the search: added, and the search
  /// cleared for the next.
  void _addTyped() {
    final name = _query.trim();
    if (name.isEmpty) return;
    final listed = widget.options.where((o) => o.name.toLowerCase() == name.toLowerCase());
    final canonical = listed.isEmpty ? name : listed.first.name;
    if (!_chosen(canonical)) widget.onToggle(canonical);
    _search.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final hue = ActionCategory.laboratory.color;
    final q = _query.trim().toLowerCase();
    final searching = q.isNotEmpty;
    final matches = searching
        ? widget.options.where((o) => o.name.toLowerCase().contains(q)).toList()
        : widget.options.where((o) => _category == null || o.category == _category).toList();
    final exact = widget.options.any((o) => o.name.toLowerCase() == q);

    Widget testChip(LabTestOption o) {
      final chosen = _chosen(o.name);
      final chip = FilterChip(
        key: Key('lab-test-${o.name}'),
        avatar: o.isSendOut
            ? Icon(LucideIcons.truck, size: AppDimensions.iconXs, color: context.colors.warningStrong)
            : null,
        label: _ChipText(o.name),
        selected: chosen,
        color: AppChip.fill(context, selected: AppColors.tint(hue)),
        checkmarkColor: hue,
        side: chosen ? BorderSide(color: hue) : null,
        onSelected: (_) => widget.onToggle(o.name),
      );
      return o.isSendOut
          ? Tooltip(message: 'Send-out: processed at another laboratory', child: chip)
          : chip;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSearchField(
          key: const Key('lab-test-search'),
          controller: _search,
          hintText: 'Search tests, or type one not listed',
          onChanged: (v) => setState(() => _query = v),
          onSubmitted: (_) => _addTyped(),
        ),
        if (searching && !exact)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: TextButton.icon(
              key: const Key('lab-test-add-typed'),
              onPressed: _addTyped,
              icon: Icon(LucideIcons.plus, size: AppDimensions.iconSm, color: hue),
              label: Text('Add "${_query.trim()}" as a test', style: TextStyle(color: hue)),
            ),
          ),
        if (widget.selected.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text('Selected (${widget.selected.length})', style: text.label),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            key: const Key('lab-test-selected'),
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final name in widget.selected)
                InputChip(
                  key: Key('lab-selected-$name'),
                  label: _ChipText(name),
                  backgroundColor: AppColors.tint(hue),
                  side: BorderSide(color: AppColors.tintBorder(hue)),
                  deleteButtonTooltipMessage: 'Remove $name',
                  onDeleted: () => widget.onToggle(name),
                ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        if (!searching && _categories.length > 1) ...[
          // A category at a time, each saying how many of its tests are
          // chosen; All for the whole catalogue.
          Wrap(
            key: const Key('lab-test-categories'),
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final c in [..._categories, null])
                () {
                  final inIt = widget.options.where((o) => c == null || o.category == c);
                  final chosen = inIt.where((o) => _chosen(o.name)).length;
                  return ChoiceChip(
                    key: Key('lab-category-${c ?? 'all'}'),
                    label: _ChipText('${c ?? 'All'}${chosen > 0 ? ' · $chosen' : ''}'),
                    selected: _category == c,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _category = c),
                  );
                }(),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (searching && matches.isEmpty)
          Text('No test in the catalogue matches "${_query.trim()}".', style: text.bodySmall)
        else
          Wrap(
            key: const Key('lab-test-options'),
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [for (final o in matches) testChip(o)],
          ),
      ],
    );
  }
}

/// A chip's label that wraps rather than fading out: a chip keeps its label
/// to one line, and a test's name on a phone at a large text size needs more.
class _ChipText extends StatelessWidget {
  final String text;

  const _ChipText(this.text);

  @override
  Widget build(BuildContext context) =>
      Text(text, softWrap: true, maxLines: 3, overflow: TextOverflow.ellipsis);
}
