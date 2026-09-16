import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/blood_donor.dart';
import '../../../../data/models/blood_unit.dart';
import '../../../../data/services/database_service.dart';

// The walking donor panel. In most deployments this is the real supply, so
// the question it has to answer fast is "who can I call for O negative right
// now" - not "show me a table of everyone".

String _plainError(Object e) => '$e'.replaceFirst('Bad state: ', '');

/// The panel, grouped by what each donor is, with a call-out filter.
class DonorPanel extends StatefulWidget {
  final List<BloodDonor> donors;

  /// Called when something changed, so the portal can say so.
  final void Function(String message, {bool isError}) onSaid;

  const DonorPanel({super.key, required this.donors, required this.onSaid});

  @override
  State<DonorPanel> createState() => _DonorPanelState();
}

class _DonorPanelState extends State<DonorPanel> {
  /// When set, the panel is narrowed to donors who could give red cells to
  /// someone of this group.
  AboGroup? _needAbo;
  RhD? _needRh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final now = DateTime.now();

    final callingFor = _needAbo != null && _needRh != null;
    final shown = callingFor
        ? DonorCallOut.forRedCells(widget.donors,
            recipientAbo: _needAbo!, recipientRh: _needRh!, now: now)
        : widget.donors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(
            child: Text('Walking donor panel',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold)),
          ),
          FilledButton.icon(
            key: const Key('dp-add'),
            onPressed: () => _editDonor(null),
            icon: const Icon(LucideIcons.userPlus, size: 16),
            label: const Text('Add a donor'),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          callingFor
              ? 'Who can give red cells to ${_needAbo!.label}${_needRh!.sign} '
                  'right now. Universal donors are listed last: worth keeping '
                  'for the patient whose group nobody knows yet.'
              : 'Everyone on the panel. Deferrals and the 90-day gap are '
                  'worked out from the record, never stored.',
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 12),
        _callOutBar(isDark),
        const SizedBox(height: 12),
        if (widget.donors.isEmpty)
          _empty(isDark, 'No donors on the panel',
              'Add the people who can be called in.')
        else if (shown.isEmpty)
          _empty(isDark, 'Nobody can be called for that group',
              'Everyone compatible is resting or deferred.')
        else
          Column(
            children: [
              for (final d in shown) _donorRow(theme, isDark, d, now),
            ],
          ),
      ],
    );
  }

  Widget _callOutBar(bool isDark) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('Call out for:', style: TextStyle(fontSize: 12)),
        for (final abo in AboGroup.values)
          for (final rh in RhD.values)
            ChoiceChip(
              key: Key('dp-need-${abo.name}-${rh.name}'),
              selected: _needAbo == abo && _needRh == rh,
              label: Text('${abo.label}${rh.sign}',
                  style: const TextStyle(fontSize: 12)),
              onSelected: (selected) => setState(() {
                _needAbo = selected ? abo : null;
                _needRh = selected ? rh : null;
              }),
            ),
        if (_needAbo != null)
          TextButton(
            key: const Key('dp-clear-need'),
            onPressed: () => setState(() {
              _needAbo = null;
              _needRh = null;
            }),
            child: const Text('Show everyone'),
          ),
      ],
    );
  }

  Widget _donorRow(ThemeData theme, bool isDark, BloodDonor d, DateTime now) {
    final blocked = d.ineligibilityAt(now);
    return Container(
      key: Key('dp-donor-${d.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFB91C1C).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(d.groupLabel,
                style: const TextStyle(
                    color: Color(0xFFB91C1C),
                    fontWeight: FontWeight.bold,
                    fontSize: 13)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.name,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                Text(
                  blocked ??
                      (d.lastDonatedAt == null
                          ? 'Available · has not given before'
                          : 'Available · last gave '
                              '${DateFormat('dd MMM yyyy').format(d.lastDonatedAt!)}'),
                  style: TextStyle(
                    fontSize: 12,
                    color: blocked == null
                        ? const Color(0xFF059669)
                        : const Color(0xFFB45309),
                  ),
                ),
                if (d.contact != null && d.contact!.isNotEmpty)
                  Text(d.contact!,
                      style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
          ),
          if (blocked == null)
            TextButton(
              key: Key('dp-collect-${d.id}'),
              onPressed: () => _recordDonation(d),
              child: const Text('Record a donation'),
            ),
          IconButton(
            key: Key('dp-edit-${d.id}'),
            tooltip: 'Edit',
            icon: const Icon(LucideIcons.pencil, size: 16),
            onPressed: () => _editDonor(d),
          ),
        ],
      ),
    );
  }

  Widget _empty(bool isDark, String title, String subtitle) => Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(children: [
          const Icon(LucideIcons.users, size: 32, color: Colors.grey),
          const SizedBox(height: 10),
          Text(title,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 4),
          Text(subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey, fontSize: 13)),
        ]),
      );

  Future<void> _editDonor(BloodDonor? existing) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => DonorDialog(donor: existing),
    );
    if (saved == true) {
      widget.onSaid(existing == null
          ? 'Donor added to the panel.'
          : 'Donor updated.');
    }
  }

  Future<void> _recordDonation(BloodDonor d) async {
    try {
      await Get.find<DatabaseService>()
          .recordBloodDonation(donorId: d.id, volumeMl: 450);
      widget.onSaid(
          '${d.name} has given. They come back onto the panel in 90 days.');
    } catch (e) {
      widget.onSaid(_plainError(e), isError: true);
    }
  }
}

/// Adds a donor, or edits one — including deferring them.
class DonorDialog extends StatefulWidget {
  final BloodDonor? donor;

  const DonorDialog({super.key, this.donor});

  @override
  State<DonorDialog> createState() => _DonorDialogState();
}

class _DonorDialogState extends State<DonorDialog> {
  late final _name = TextEditingController(text: widget.donor?.name ?? '');
  late final _contact =
      TextEditingController(text: widget.donor?.contact ?? '');
  late final _reason =
      TextEditingController(text: widget.donor?.deferralReason ?? '');
  late AboGroup _abo = widget.donor?.abo ?? AboGroup.o;
  late RhD _rh = widget.donor?.rh ?? RhD.negative;
  late bool _deferred = widget.donor?.isDeferred ?? false;
  late DateTime? _until = widget.donor?.deferredUntil;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = "Enter the donor's name.");
      return;
    }
    if (_deferred && _reason.text.trim().isEmpty) {
      setState(() => _error = 'Say why the donor is deferred.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Get.find<DatabaseService>().saveBloodDonor(BloodDonor(
        id: widget.donor?.id ?? '',
        name: _name.text.trim(),
        abo: _abo,
        rh: _rh,
        contact: _contact.text.trim().isEmpty ? null : _contact.text.trim(),
        isDeferred: _deferred,
        deferralReason: _deferred ? _reason.text.trim() : null,
        deferredUntil: _deferred ? _until : null,
        lastDonatedAt: widget.donor?.lastDonatedAt,
      ));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _plainError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.donor == null ? 'Add a donor' : 'Edit donor'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('dp-name'),
                controller: _name,
                decoration: const InputDecoration(
                    labelText: 'Name *',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<AboGroup>(
                    key: const Key('dp-abo'),
                    initialValue: _abo,
                    decoration: const InputDecoration(
                        labelText: 'ABO',
                        border: OutlineInputBorder(),
                        isDense: true),
                    items: [
                      for (final g in AboGroup.values)
                        DropdownMenuItem(value: g, child: Text(g.label)),
                    ],
                    onChanged: (v) => setState(() => _abo = v ?? _abo),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DropdownButtonFormField<RhD>(
                    key: const Key('dp-rh'),
                    initialValue: _rh,
                    isExpanded: true,
                    decoration: const InputDecoration(
                        labelText: 'RhD',
                        border: OutlineInputBorder(),
                        isDense: true),
                    items: [
                      for (final r in RhD.values)
                        DropdownMenuItem(
                            value: r,
                            child: Text(r.displayName,
                                overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _rh = v ?? _rh),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              TextField(
                key: const Key('dp-contact'),
                controller: _contact,
                decoration: const InputDecoration(
                    labelText: 'Contact',
                    helperText: 'How to reach them for a call-out',
                    border: OutlineInputBorder(),
                    isDense: true),
              ),
              const SizedBox(height: 6),
              CheckboxListTile(
                key: const Key('dp-deferred'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Deferred', style: TextStyle(fontSize: 13)),
                subtitle: const Text(
                  'Leave the date empty for a permanent deferral',
                  style: TextStyle(fontSize: 11),
                ),
                value: _deferred,
                onChanged: (v) => setState(() => _deferred = v ?? false),
              ),
              if (_deferred) ...[
                TextField(
                  key: const Key('dp-reason'),
                  controller: _reason,
                  decoration: const InputDecoration(
                      labelText: 'Why *',
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: Text(
                      _until == null
                          ? 'Permanent'
                          : 'Until ${DateFormat('dd MMM yyyy').format(_until!)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  TextButton(
                    key: const Key('dp-until'),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate:
                            _until ?? DateTime.now().add(const Duration(days: 30)),
                        firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 3650)),
                      );
                      if (picked != null) setState(() => _until = picked);
                    },
                    child: const Text('Set a date'),
                  ),
                  if (_until != null)
                    TextButton(
                      onPressed: () => setState(() => _until = null),
                      child: const Text('Make permanent'),
                    ),
                ]),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    key: const Key('dp-error'),
                    style:
                        const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Cancel')),
        FilledButton(
          key: const Key('dp-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
    );
  }
}
