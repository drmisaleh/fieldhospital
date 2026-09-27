import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/patient_allergy.dart';
import '../../../../data/services/allergy_conflict_engine.dart';

/// One drug and the allergies it runs into.
class DrugConflicts {
  final String medicationName;
  final List<AllergyConflict> conflicts;

  const DrugConflicts(this.medicationName, this.conflicts);
}

/// Tells the clinician which allergies on the record the drugs run into,
/// why, and how sure the record is; and takes the reason to go ahead
/// (docs/allergy-design.md). Cancelling answers null and nothing is
/// prescribed or given.
///
/// One dialog for every drug being submitted, so a plan with three drugs
/// asks once. A hard stop needs a written reason; a warning takes one of
/// the usual reasons or a written one. Intolerances are shown, never asked
/// about: a list with nothing worse never opens this.
///
/// One prompt for both the prescriber and the nurse at the bedside, so the
/// two decisions read the same way on the trail.
abstract final class AllergyOverrideDialog {
  ///
  /// [prescriberReason], when giving a dose whose every conflict the
  /// prescriber already accepted: it is shown, and the nurse confirms
  /// without having to argue it again (the answer may then be empty).
  static Future<String?> show(
    BuildContext context, {
    required List<DrugConflicts> drugs,
    required bool administering,
    String? prescriberReason,
  }) =>
      showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _AllergyAlertDialog(
          drugs: drugs,
          administering: administering,
          prescriberReason: prescriberReason,
        ),
      );

  /// Whether [conflicts] need asking about at all.
  static bool needsAsking(Iterable<AllergyConflict> conflicts) =>
      conflicts.any((c) => c.tier != AllergyConflictTier.info);
}

class _AllergyAlertDialog extends StatefulWidget {
  final List<DrugConflicts> drugs;
  final bool administering;
  final String? prescriberReason;

  const _AllergyAlertDialog({required this.drugs, required this.administering, this.prescriberReason});

  @override
  State<_AllergyAlertDialog> createState() => _AllergyAlertDialogState();
}

class _AllergyAlertDialogState extends State<_AllergyAlertDialog> {
  static const _quickReasons = [
    'Tolerated it before without reaction',
    'Allergy history doubtful',
    'No suitable alternative; benefit outweighs risk',
    'Premedicated and monitored',
  ];

  final _reason = TextEditingController();
  String? _quick;
  String? _error;

  late final AllergyConflictTier? _worst =
      AllergyConflictEngine.worst(widget.drugs.expand((d) => d.conflicts));
  bool get _hardStop => _worst == AllergyConflictTier.hardStop;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  String get _composedReason => [
        if (_quick != null) _quick!,
        if (_reason.text.trim().isNotEmpty) _reason.text.trim(),
      ].join('. ');

  bool get _acknowledged => widget.prescriberReason != null;

  void _confirm() {
    final reason = _hardStop ? _reason.text.trim() : _composedReason;
    final problem =
        _acknowledged ? null : AllergyConflictEngine.overrideProblem(widget.drugs.expand((d) => d.conflicts), reason);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    Navigator.of(context).pop(reason);
  }

  Color _tierColor(AllergyConflictTier t) => switch (t) {
        AllergyConflictTier.hardStop => const Color(0xFFDC2626),
        AllergyConflictTier.warning => const Color(0xFFD97706),
        AllergyConflictTier.info => const Color(0xFF64748B),
      };

  Widget _conflict(AllergyConflict c) {
    final color = _tierColor(c.tier);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                c.substance,
                style: TextStyle(fontWeight: FontWeight.bold, color: color),
              ),
              if (c.reactions.isNotEmpty)
                Text(
                  c.reactions.map((r) => r.displayName.toLowerCase()).join(', '),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: c.reactions.any((r) => r.isSevere) ? FontWeight.bold : null,
                  ),
                ),
              _tag(c.tier.displayName.toUpperCase(), color, solid: c.tier == AllergyConflictTier.hardStop),
              if (c.unverified) _tag('UNVERIFIED', const Color(0xFF64748B)),
            ],
          ),
          const SizedBox(height: 4),
          Text(c.explanation, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  Widget _tag(String text, Color color, {bool solid = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: solid ? color : color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          text,
          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: solid ? Colors.white : color),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final color = _tierColor(_worst ?? AllergyConflictTier.warning);
    final drugs = widget.drugs.where((d) => d.conflicts.isNotEmpty).toList();
    final anaphylaxis = drugs.any((d) => d.conflicts.any((c) => c.reactions.contains(AllergyReaction.anaphylaxis)));
    final unverifiedOnly = drugs.every((d) => d.conflicts.every((c) => c.unverified));
    return AlertDialog(
      key: const Key('allergy-override-dialog'),
      title: Row(
        children: [
          Icon(LucideIcons.shieldAlert, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(_hardStop ? 'Documented severe allergy' : 'Allergy warning')),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final d in drugs) ...[
                Text(
                  '${d.medicationName} runs into the allergy record:',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                for (final c in d.conflicts) _conflict(c),
                const SizedBox(height: 6),
              ],
              if (anaphylaxis)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Anaphylaxis is documented. If the record is wrong, correct it on the patient '
                    'before going on.',
                    style: TextStyle(fontSize: 12, color: Color(0xFFDC2626)),
                  ),
                ),
              if (unverifiedOnly)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Nobody has confirmed these entries yet. Ask the patient; unverified is not the same as wrong.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              if (_acknowledged) ...[
                Container(
                  key: const Key('allergy-prescriber-reason'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Prescribed despite this: "${widget.prescriberReason}". Check the patient and confirm; '
                    'a note of your own is optional.',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(height: 12),
              ] else
                Text(
                  widget.administering
                      ? 'Giving this dose needs a reason. It is recorded on the MAR and the order\'s audit trail.'
                      : 'Going ahead needs a reason. It is recorded on the order\'s audit trail.',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              const SizedBox(height: 12),
              if (!_hardStop && !_acknowledged) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in _quickReasons)
                      ChoiceChip(
                        label: Text(r, style: const TextStyle(fontSize: 12)),
                        selected: _quick == r,
                        onSelected: (on) => setState(() {
                          _quick = on ? r : null;
                          _error = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                key: const Key('allergy-override-reason'),
                controller: _reason,
                autofocus: _hardStop,
                maxLines: 2,
                onChanged: (_) => setState(() => _error = null),
                decoration: InputDecoration(
                  labelText: _acknowledged
                      ? 'Note (optional)'
                      : _hardStop
                          ? 'Reason *'
                          : 'Reason (or pick one above)',
                  hintText: 'e.g. Tolerated amoxicillin in 2025; recorded reaction was a rash; no alternative',
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('allergy-override-cancel'),
          onPressed: () => Navigator.of(context).pop(null),
          child: Text(widget.administering ? 'Cancel — Do Not Give' : 'Cancel — Do Not Prescribe'),
        ),
        ElevatedButton(
          key: const Key('allergy-override-confirm'),
          style: ElevatedButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
          onPressed: _confirm,
          child: Text(_acknowledged
              ? 'Confirm & Give'
              : widget.administering
                  ? 'Give Anyway & Record'
                  : 'Prescribe Anyway & Record'),
        ),
      ],
    );
  }
}
