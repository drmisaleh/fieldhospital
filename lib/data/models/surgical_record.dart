enum SurgeryStatus {
  pending,
  scheduled,
  called,
  preOpCheckedIn,
  inProgress,
  postOpRecovery,
  completed,
  cancelled,
  postponed;

  String get displayName {
    switch (this) {
      case SurgeryStatus.pending:
        return 'Pending';
      case SurgeryStatus.scheduled:
        return 'Scheduled';
      case SurgeryStatus.called:
        return 'Called (En Route)';
      case SurgeryStatus.preOpCheckedIn:
        return 'Pre-Op Holding';
      case SurgeryStatus.inProgress:
        return 'In Progress (OT)';
      case SurgeryStatus.postOpRecovery:
        return 'Post-Op PACU';
      case SurgeryStatus.completed:
        return 'Completed';
      case SurgeryStatus.cancelled:
        return 'Cancelled';
      case SurgeryStatus.postponed:
        return 'Postponed';
    }
  }

  static SurgeryStatus fromString(String statusStr) {
    final lower = statusStr.toLowerCase().trim();
    return SurgeryStatus.values.firstWhere(
      (e) => e.name.toLowerCase() == lower,
      orElse: () => SurgeryStatus.pending,
    );
  }
}

class SurgicalRecord {
  final String id;
  final String patientId;
  final String encounterId; // Linked to Admission or Daycare Admission encounter
  final SurgeryStatus status;
  final DateTime scheduledDateTime;
  final String operatingRoom;
  final int priority; // Numerical priority for each OT (1, 2, 3...)
  final String surgeonName;
  final String? assistantSurgeon;
  final String? scrubNurse;
  final String? circulatingNurse;
  final String? anesthesiologist; // Anesthesia Doctor
  final String? anesthesiaDoctor; // Synonym for anesthesiologist
  final String? anesthesiaTechnician;
  final String? anesthesiaType;
  final String? patientPosition;
  final String? operationName;
  final String? preOpDiagnosis;
  final String? postOpDiagnosis;
  final String? findings;
  final String? procedureDescription;
  final String? surgicalNotes;
  final String? postOpPlan;
  final String? cancelReason;
  final String? postponementReason;
  final DateTime? postponedToDate;
  final String? rescheduledSurgeryId;
  final String? postponedFromId;
  final DateTime timestamp;
  final String providerName;
  final List<String> attachments;

  SurgicalRecord({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.status,
    required this.scheduledDateTime,
    required this.operatingRoom,
    this.priority = 1,
    required this.surgeonName,
    this.assistantSurgeon,
    this.scrubNurse,
    this.circulatingNurse,
    this.anesthesiologist,
    this.anesthesiaDoctor,
    this.anesthesiaTechnician,
    this.anesthesiaType,
    this.patientPosition,
    this.operationName,
    this.preOpDiagnosis,
    this.postOpDiagnosis,
    this.findings,
    this.procedureDescription,
    this.surgicalNotes,
    this.postOpPlan,
    this.cancelReason,
    this.postponementReason,
    this.postponedToDate,
    this.rescheduledSurgeryId,
    this.postponedFromId,
    required this.timestamp,
    required this.providerName,
    this.attachments = const [],
  });

  String get effectiveAnesthesiaDoctor => anesthesiaDoctor ?? anesthesiologist ?? '';

  SurgicalRecord copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    SurgeryStatus? status,
    DateTime? scheduledDateTime,
    String? operatingRoom,
    int? priority,
    String? surgeonName,
    String? assistantSurgeon,
    String? scrubNurse,
    String? circulatingNurse,
    String? anesthesiologist,
    String? anesthesiaDoctor,
    String? anesthesiaTechnician,
    String? anesthesiaType,
    String? patientPosition,
    String? operationName,
    String? preOpDiagnosis,
    String? postOpDiagnosis,
    String? findings,
    String? procedureDescription,
    String? surgicalNotes,
    String? postOpPlan,
    String? cancelReason,
    String? postponementReason,
    DateTime? postponedToDate,
    String? rescheduledSurgeryId,
    String? postponedFromId,
    DateTime? timestamp,
    String? providerName,
    List<String>? attachments,
  }) {
    return SurgicalRecord(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      status: status ?? this.status,
      scheduledDateTime: scheduledDateTime ?? this.scheduledDateTime,
      operatingRoom: operatingRoom ?? this.operatingRoom,
      priority: priority ?? this.priority,
      surgeonName: surgeonName ?? this.surgeonName,
      assistantSurgeon: assistantSurgeon ?? this.assistantSurgeon,
      scrubNurse: scrubNurse ?? this.scrubNurse,
      circulatingNurse: circulatingNurse ?? this.circulatingNurse,
      anesthesiologist: anesthesiologist ?? this.anesthesiologist,
      anesthesiaDoctor: anesthesiaDoctor ?? this.anesthesiaDoctor ?? this.anesthesiologist,
      anesthesiaTechnician: anesthesiaTechnician ?? this.anesthesiaTechnician,
      anesthesiaType: anesthesiaType ?? this.anesthesiaType,
      patientPosition: patientPosition ?? this.patientPosition,
      operationName: operationName ?? this.operationName,
      preOpDiagnosis: preOpDiagnosis ?? this.preOpDiagnosis,
      postOpDiagnosis: postOpDiagnosis ?? this.postOpDiagnosis,
      findings: findings ?? this.findings,
      procedureDescription: procedureDescription ?? this.procedureDescription,
      surgicalNotes: surgicalNotes ?? this.surgicalNotes,
      postOpPlan: postOpPlan ?? this.postOpPlan,
      cancelReason: cancelReason ?? this.cancelReason,
      postponementReason: postponementReason ?? this.postponementReason,
      postponedToDate: postponedToDate ?? this.postponedToDate,
      rescheduledSurgeryId: rescheduledSurgeryId ?? this.rescheduledSurgeryId,
      postponedFromId: postponedFromId ?? this.postponedFromId,
      timestamp: timestamp ?? this.timestamp,
      providerName: providerName ?? this.providerName,
      attachments: attachments ?? this.attachments,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'status': status.name,
      'scheduledDateTime': scheduledDateTime.toIso8601String(),
      'operatingRoom': operatingRoom,
      'priority': priority,
      'surgeonName': surgeonName,
      'assistantSurgeon': assistantSurgeon,
      'scrubNurse': scrubNurse,
      'circulatingNurse': circulatingNurse,
      'anesthesiologist': anesthesiologist ?? anesthesiaDoctor,
      'anesthesiaDoctor': anesthesiaDoctor ?? anesthesiologist,
      'anesthesiaTechnician': anesthesiaTechnician,
      'anesthesiaType': anesthesiaType,
      'patientPosition': patientPosition,
      'operationName': operationName,
      'preOpDiagnosis': preOpDiagnosis,
      'postOpDiagnosis': postOpDiagnosis,
      'findings': findings,
      'procedureDescription': procedureDescription,
      'surgicalNotes': surgicalNotes,
      'postOpPlan': postOpPlan,
      'cancelReason': cancelReason,
      'postponementReason': postponementReason,
      'postponedToDate': postponedToDate?.toIso8601String(),
      'rescheduledSurgeryId': rescheduledSurgeryId,
      'postponedFromId': postponedFromId,
      'timestamp': timestamp.toIso8601String(),
      'providerName': providerName,
      'attachments': attachments,
    };
  }

  factory SurgicalRecord.fromMap(Map<String, dynamic> map, {String? docId}) {
    final anesDoc = map['anesthesiaDoctor'] ?? map['anesthesiologist'];
    return SurgicalRecord(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      status: SurgeryStatus.fromString(map['status'] ?? 'pending'),
      scheduledDateTime: map['scheduledDateTime'] != null 
          ? DateTime.parse(map['scheduledDateTime']) 
          : DateTime.now(),
      operatingRoom: map['operatingRoom'] ?? '',
      priority: map['priority'] != null ? (map['priority'] as num).toInt() : 1,
      surgeonName: map['surgeonName'] ?? '',
      assistantSurgeon: map['assistantSurgeon'],
      scrubNurse: map['scrubNurse'],
      circulatingNurse: map['circulatingNurse'],
      anesthesiologist: anesDoc,
      anesthesiaDoctor: anesDoc,
      anesthesiaTechnician: map['anesthesiaTechnician'],
      anesthesiaType: map['anesthesiaType'],
      patientPosition: map['patientPosition'],
      operationName: map['operationName'],
      preOpDiagnosis: map['preOpDiagnosis'],
      postOpDiagnosis: map['postOpDiagnosis'],
      findings: map['findings'],
      procedureDescription: map['procedureDescription'],
      surgicalNotes: map['surgicalNotes'],
      postOpPlan: map['postOpPlan'],
      cancelReason: map['cancelReason'],
      postponementReason: map['postponementReason'],
      postponedToDate: map['postponedToDate'] != null ? DateTime.parse(map['postponedToDate']) : null,
      rescheduledSurgeryId: map['rescheduledSurgeryId'],
      postponedFromId: map['postponedFromId'],
      timestamp: map['timestamp'] != null 
          ? DateTime.parse(map['timestamp']) 
          : DateTime.now(),
      providerName: map['providerName'] ?? '',
      attachments: List<String>.from(map['attachments'] ?? []),
    );
  }
}

