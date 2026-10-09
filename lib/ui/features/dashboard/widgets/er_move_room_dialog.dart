import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/care_unit_routing.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/er_room.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../patient/controllers/patient_controller.dart';
import 'care_unit_pickers.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// Moves an open ER visit to another room, or to none, and shows where it
/// has been (move_er_room). [suggestedRoomId] and [reason] start the form,
/// as after a re-triage. Resolves true when the patient was moved.
Future<bool?> showErMoveRoomDialog(
  BuildContext context,
  ClinicalService visit, {
  String? suggestedRoomId,
  String? reason,
}) =>
    showAppDialog<bool>(
      context: context,
      builder: (_) => ErMoveRoomDialog(
        visit: visit,
        suggestedRoomId: suggestedRoomId,
        reason: reason,
      ),
    );

class ErMoveRoomDialog extends StatefulWidget {
  final ClinicalService visit;
  final String? suggestedRoomId;
  final String? reason;

  const ErMoveRoomDialog({
    super.key,
    required this.visit,
    this.suggestedRoomId,
    this.reason,
  });

  @override
  State<ErMoveRoomDialog> createState() => _ErMoveRoomDialogState();
}

class _ErMoveRoomDialogState extends State<ErMoveRoomDialog> {
  final PatientController _patients = Get.find<PatientController>();
  late String? _roomId = widget.suggestedRoomId ?? widget.visit.erRoomId;
  late final TextEditingController _reason = TextEditingController(text: widget.reason ?? '');
  late final Stream<List<ErRoomMove>> _moves =
      LiveFeeds.stream('ER room moves', () => Get.find<DatabaseService>().getErRoomMovesStream(widget.visit.id));
  bool _saving = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  String _roomName(String? id) =>
      id == null ? 'Not assigned' : (_patients.erRooms.firstWhereOrNull((r) => r.id == id)?.name ?? 'A closed room');

  Future<void> _save({bool allowFull = false}) async {
    setState(() => _saving = true);
    try {
      await _patients.moveErRoom(
        encounterId: widget.visit.id,
        roomId: _roomId,
        reason: _reason.text,
        allowFull: allowFull,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ErRoomFull catch (full) {
      if (!mounted) return;
      setState(() => _saving = false);
      final anyway = await showAppDialog<bool>(
        context: context,
        builder: (ctx) => AppDialog(
          title: 'Room full',
          icon: LucideIcons.triangleAlert,
          color: ctx.colors.warning,
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
            FilledButton(
              key: const Key('er-move-anyway'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Move anyway'),
            ),
          ],
          child: Text(
            '${full.message} Move the patient there anyway, over its places?',
            style: ctx.text.body,
          ),
        ),
      );
      if (anyway == true && mounted) await _save(allowFull: true);
    } catch (_) {
      // Said by PatientController.moveErRoom; the dialog stays open.
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = CareUnitRouter.erRoomsFor(widget.visit.serviceLineId, _patients.erRooms);
    final occupancy = CareUnitRouter.erRoomOccupancy(_patients.allEncounters);
    final unchanged = _roomId == widget.visit.erRoomId;

    return AppDialog(
      title: 'Move room',
      subtitle: 'Now: ${_roomName(widget.visit.erRoomId)}',
      icon: LucideIcons.doorOpen,
      showClose: !_saving,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('er-move-room-save'),
          onPressed: _saving || unchanged ? null : _save,
          child: const Text('Move'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ErRoomPicker(
            rooms: rooms,
            occupancy: occupancy,
            value: _roomId,
            onChanged: (r) => setState(() => _roomId = r?.id),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            key: const Key('er-move-room-reason'),
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Why (optional)'),
          ),
          const SizedBox(height: AppSpacing.lg),
          StreamBuilder<List<ErRoomMove>>(
            stream: _moves,
            builder: (context, snap) {
              final moves = snap.data ?? const <ErRoomMove>[];
              if (moves.isEmpty) return const SizedBox.shrink();
              return AppInset(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Moves', style: context.text.label),
                    const SizedBox(height: AppSpacing.xs),
                    for (final m in moves.reversed)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          '${DateFormat('dd MMM, HH:mm').format(m.movedAt)} · '
                          '${_roomName(m.fromRoomId)} → ${_roomName(m.toRoomId)} · ${m.movedByName}'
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
