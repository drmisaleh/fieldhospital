import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/models/ward_board.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// Moves a patient in a bed to another bed, of their ward or another, or to
/// Overflow; shows where they have been (move_bed). Beds held by another
/// patient are not offered. Resolves true when the patient was moved.
Future<bool?> showMoveBedDialog(BuildContext context, ClinicalService admission) =>
    showAppDialog<bool>(
      context: context,
      builder: (_) => MoveBedDialog(admission: admission),
    );

/// Checks a booked admission in, now, into the bed chosen
/// (check_in_admission). Resolves true when the patient was checked in.
Future<bool?> showCheckInAdmissionDialog(BuildContext context, ClinicalService admission) =>
    showAppDialog<bool>(
      context: context,
      builder: (_) => MoveBedDialog(admission: admission, checkIn: true),
    );

class MoveBedDialog extends StatefulWidget {
  final ClinicalService admission;

  /// Checking a booked admission in, rather than moving a patient in a bed.
  final bool checkIn;

  const MoveBedDialog({super.key, required this.admission, this.checkIn = false});

  @override
  State<MoveBedDialog> createState() => _MoveBedDialogState();
}

class _MoveBedDialogState extends State<MoveBedDialog> {
  final PatientController _patients = Get.find<PatientController>();
  late final List<Ward> _wards = WardBoard.wardsOnBoard(_patients.wards);
  late String? _wardId =
      _wards.firstWhereOrNull(widget.admission.isOnWard)?.id ?? _wards.firstOrNull?.id;
  late String? _bed = WardBoard.normaliseBed(widget.admission.bedNumber);
  final TextEditingController _reason = TextEditingController();
  late final Stream<List<BedMove>> _moves =
      LiveFeeds.stream('Bed moves', () => Get.find<DatabaseService>().getBedMovesStream(widget.admission.id));
  bool _saving = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Ward? get _ward => _wards.firstWhereOrNull((w) => w.id == _wardId);

  String _wardName(String? id) =>
      _patients.wards.firstWhereOrNull((w) => w.id == id)?.name ?? 'No ward';

  String _bedLabel(String? bed) => bed == null
      ? 'no bed'
      : (bed == WardBoard.overflow ? 'Overflow' : 'bed $bed');

  Future<void> _save() async {
    final ward = _ward;
    if (ward == null) return;
    setState(() => _saving = true);
    try {
      if (widget.checkIn) {
        await _patients.checkInAdmission(encounterId: widget.admission.id, wardId: ward.id, bed: _bed);
      } else {
        await _patients.moveBed(
          encounterId: widget.admission.id,
          wardId: ward.id,
          bed: _bed,
          reason: _reason.text,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      // Said by PatientController.moveBed; the dialog stays open.
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ward = _ward;
    // Beds another patient holds are not offered.
    final held = ward == null
        ? const <int>{}
        : {
            for (final e in WardBoard.inWard(_patients.allEncounters, ward))
              if (e.id != widget.admission.id) ?WardBoard.bedOf(e),
          };
    final here = _wards.firstWhereOrNull(widget.admission.isOnWard);
    final unchanged = !widget.checkIn &&
        ward?.id == here?.id &&
        _bed == WardBoard.normaliseBed(widget.admission.bedNumber);

    return AppDialog(
      title: widget.checkIn ? 'Check in' : 'Move bed',
      subtitle: widget.checkIn
          ? 'Booked for ${DateFormat('d MMM, HH:mm').format(WardBoard.plannedFor(widget.admission))}; arrives now'
          : 'Now: ${here?.name ?? 'no ward'}, ${_bedLabel(WardBoard.normaliseBed(widget.admission.bedNumber))}',
      icon: LucideIcons.bedDouble,
      showClose: !_saving,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('move-bed-save'),
          onPressed: _saving || unchanged || ward == null ? null : _save,
          child: Text(widget.checkIn ? 'Check in' : 'Move'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            key: const Key('move-bed-ward'),
            initialValue: _wardId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Ward'),
            items: [
              for (final w in _wards) DropdownMenuItem(value: w.id, child: Text(w.name)),
            ],
            onChanged: (id) => setState(() {
              _wardId = id;
              _bed = null;
            }),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Bed', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (var n = 1; n <= (ward?.capacity ?? 0); n++)
                if (!held.contains(n))
                  ChoiceChip(
                    key: Key('move-bed-$n'),
                    label: Text('$n'),
                    selected: _bed == '$n',
                    onSelected: (_) => setState(() => _bed = '$n'),
                  ),
              ChoiceChip(
                key: const Key('move-bed-overflow'),
                avatar: Icon(LucideIcons.triangleAlert, size: AppDimensions.iconXs, color: colors.warning),
                label: const Text('Overflow'),
                selected: _bed == WardBoard.overflow,
                onSelected: (_) => setState(() => _bed = WardBoard.overflow),
              ),
              ChoiceChip(
                key: const Key('move-bed-none'),
                label: const Text('No bed yet'),
                selected: _bed == null,
                onSelected: (_) => setState(() => _bed = null),
              ),
            ],
          ),
          if (ward != null && held.length >= ward.capacity && ward.capacity > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text('Every bed on ${ward.name} is taken: Overflow holds no bed.', style: context.text.caption),
          ],
          if (!widget.checkIn) ...[
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('move-bed-reason'),
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Why (optional)'),
          ),
          ],
          const SizedBox(height: AppSpacing.md),
          StreamBuilder<List<BedMove>>(
            stream: _moves,
            builder: (context, snap) {
              final moves = snap.data ?? const <BedMove>[];
              if (moves.isEmpty) return const SizedBox.shrink();
              return AppInset(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Moves', style: context.text.label),
                    for (final m in moves.reversed)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          '${DateFormat('dd MMM, HH:mm').format(m.movedAt)} · '
                          '${_wardName(m.fromWardId)} ${_bedLabel(m.fromBed)} → '
                          '${_wardName(m.toWardId)} ${_bedLabel(m.toBed)} · ${m.movedByName}'
                          '${m.reason == null ? '' : ' · ${m.reason}'}',
                          style: context.text.bodySmall,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
