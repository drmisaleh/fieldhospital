import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart' show ServiceType;
import '../../../../data/models/presenting_complaint.dart';
import '../../../design_system/design_system.dart';

/// Picks why the patient came from the facility's list
/// (docs/presenting-complaints-design.md): search by name, term or code, or
/// browse by group; several complaints, the first the main one; a detail on
/// the main one ("L thigh, 2 h ago"); and free text for a complaint the list
/// does not have, so the desk is never held up by the list.
class PresentingComplaintPicker extends StatefulWidget {
  final PresentingComplaintCatalog catalog;
  final ServiceType service;
  final List<EncounterComplaint> value;
  final ValueChanged<List<EncounterComplaint>> onChanged;
  final bool enabled;

  const PresentingComplaintPicker({
    super.key,
    required this.catalog,
    required this.service,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  State<PresentingComplaintPicker> createState() =>
      _PresentingComplaintPickerState();
}

class _PresentingComplaintPickerState extends State<PresentingComplaintPicker> {
  final _search = TextEditingController();
  late final _detail = TextEditingController(text: _mainCoded?.detail ?? '');
  String _query = '';
  bool _browsing = false;

  /// How many matches show under the search box.
  static const _shown = 8;

  EncounterComplaint? get _mainCoded =>
      widget.value.isNotEmpty && widget.value.first.code != null
      ? widget.value.first
      : null;

  @override
  void dispose() {
    _search.dispose();
    _detail.dispose();
    super.dispose();
  }

  void _emit(List<EncounterComplaint> next) =>
      widget.onChanged(List.unmodifiable(next));

  void _add(EncounterComplaint c) {
    final next = [...widget.value];
    if (c.code != null && next.any((e) => e.code == c.code)) return;
    if (c.code == null &&
        next.any((e) => e.code == null && e.detail == c.detail))
      return;
    next.add(next.isEmpty && c.code != null ? c.withDetail(_detail.text) : c);
    _search.clear();
    setState(() {
      _query = '';
      _browsing = false;
    });
    _emit(next);
  }

  void _remove(int index) {
    final next = [...widget.value]..removeAt(index);
    // The detail belongs to the main complaint, whichever that now is.
    if (index == 0 && next.isNotEmpty && next.first.code != null) {
      next[0] = next.first.withDetail(_detail.text);
    }
    if (next.isEmpty || next.first.code == null) _detail.clear();
    _emit(next);
  }

  void _makeMain(int index) {
    final next = [...widget.value];
    final picked = next.removeAt(index);
    if (next.isNotEmpty && next.first.code != null)
      next[0] = next.first.withDetail(null);
    next.insert(
      0,
      picked.code == null ? picked : picked.withDetail(_detail.text),
    );
    _emit(next);
  }

  void _setDetail(String text) {
    if (_mainCoded == null) return;
    final next = [...widget.value];
    next[0] = next.first.withDetail(text);
    _emit(next);
  }

  String _labelOf(EncounterComplaint c) {
    if (c.code == null) return c.detail ?? '';
    return widget.catalog.byCode(c.code!)?.name ?? c.code!;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final matches = _query.trim().isEmpty
        ? const <PresentingComplaint>[]
        : widget.catalog.search(_query, widget.service).take(_shown).toList();
    final exact = matches.any(
      (c) => c.name.toLowerCase() == _query.trim().toLowerCase(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Presenting complaint', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        if (widget.value.isNotEmpty) ...[
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final (i, c) in widget.value.indexed)
                InputChip(
                  key: ValueKey('complaint-picked-${c.code ?? 'free-$i'}'),
                  avatar: Icon(
                    widget.catalog.byCode(c.code ?? '')?.confidential == true
                        ? LucideIcons.eyeOff
                        : (c.code == null
                              ? LucideIcons.pencilLine
                              : LucideIcons.messageSquareText),
                    size: AppDimensions.iconXs,
                  ),
                  label: Text(
                    i == 0 && widget.value.length > 1
                        ? 'Main · ${_labelOf(c)}'
                        : _labelOf(c),
                  ),
                  tooltip: i == 0 ? 'Main complaint' : 'Make main complaint',
                  onPressed: widget.enabled && i > 0
                      ? () => _makeMain(i)
                      : null,
                  onDeleted: widget.enabled ? () => _remove(i) : null,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (widget.enabled) ...[
          AppSearchField(
            key: const Key('complaint-picker-search'),
            controller: _search,
            hintText: widget.value.isEmpty
                ? 'Search complaints, e.g. gunshot, fever, GSW'
                : 'Add another complaint',
            onChanged: (v) => setState(() => _query = v),
            onSubmitted: (_) {
              if (matches.isNotEmpty) {
                _add(EncounterComplaint(code: matches.first.code));
              } else if (_query.trim().isNotEmpty) {
                _add(EncounterComplaint(detail: _query.trim()));
              }
            },
          ),
          if (_query.trim().isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: AppSpacing.xxs),
              decoration: BoxDecoration(
                border: Border.all(color: colors.border),
                borderRadius: AppRadius.insetAll,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final c in matches)
                    _ComplaintOption(
                      key: ValueKey('complaint-option-${c.code}'),
                      complaint: c,
                      onTap: () => _add(EncounterComplaint(code: c.code)),
                    ),
                  if (!exact)
                    ListTile(
                      key: const Key('complaint-option-free-text'),
                      dense: true,
                      leading: const Icon(
                        LucideIcons.pencilLine,
                        size: AppDimensions.iconSm,
                      ),
                      title: Text('Add "${_query.trim()}" as written'),
                      subtitle: matches.isEmpty
                          ? const Text('Not on the list')
                          : null,
                      onTap: () =>
                          _add(EncounterComplaint(detail: _query.trim())),
                    ),
                ],
              ),
            )
          else
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('complaint-picker-browse'),
                style: AppButtonStyles.dense(),
                icon: Icon(
                  _browsing ? LucideIcons.chevronUp : LucideIcons.listTree,
                  size: AppDimensions.iconXs,
                ),
                label: Text(_browsing ? 'Hide the list' : 'Browse the list'),
                onPressed: () => setState(() => _browsing = !_browsing),
              ),
            ),
          if (_browsing && _query.trim().isEmpty)
            for (final (group, rows) in PresentingComplaintCatalog.grouped(
              widget.catalog.offeredFor(widget.service),
            )) ...[
              Padding(
                padding: const EdgeInsets.only(
                  top: AppSpacing.sm,
                  bottom: AppSpacing.xxs,
                ),
                child: Text(group.toUpperCase(), style: context.text.overline),
              ),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final c in rows)
                    ActionChip(
                      key: ValueKey('complaint-browse-${c.code}'),
                      label: Text(c.name),
                      onPressed: () => _add(EncounterComplaint(code: c.code)),
                    ),
                ],
              ),
            ],
        ],
        if (_mainCoded != null) ...[
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: const Key('complaint-picker-detail'),
            controller: _detail,
            enabled: widget.enabled,
            textCapitalization: TextCapitalization.sentences,
            maxLines: null,
            decoration: InputDecoration(
              labelText: 'Details',
              hintText: 'Where, since when, e.g. L thigh, 2 h ago',
              helperText:
                  widget.catalog.byCode(_mainCoded!.code!)?.confidential == true
                  ? 'Kept on the chart only; boards show "Confidential complaint"'
                  : null,
              helperMaxLines: 2,
            ),
            onChanged: _setDetail,
          ),
        ],
      ],
    );
  }
}

/// One match under the search box: the name, its group, and an Arabic name
/// when the list has one.
class _ComplaintOption extends StatelessWidget {
  final PresentingComplaint complaint;
  final VoidCallback onTap;

  const _ComplaintOption({
    super.key,
    required this.complaint,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = complaint;
    return ListTile(
      dense: true,
      leading: Icon(
        c.confidential ? LucideIcons.eyeOff : LucideIcons.messageSquareText,
        size: AppDimensions.iconSm,
      ),
      title: Text(c.name),
      subtitle: Text(c.nameAr == null ? c.group : '${c.group}  ·  ${c.nameAr}'),
      onTap: onTap,
    );
  }
}

/// What the picked complaints bring to the chart, under the picker: the
/// modules they add, ticked and untickable, and the ones the clinician will
/// be offered.
class PresentingComplaintModules extends StatelessWidget {
  final ComplaintModules modules;

  /// The added modules the desk has unticked.
  final Set<ClinicalModule> unticked;
  final ValueChanged<Set<ClinicalModule>> onChanged;
  final bool enabled;

  const PresentingComplaintModules({
    super.key,
    required this.modules,
    required this.unticked,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    if (modules.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (modules.attach.isNotEmpty) ...[
          Text('Adds to the chart', style: context.text.label),
          const SizedBox(height: AppSpacing.xxs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final m in modules.attach)
                FilterChip(
                  key: ValueKey('complaint-adds-${m.wire}'),
                  avatar: Icon(
                    m.definition.icon,
                    size: AppDimensions.iconXs,
                    color: m.definition.accent,
                  ),
                  label: Text(m.definition.displayName),
                  selected: !unticked.contains(m),
                  onSelected: enabled
                      ? (on) => onChanged(
                          on ? ({...unticked}..remove(m)) : {...unticked, m},
                        )
                      : null,
                ),
            ],
          ),
        ],
        if (modules.offer.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'The clinician will be offered: '
            '${modules.offer.map((m) => m.definition.displayName).join(', ')}',
            key: const Key('complaint-offers'),
            style: context.text.helper,
          ),
        ],
      ],
    );
  }
}
