import '../../app/utils/app_datetime_utils.dart';
import 'mci_incident.dart';

/// A single incident (event) belonging to a live MCI declaration.
/// One MCI is active at a time, but it can carry multiple events.
class MciEvent {
  final String id;
  final String mciIncidentId;
  final String name;
  final MciIncidentType incidentType;
  final String? notes;
  final DateTime declaredAt;
  final String? declaredById;
  final String declaredBy;

  const MciEvent({
    required this.id,
    required this.mciIncidentId,
    required this.name,
    required this.incidentType,
    this.notes,
    required this.declaredAt,
    this.declaredById,
    required this.declaredBy,
  });

  bool get isLive => true; // Events live and die with their parent MCI.

  Duration durationSinceDeclared({DateTime? now}) {
    final effectiveNow = now ?? DateTime.now();
    final diff = effectiveNow.difference(declaredAt);
    return diff.isNegative ? Duration.zero : diff;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'mci_incident_id': mciIncidentId,
        'name': name,
        'incident_type': incidentType.toWire(),
        'notes': notes,
        'declared_at': AppDateTimeUtils.toUtcIsoRequired(declaredAt),
        'declared_by_id': declaredById,
        'declared_by': declaredBy,
      };

  factory MciEvent.fromMap(Map<String, dynamic> map, {String? docId}) {
    return MciEvent(
      id: docId ?? map['id'] ?? '',
      mciIncidentId: map['mci_incident_id'] ?? map['mciIncidentId'] ?? '',
      name: map['name'] ?? '',
      incidentType:
          MciIncidentType.fromString(map['incident_type'] ?? map['incidentType']),
      notes: map['notes'],
      declaredAt: AppDateTimeUtils.parseToLocalRequired(
          map['declared_at'] ?? map['declaredAt']),
      declaredById: map['declared_by_id'] ?? map['declaredById'],
      declaredBy: map['declared_by'] ?? map['declaredBy'] ?? 'Unknown',
    );
  }
}