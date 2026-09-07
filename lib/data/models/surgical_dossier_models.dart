/// Thrown when a dossier record is saved over a newer stored version.
///
/// The scrub nurse, anesthetist and surgeon document the same case at the same
/// time, so a blind overwrite silently discards a colleague's entry. Every
/// dossier write carries the version it was read at; the store rejects the
/// write if that no longer matches.
class StaleDossierRecordException implements Exception {
  /// Human-readable name of the module, e.g. 'nursing record'.
  final String module;
  final int expectedVersion;
  final int storedVersion;

  const StaleDossierRecordException({
    required this.module,
    required this.expectedVersion,
    required this.storedVersion,
  });

  @override
  String toString() =>
      'This $module was changed by someone else while you were editing it '
      '(you loaded v$expectedVersion, the saved copy is now v$storedVersion). '
      'Reopen it to see their changes, then reapply yours.';
}

// ============================================================================
// 1. WHO SURGICAL SAFETY CHECKLIST MODELS
// ============================================================================

class SignInChecklist {
  final bool patientConfirmed;
  final bool siteMarked;
  final bool anesthesiaCheckDone;
  final bool pulseOxOn;
  final bool knownAllergy;
  final String? allergyDetails;
  final bool difficultAirwayRisk;
  final String? difficultAirwayPlan;
  final bool bloodLossRisk; // Risk of >500ml blood loss (7ml/kg in children)
  final String? bloodAccessPlan;

  const SignInChecklist({
    this.patientConfirmed = false,
    this.siteMarked = false,
    this.anesthesiaCheckDone = false,
    this.pulseOxOn = false,
    this.knownAllergy = false,
    this.allergyDetails,
    this.difficultAirwayRisk = false,
    this.difficultAirwayPlan,
    this.bloodLossRisk = false,
    this.bloodAccessPlan,
  });

  bool get isComplete =>
      patientConfirmed && siteMarked && anesthesiaCheckDone && pulseOxOn;

  /// Whether anything at all has been recorded — a flagged risk counts.
  bool get hasAnyEntry =>
      patientConfirmed ||
      siteMarked ||
      anesthesiaCheckDone ||
      pulseOxOn ||
      knownAllergy ||
      difficultAirwayRisk ||
      bloodLossRisk;

  Map<String, dynamic> toMap() => {
    'patientConfirmed': patientConfirmed,
    'siteMarked': siteMarked,
    'anesthesiaCheckDone': anesthesiaCheckDone,
    'pulseOxOn': pulseOxOn,
    'knownAllergy': knownAllergy,
    'allergyDetails': allergyDetails,
    'difficultAirwayRisk': difficultAirwayRisk,
    'difficultAirwayPlan': difficultAirwayPlan,
    'bloodLossRisk': bloodLossRisk,
    'bloodAccessPlan': bloodAccessPlan,
  };

  factory SignInChecklist.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const SignInChecklist();
    return SignInChecklist(
      patientConfirmed: map['patientConfirmed'] == true,
      siteMarked: map['siteMarked'] == true,
      anesthesiaCheckDone: map['anesthesiaCheckDone'] == true,
      pulseOxOn: map['pulseOxOn'] == true,
      knownAllergy: map['knownAllergy'] == true,
      allergyDetails: map['allergyDetails'],
      difficultAirwayRisk: map['difficultAirwayRisk'] == true,
      difficultAirwayPlan: map['difficultAirwayPlan'],
      bloodLossRisk: map['bloodLossRisk'] == true,
      bloodAccessPlan: map['bloodAccessPlan'],
    );
  }

  SignInChecklist copyWith({
    bool? patientConfirmed,
    bool? siteMarked,
    bool? anesthesiaCheckDone,
    bool? pulseOxOn,
    bool? knownAllergy,
    String? allergyDetails,
    bool? difficultAirwayRisk,
    String? difficultAirwayPlan,
    bool? bloodLossRisk,
    String? bloodAccessPlan,
  }) {
    return SignInChecklist(
      patientConfirmed: patientConfirmed ?? this.patientConfirmed,
      siteMarked: siteMarked ?? this.siteMarked,
      anesthesiaCheckDone: anesthesiaCheckDone ?? this.anesthesiaCheckDone,
      pulseOxOn: pulseOxOn ?? this.pulseOxOn,
      knownAllergy: knownAllergy ?? this.knownAllergy,
      allergyDetails: allergyDetails ?? this.allergyDetails,
      difficultAirwayRisk: difficultAirwayRisk ?? this.difficultAirwayRisk,
      difficultAirwayPlan: difficultAirwayPlan ?? this.difficultAirwayPlan,
      bloodLossRisk: bloodLossRisk ?? this.bloodLossRisk,
      bloodAccessPlan: bloodAccessPlan ?? this.bloodAccessPlan,
    );
  }
}

class TimeOutChecklist {
  final bool teamIntroduced;
  final bool patientProcedureConfirmed;
  final bool surgeonCriticalReviewed;
  final bool anesthesiaCriticalReviewed;
  final bool nurseSterilityReviewed;
  final bool antibioticWithin60Min;
  final String? antibioticDetails;
  final bool imagingDisplayed;

  const TimeOutChecklist({
    this.teamIntroduced = false,
    this.patientProcedureConfirmed = false,
    this.surgeonCriticalReviewed = false,
    this.anesthesiaCriticalReviewed = false,
    this.nurseSterilityReviewed = false,
    this.antibioticWithin60Min = false,
    this.antibioticDetails,
    this.imagingDisplayed = false,
  });

  bool get isComplete =>
      teamIntroduced &&
      patientProcedureConfirmed &&
      surgeonCriticalReviewed &&
      anesthesiaCriticalReviewed &&
      nurseSterilityReviewed;

  /// Whether anything at all has been recorded.
  bool get hasAnyEntry =>
      teamIntroduced ||
      patientProcedureConfirmed ||
      surgeonCriticalReviewed ||
      anesthesiaCriticalReviewed ||
      nurseSterilityReviewed ||
      antibioticWithin60Min ||
      imagingDisplayed;

  Map<String, dynamic> toMap() => {
    'teamIntroduced': teamIntroduced,
    'patientProcedureConfirmed': patientProcedureConfirmed,
    'surgeonCriticalReviewed': surgeonCriticalReviewed,
    'anesthesiaCriticalReviewed': anesthesiaCriticalReviewed,
    'nurseSterilityReviewed': nurseSterilityReviewed,
    'antibioticWithin60Min': antibioticWithin60Min,
    'antibioticDetails': antibioticDetails,
    'imagingDisplayed': imagingDisplayed,
  };

  factory TimeOutChecklist.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const TimeOutChecklist();
    return TimeOutChecklist(
      teamIntroduced: map['teamIntroduced'] == true,
      patientProcedureConfirmed: map['patientProcedureConfirmed'] == true,
      surgeonCriticalReviewed: map['surgeonCriticalReviewed'] == true,
      anesthesiaCriticalReviewed: map['anesthesiaCriticalReviewed'] == true,
      nurseSterilityReviewed: map['nurseSterilityReviewed'] == true,
      antibioticWithin60Min: map['antibioticWithin60Min'] == true,
      antibioticDetails: map['antibioticDetails'],
      imagingDisplayed: map['imagingDisplayed'] == true,
    );
  }

  TimeOutChecklist copyWith({
    bool? teamIntroduced,
    bool? patientProcedureConfirmed,
    bool? surgeonCriticalReviewed,
    bool? anesthesiaCriticalReviewed,
    bool? nurseSterilityReviewed,
    bool? antibioticWithin60Min,
    String? antibioticDetails,
    bool? imagingDisplayed,
  }) {
    return TimeOutChecklist(
      teamIntroduced: teamIntroduced ?? this.teamIntroduced,
      patientProcedureConfirmed:
          patientProcedureConfirmed ?? this.patientProcedureConfirmed,
      surgeonCriticalReviewed:
          surgeonCriticalReviewed ?? this.surgeonCriticalReviewed,
      anesthesiaCriticalReviewed:
          anesthesiaCriticalReviewed ?? this.anesthesiaCriticalReviewed,
      nurseSterilityReviewed:
          nurseSterilityReviewed ?? this.nurseSterilityReviewed,
      antibioticWithin60Min:
          antibioticWithin60Min ?? this.antibioticWithin60Min,
      antibioticDetails: antibioticDetails ?? this.antibioticDetails,
      imagingDisplayed: imagingDisplayed ?? this.imagingDisplayed,
    );
  }
}

class SignOutChecklist {
  final bool procedureConfirmed;
  final bool countsCorrect;
  final bool specimenLabeled;
  final bool equipmentIssues;
  final String? equipmentIssuesDetails;
  final bool recoveryKeyConcernsReviewed;

  const SignOutChecklist({
    this.procedureConfirmed = false,
    this.countsCorrect = false,
    this.specimenLabeled = false,
    this.equipmentIssues = false,
    this.equipmentIssuesDetails,
    this.recoveryKeyConcernsReviewed = false,
  });

  bool get isComplete =>
      procedureConfirmed &&
      countsCorrect &&
      specimenLabeled &&
      recoveryKeyConcernsReviewed;

  /// Whether anything at all has been recorded — a reported equipment problem
  /// counts.
  bool get hasAnyEntry =>
      procedureConfirmed ||
      countsCorrect ||
      specimenLabeled ||
      equipmentIssues ||
      recoveryKeyConcernsReviewed;

  Map<String, dynamic> toMap() => {
    'procedureConfirmed': procedureConfirmed,
    'countsCorrect': countsCorrect,
    'specimenLabeled': specimenLabeled,
    'equipmentIssues': equipmentIssues,
    'equipmentIssuesDetails': equipmentIssuesDetails,
    'recoveryKeyConcernsReviewed': recoveryKeyConcernsReviewed,
  };

  factory SignOutChecklist.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const SignOutChecklist();
    return SignOutChecklist(
      procedureConfirmed: map['procedureConfirmed'] == true,
      countsCorrect: map['countsCorrect'] == true,
      specimenLabeled: map['specimenLabeled'] == true,
      equipmentIssues: map['equipmentIssues'] == true,
      equipmentIssuesDetails: map['equipmentIssuesDetails'],
      recoveryKeyConcernsReviewed: map['recoveryKeyConcernsReviewed'] == true,
    );
  }

  SignOutChecklist copyWith({
    bool? procedureConfirmed,
    bool? countsCorrect,
    bool? specimenLabeled,
    bool? equipmentIssues,
    String? equipmentIssuesDetails,
    bool? recoveryKeyConcernsReviewed,
  }) {
    return SignOutChecklist(
      procedureConfirmed: procedureConfirmed ?? this.procedureConfirmed,
      countsCorrect: countsCorrect ?? this.countsCorrect,
      specimenLabeled: specimenLabeled ?? this.specimenLabeled,
      equipmentIssues: equipmentIssues ?? this.equipmentIssues,
      equipmentIssuesDetails:
          equipmentIssuesDetails ?? this.equipmentIssuesDetails,
      recoveryKeyConcernsReviewed:
          recoveryKeyConcernsReviewed ?? this.recoveryKeyConcernsReviewed,
    );
  }
}

class WhoSurgicalChecklist {
  final String id;
  final String surgeryId;
  final String patientId;
  final String encounterId;
  final SignInChecklist signIn;
  final TimeOutChecklist timeOut;
  final SignOutChecklist signOut;
  final bool signInCompleted;
  final bool timeOutCompleted;
  final bool signOutCompleted;

  // Each phase is attested at a different moment by a different person: Sign
  // In before induction, Time Out before incision, Sign Out before the patient
  // leaves. A single completedBy for all three cannot express that, so each
  // phase carries its own signature. See [withPhaseAttribution].
  final String? signInBy;
  final String? signInById;
  final DateTime? signInAt;
  final String? timeOutBy;
  final String? timeOutById;
  final DateTime? timeOutAt;
  final String? signOutBy;
  final String? signOutById;
  final DateTime? signOutAt;

  final String completedBy;
  final String? completedById;
  final String? updatedBy;
  final String? updatedById;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Incremented by the store on every write. See [StaleDossierRecordException].
  final int version;

  const WhoSurgicalChecklist({
    required this.id,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
    this.signIn = const SignInChecklist(),
    this.timeOut = const TimeOutChecklist(),
    this.signOut = const SignOutChecklist(),
    this.signInCompleted = false,
    this.timeOutCompleted = false,
    this.signOutCompleted = false,
    this.signInBy,
    this.signInById,
    this.signInAt,
    this.timeOutBy,
    this.timeOutById,
    this.timeOutAt,
    this.signOutBy,
    this.signOutById,
    this.signOutAt,
    this.completedBy = 'System',
    this.completedById,
    this.updatedBy,
    this.updatedById,
    required this.createdAt,
    required this.updatedAt,
    this.version = 0,
  });

  bool get isFullyComplete =>
      signInCompleted && timeOutCompleted && signOutCompleted;

  /// Signs off each phase that has just become complete.
  ///
  /// A phase is signed the moment it first completes, by whoever saved it, and
  /// that signature is then carried forward untouched — a later edit by
  /// somebody else must not rewrite who attested Sign In. If a phase is
  /// reopened (a box unticked) its signature is cleared: an attestation must
  /// never outlive the completion it attests to.
  ///
  /// [previous] is the checklist as currently stored, or null for a first save.
  WhoSurgicalChecklist withPhaseAttribution({
    required WhoSurgicalChecklist? previous,
    required String actorName,
    required DateTime at,
    String? actorId,
  }) {
    (String?, String?, DateTime?) sign({
      required bool completed,
      required bool wasCompleted,
      required String? existingBy,
      required String? existingById,
      required DateTime? existingAt,
    }) {
      if (!completed) return (null, null, null);
      if (wasCompleted && existingAt != null) {
        return (existingBy, existingById, existingAt);
      }
      return (actorName, actorId, at);
    }

    final signInSignature = sign(
      completed: signInCompleted,
      wasCompleted: previous?.signInCompleted == true,
      existingBy: previous?.signInBy,
      existingById: previous?.signInById,
      existingAt: previous?.signInAt,
    );
    final timeOutSignature = sign(
      completed: timeOutCompleted,
      wasCompleted: previous?.timeOutCompleted == true,
      existingBy: previous?.timeOutBy,
      existingById: previous?.timeOutById,
      existingAt: previous?.timeOutAt,
    );
    final signOutSignature = sign(
      completed: signOutCompleted,
      wasCompleted: previous?.signOutCompleted == true,
      existingBy: previous?.signOutBy,
      existingById: previous?.signOutById,
      existingAt: previous?.signOutAt,
    );

    // Built explicitly because copyWith cannot write null, and clearing a
    // reopened phase's signature requires exactly that.
    return WhoSurgicalChecklist(
      id: id,
      surgeryId: surgeryId,
      patientId: patientId,
      encounterId: encounterId,
      signIn: signIn,
      timeOut: timeOut,
      signOut: signOut,
      signInCompleted: signInCompleted,
      timeOutCompleted: timeOutCompleted,
      signOutCompleted: signOutCompleted,
      signInBy: signInSignature.$1,
      signInById: signInSignature.$2,
      signInAt: signInSignature.$3,
      timeOutBy: timeOutSignature.$1,
      timeOutById: timeOutSignature.$2,
      timeOutAt: timeOutSignature.$3,
      signOutBy: signOutSignature.$1,
      signOutById: signOutSignature.$2,
      signOutAt: signOutSignature.$3,
      // The last person to attest a phase, for the record's summary line.
      completedBy: signOutSignature.$1 ??
          timeOutSignature.$1 ??
          signInSignature.$1 ??
          completedBy,
      completedById: signOutSignature.$2 ??
          timeOutSignature.$2 ??
          signInSignature.$2 ??
          completedById,
      updatedBy: actorName,
      updatedById: actorId,
      createdAt: createdAt,
      updatedAt: at,
      // Carried through: this is the version the edit was made against, and
      // dropping it would turn every attributed save into a blind overwrite.
      version: version,
    );
  }

  /// True once any part of the checklist has been documented.
  ///
  /// Decides between the "not started" prompt and the phase cards. A risk
  /// flagged on its own — an allergy, a difficult airway — is real
  /// documentation and must never be hidden behind "not started".
  bool get hasAnyEntry =>
      signIn.hasAnyEntry || timeOut.hasAnyEntry || signOut.hasAnyEntry;

  Map<String, dynamic> toMap() => {
    'id': id,
    'surgery_id': surgeryId,
    'patient_id': patientId,
    'encounter_id': encounterId,
    'sign_in': signIn.toMap(),
    'time_out': timeOut.toMap(),
    'sign_out': signOut.toMap(),
    'sign_in_completed': signInCompleted,
    'time_out_completed': timeOutCompleted,
    'sign_out_completed': signOutCompleted,
    'sign_in_by': signInBy,
    'sign_in_by_id': signInById,
    'sign_in_at': signInAt?.toIso8601String(),
    'time_out_by': timeOutBy,
    'time_out_by_id': timeOutById,
    'time_out_at': timeOutAt?.toIso8601String(),
    'sign_out_by': signOutBy,
    'sign_out_by_id': signOutById,
    'sign_out_at': signOutAt?.toIso8601String(),
    'completed_by': completedBy,
    'completed_by_id': completedById,
    'updated_by': updatedBy,
    'updated_by_id': updatedById,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'version': version,
  };

  factory WhoSurgicalChecklist.fromMap(Map<String, dynamic> map) {
    return WhoSurgicalChecklist(
      id: map['id'] ?? '',
      surgeryId: map['surgery_id'] ?? '',
      patientId: map['patient_id'] ?? '',
      encounterId: map['encounter_id'] ?? '',
      signIn: SignInChecklist.fromMap(map['sign_in']),
      timeOut: TimeOutChecklist.fromMap(map['time_out']),
      signOut: SignOutChecklist.fromMap(map['sign_out']),
      signInCompleted: map['sign_in_completed'] == true,
      timeOutCompleted: map['time_out_completed'] == true,
      signOutCompleted: map['sign_out_completed'] == true,
      signInBy: map['sign_in_by'],
      signInById: map['sign_in_by_id'],
      signInAt: DateTime.tryParse(map['sign_in_at']?.toString() ?? ''),
      timeOutBy: map['time_out_by'],
      timeOutById: map['time_out_by_id'],
      timeOutAt: DateTime.tryParse(map['time_out_at']?.toString() ?? ''),
      signOutBy: map['sign_out_by'],
      signOutById: map['sign_out_by_id'],
      signOutAt: DateTime.tryParse(map['sign_out_at']?.toString() ?? ''),
      completedBy: map['completed_by'] ?? 'System',
      completedById: map['completed_by_id'],
      updatedBy: map['updated_by'],
      updatedById: map['updated_by_id'],
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(map['updated_at']?.toString() ?? '') ??
          DateTime.now(),
      version: map['version'] is int ? map['version'] as int : 0,
    );
  }

  WhoSurgicalChecklist copyWith({
    String? id,
    String? surgeryId,
    String? patientId,
    String? encounterId,
    SignInChecklist? signIn,
    TimeOutChecklist? timeOut,
    SignOutChecklist? signOut,
    bool? signInCompleted,
    bool? timeOutCompleted,
    bool? signOutCompleted,
    String? signInBy,
    String? signInById,
    DateTime? signInAt,
    String? timeOutBy,
    String? timeOutById,
    DateTime? timeOutAt,
    String? signOutBy,
    String? signOutById,
    DateTime? signOutAt,
    String? completedBy,
    String? completedById,
    String? updatedBy,
    String? updatedById,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? version,
  }) {
    return WhoSurgicalChecklist(
      id: id ?? this.id,
      surgeryId: surgeryId ?? this.surgeryId,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      signIn: signIn ?? this.signIn,
      timeOut: timeOut ?? this.timeOut,
      signOut: signOut ?? this.signOut,
      signInCompleted: signInCompleted ?? this.signInCompleted,
      timeOutCompleted: timeOutCompleted ?? this.timeOutCompleted,
      signOutCompleted: signOutCompleted ?? this.signOutCompleted,
      signInBy: signInBy ?? this.signInBy,
      signInById: signInById ?? this.signInById,
      signInAt: signInAt ?? this.signInAt,
      timeOutBy: timeOutBy ?? this.timeOutBy,
      timeOutById: timeOutById ?? this.timeOutById,
      timeOutAt: timeOutAt ?? this.timeOutAt,
      signOutBy: signOutBy ?? this.signOutBy,
      signOutById: signOutById ?? this.signOutById,
      signOutAt: signOutAt ?? this.signOutAt,
      completedBy: completedBy ?? this.completedBy,
      completedById: completedById ?? this.completedById,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedById: updatedById ?? this.updatedById,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      version: version ?? this.version,
    );
  }
}

// ============================================================================
// 2. SURGICAL ANESTHESIA RECORD MODELS
// ============================================================================

class SurgicalAnesthesiaRecord {
  final String id;
  final String surgeryId;
  final String patientId;
  final String encounterId;

  // Pre-Op Assessment
  final String asaGrade; // ASA I, ASA II, ASA III, ASA IV, ASA V, ASA VI
  final bool isEmergency; // 'E' suffix
  final String mallampatiClass; // Class I, Class II, Class III, Class IV
  final int? npoHoursSolids;
  final int? npoHoursLiquids;
  final String? preOpNotes;

  // Technique & Airway
  final String primaryTechnique;
  final String? secondaryTechnique;
  final String airwayDevice;
  final String? airwaySize;
  final int intubationAttempts;
  final bool difficultAirway;

  // Staff & Timing
  final String? anesthetistName;
  final String? anesthetistId;
  final DateTime? inductionTime;
  final DateTime? intubationTime;
  final DateTime? extubationTime;
  final DateTime? anesthesiaEndTime;
  final String? maintenanceAgents;

  // Fluids & Balance
  final int crystalloidsMl;
  final int colloidsMl;
  final int bloodProductsMl;
  final int estimatedBloodLossMl;
  final int urineOutputMl;

  // Notes
  final String? intraOpEvents;
  final String? postAnesthesiaPlan;

  // Audit
  final String createdBy;
  final String? createdById;
  final String? updatedBy;
  final String? updatedById;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Incremented by the store on every write. See [StaleDossierRecordException].
  final int version;

  const SurgicalAnesthesiaRecord({
    required this.id,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
    this.asaGrade = 'ASA I',
    this.isEmergency = false,
    this.mallampatiClass = 'Class I',
    this.npoHoursSolids,
    this.npoHoursLiquids,
    this.preOpNotes,
    this.primaryTechnique = 'General Anesthesia (ETT)',
    this.secondaryTechnique,
    this.airwayDevice = 'Endotracheal Tube',
    this.airwaySize,
    this.intubationAttempts = 1,
    this.difficultAirway = false,
    this.anesthetistName,
    this.anesthetistId,
    this.inductionTime,
    this.intubationTime,
    this.extubationTime,
    this.anesthesiaEndTime,
    this.maintenanceAgents,
    this.crystalloidsMl = 0,
    this.colloidsMl = 0,
    this.bloodProductsMl = 0,
    this.estimatedBloodLossMl = 0,
    this.urineOutputMl = 0,
    this.intraOpEvents,
    this.postAnesthesiaPlan,
    this.createdBy = 'System',
    this.createdById,
    this.updatedBy,
    this.updatedById,
    required this.createdAt,
    required this.updatedAt,
    this.version = 0,
  });

  String get effectiveAsaDisplay => isEmergency ? '$asaGrade (E)' : asaGrade;

  int get totalFluidsInMl => crystalloidsMl + colloidsMl + bloodProductsMl;
  int get netFluidBalanceMl =>
      totalFluidsInMl - (estimatedBloodLossMl + urineOutputMl);

  Map<String, dynamic> toMap() => {
    'id': id,
    'surgery_id': surgeryId,
    'patient_id': patientId,
    'encounter_id': encounterId,
    'asa_grade': asaGrade,
    'is_emergency': isEmergency,
    'mallampati_class': mallampatiClass,
    'npo_hours_solids': npoHoursSolids,
    'npo_hours_liquids': npoHoursLiquids,
    'pre_op_notes': preOpNotes,
    'primary_technique': primaryTechnique,
    'secondary_technique': secondaryTechnique,
    'airway_device': airwayDevice,
    'airway_size': airwaySize,
    'intubation_attempts': intubationAttempts,
    'difficult_airway': difficultAirway,
    'anesthetist_name': anesthetistName,
    'anesthetist_id': anesthetistId,
    'induction_time': inductionTime?.toIso8601String(),
    'intubation_time': intubationTime?.toIso8601String(),
    'extubation_time': extubationTime?.toIso8601String(),
    'anesthesia_end_time': anesthesiaEndTime?.toIso8601String(),
    'maintenance_agents': maintenanceAgents,
    'crystalloids_ml': crystalloidsMl,
    'colloids_ml': colloidsMl,
    'blood_products_ml': bloodProductsMl,
    'estimated_blood_loss_ml': estimatedBloodLossMl,
    'urine_output_ml': urineOutputMl,
    'intra_op_events': intraOpEvents,
    'post_anesthesia_plan': postAnesthesiaPlan,
    'created_by': createdBy,
    'created_by_id': createdById,
    'updated_by': updatedBy,
    'updated_by_id': updatedById,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'version': version,
  };

  factory SurgicalAnesthesiaRecord.fromMap(Map<String, dynamic> map) {
    return SurgicalAnesthesiaRecord(
      id: map['id'] ?? '',
      surgeryId: map['surgery_id'] ?? '',
      patientId: map['patient_id'] ?? '',
      encounterId: map['encounter_id'] ?? '',
      asaGrade: map['asa_grade'] ?? 'ASA I',
      isEmergency: map['is_emergency'] == true,
      mallampatiClass: map['mallampati_class'] ?? 'Class I',
      npoHoursSolids: map['npo_hours_solids'],
      npoHoursLiquids: map['npo_hours_liquids'],
      preOpNotes: map['pre_op_notes'],
      primaryTechnique:
          map['primary_technique'] ?? 'General Anesthesia (ETT)',
      secondaryTechnique: map['secondary_technique'],
      airwayDevice: map['airway_device'] ?? 'Endotracheal Tube',
      airwaySize: map['airway_size'],
      intubationAttempts: map['intubation_attempts'] ?? 1,
      difficultAirway: map['difficult_airway'] == true,
      anesthetistName: map['anesthetist_name'],
      anesthetistId: map['anesthetist_id'],
      inductionTime: DateTime.tryParse(map['induction_time']?.toString() ?? ''),
      intubationTime: DateTime.tryParse(
        map['intubation_time']?.toString() ?? '',
      ),
      extubationTime: DateTime.tryParse(
        map['extubation_time']?.toString() ?? '',
      ),
      anesthesiaEndTime: DateTime.tryParse(
        map['anesthesia_end_time']?.toString() ?? '',
      ),
      maintenanceAgents: map['maintenance_agents'],
      crystalloidsMl: map['crystalloids_ml'] ?? 0,
      colloidsMl: map['colloids_ml'] ?? 0,
      bloodProductsMl: map['blood_products_ml'] ?? 0,
      estimatedBloodLossMl: map['estimated_blood_loss_ml'] ?? 0,
      urineOutputMl: map['urine_output_ml'] ?? 0,
      intraOpEvents: map['intra_op_events'],
      postAnesthesiaPlan: map['post_anesthesia_plan'],
      createdBy: map['created_by'] ?? 'System',
      createdById: map['created_by_id'],
      updatedBy: map['updated_by'],
      updatedById: map['updated_by_id'],
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(map['updated_at']?.toString() ?? '') ??
          DateTime.now(),
      version: map['version'] is int ? map['version'] as int : 0,
    );
  }

  SurgicalAnesthesiaRecord copyWith({
    String? id,
    String? surgeryId,
    String? patientId,
    String? encounterId,
    String? asaGrade,
    bool? isEmergency,
    String? mallampatiClass,
    int? npoHoursSolids,
    int? npoHoursLiquids,
    String? preOpNotes,
    String? primaryTechnique,
    String? secondaryTechnique,
    String? airwayDevice,
    String? airwaySize,
    int? intubationAttempts,
    bool? difficultAirway,
    String? anesthetistName,
    String? anesthetistId,
    DateTime? inductionTime,
    DateTime? intubationTime,
    DateTime? extubationTime,
    DateTime? anesthesiaEndTime,
    String? maintenanceAgents,
    int? crystalloidsMl,
    int? colloidsMl,
    int? bloodProductsMl,
    int? estimatedBloodLossMl,
    int? urineOutputMl,
    String? intraOpEvents,
    String? postAnesthesiaPlan,
    String? createdBy,
    String? createdById,
    String? updatedBy,
    String? updatedById,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? version,
    // A timestamp entered against the wrong patient or the wrong case has to
    // be retractable. copyWith cannot write null, so clearing is explicit —
    // the same convention SurgeryActionOrder.copyWith already uses.
    bool clearInductionTime = false,
    bool clearIntubationTime = false,
    bool clearExtubationTime = false,
    bool clearAnesthesiaEndTime = false,
  }) {
    return SurgicalAnesthesiaRecord(
      id: id ?? this.id,
      surgeryId: surgeryId ?? this.surgeryId,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      asaGrade: asaGrade ?? this.asaGrade,
      isEmergency: isEmergency ?? this.isEmergency,
      mallampatiClass: mallampatiClass ?? this.mallampatiClass,
      npoHoursSolids: npoHoursSolids ?? this.npoHoursSolids,
      npoHoursLiquids: npoHoursLiquids ?? this.npoHoursLiquids,
      preOpNotes: preOpNotes ?? this.preOpNotes,
      primaryTechnique: primaryTechnique ?? this.primaryTechnique,
      secondaryTechnique: secondaryTechnique ?? this.secondaryTechnique,
      airwayDevice: airwayDevice ?? this.airwayDevice,
      airwaySize: airwaySize ?? this.airwaySize,
      intubationAttempts: intubationAttempts ?? this.intubationAttempts,
      difficultAirway: difficultAirway ?? this.difficultAirway,
      anesthetistName: anesthetistName ?? this.anesthetistName,
      anesthetistId: anesthetistId ?? this.anesthetistId,
      inductionTime:
          clearInductionTime ? null : (inductionTime ?? this.inductionTime),
      intubationTime:
          clearIntubationTime ? null : (intubationTime ?? this.intubationTime),
      extubationTime:
          clearExtubationTime ? null : (extubationTime ?? this.extubationTime),
      anesthesiaEndTime: clearAnesthesiaEndTime
          ? null
          : (anesthesiaEndTime ?? this.anesthesiaEndTime),
      maintenanceAgents: maintenanceAgents ?? this.maintenanceAgents,
      crystalloidsMl: crystalloidsMl ?? this.crystalloidsMl,
      colloidsMl: colloidsMl ?? this.colloidsMl,
      bloodProductsMl: bloodProductsMl ?? this.bloodProductsMl,
      estimatedBloodLossMl: estimatedBloodLossMl ?? this.estimatedBloodLossMl,
      urineOutputMl: urineOutputMl ?? this.urineOutputMl,
      intraOpEvents: intraOpEvents ?? this.intraOpEvents,
      postAnesthesiaPlan: postAnesthesiaPlan ?? this.postAnesthesiaPlan,
      createdBy: createdBy ?? this.createdBy,
      createdById: createdById ?? this.createdById,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedById: updatedById ?? this.updatedById,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      version: version ?? this.version,
    );
  }
}

// ============================================================================
// 3. PERIOPERATIVE NURSING & COUNT RECORD MODELS
// ============================================================================

class SurgicalCountItem {
  final String itemName; // e.g. Laparotomy Sponges, Ray-Tec 4x4, Suture Needles, Scalpel Blades
  final int initialCount;
  final int addedCount;
  final int finalCount;
  final bool isCorrect;

  const SurgicalCountItem({
    required this.itemName,
    this.initialCount = 0,
    this.addedCount = 0,
    this.finalCount = 0,
    this.isCorrect = true,
  });

  int get totalExpected => initialCount + addedCount;

  /// A count item reconciles only when the closing count matches everything
  /// that went onto the field AND the team has not flagged it.
  ///
  /// This is the single definition of "count correct" for the whole dossier —
  /// never re-derive it at a call site, or the reconciliation table and the
  /// stored record end up disagreeing about the same case.
  bool get reconciles => isCorrect && finalCount == totalExpected;

  Map<String, dynamic> toMap() => {
    'itemName': itemName,
    'initialCount': initialCount,
    'addedCount': addedCount,
    'finalCount': finalCount,
    'isCorrect': isCorrect,
  };

  factory SurgicalCountItem.fromMap(Map<String, dynamic> map) {
    return SurgicalCountItem(
      itemName: map['itemName'] ?? '',
      initialCount: map['initialCount'] ?? 0,
      addedCount: map['addedCount'] ?? 0,
      finalCount: map['finalCount'] ?? 0,
      isCorrect: map['isCorrect'] != false,
    );
  }

  SurgicalCountItem copyWith({
    String? itemName,
    int? initialCount,
    int? addedCount,
    int? finalCount,
    bool? isCorrect,
  }) {
    return SurgicalCountItem(
      itemName: itemName ?? this.itemName,
      initialCount: initialCount ?? this.initialCount,
      addedCount: addedCount ?? this.addedCount,
      finalCount: finalCount ?? this.finalCount,
      isCorrect: isCorrect ?? this.isCorrect,
    );
  }
}

class DrainItem {
  final String drainType; // Jackson-Pratt, Penrose, Chest Tube, Redivac
  final String anatomicalLocation;
  final String? notes;

  const DrainItem({
    required this.drainType,
    required this.anatomicalLocation,
    this.notes,
  });

  Map<String, dynamic> toMap() => {
    'drainType': drainType,
    'anatomicalLocation': anatomicalLocation,
    'notes': notes,
  };

  factory DrainItem.fromMap(Map<String, dynamic> map) {
    return DrainItem(
      drainType: map['drainType'] ?? '',
      anatomicalLocation: map['anatomicalLocation'] ?? '',
      notes: map['notes'],
    );
  }
}

class PerioperativeNurseRecord {
  final String id;
  final String surgeryId;
  final String patientId;
  final String encounterId;

  // Nursing Staff
  final String? scrubNurseName;
  final String? scrubNurseId;
  final String? circulatingNurseName;
  final String? circulatingNurseId;

  // Safety & Positioning
  final String patientPosition;
  final String? pressureAreaProtection;
  final String skinPrepSolution;
  final bool urinaryCatheter;
  final String? electrosurgicalPadSite;

  // Counts
  final bool countsCorrect;
  final List<SurgicalCountItem> countsData;
  final String? countsDiscrepancyNote;

  // Wound & Output
  final String woundClassification;
  final List<DrainItem> drainsPlaced;
  final List<String> specimensCollected;
  final String? dressingApplied;

  // Notes
  final String? nurseNotes;

  // Audit
  final String createdBy;
  final String? createdById;
  final String? updatedBy;
  final String? updatedById;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Incremented by the store on every write. See [StaleDossierRecordException].
  final int version;

  const PerioperativeNurseRecord({
    required this.id,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
    this.scrubNurseName,
    this.scrubNurseId,
    this.circulatingNurseName,
    this.circulatingNurseId,
    this.patientPosition = 'Supine',
    this.pressureAreaProtection,
    this.skinPrepSolution = 'Chlorhexidine 2% in Alcohol',
    this.urinaryCatheter = false,
    this.electrosurgicalPadSite,
    this.countsCorrect = true,
    this.countsData = const [],
    this.countsDiscrepancyNote,
    this.woundClassification = 'Class I (Clean)',
    this.drainsPlaced = const [],
    this.specimensCollected = const [],
    this.dressingApplied,
    this.nurseNotes,
    this.createdBy = 'System',
    this.createdById,
    this.updatedBy,
    this.updatedById,
    required this.createdAt,
    required this.updatedAt,
    this.version = 0,
  });

  static List<SurgicalCountItem> get standardInitialCounts => const [
    SurgicalCountItem(itemName: 'Laparotomy Sponges (Packs)'),
    SurgicalCountItem(itemName: 'Ray-Tec Gauze 4x4'),
    SurgicalCountItem(itemName: 'Suture Needles'),
    SurgicalCountItem(itemName: 'Scalpel Blades'),
    SurgicalCountItem(itemName: 'Instruments / Clamps'),
  ];

  /// An empty record for a case with no nursing documentation yet.
  ///
  /// Every write path must start from either the existing record or this seed
  /// and then [copyWith] — building a fresh record field-by-field silently
  /// resets whatever the caller did not think to list (drains, specimens,
  /// dressing, catheter, pad site, nurse ids).
  factory PerioperativeNurseRecord.seed({
    required String surgeryId,
    required String patientId,
    required String encounterId,
  }) {
    final now = DateTime.now();
    return PerioperativeNurseRecord(
      id: '',
      surgeryId: surgeryId,
      patientId: patientId,
      encounterId: encounterId,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// True only once counts have actually been documented and every item
  /// reconciles. A case with no count sheet is not "correct", it is undocumented.
  bool get countsReconciled =>
      countsData.isNotEmpty && countsData.every((c) => c.reconciles);

  /// Replaces the count sheet, keeping the persisted [countsCorrect] flag in
  /// step with [countsReconciled] so the stored value can never contradict the
  /// reconciliation table. All count writes go through here.
  PerioperativeNurseRecord withCounts(List<SurgicalCountItem> counts) {
    final next = List<SurgicalCountItem>.unmodifiable(counts);
    return copyWith(
      countsData: next,
      countsCorrect: next.isNotEmpty && next.every((c) => c.reconciles),
      updatedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'surgery_id': surgeryId,
    'patient_id': patientId,
    'encounter_id': encounterId,
    'scrub_nurse_name': scrubNurseName,
    'scrub_nurse_id': scrubNurseId,
    'circulating_nurse_name': circulatingNurseName,
    'circulating_nurse_id': circulatingNurseId,
    'patient_position': patientPosition,
    'pressure_area_protection': pressureAreaProtection,
    'skin_prep_solution': skinPrepSolution,
    'urinary_catheter': urinaryCatheter,
    'electrosurgical_pad_site': electrosurgicalPadSite,
    'counts_correct': countsCorrect,
    'counts_data': countsData.map((c) => c.toMap()).toList(),
    'counts_discrepancy_note': countsDiscrepancyNote,
    'wound_classification': woundClassification,
    'drains_placed': drainsPlaced.map((d) => d.toMap()).toList(),
    'specimens_collected': specimensCollected,
    'dressing_applied': dressingApplied,
    'nurse_notes': nurseNotes,
    'created_by': createdBy,
    'created_by_id': createdById,
    'updated_by': updatedBy,
    'updated_by_id': updatedById,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'version': version,
  };

  factory PerioperativeNurseRecord.fromMap(Map<String, dynamic> map) {
    return PerioperativeNurseRecord(
      id: map['id'] ?? '',
      surgeryId: map['surgery_id'] ?? '',
      patientId: map['patient_id'] ?? '',
      encounterId: map['encounter_id'] ?? '',
      scrubNurseName: map['scrub_nurse_name'],
      scrubNurseId: map['scrub_nurse_id'],
      circulatingNurseName: map['circulating_nurse_name'],
      circulatingNurseId: map['circulating_nurse_id'],
      patientPosition: map['patient_position'] ?? 'Supine',
      pressureAreaProtection: map['pressure_area_protection'],
      skinPrepSolution:
          map['skin_prep_solution'] ?? 'Chlorhexidine 2% in Alcohol',
      urinaryCatheter: map['urinary_catheter'] == true,
      electrosurgicalPadSite: map['electrosurgical_pad_site'],
      countsCorrect: map['counts_correct'] != false,
      countsData:
          (map['counts_data'] as List<dynamic>?)
              ?.map((item) => SurgicalCountItem.fromMap(item))
              .toList() ??
          [],
      countsDiscrepancyNote: map['counts_discrepancy_note'],
      woundClassification: map['wound_classification'] ?? 'Class I (Clean)',
      drainsPlaced:
          (map['drains_placed'] as List<dynamic>?)
              ?.map((item) => DrainItem.fromMap(item))
              .toList() ??
          [],
      specimensCollected:
          (map['specimens_collected'] as List<dynamic>?)
              ?.map((s) => s.toString())
              .toList() ??
          [],
      dressingApplied: map['dressing_applied'],
      nurseNotes: map['nurse_notes'],
      createdBy: map['created_by'] ?? 'System',
      createdById: map['created_by_id'],
      updatedBy: map['updated_by'],
      updatedById: map['updated_by_id'],
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(map['updated_at']?.toString() ?? '') ??
          DateTime.now(),
      version: map['version'] is int ? map['version'] as int : 0,
    );
  }

  PerioperativeNurseRecord copyWith({
    String? id,
    String? surgeryId,
    String? patientId,
    String? encounterId,
    String? scrubNurseName,
    String? scrubNurseId,
    String? circulatingNurseName,
    String? circulatingNurseId,
    String? patientPosition,
    String? pressureAreaProtection,
    String? skinPrepSolution,
    bool? urinaryCatheter,
    String? electrosurgicalPadSite,
    bool? countsCorrect,
    List<SurgicalCountItem>? countsData,
    String? countsDiscrepancyNote,
    String? woundClassification,
    List<DrainItem>? drainsPlaced,
    List<String>? specimensCollected,
    String? dressingApplied,
    String? nurseNotes,
    String? createdBy,
    String? createdById,
    String? updatedBy,
    String? updatedById,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? version,
    /// Withdraws a discrepancy note recorded against the wrong case.
    bool clearCountsDiscrepancyNote = false,
  }) {
    return PerioperativeNurseRecord(
      id: id ?? this.id,
      surgeryId: surgeryId ?? this.surgeryId,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      scrubNurseName: scrubNurseName ?? this.scrubNurseName,
      scrubNurseId: scrubNurseId ?? this.scrubNurseId,
      circulatingNurseName: circulatingNurseName ?? this.circulatingNurseName,
      circulatingNurseId: circulatingNurseId ?? this.circulatingNurseId,
      patientPosition: patientPosition ?? this.patientPosition,
      pressureAreaProtection:
          pressureAreaProtection ?? this.pressureAreaProtection,
      skinPrepSolution: skinPrepSolution ?? this.skinPrepSolution,
      urinaryCatheter: urinaryCatheter ?? this.urinaryCatheter,
      electrosurgicalPadSite:
          electrosurgicalPadSite ?? this.electrosurgicalPadSite,
      countsCorrect: countsCorrect ?? this.countsCorrect,
      countsData: countsData ?? this.countsData,
      countsDiscrepancyNote: clearCountsDiscrepancyNote
          ? null
          : (countsDiscrepancyNote ?? this.countsDiscrepancyNote),
      woundClassification: woundClassification ?? this.woundClassification,
      drainsPlaced: drainsPlaced ?? this.drainsPlaced,
      specimensCollected: specimensCollected ?? this.specimensCollected,
      dressingApplied: dressingApplied ?? this.dressingApplied,
      nurseNotes: nurseNotes ?? this.nurseNotes,
      createdBy: createdBy ?? this.createdBy,
      createdById: createdById ?? this.createdById,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedById: updatedById ?? this.updatedById,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      version: version ?? this.version,
    );
  }
}

// ============================================================================
// 4. PACU POST-ANESTHESIA RECOVERY RECORD MODELS
// ============================================================================

class AldreteScore {
  final int activity; // 2: Moves 4 extremities, 1: Moves 2, 0: Unable
  final int respiration; // 2: Deep breath/cough, 1: Dyspnea/shallow, 0: Apneic
  final int circulation; // 2: BP ±20% pre-op, 1: BP ±20-49%, 0: BP ±50%
  final int consciousness; // 2: Fully awake, 1: Arousable, 0: Unresponsive
  final int o2Saturation; // 2: >92% on room air, 1: Needs O2 for >90%, 0: <90%

  const AldreteScore({
    this.activity = 2,
    this.respiration = 2,
    this.circulation = 2,
    this.consciousness = 2,
    this.o2Saturation = 2,
  });

  int get totalScore =>
      activity + respiration + circulation + consciousness + o2Saturation;

  bool get isDischargeReady => totalScore >= 9;

  Map<String, dynamic> toMap() => {
    'activity': activity,
    'respiration': respiration,
    'circulation': circulation,
    'consciousness': consciousness,
    'o2Saturation': o2Saturation,
    'totalScore': totalScore,
  };

  factory AldreteScore.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const AldreteScore();
    return AldreteScore(
      activity: map['activity'] ?? 2,
      respiration: map['respiration'] ?? 2,
      circulation: map['circulation'] ?? 2,
      consciousness: map['consciousness'] ?? 2,
      o2Saturation: map['o2Saturation'] ?? 2,
    );
  }

  AldreteScore copyWith({
    int? activity,
    int? respiration,
    int? circulation,
    int? consciousness,
    int? o2Saturation,
  }) {
    return AldreteScore(
      activity: activity ?? this.activity,
      respiration: respiration ?? this.respiration,
      circulation: circulation ?? this.circulation,
      consciousness: consciousness ?? this.consciousness,
      o2Saturation: o2Saturation ?? this.o2Saturation,
    );
  }
}

/// One version of one PACU assessment.
///
/// Recovery is a series, not a state: Aldrete is scored on arrival and at
/// intervals until discharge, and the shape of that trend is the clinical
/// signal. Keeping only the latest values threw the trend away and made a
/// deteriorating patient indistinguishable from a stable one.
///
/// Assessments are never edited in place. Amending one appends a new version
/// carrying the same [observationId], and every version stays in the record's
/// own observations list — an amended entry must remain visible as amended,
/// alongside what it replaced and why. [PacuRecoveryRecord.currentObservations]
/// is the live chart; [PacuRecoveryRecord.versionsOf] is the audit trail.
class PacuObservation {
  /// Identity of the assessment, stable across its versions.
  final String observationId;

  /// 1 for the original entry, incremented by each amendment.
  final int version;

  /// When this version was written, as opposed to [recordedAt], which is when
  /// the assessment was taken and may itself be corrected by an amendment.
  final DateTime enteredAt;

  /// Why this version replaced the one before it. Null on the original.
  final String? amendmentReason;

  final DateTime recordedAt;
  final AldreteScore aldrete;
  final int painScore;
  final String airwayPatency;
  final String oxygenTherapy;
  final bool nauseaVomiting;
  final bool shivering;
  final String? notes;
  final String recordedBy;
  final String? recordedById;

  const PacuObservation({
    required this.observationId,
    required this.recordedAt,
    required this.enteredAt,
    this.version = 1,
    this.amendmentReason,
    this.aldrete = const AldreteScore(),
    this.painScore = 0,
    this.airwayPatency = 'Clear / Spontaneous',
    this.oxygenTherapy = 'Room Air',
    this.nauseaVomiting = false,
    this.shivering = false,
    this.notes,
    this.recordedBy = 'System',
    this.recordedById,
  });

  /// Ids follow the store's convention of a prefixed timestamp.
  static String newId() =>
      'obs_${DateTime.now().microsecondsSinceEpoch}';

  Map<String, dynamic> toMap() => {
    'observationId': observationId,
    'version': version,
    'enteredAt': enteredAt.toIso8601String(),
    'amendmentReason': amendmentReason,
    'recordedAt': recordedAt.toIso8601String(),
    'aldrete': aldrete.toMap(),
    'painScore': painScore,
    'airwayPatency': airwayPatency,
    'oxygenTherapy': oxygenTherapy,
    'nauseaVomiting': nauseaVomiting,
    'shivering': shivering,
    'notes': notes,
    'recordedBy': recordedBy,
    'recordedById': recordedById,
  };

  factory PacuObservation.fromMap(Map<String, dynamic> map) {
    final recordedAt =
        DateTime.tryParse(map['recordedAt']?.toString() ?? '') ??
        DateTime.now();
    return PacuObservation(
      // Entries written before assessments were versioned carry neither an id
      // nor a version; treat each as its own original.
      observationId:
          map['observationId']?.toString().isNotEmpty == true
          ? map['observationId'].toString()
          : 'obs_${recordedAt.microsecondsSinceEpoch}',
      version: map['version'] is int ? map['version'] as int : 1,
      enteredAt:
          DateTime.tryParse(map['enteredAt']?.toString() ?? '') ?? recordedAt,
      amendmentReason: map['amendmentReason'],
      recordedAt: recordedAt,
      aldrete: AldreteScore.fromMap(map['aldrete']),
      painScore: map['painScore'] ?? 0,
      airwayPatency: map['airwayPatency'] ?? 'Clear / Spontaneous',
      oxygenTherapy: map['oxygenTherapy'] ?? 'Room Air',
      nauseaVomiting: map['nauseaVomiting'] == true,
      shivering: map['shivering'] == true,
      notes: map['notes'],
      recordedBy: map['recordedBy'] ?? 'System',
      recordedById: map['recordedById'],
    );
  }

  PacuObservation copyWith({
    DateTime? recordedAt,
    AldreteScore? aldrete,
    int? painScore,
    String? airwayPatency,
    String? oxygenTherapy,
    bool? nauseaVomiting,
    bool? shivering,
    String? notes,
    String? recordedBy,
    String? recordedById,
  }) {
    return PacuObservation(
      observationId: observationId,
      version: version,
      enteredAt: enteredAt,
      amendmentReason: amendmentReason,
      recordedAt: recordedAt ?? this.recordedAt,
      aldrete: aldrete ?? this.aldrete,
      painScore: painScore ?? this.painScore,
      airwayPatency: airwayPatency ?? this.airwayPatency,
      oxygenTherapy: oxygenTherapy ?? this.oxygenTherapy,
      nauseaVomiting: nauseaVomiting ?? this.nauseaVomiting,
      shivering: shivering ?? this.shivering,
      notes: notes ?? this.notes,
      recordedBy: recordedBy ?? this.recordedBy,
      recordedById: recordedById ?? this.recordedById,
    );
  }
}

class PacuRecoveryRecord {
  final String id;
  final String surgeryId;
  final String patientId;
  final String encounterId;

  // Staff & Timing
  final String? pacuNurseName;
  final String? pacuNurseId;
  final DateTime? admissionTime;
  final DateTime? dischargeTime;

  // Scores
  final int initialAldreteScore;
  final int dischargeAldreteScore;

  /// The latest assessment. Derived from [observations] whenever one is added,
  /// and kept as a field so existing readers do not each re-derive it.
  final AldreteScore aldreteDetails;

  /// Every version of every assessment taken in PACU, held in this record's
  /// own row. Read the chart through [currentObservations] and the audit trail
  /// through [versionsOf]; this raw list contains superseded versions too.
  final List<PacuObservation> observations;

  // Clinical Parameters
  final String airwayPatency;
  final String oxygenTherapy;
  final int painScore; // 0 - 10 Numeric Rating Scale
  final bool nauseaVomiting;
  final bool shivering;

  // Handover & Exit
  final String dischargeDestination; // Surgical Ward, ICU, HDU, Discharge Home
  final String? handoverNurseName;
  final bool dischargeCriteriaMet;
  final String? pacuClinicalNotes;

  // Audit
  final String createdBy;
  final String? createdById;
  final String? updatedBy;
  final String? updatedById;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Incremented by the store on every write. See [StaleDossierRecordException].
  final int version;

  const PacuRecoveryRecord({
    required this.id,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
    this.pacuNurseName,
    this.pacuNurseId,
    this.admissionTime,
    this.dischargeTime,
    this.initialAldreteScore = 0,
    this.dischargeAldreteScore = 0,
    this.aldreteDetails = const AldreteScore(),
    this.observations = const [],
    this.airwayPatency = 'Clear / Spontaneous',
    this.oxygenTherapy = 'Room Air',
    this.painScore = 0,
    this.nauseaVomiting = false,
    this.shivering = false,
    this.dischargeDestination = 'Surgical Ward',
    this.handoverNurseName,
    this.dischargeCriteriaMet = false,
    this.pacuClinicalNotes,
    this.createdBy = 'System',
    this.createdById,
    this.updatedBy,
    this.updatedById,
    required this.createdAt,
    required this.updatedAt,
    this.version = 0,
  });

  /// The chart as it currently stands: the latest version of each assessment,
  /// in the order the assessments were taken.
  List<PacuObservation> get currentObservations {
    final latest = <String, PacuObservation>{};
    for (final o in observations) {
      final held = latest[o.observationId];
      if (held == null || o.version > held.version) {
        latest[o.observationId] = o;
      }
    }
    return List<PacuObservation>.unmodifiable(
      latest.values.toList()
        ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt)),
    );
  }

  /// Every version of one assessment, oldest first. A single entry means it
  /// has never been amended.
  List<PacuObservation> versionsOf(String observationId) {
    return List<PacuObservation>.unmodifiable(
      observations.where((o) => o.observationId == observationId).toList()
        ..sort((a, b) => a.version.compareTo(b.version)),
    );
  }

  /// Whether this assessment has been amended since it was first entered.
  bool isAmended(String observationId) =>
      observations.where((o) => o.observationId == observationId).length > 1;

  /// Records a new assessment.
  PacuRecoveryRecord withObservation(PacuObservation observation) =>
      _withObservations([...observations, observation]);

  /// Amends an assessment by appending a new version of it.
  ///
  /// Nothing is removed: the superseded version stays in the record so the
  /// chart can show what was changed, by whom and why. Amending an assessment
  /// that is not in the record leaves it untouched.
  PacuRecoveryRecord withAmendedObservation(
    PacuObservation amended, {
    required String reason,
    required String amendedBy,
    String? amendedById,
  }) {
    final existing = versionsOf(amended.observationId);
    if (existing.isEmpty) return this;

    final next = PacuObservation(
      observationId: amended.observationId,
      version: existing.last.version + 1,
      enteredAt: DateTime.now(),
      amendmentReason: reason,
      recordedAt: amended.recordedAt,
      aldrete: amended.aldrete,
      painScore: amended.painScore,
      airwayPatency: amended.airwayPatency,
      oxygenTherapy: amended.oxygenTherapy,
      nauseaVomiting: amended.nauseaVomiting,
      shivering: amended.shivering,
      notes: amended.notes,
      recordedBy: amendedBy,
      recordedById: amendedById,
    );
    return _withObservations([...observations, next]);
  }

  /// Re-derives the record's summary from the chart.
  ///
  /// The series is the record; the snapshot fields track the latest assessment
  /// on it. [initialAldreteScore] is fixed by the earliest assessment — the
  /// score on arrival does not change because the patient was reassessed, nor
  /// because a later entry was amended.
  PacuRecoveryRecord _withObservations(List<PacuObservation> all) {
    final updated = copyWith(
      observations: List<PacuObservation>.unmodifiable(all),
      updatedAt: DateTime.now(),
    );
    final chart = updated.currentObservations;
    if (chart.isEmpty) return updated;

    final latest = chart.last;
    return updated.copyWith(
      aldreteDetails: latest.aldrete,
      painScore: latest.painScore,
      airwayPatency: latest.airwayPatency,
      oxygenTherapy: latest.oxygenTherapy,
      nauseaVomiting: latest.nauseaVomiting,
      shivering: latest.shivering,
      initialAldreteScore: chart.first.aldrete.totalScore,
      admissionTime: admissionTime ?? chart.first.recordedAt,
    );
  }

  /// An empty record for a case that has not reached PACU documentation yet.
  /// See [PerioperativeNurseRecord.seed] for why write paths must start here
  /// rather than constructing a record field-by-field.
  factory PacuRecoveryRecord.seed({
    required String surgeryId,
    required String patientId,
    required String encounterId,
  }) {
    final now = DateTime.now();
    return PacuRecoveryRecord(
      id: '',
      surgeryId: surgeryId,
      patientId: patientId,
      encounterId: encounterId,
      createdAt: now,
      updatedAt: now,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'surgery_id': surgeryId,
    'patient_id': patientId,
    'encounter_id': encounterId,
    'pacu_nurse_name': pacuNurseName,
    'pacu_nurse_id': pacuNurseId,
    'admission_time': admissionTime?.toIso8601String(),
    'discharge_time': dischargeTime?.toIso8601String(),
    'initial_aldrete_score': initialAldreteScore,
    'discharge_aldrete_score': dischargeAldreteScore,
    'aldrete_details': aldreteDetails.toMap(),
    'observations': observations.map((o) => o.toMap()).toList(),
    'airway_patency': airwayPatency,
    'oxygen_therapy': oxygenTherapy,
    'pain_score': painScore,
    'nausea_vomiting': nauseaVomiting,
    'shivering': shivering,
    'discharge_destination': dischargeDestination,
    'handover_nurse_name': handoverNurseName,
    'discharge_criteria_met': dischargeCriteriaMet,
    'pacu_clinical_notes': pacuClinicalNotes,
    'created_by': createdBy,
    'created_by_id': createdById,
    'updated_by': updatedBy,
    'updated_by_id': updatedById,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'version': version,
  };

  factory PacuRecoveryRecord.fromMap(Map<String, dynamic> map) {
    return PacuRecoveryRecord(
      id: map['id'] ?? '',
      surgeryId: map['surgery_id'] ?? '',
      patientId: map['patient_id'] ?? '',
      encounterId: map['encounter_id'] ?? '',
      pacuNurseName: map['pacu_nurse_name'],
      pacuNurseId: map['pacu_nurse_id'],
      admissionTime: DateTime.tryParse(map['admission_time']?.toString() ?? ''),
      dischargeTime: DateTime.tryParse(map['discharge_time']?.toString() ?? ''),
      initialAldreteScore: map['initial_aldrete_score'] ?? 0,
      dischargeAldreteScore: map['discharge_aldrete_score'] ?? 0,
      aldreteDetails: AldreteScore.fromMap(map['aldrete_details']),
      observations:
          (map['observations'] as List<dynamic>?)
              ?.map((o) => PacuObservation.fromMap(o))
              .toList() ??
          const [],
      airwayPatency: map['airway_patency'] ?? 'Clear / Spontaneous',
      oxygenTherapy: map['oxygen_therapy'] ?? 'Room Air',
      painScore: map['pain_score'] ?? 0,
      nauseaVomiting: map['nausea_vomiting'] == true,
      shivering: map['shivering'] == true,
      dischargeDestination: map['discharge_destination'] ?? 'Surgical Ward',
      handoverNurseName: map['handover_nurse_name'],
      dischargeCriteriaMet: map['discharge_criteria_met'] == true,
      pacuClinicalNotes: map['pacu_clinical_notes'],
      createdBy: map['created_by'] ?? 'System',
      createdById: map['created_by_id'],
      updatedBy: map['updated_by'],
      updatedById: map['updated_by_id'],
      createdAt:
          DateTime.tryParse(map['created_at']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(map['updated_at']?.toString() ?? '') ??
          DateTime.now(),
      version: map['version'] is int ? map['version'] as int : 0,
    );
  }

  PacuRecoveryRecord copyWith({
    String? id,
    String? surgeryId,
    String? patientId,
    String? encounterId,
    String? pacuNurseName,
    String? pacuNurseId,
    DateTime? admissionTime,
    DateTime? dischargeTime,
    int? initialAldreteScore,
    int? dischargeAldreteScore,
    AldreteScore? aldreteDetails,
    List<PacuObservation>? observations,
    String? airwayPatency,
    String? oxygenTherapy,
    int? painScore,
    bool? nauseaVomiting,
    bool? shivering,
    String? dischargeDestination,
    String? handoverNurseName,
    bool? dischargeCriteriaMet,
    String? pacuClinicalNotes,
    String? createdBy,
    String? createdById,
    String? updatedBy,
    String? updatedById,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? version,
    /// Withdraws a discharge recorded in error, returning the patient to PACU.
    bool clearDischargeTime = false,
    bool clearAdmissionTime = false,
  }) {
    return PacuRecoveryRecord(
      id: id ?? this.id,
      surgeryId: surgeryId ?? this.surgeryId,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      pacuNurseName: pacuNurseName ?? this.pacuNurseName,
      pacuNurseId: pacuNurseId ?? this.pacuNurseId,
      admissionTime:
          clearAdmissionTime ? null : (admissionTime ?? this.admissionTime),
      dischargeTime:
          clearDischargeTime ? null : (dischargeTime ?? this.dischargeTime),
      initialAldreteScore: initialAldreteScore ?? this.initialAldreteScore,
      dischargeAldreteScore:
          dischargeAldreteScore ?? this.dischargeAldreteScore,
      aldreteDetails: aldreteDetails ?? this.aldreteDetails,
      observations: observations ?? this.observations,
      airwayPatency: airwayPatency ?? this.airwayPatency,
      oxygenTherapy: oxygenTherapy ?? this.oxygenTherapy,
      painScore: painScore ?? this.painScore,
      nauseaVomiting: nauseaVomiting ?? this.nauseaVomiting,
      shivering: shivering ?? this.shivering,
      dischargeDestination: dischargeDestination ?? this.dischargeDestination,
      handoverNurseName: handoverNurseName ?? this.handoverNurseName,
      dischargeCriteriaMet: dischargeCriteriaMet ?? this.dischargeCriteriaMet,
      pacuClinicalNotes: pacuClinicalNotes ?? this.pacuClinicalNotes,
      createdBy: createdBy ?? this.createdBy,
      createdById: createdById ?? this.createdById,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedById: updatedById ?? this.updatedById,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      version: version ?? this.version,
    );
  }
}
