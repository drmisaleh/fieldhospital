import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../app/utils/app_datetime_utils.dart';
import 'ward.dart';
import 'clinical_module.dart';
import 'mci_intake.dart';
export 'vital_entry.dart';

enum ErTriageLevel {
  nonUrgent, // Green (Minor)
  urgent, // Yellow (Urgent/Delayed)
  immediate, // Red (Immediate)
  expectant, // Blue (Expectant)
  deceased; // Black (Deceased)

  String get displayName {
    switch (this) {
      case ErTriageLevel.nonUrgent:
        return 'Green — Minor';
      case ErTriageLevel.urgent:
        return 'Yellow — Urgent / Delayed';
      case ErTriageLevel.immediate:
        return 'Red — Immediate';
      case ErTriageLevel.expectant:
        return 'Blue — Expectant';
      case ErTriageLevel.deceased:
        return 'Black — Deceased';
    }
  }

  String get shortName {
    switch (this) {
      case ErTriageLevel.nonUrgent:
        return 'GREEN';
      case ErTriageLevel.urgent:
        return 'YELLOW';
      case ErTriageLevel.immediate:
        return 'RED';
      case ErTriageLevel.expectant:
        return 'BLUE';
      case ErTriageLevel.deceased:
        return 'BLACK';
    }
  }

  Color get color {
    switch (this) {
      case ErTriageLevel.nonUrgent:
        return const Color(0xFF10B981);
      case ErTriageLevel.urgent:
        return const Color(0xFFF59E0B);
      case ErTriageLevel.immediate:
        return const Color(0xFFEF4444);
      case ErTriageLevel.expectant:
        return const Color(0xFF2563EB);
      case ErTriageLevel.deceased:
        return const Color(0xFF334155);
    }
  }

  IconData get icon {
    switch (this) {
      case ErTriageLevel.nonUrgent:
        return LucideIcons.circleCheckBig;
      case ErTriageLevel.urgent:
        return LucideIcons.triangleAlert;
      case ErTriageLevel.immediate:
        return LucideIcons.siren;
      case ErTriageLevel.expectant:
        return LucideIcons.activity;
      case ErTriageLevel.deceased:
        return LucideIcons.skull;
    }
  }

  /// Clinical triage severity order from lowest to highest:
  /// Green (0) -> Yellow (1) -> Red (2) -> Blue (3) -> Black (4).
  ///
  /// - Moving up in this sequence (e.g. Yellow -> Blue or Yellow -> Red) represents
  ///   clinical escalation/deterioration.
  /// - Moving down in this sequence (e.g. Blue -> Yellow or Red -> Yellow) represents
  ///   clinical stabilization/improvement.
  int get severityIndex {
    switch (this) {
      case ErTriageLevel.nonUrgent:
        return 0; // Green — Minor / Non-Urgent
      case ErTriageLevel.urgent:
        return 1; // Yellow — Urgent / Delayed
      case ErTriageLevel.immediate:
        return 2; // Red — Immediate / Emergent
      case ErTriageLevel.expectant:
        return 3; // Blue — Expectant / Catastrophic
      case ErTriageLevel.deceased:
        return 4; // Black — Deceased
    }
  }

  static ErTriageLevel? fromString(String? s) {
    if (s == null || s.isEmpty) return null;
    final lower = s.toLowerCase();
    for (final e in ErTriageLevel.values) {
      if (e.name.toLowerCase() == lower || e.shortName.toLowerCase() == lower) {
        return e;
      }
    }
    return null;
  }
}

enum EncounterDisposition {
  dischargeHome,
  inpatientAdmission,
  internalTransfer,
  referToHospital,
  scheduleOpd,
  leftAgainstMedicalAdvice,
  deceased;

  String get displayName {
    switch (this) {
      case EncounterDisposition.dischargeHome:
        return 'Discharged Home';
      case EncounterDisposition.inpatientAdmission:
        return 'Hospital Admission';
      case EncounterDisposition.internalTransfer:
        return 'Internal Transfer';
      case EncounterDisposition.referToHospital:
        return 'Referred to Another Hospital';
      case EncounterDisposition.scheduleOpd:
        return 'OPD Follow-up Scheduled';
      case EncounterDisposition.leftAgainstMedicalAdvice:
        return 'Left Against Medical Advice (DAMA)';
      case EncounterDisposition.deceased:
        return 'Deceased';
    }
  }

  IconData get icon {
    switch (this) {
      case EncounterDisposition.dischargeHome:
        return LucideIcons.home;
      case EncounterDisposition.inpatientAdmission:
        return LucideIcons.hotel;
      case EncounterDisposition.internalTransfer:
        return LucideIcons.arrowRightLeft;
      case EncounterDisposition.referToHospital:
        return LucideIcons.landmark;
      case EncounterDisposition.scheduleOpd:
        return LucideIcons.clipboardList;
      case EncounterDisposition.leftAgainstMedicalAdvice:
        return LucideIcons.logOut;
      case EncounterDisposition.deceased:
        return LucideIcons.skull;
    }
  }

  Color get color {
    switch (this) {
      case EncounterDisposition.dischargeHome:
        return const Color(0xFF10B981);
      case EncounterDisposition.inpatientAdmission:
        return const Color(0xFF6366F1);
      case EncounterDisposition.internalTransfer:
        return const Color(0xFF8B5CF6);
      case EncounterDisposition.referToHospital:
        return const Color(0xFFD97706);
      case EncounterDisposition.scheduleOpd:
        return const Color(0xFF0D9488);
      case EncounterDisposition.leftAgainstMedicalAdvice:
        return const Color(0xFFF97316);
      case EncounterDisposition.deceased:
        return const Color(0xFF334155);
    }
  }

  static EncounterDisposition? fromString(String? s) {
    if (s == null || s.isEmpty) return null;
    for (final e in EncounterDisposition.values) {
      if (e.name.toLowerCase() == s.toLowerCase()) return e;
    }
    final lower = s.toLowerCase();
    if (lower == 'proceededtoadmission' || lower == 'scheduledadmission') {
      return EncounterDisposition.inpatientAdmission;
    }
    return null;
  }
}

enum ServiceType {
  opd,
  er,
  admission;

  String get displayName {
    switch (this) {
      case ServiceType.opd:
        return 'OPD Visit';
      case ServiceType.er:
        return 'ER Visit';
      case ServiceType.admission:
        return 'Hospital Admission';
    }
  }

  static ServiceType fromString(String typeStr) {
    return ServiceType.values.firstWhere(
      (e) => e.name.toLowerCase() == typeStr.toLowerCase(),
      orElse: () => ServiceType.opd,
    );
  }
}

/// Where an outpatient visit stands (opd_visit_state on the server).
enum OpdVisitState {
  booked('booked', 'Booked'),
  waiting('waiting', 'Waiting'),
  ready('ready', 'Ready'),
  inConsultation('inConsultation', 'In consultation'),
  done('done', 'Completed'),
  noShow('noShow', 'No-show'),
  cancelled('cancelled', 'Cancelled');

  const OpdVisitState(this.wire, this.label);

  /// What set_opd_visit_state takes and returns.
  final String wire;
  final String label;

  static OpdVisitState? fromWire(String? wire) {
    for (final s in values) {
      if (s.wire == wire) return s;
    }
    return null;
  }
}

class ClinicalService {
  final String id;
  final String patientId;
  final ServiceType type;
  final DateTime timestamp;
  final String? createdBy;

  /// The clinician answerable for this encounter: whoever opened it until it
  /// is handed over. Set only by set_encounter_attending on the server (and
  /// defaulted there on insert), so the app reads it and never writes it.
  final String? attendingId;

  // Admission details
  final DateTime? admissionDateTime;
  final DateTime? dischargeDateTime;
  final String? wardNumber;
  final String? bedNumber;

  // Relational & workflow variables
  final String? parentEncounterId;
  final bool? isAdmissionScheduled;
  final String? visitId;
  final String? referredHospitalName;

  /// The hospital that sent the patient here (referring_facility,
  /// 20261222200003). Apart from [referredHospitalName], which is only where
  /// the patient was sent on to at discharge.
  final String? referringFacility;

  /// Why the patient came, in the words taken at the ER desk or at
  /// mass-casualty intake (chief_complaint, 20261222200006).
  final String? chiefComplaint;
  final EncounterDisposition? disposition;
  final String? dischargedById;
  final String? followUpEncounterId;
  final bool? isDaycare;
  final bool? isNoShow;
  final String? clinicId;
  final String? clinicName;
  final ErTriageLevel? triageLevel;
  final String? referralSource;
  final String? arrivalMode;
  final String? arrivalMobility;
  final String? accompaniedBy;

  /// The bed's ward. Resolved by the database from [wardNumber], which holds
  /// the ward's id on some paths and its name on others; prefer [isOnWard].
  final String? wardId;

  /// The ER room the patient is in.
  final String? erRoomId;

  /// The team that owns the patient — separate from the bed, so a Maternity
  /// patient on the Female Ward is still Maternity's.
  final String? serviceLineId;

  /// Maintained by the database, never written by the app: the bed is not on
  /// the owning service line's ward.
  final bool isOutlier;

  /// The clinical modules on this chart.
  ///
  /// Resolved by the database when the chart is opened - the service line's
  /// modules, and Maternity for a woman with a pregnancy on file - and kept:
  /// a later change to the line does not reach a chart already open, still
  /// less a signed one (20261205200000). Null only on a chart that never
  /// passed through that trigger (the in-memory test database); it follows
  /// the line live, as every chart used to.
  ///
  /// Separate from [serviceLineId] on purpose: a module is a lens on the
  /// record, not a team, and detaching one hides its tab without touching a
  /// single note, vital or order taken during the visit.
  final List<ClinicalModule>? modules;

  /// Why each module is on the chart, keyed by module wire value; a
  /// [ModuleSource.removed] entry is one a clinician took off. Written with
  /// [modules] through setEncounterModules, never by a whole-row update.
  final Map<String, ModuleSource> moduleSources;

  /// A clinician's reason for a module, keyed by module wire value: required
  /// where the module is not usually for this patient. Written with
  /// [modules]; the database drops a reason whose module is taken off.
  final Map<String, String> moduleReasons;

  /// The active MCI (Mass Casualty Incident) this encounter was admitted under.
  final String? mciIncidentId;

  /// The specific event/incident within the MCI this encounter belongs to.
  final String? mciEventId;

  /// Emergency disaster tag (e.g., MCI-18SEP-007 or paper wristband number).
  final String? casualtyTag;

  /// Body-map findings recorded during MCI triage.
  ///
  /// Null means nothing was ever recorded; the empty list means somebody
  /// looked and found none. These used to be packed as text into
  /// [referralSource], which clobbered the real referral value and could not
  /// survive a finding containing ';' or ':'.
  final List<AnatomicalInjury>? anatomicalInjuries;

  /// OPD: when a clinician called the patient in; null while they wait.
  /// Set only by set_opd_visit_state, never written through an update.
  final DateTime? consultStartedAt;

  /// OPD: when the visit was cancelled - a booking withdrawn, or a patient
  /// who left without being seen - and why. Set only by set_opd_visit_state.
  final DateTime? cancelledAt;
  final String? cancelReason;

  /// When an ER visit was first given a triage level, and when a clinician
  /// first saw the patient, who and their name (20261222200005): the
  /// database's own, set by the triage and by mark_er_seen. Door to triage
  /// and door to doctor are measured from [timestamp].
  final DateTime? triagedAt;
  final DateTime? seenAt;
  final String? seenBy;
  final String? seenByName;

  /// OPD: when the patient was roomed and ready for the clinician, and the
  /// room. Set only by set_opd_visit_state.
  final DateTime? readyAt;
  final String? opdRoom;

  /// OPD: when the booking was marked missed, by hand or by
  /// sweep_missed_opd_visits. Kept when the visit is restored.
  final DateTime? noShowAt;

  /// OPD: seen before the routine visits in the same state; null for
  /// routine. Set only by set_opd_priority (20261223200005).
  final OpdPriority? opdPriority;

  ClinicalService({
    required this.id,
    required this.patientId,
    required this.type,
    required this.timestamp,
    this.createdBy,
    this.attendingId,
    this.admissionDateTime,
    this.dischargeDateTime,
    this.wardNumber,
    this.bedNumber,
    this.parentEncounterId,
    this.isAdmissionScheduled = false,
    this.visitId,
    this.referredHospitalName,
    this.referringFacility,
    this.chiefComplaint,
    this.disposition,
    this.dischargedById,
    this.followUpEncounterId,
    this.isDaycare = false,
    this.isNoShow = false,
    this.clinicId,
    this.clinicName,
    this.triageLevel,
    this.referralSource,
    this.arrivalMode,
    this.arrivalMobility,
    this.accompaniedBy,
    this.wardId,
    this.erRoomId,
    this.serviceLineId,
    this.isOutlier = false,
    this.modules,
    this.moduleSources = const {},
    this.moduleReasons = const {},
    this.mciIncidentId,
    this.mciEventId,
    this.casualtyTag,
    this.anatomicalInjuries,
    this.consultStartedAt,
    this.cancelledAt,
    this.cancelReason,
    this.triagedAt,
    this.seenAt,
    this.seenBy,
    this.seenByName,
    this.readyAt,
    this.opdRoom,
    this.noShowAt,
    this.opdPriority,
  });

  /// Where an outpatient visit stands, read off the row exactly as the
  /// database's opd_visit_state reads it. Meaningful for OPD visits only.
  OpdVisitState get opdState {
    if (dischargeDateTime != null) return OpdVisitState.done;
    if (cancelledAt != null) return OpdVisitState.cancelled;
    if (isNoShow == true) return OpdVisitState.noShow;
    if (isAdmissionScheduled == true) return OpdVisitState.booked;
    if (consultStartedAt != null) return OpdVisitState.inConsultation;
    if (readyAt != null) return OpdVisitState.ready;
    return OpdVisitState.waiting;
  }

  /// Still to be seen or being seen: not finished, cancelled or a no-show.
  /// A booked visit is open; a cancelled or missed one is not, although
  /// neither has a discharge.
  bool get isOpen =>
      dischargeDateTime == null && cancelledAt == null && isNoShow != true;

  /// Finished: discharged, or cancelled as opened in error. A closed
  /// encounter is read-only - no new orders, notes or diagnoses, and no
  /// edits; only addenda to its signed notes and the lifecycle of what it
  /// already holds. The database refuses the rest (encounter_is_closed,
  /// 20261222200000). Reverting the discharge reopens it.
  bool get isClosed => dischargeDateTime != null || cancelledAt != null;

  /// How long the encounter stays in the app's working set (active_until,
  /// 20261201100000): far in the future while it is open, else the latest
  /// of its times. As encounter_active_until computes it.
  DateTime get activeUntil {
    if (dischargeDateTime == null && cancelledAt == null && isNoShow != true) {
      return DateTime.utc(9999, 12, 31);
    }
    return [timestamp, admissionDateTime, dischargeDateTime, cancelledAt]
        .whereType<DateTime>()
        .reduce((a, b) => a.isAfter(b) ? a : b);
  }

  /// What the visit is or was booked for, when it was booked at all. A
  /// booked visit's [timestamp] is its booking; once the patient arrives it
  /// is their arrival, and the booking moves to [admissionDateTime].
  DateTime? get bookedFor =>
      isAdmissionScheduled == true ? timestamp : admissionDateTime;

  /// Whether this encounter's bed is on [ward]. Uses [wardId] once the
  /// database has resolved it; until then [wardNumber] may hold the ward's id
  /// or, from a disposition, its name.
  bool isOnWard(Ward ward) {
    if (wardId != null && wardId!.isNotEmpty) return wardId == ward.id;
    final key = wardNumber?.trim();
    if (key == null || key.isEmpty) return false;
    return key == ward.id || key.toLowerCase() == ward.name.trim().toLowerCase();
  }

  ClinicalService copyWith({
    String? id,
    String? patientId,
    ServiceType? type,
    DateTime? timestamp,
    String? createdBy,
    String? attendingId,
    DateTime? admissionDateTime,
    DateTime? dischargeDateTime,
    String? wardNumber,
    String? bedNumber,
    String? parentEncounterId,
    bool? isAdmissionScheduled,
    String? visitId,
    String? referredHospitalName,
    String? referringFacility,
    String? chiefComplaint,
    EncounterDisposition? disposition,
    String? dischargedById,
    String? followUpEncounterId,
    bool? isDaycare,
    bool? isNoShow,
    String? clinicId,
    String? clinicName,
    ErTriageLevel? triageLevel,
    String? referralSource,
    String? arrivalMode,
    String? arrivalMobility,
    String? accompaniedBy,
    String? wardId,
    String? erRoomId,
    String? serviceLineId,
    bool? isOutlier,
    List<ClinicalModule>? modules,
    Map<String, ModuleSource>? moduleSources,
    Map<String, String>? moduleReasons,
    String? mciIncidentId,
    String? mciEventId,
    String? casualtyTag,
    List<AnatomicalInjury>? anatomicalInjuries,
    DateTime? consultStartedAt,
    DateTime? cancelledAt,
    String? cancelReason,
    DateTime? triagedAt,
    DateTime? seenAt,
    String? seenBy,
    String? seenByName,
    DateTime? readyAt,
    String? opdRoom,
    DateTime? noShowAt,
    OpdPriority? opdPriority,
    bool clearOpdPriority = false,
    bool clearConsultStartedAt = false,
    bool clearReady = false,
    bool clearCancellation = false,
    bool clearDisposition = false,
    bool clearErRoomId = false,
    bool clearServiceLineId = false,
    bool clearModules = false,
    bool clearFollowUpEncounterId = false,
    bool clearReferredHospitalName = false,
    bool clearMciIncidentId = false,
    bool clearMciEventId = false,
    bool clearCasualtyTag = false,
  }) {
    return ClinicalService(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      type: type ?? this.type,
      timestamp: timestamp ?? this.timestamp,
      createdBy: createdBy ?? this.createdBy,
      attendingId: attendingId ?? this.attendingId,
      admissionDateTime: admissionDateTime ?? this.admissionDateTime,
      dischargeDateTime: clearDisposition
          ? null
          : (dischargeDateTime ?? this.dischargeDateTime),
      wardNumber: wardNumber ?? this.wardNumber,
      bedNumber: bedNumber ?? this.bedNumber,
      parentEncounterId: parentEncounterId ?? this.parentEncounterId,
      isAdmissionScheduled: isAdmissionScheduled ?? this.isAdmissionScheduled,
      visitId: visitId ?? this.visitId,
      referredHospitalName: (clearDisposition || clearReferredHospitalName)
          ? null
          : (referredHospitalName ?? this.referredHospitalName),
      referringFacility: referringFacility ?? this.referringFacility,
      chiefComplaint: chiefComplaint ?? this.chiefComplaint,
      disposition: clearDisposition
          ? null
          : (disposition ?? this.disposition),
      dischargedById: clearDisposition
          ? null
          : (dischargedById ?? this.dischargedById),
      followUpEncounterId: clearFollowUpEncounterId
          ? null
          : (followUpEncounterId ?? this.followUpEncounterId),
      isDaycare: isDaycare ?? this.isDaycare,
      isNoShow: isNoShow ?? this.isNoShow,
      clinicId: clinicId ?? this.clinicId,
      clinicName: clinicName ?? this.clinicName,
      triageLevel: triageLevel ?? this.triageLevel,
      referralSource: referralSource ?? this.referralSource,
      arrivalMode: arrivalMode ?? this.arrivalMode,
      arrivalMobility: arrivalMobility ?? this.arrivalMobility,
      accompaniedBy: accompaniedBy ?? this.accompaniedBy,
      wardId: wardId ?? this.wardId,
      erRoomId: clearErRoomId ? null : (erRoomId ?? this.erRoomId),
      serviceLineId: clearServiceLineId ? null : (serviceLineId ?? this.serviceLineId),
      isOutlier: isOutlier ?? this.isOutlier,
      modules: clearModules ? null : (modules ?? this.modules),
      moduleSources: moduleSources ?? this.moduleSources,
      moduleReasons: moduleReasons ?? this.moduleReasons,
      anatomicalInjuries: anatomicalInjuries ?? this.anatomicalInjuries,
      mciIncidentId: clearMciIncidentId ? null : (mciIncidentId ?? this.mciIncidentId),
      mciEventId: clearMciEventId ? null : (mciEventId ?? this.mciEventId),
      casualtyTag: clearCasualtyTag ? null : (casualtyTag ?? this.casualtyTag),
      consultStartedAt: clearConsultStartedAt
          ? null
          : (consultStartedAt ?? this.consultStartedAt),
      cancelledAt: clearCancellation ? null : (cancelledAt ?? this.cancelledAt),
      cancelReason: clearCancellation ? null : (cancelReason ?? this.cancelReason),
      triagedAt: triagedAt ?? this.triagedAt,
      seenAt: seenAt ?? this.seenAt,
      seenBy: seenBy ?? this.seenBy,
      seenByName: seenByName ?? this.seenByName,
      readyAt: clearReady ? null : (readyAt ?? this.readyAt),
      opdRoom: clearReady ? null : (opdRoom ?? this.opdRoom),
      noShowAt: noShowAt ?? this.noShowAt,
      opdPriority: clearOpdPriority ? null : (opdPriority ?? this.opdPriority),
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'patientId': patientId,
      'type': type.name,
      'timestamp': AppDateTimeUtils.toUtcIsoRequired(timestamp),
      'createdBy': createdBy,
      'attendingId': attendingId,
      'admissionDateTime': AppDateTimeUtils.toUtcIso(admissionDateTime),
      'dischargeDateTime': AppDateTimeUtils.toUtcIso(dischargeDateTime),
      'wardNumber': wardNumber,
      'bedNumber': bedNumber,
      'parentEncounterId': parentEncounterId,
      'isAdmissionScheduled': isAdmissionScheduled,
      'visitId': visitId,
      'referredHospitalName': referredHospitalName,
      'referringFacility': referringFacility,
      'chiefComplaint': chiefComplaint,
      'disposition': disposition?.name,
      'dischargedById': dischargedById,
      'followUpEncounterId': followUpEncounterId,
      'isDaycare': isDaycare,
      'isNoShow': isNoShow,
      'clinicId': clinicId,
      'clinicName': clinicName,
      'triageLevel': triageLevel?.name,
      'referralSource': referralSource,
      'arrivalMode': arrivalMode,
      'arrivalMobility': arrivalMobility,
      'accompaniedBy': accompaniedBy,
      'wardId': wardId,
      'erRoomId': erRoomId,
      'serviceLineId': serviceLineId,
      'isOutlier': isOutlier,
      'mciIncidentId': mciIncidentId,
      'mciEventId': mciEventId,
      'casualtyTag': casualtyTag,
      // Written only by set_opd_visit_state; the Supabase service drops them
      // from every insert and update.
      'consultStartedAt': AppDateTimeUtils.toUtcIso(consultStartedAt),
      'cancelledAt': AppDateTimeUtils.toUtcIso(cancelledAt),
      'cancelReason': cancelReason,
      // The database's own; the Supabase service never writes them.
      'triagedAt': AppDateTimeUtils.toUtcIso(triagedAt),
      'seenAt': AppDateTimeUtils.toUtcIso(seenAt),
      'seenBy': seenBy,
      'seenByName': seenByName,
      'readyAt': AppDateTimeUtils.toUtcIso(readyAt),
      'opdRoom': opdRoom,
      'noShowAt': AppDateTimeUtils.toUtcIso(noShowAt),
      'opdPriority': opdPriority?.wire,
      // As for modules: null is stripped, so a whole-row update never wipes
      // injuries it was not given. Recording "none" goes through
      // setEncounterAnatomicalInjuries.
      'anatomicalInjuries': anatomicalInjuries == null
          ? null
          : AnatomicalInjury.toWire(anatomicalInjuries!),
      // Sent on an insert only (the Supabase service drops both from a
      // whole-row update): a chart's modules change through
      // setEncounterModules, so a stale copy of the row cannot undo a
      // module somebody else just added.
      'modules': modules == null ? null : ClinicalModule.toWire(modules!),
      'moduleSources':
          moduleSources.isEmpty ? null : ModuleSource.toWireMap(moduleSources),
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  /// What this encounter changes from [before], as [toMap] keys and values,
  /// a cleared field as null: an edit made on a copy read earlier writes
  /// only this, and leaves whatever somebody else changed since then. A
  /// whole-row save wrote the stale copy back - undoing a re-triage made in
  /// the meantime and logging it as a new one.
  Map<String, dynamic> changesFrom(ClinicalService before) {
    final after = toMap();
    final was = before.toMap();
    return {
      for (final key in {...after.keys, ...was.keys})
        if (jsonEncode(after[key]) != jsonEncode(was[key])) key: after[key],
    };
  }

  static Map<String, String> _stringMap(dynamic raw) => raw is Map
      ? {
          for (final e in raw.entries)
            if (e.value is String) e.key.toString(): e.value as String,
        }
      : const {};

  factory ClinicalService.fromMap(Map<String, dynamic> map, {String? docId}) {
    return ClinicalService(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      type: ServiceType.fromString(map['type'] ?? 'opd'),
      timestamp: AppDateTimeUtils.parseToLocalRequired(map['timestamp']),
      createdBy: map['createdBy'] ?? map['providerId'] ?? map['providerName'],
      attendingId: map['attendingId']?.toString(),
      admissionDateTime: AppDateTimeUtils.parseToLocal(map['admissionDateTime']),
      dischargeDateTime: AppDateTimeUtils.parseToLocal(map['dischargeDateTime']),
      wardNumber: map['wardNumber'],
      bedNumber: map['bedNumber'],
      parentEncounterId: map['parentEncounterId'],
      isAdmissionScheduled: map['isAdmissionScheduled'] ?? false,
      visitId: map['visitId'],
      referredHospitalName: map['referredHospitalName'],
      referringFacility: map['referringFacility'],
      chiefComplaint: map['chiefComplaint'] as String?,
      disposition: EncounterDisposition.fromString(
        map['disposition'] ?? map['dischargeType'],
      ),
      dischargedById: map['dischargedById'],
      followUpEncounterId: map['followUpEncounterId'],
      isDaycare: map['isDaycare'] ?? false,
      isNoShow: map['isNoShow'] ?? false,
      clinicId: map['clinicId'],
      clinicName: map['clinicName'],
      triageLevel: ErTriageLevel.fromString(map['triageLevel']),
      referralSource: map['referralSource'],
      arrivalMode: map['arrivalMode'],
      arrivalMobility: map['arrivalMobility'],
      accompaniedBy: map['accompaniedBy'],
      wardId: map['wardId'],
      erRoomId: map['erRoomId'],
      serviceLineId: map['serviceLineId'],
      isOutlier: map['isOutlier'] ?? false,
      mciIncidentId: map['mciIncidentId'] ?? map['mci_incident_id'],
      mciEventId: map['mciEventId'] ?? map['mci_event_id'],
      casualtyTag: map['casualtyTag'] ?? map['casualty_tag'],
      consultStartedAt: AppDateTimeUtils.parseToLocal(map['consultStartedAt']),
      cancelledAt: AppDateTimeUtils.parseToLocal(map['cancelledAt']),
      cancelReason: map['cancelReason'],
      triagedAt: AppDateTimeUtils.parseToLocal(map['triagedAt']),
      seenAt: AppDateTimeUtils.parseToLocal(map['seenAt']),
      seenBy: map['seenBy'] as String?,
      seenByName: map['seenByName'] as String?,
      readyAt: AppDateTimeUtils.parseToLocal(map['readyAt']),
      opdRoom: map['opdRoom'],
      noShowAt: AppDateTimeUtils.parseToLocal(map['noShowAt']),
      opdPriority: OpdPriority.fromWire(map['opdPriority'] ?? map['opd_priority']),
      anatomicalInjuries: AnatomicalInjury.parseNullableList(
        map['anatomicalInjuries'] ?? map['anatomical_injuries'],
      ),
      // An empty array is a chart with no modules, and must not collapse
      // into null (a chart the database never resolved).
      modules: ClinicalModule.parseNullableList(map['modules']),
      moduleSources:
          ModuleSource.parseMap(map['moduleSources'] ?? map['module_sources']),
      moduleReasons: _stringMap(map['moduleReasons'] ?? map['module_reasons']),
    );
  }
}

class LabRequest {
  final String id;
  final String patientId;
  final String encounterId;
  final DateTime timestamp;
  final List<String> tests;
  final bool isCompleted;
  final String? result;
  final Map<String, String> testResults;
  final String? technicianNotes;
  final DateTime? completedAt;
  final List<String> attachments;

  LabRequest({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.timestamp,
    required this.tests,
    this.isCompleted = false,
    this.result,
    this.testResults = const {},
    this.technicianNotes,
    this.completedAt,
    this.attachments = const [],
  });

  LabRequest copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    DateTime? timestamp,
    List<String>? tests,
    bool? isCompleted,
    String? result,
    Map<String, String>? testResults,
    String? technicianNotes,
    DateTime? completedAt,
    List<String>? attachments,
  }) {
    return LabRequest(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      timestamp: timestamp ?? this.timestamp,
      tests: tests ?? this.tests,
      isCompleted: isCompleted ?? this.isCompleted,
      result: result ?? this.result,
      testResults: testResults ?? this.testResults,
      technicianNotes: technicianNotes ?? this.technicianNotes,
      completedAt: completedAt ?? this.completedAt,
      attachments: attachments ?? this.attachments,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'timestamp': AppDateTimeUtils.toUtcIsoRequired(timestamp),
      'tests': tests,
      'isCompleted': isCompleted,
      'result': result,
      'testResults': testResults,
      'technicianNotes': technicianNotes,
      'completedAt': AppDateTimeUtils.toUtcIso(completedAt),
      'attachments': attachments,
    };
  }

  factory LabRequest.fromMap(Map<String, dynamic> map, {String? docId, String? defaultPatientId, String? defaultEncounterId}) {
    return LabRequest(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? defaultPatientId ?? '',
      encounterId: map['encounterId'] ?? defaultEncounterId ?? '',
      timestamp: AppDateTimeUtils.parseToLocalRequired(map['timestamp']),
      tests: List<String>.from(map['tests'] ?? []),
      isCompleted: map['isCompleted'] ?? false,
      result: map['result'],
      testResults: Map<String, String>.from(map['testResults'] ?? {}),
      technicianNotes: map['technicianNotes'],
      completedAt: AppDateTimeUtils.parseToLocal(map['completedAt']),
      attachments: List<String>.from(map['attachments'] ?? []),
    );
  }
}

class RadiologyRequest {
  final String id;
  final String patientId;
  final String encounterId;
  final DateTime timestamp;
  final List<String> tests;
  final bool isCompleted;
  final String? result;
  final String? technicianNotes;
  final DateTime? completedAt;
  final List<String> attachments;

  RadiologyRequest({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.timestamp,
    required this.tests,
    this.isCompleted = false,
    this.result,
    this.technicianNotes,
    this.completedAt,
    this.attachments = const [],
  });

  RadiologyRequest copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    DateTime? timestamp,
    List<String>? tests,
    bool? isCompleted,
    String? result,
    String? technicianNotes,
    DateTime? completedAt,
    List<String>? attachments,
  }) {
    return RadiologyRequest(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      timestamp: timestamp ?? this.timestamp,
      tests: tests ?? this.tests,
      isCompleted: isCompleted ?? this.isCompleted,
      result: result ?? this.result,
      technicianNotes: technicianNotes ?? this.technicianNotes,
      completedAt: completedAt ?? this.completedAt,
      attachments: attachments ?? this.attachments,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'timestamp': AppDateTimeUtils.toUtcIsoRequired(timestamp),
      'tests': tests,
      'isCompleted': isCompleted,
      'result': result,
      'technicianNotes': technicianNotes,
      'completedAt': AppDateTimeUtils.toUtcIso(completedAt),
      'attachments': attachments,
    };
  }

  factory RadiologyRequest.fromMap(Map<String, dynamic> map, {String? docId, String? defaultPatientId, String? defaultEncounterId}) {
    return RadiologyRequest(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? defaultPatientId ?? '',
      encounterId: map['encounterId'] ?? defaultEncounterId ?? '',
      timestamp: AppDateTimeUtils.parseToLocalRequired(map['timestamp']),
      tests: List<String>.from(map['tests'] ?? []),
      isCompleted: map['isCompleted'] ?? false,
      result: map['result'],
      technicianNotes: map['technicianNotes'],
      completedAt: AppDateTimeUtils.parseToLocal(map['completedAt']),
      attachments: List<String>.from(map['attachments'] ?? []),
    );
  }
}

/// How soon an outpatient is seen within their state: urgent, then
/// priority, then routine (no priority). The desk or the nurse rooming them
/// sets it (set_opd_priority): the febrile child, the late pregnancy, the
/// red vitals are not left behind the routine follow-ups.
enum OpdPriority {
  urgent('urgent', 'Urgent'),
  priority('priority', 'Priority');

  const OpdPriority(this.wire, this.label);

  final String wire;
  final String label;

  static OpdPriority? fromWire(Object? wire) {
    for (final p in values) {
      if (p.wire == wire) return p;
    }
    return null;
  }
}

/// An outpatient visit moved since the screen showed it (set_opd_visit_state,
/// hint opd_state_changed): another device called the patient in, roomed
/// them, or cancelled the visit. The board looks again; Call Next takes the
/// next patient instead.
class OpdVisitMoved extends StateError {
  OpdVisitMoved(super.message);
}

/// The patient already has an open ER visit (start_er_visit, hint
/// open_er_visit): the desk opens [encounterId] instead, or asks for a
/// second visit on purpose.
class OpenErVisitExists implements Exception {
  final String encounterId;
  const OpenErVisitExists(this.encounterId);

  @override
  String toString() => 'This patient already has an open ER visit.';
}
