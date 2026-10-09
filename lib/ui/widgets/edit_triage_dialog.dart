import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../data/models/clinical_service.dart';
import '../../data/models/app_permissions.dart';
import '../../data/models/triage_event.dart';
import '../../data/services/database_service.dart';
import '../features/auth/controllers/auth_controller.dart';
import '../features/common/widgets/app_toast.dart';
import '../features/patient/controllers/patient_controller.dart';
import '../features/dashboard/widgets/er_move_room_dialog.dart';
import '../../data/models/care_unit_routing.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

Future<void> showEditTriageDialog(
  BuildContext context,
  ClinicalService encounter,
) async {
  final authCtrl = Get.isRegistered<AuthController>()
      ? Get.find<AuthController>()
      : null;
  if (authCtrl == null || !authCtrl.can(AppPermissions.triagePatient)) {
    AppToast.snackbar(
      'Not Authorized',
      'Assigning a triage level requires the '
          '${AppPermissions.getLabel(AppPermissions.triagePatient)} permission.',
      snackPosition: SnackPosition.BOTTOM,
    );
    return;
  }

  final level = await showDialog<ErTriageLevel>(
    context: context,
    builder: (dialogContext) => EditTriageDialogWidget(encounter: encounter),
  );
  if (level == null || !context.mounted) return;
  await _offerRoomForTriage(context, encounter.id, level);
}

/// After a re-triage, offers the room meant for the new triage when the
/// patient is somewhere else: a patient re-triaged Red stayed listed in the
/// Green room. Nothing is moved without the desk saying so.
Future<void> _offerRoomForTriage(
  BuildContext context,
  String encounterId,
  ErTriageLevel level,
) async {
  if (!Get.isRegistered<PatientController>()) return;
  final patients = Get.find<PatientController>();
  final visit = patients.allEncounters.firstWhereOrNull((e) => e.id == encounterId);
  if (visit == null || visit.type != ServiceType.er || !visit.isOpen) return;
  final auth = Get.find<AuthController>();
  if (!auth.can(AppPermissions.editEncounter)) return;
  final room = CareUnitRouter.suggestErRoom(
    serviceLineId: visit.serviceLineId,
    triage: level,
    rooms: patients.erRooms,
    occupancy: CareUnitRouter.erRoomOccupancy(patients.allEncounters),
  );
  if (room == null || room.id == visit.erRoomId || room.defaultTriage != level) return;
  await showErMoveRoomDialog(
    context,
    visit,
    suggestedRoomId: room.id,
    reason: 'Re-triaged ${level.shortName}',
  );
}

class EditTriageDialogWidget extends StatefulWidget {
  final ClinicalService encounter;

  const EditTriageDialogWidget({super.key, required this.encounter});

  @override
  State<EditTriageDialogWidget> createState() => _EditTriageDialogWidgetState();
}

class _EditTriageDialogWidgetState extends State<EditTriageDialogWidget> {
  late final Stream<List<TriageEvent>> _eventsStream;
  late final TextEditingController _reasonController;
  late ErTriageLevel _selectedLevel;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _selectedLevel = widget.encounter.triageLevel ?? ErTriageLevel.nonUrgent;
    _reasonController = TextEditingController();
    final db = Get.find<DatabaseService>();
    // Memoize stream in initState to conform strictly to Stream lifecycle guidelines
    _eventsStream = LiveFeeds.stream('Triage events', () => db.getTriageEventsStream(widget.encounter.id));
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _selectedLevel.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(_selectedLevel.icon,
                        color: _selectedLevel.color, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Update ER Triage Priority',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Encounter #${widget.encounter.id.substring(0, widget.encounter.id.length.clamp(0, 8))}',
                          style:
                              const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Select new triage priority category:',
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
              const SizedBox(height: 12),

              // Triage Level Selection
              Column(
                children: ErTriageLevel.values.map((level) {
                  final isSelected = _selectedLevel == level;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6.0),
                    child: InkWell(
                      onTap: _isSaving
                          ? null
                          : () => setState(() => _selectedLevel = level),
                      borderRadius: BorderRadius.circular(10),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? level.color.withValues(alpha: 0.15)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color:
                                isSelected ? level.color : Colors.grey.shade300,
                            width: isSelected ? 2.0 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: level.color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Icon(level.icon, size: 16, color: level.color),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                level.displayName,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: isSelected ? level.color : null,
                                ),
                              ),
                            ),
                            if (isSelected)
                              Icon(LucideIcons.checkCircle2,
                                  size: 16, color: level.color),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              // Re-triage Reason Input
              TextField(
                controller: _reasonController,
                decoration: InputDecoration(
                  labelText: 'Clinical Reason / Justification (Optional)',
                  hintText:
                      'e.g. Vital deterioration, Responded to IV fluids, Secondary survey',
                  hintStyle:
                      TextStyle(fontSize: 12, color: Colors.grey.shade400),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  isDense: true,
                ),
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),

              // Historical Audit Timeline
              const Row(
                children: [
                  Icon(LucideIcons.history, size: 14, color: Colors.grey),
                  SizedBox(width: 6),
                  Text(
                    'Triage Audit History',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: StreamBuilder<List<TriageEvent>>(
                    stream: _eventsStream,
                    builder: (context, snapshot) {
                      final events = snapshot.data ?? [];
                      if (events.isEmpty) {
                        return const Center(
                          child: Text(
                            'No prior re-triage events recorded',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                        );
                      }

                      return ListView.separated(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        itemCount: events.length,
                        separatorBuilder: (context, index) =>
                            Divider(height: 8, color: Colors.grey.shade200),
                        itemBuilder: (context, index) {
                          final event = events[index];
                          final timeStr = DateFormat('HH:mm:ss • dd MMM')
                              .format(event.recordedAt.toLocal());
                          final prev = event.previousLevel;

                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                margin: const EdgeInsets.only(top: 4, right: 8),
                                decoration: BoxDecoration(
                                  color: event.level.color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (prev != null) ...[
                                          Text(
                                            prev.shortName,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: prev.color,
                                            ),
                                          ),
                                          const Text(' → ',
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.grey)),
                                        ],
                                        Text(
                                          event.level.shortName,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: event.level.color,
                                          ),
                                        ),
                                        const Spacer(),
                                        Text(
                                          timeStr,
                                          style: TextStyle(
                                              fontSize: 10,
                                              color: Colors.grey.shade600),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      'By: ${event.recordedBy}${event.reason != null && event.reason!.isNotEmpty ? ' — "${event.reason}"' : ''}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Dialog Actions
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed:
                        _isSaving ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _selectedLevel.color,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                    ),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(LucideIcons.save, size: 16),
                    label: const Text('Save Triage Status'),
                    onPressed: _isSaving
                        ? null
                        : () async {
                            setState(() => _isSaving = true);
                            try {
                              await patientCtrl.retriageEncounter(
                                encounterId: widget.encounter.id,
                                newLevel: _selectedLevel,
                                reason: _reasonController.text.trim(),
                              );
                              if (context.mounted) {
                                Navigator.of(context).pop(_selectedLevel);
                              }
                            } catch (_) {
                              // Said by retriageEncounter; the dialog stays
                              // open with the choice made.
                            } finally {
                              if (context.mounted) {
                                setState(() => _isSaving = false);
                              }
                            }
                          },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
