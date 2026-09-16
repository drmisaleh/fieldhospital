import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/blood_compatibility.dart';
import '../../../../data/models/blood_unit.dart';
import '../../../../data/services/database_service.dart';

// Recording a patient's ABO/RhD (docs/blood-bank-design.md §4.2). The
// two-sample rule is the control that catches a mislabelled tube, which is
// the commonest route to a fatal wrong-unit transfusion - the check at the
// bedside is the last barrier, not the first. So this is mostly about showing
// where a patient stands, and only secondarily about taking a result.

/// Where a patient's group stands, in a sentence and a colour.
class BloodGroupStanding {
  final String headline;
  final String detail;
  final Color colour;
  final bool isConfirmed;

  const BloodGroupStanding(
      this.headline, this.detail, this.colour, this.isConfirmed);

  factory BloodGroupStanding.of(List<BloodGroupResult> results) {
    if (results.isEmpty) {
      return const BloodGroupStanding(
        'No group on file',
        'Only O negative red cells or AB plasma may be issued until two '
            'agreeing samples are recorded.',
        Color(0xFFF59E0B),
        false,
      );
    }
    final confirmed = BloodCompatibility.confirm(results);
    if (confirmed != null) {
      return BloodGroupStanding(
        'Confirmed ${confirmed.groupLabel}',
        '${confirmed.determinations} agreeing samples'
            '${confirmed.antibodyScreenPositive ? " · antibody screen positive" : ""}.',
        const Color(0xFF059669),
        true,
      );
    }
    // Unconfirmed is either one tube used twice or a disagreement. The second
    // is the dangerous one, so it is named rather than lumped in with the
    // merely incomplete.
    final groups = {for (final r in results) '${r.abo.name}|${r.rh.name}'};
    if (groups.length > 1) {
      return const BloodGroupStanding(
        'Samples disagree',
        "One of these tubes is not this patient's. Regroup from a fresh draw "
            'before anything group-specific is issued.',
        Color(0xFFDC2626),
        false,
      );
    }
    final specimens = {
      for (final r in results) r.specimenId.trim().toLowerCase(),
    };
    return BloodGroupStanding(
      '${results.first.abo.label}${results.first.rh.sign} — not yet confirmed',
      specimens.length < 2
          ? 'A second, independently drawn sample is needed. Until then, only '
              'O negative red cells or AB plasma may be issued.'
          : 'Waiting on a second agreeing result.',
      const Color(0xFFF59E0B),
      false,
    );
  }
}

/// The standing, as a banner.
class BloodGroupBanner extends StatelessWidget {
  final List<BloodGroupResult> results;

  const BloodGroupBanner({super.key, required this.results});

  @override
  Widget build(BuildContext context) {
    final standing = BloodGroupStanding.of(results);
    return Container(
      key: Key(standing.isConfirmed ? 'bg-confirmed' : 'bg-unconfirmed'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: standing.colour.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: standing.colour.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            standing.isConfirmed
                ? LucideIcons.circleCheck
                : LucideIcons.triangleAlert,
            size: 16,
            color: standing.colour,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(standing.headline,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: standing.colour)),
                const SizedBox(height: 2),
                Text(standing.detail, style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Records one ABO/RhD determination against one specimen.
class RecordBloodGroupDialog extends StatefulWidget {
  final String patientId;
  final String patientName;

  const RecordBloodGroupDialog({
    super.key,
    required this.patientId,
    required this.patientName,
  });

  @override
  State<RecordBloodGroupDialog> createState() => _RecordBloodGroupDialogState();
}

class _RecordBloodGroupDialogState extends State<RecordBloodGroupDialog> {
  final _specimen = TextEditingController();
  final _specificity = TextEditingController();
  AboGroup _abo = AboGroup.o;
  RhD _rh = RhD.positive;
  bool _antibody = false;
  bool _saving = false;
  bool _loading = true;
  String? _error;
  List<BloodGroupResult> _results = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _specimen.dispose();
    _specificity.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final all = await Get.find<DatabaseService>().getBloodGroupsStream().first;
      if (!mounted) return;
      setState(() {
        _results = [
          for (final g in all)
            if (g.patientId == widget.patientId) g,
        ]..sort((a, b) => a.determinedAt.compareTo(b.determinedAt));
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final specimen = _specimen.text.trim();
    if (specimen.isEmpty) {
      setState(() => _error = 'Name the specimen this group came from.');
      return;
    }
    if (_antibody && _specificity.text.trim().isEmpty) {
      setState(() => _error = 'Name the antibody found.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Get.find<DatabaseService>().recordBloodGroup(
        patientId: widget.patientId,
        abo: _abo,
        rh: _rh,
        specimenId: specimen,
        antibodyScreenPositive: _antibody,
        antibodySpecificity: _antibody ? _specificity.text.trim() : null,
      );
      if (!mounted) return;
      _specimen.clear();
      setState(() => _saving = false);
      await _load();
      // Stay open otherwise: the second sample is usually recorded straight
      // after the first, and closing would hide the standing that changed.
      if (mounted && BloodGroupStanding.of(_results).isConfirmed) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$e'.replaceFirst('Bad state: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Blood group — ${widget.patientName}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: LinearProgressIndicator(),
                )
              else
                BloodGroupBanner(results: _results),
              if (_results.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('On file',
                    style:
                        TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                for (final r in _results)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '${r.groupLabel} · specimen ${r.specimenId} · '
                      '${DateFormat('dd MMM HH:mm').format(r.determinedAt)}'
                      '${r.antibodyScreenPositive ? " · ${r.antibodySpecificity}" : ""}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
              const Divider(height: 28),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<AboGroup>(
                    key: const Key('bg-abo'),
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
                    key: const Key('bg-rh'),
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
                key: const Key('bg-specimen'),
                controller: _specimen,
                decoration: InputDecoration(
                  labelText: 'Specimen *',
                  helperText: _results.isEmpty
                      ? 'The tube this result came from'
                      : 'Must be an independent draw, not the same tube again',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 6),
              CheckboxListTile(
                key: const Key('bg-antibody'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Antibody screen positive',
                    style: TextStyle(fontSize: 13)),
                value: _antibody,
                onChanged: (v) => setState(() => _antibody = v ?? false),
              ),
              if (_antibody)
                TextField(
                  key: const Key('bg-specificity'),
                  controller: _specificity,
                  decoration: const InputDecoration(
                      labelText: 'Specificity *',
                      hintText: 'e.g. anti-K',
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    key: const Key('bg-error'),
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
            child: const Text('Close')),
        FilledButton(
          key: const Key('bg-save'),
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Recording…' : 'Record this sample'),
        ),
      ],
    );
  }
}
