import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/drug.dart';
import '../models/drug_product.dart';
import '../models/allergen_catalog.dart';
import '../models/presenting_complaint.dart';
import '../models/patient_allergy.dart';
import 'allergy_conflict_engine.dart';
import '../models/surface_layout.dart';
import '../models/pharmacy_stock.dart';
import '../models/stock_requisition.dart';

import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/anthropometric_measurement.dart';
import '../models/ward_board.dart';
import '../models/clinical_action_models.dart';
import '../models/staff_credentials.dart';
import '../models/surgical_dossier_models.dart';
import '../models/clinical_entry.dart';
import '../models/immunisation.dart';
import '../models/patient_history.dart';
import '../models/clinical_note_type.dart';
import '../models/checkpoint_form.dart';
import '../models/clinical_authorship.dart';
import '../models/clinical_note_version.dart';
import '../models/clinical_plan_model.dart';
import '../models/staged_medication_change.dart';
import '../models/clinical_plan_template.dart';
import '../models/clinical_value_interpretation.dart';
import '../models/clinical_service.dart';
import '../models/diagnosis_model.dart' hide DiagnosisPriority;
import '../models/fluid_record.dart';
import '../models/transfusion.dart';
import '../models/roster_models.dart';
import '../models/roster_board.dart';
import '../models/user_profile.dart';
import '../models/operation_theater.dart';
import '../models/outpatient_clinic.dart';
import '../models/patient.dart';
import '../models/ward.dart';
import '../models/service_line.dart';
import '../models/pregnancy.dart';
import '../models/labour_record.dart';
import '../models/delivery_record.dart';
import '../models/antenatal_visit.dart';
import '../models/er_room.dart';
import '../models/master_data_audit_event.dart';
import 'auth_service.dart';
import 'database_service.dart';
import 'scoped_channels.dart';
import 'shared_stream.dart';
import 'medication_scheduler_service.dart';
import '../../app/utils/app_datetime_utils.dart';
import '../models/fluid_calculators.dart';
import '../models/clinical_module.dart';
import '../models/clinical_module_record.dart';
import '../models/stoma_pathway.dart';
import '../models/stoma_observation.dart';
import '../models/stump_pathway.dart';
import '../models/stump_observation.dart';
import '../models/fracture.dart';
import '../models/primary_survey.dart';
import '../../app/utils/uuid_v4.dart';
import '../models/module_episode.dart';
import '../models/physio_episode.dart';
import '../models/physio_session.dart';
import '../models/physio_goal.dart';
import '../models/mhpss_episode.dart';
import '../models/mhpss_session.dart';
import '../models/mhpss_safety_plan.dart';
import '../models/mhpss_session_note.dart';
import '../models/therapy_group_session.dart';
import '../models/blood_unit.dart';
import '../models/blood_compatibility.dart';
import '../models/blood_donor.dart';
import '../models/lab_models.dart';
import '../models/imaging_models.dart';
import '../models/order_history.dart';
import '../models/standing_order_schedule.dart';
import '../models/lab_worklist.dart';
import '../models/mci_event.dart';
import '../models/mci_incident.dart';
import '../models/mci_tag_stock.dart';
import '../models/mci_intake.dart';
import '../models/triage_event.dart';
import '../models/smart_tools/smart_phrase.dart';
import '../models/dictionary_word.dart';
import '../models/follow_up_due.dart';
import '../models/clinical_action_step.dart';
import '../models/lab_draw_schedule.dart';
import '../models/consent.dart';

/// Supabase/Postgres implementation of [DatabaseService].
///
/// Targets the schema in supabase/migrations/20260822193000 onward — see
/// docs/supabase_migration/field_inventory.md and schema_erd.md for the
/// design rationale (27 Firestore collections -> 17 tables, the 12-way
/// ActionCategory collapse into one `actions` table, etc.).
///
/// NOT wired up as the active implementation yet (see service_provider.dart)
/// — that's a later phase. Every call here assumes `Supabase.instance.client`
/// has already been initialized via `Supabase.initialize(...)` (Phase 3's
/// job); this file does not perform that initialization itself.
class SupabaseDatabaseService implements DatabaseService {
  SupabaseClient get _db => Supabase.instance.client;

  // ===========================================================================
  // Generic camelCase (Dart model) <-> snake_case (Postgres column) row
  // translation. Top-level keys only — JSONB column *values* (schedule,
  // course, payload, details, history, metadata, changes) pass
  // through completely untouched, keeping whatever internal shape the owning
  // Dart model's own toMap()/fromMap() already expects.
  // ===========================================================================

  static String _camelToSnake(String s) {
    final buffer = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      final isUpper = ch.toUpperCase() == ch && ch.toLowerCase() != ch;
      if (isUpper) {
        if (i > 0) buffer.write('_');
        buffer.write(ch.toLowerCase());
      } else {
        buffer.write(ch);
      }
    }
    return buffer.toString();
  }

  static String _snakeToCamel(String s) {
    final parts = s.split('_');
    if (parts.isEmpty) return s;
    final buffer = StringBuffer(parts.first);
    for (final part in parts.skip(1)) {
      if (part.isEmpty) continue;
      buffer.write(part[0].toUpperCase());
      buffer.write(part.substring(1));
    }
    return buffer.toString();
  }

  /// Converts a Dart model's toMap() output (camelCase keys) into a Postgres
  /// row (snake_case keys). [overrides] handles the rare column that doesn't
  /// follow mechanical camelCase->snake_case conversion; [drop] removes keys
  /// entirely (typically 'id', so Postgres's own `default gen_random_uuid()`
  /// assigns it on insert instead of a client-supplied value).
  static Map<String, dynamic> _toRow(
    Map<String, dynamic> camelMap, {
    Map<String, String> overrides = const {},
    Set<String> drop = const {},
  }) {
    final row = <String, dynamic>{};
    camelMap.forEach((key, value) {
      if (drop.contains(key)) return;
      row[overrides[key] ?? _camelToSnake(key)] = value;
    });
    return row;
  }

  /// Converts a Postgres row (snake_case keys) into a camelCase map suitable
  /// for a Dart model's fromMap().
  static Map<String, dynamic> _toModelMap(
    Map<String, dynamic> row, {
    Map<String, String> overrides = const {},
  }) {
    final map = <String, dynamic>{};
    row.forEach((key, value) {
      map[overrides[key] ?? _snakeToCamel(key)] = value;
    });
    return map;
  }

  // MedicationOrder is the one model whose Dart field name doesn't
  // mechanically snake_case to its column name (`maxDoseAmountPer24h` would
  // naively become `max_dose_amount_per24h`, but the migration named the
  // column `max_dose_amount_per_24h`).
  static const Map<String, String> _medOrderToRow = {
    'maxDoseAmountPer24h': 'max_dose_amount_per_24h',
  };
  static const Map<String, String> _medOrderToModel = {
    'max_dose_amount_per_24h': 'maxDoseAmountPer24h',
  };

  // What an order row never takes from the app: its id, and the pharmacy's
  // check, which triggers and verify_medication_order own (20260912100000).
  // Leaving them out means an ordinary save can't undo a pharmacist's check,
  // and the app works against a database that doesn't have them yet.
  // What a physiotherapy episode row never takes from the app. The guard
  // trigger stamps updated_at on every change, sets ended_at when a course
  // reaches a resting state, and clears it again when one reopens. Sending
  // our own values would let a stale client resurrect a closed episode, or
  // close a reopened one.
  // What an MHPSS episode row never takes from the app. The guard stamps
  // updated_at and summary_updated_at, opens and closes ended_at, and
  // appends the audit entry when an episode is hidden or unhidden --
  // which is the one entry nobody should be able to write by hand.
  static const Set<String> _mhpssEpisodeServerKeys = {
    'id',
    'updatedAt',
    'endedAt',
    'summaryUpdatedAt',
    'history',
  };

  static const Set<String> _physioEpisodeServerKeys = {
    'id',
    'updatedAt',
    'endedAt',
  };

  static const Set<String> _orderServerKeys = {
    'id',
    'verificationStatus',
    'verifiedBy',
    'verifiedById',
    'verifiedAt',
    'verificationNote',
    'supply',
    // The allergy gate's (20260930100000): what it found, when, and who
    // overrode it.
    'allergyConflicts',
    'allergyCheckedAt',
    'allergyOverrideById',
  };

  /// The allergy gate's refusal as the app's AllergyConflictException, or
  /// null for any other error. Checked wherever an order row is written.
  static AllergyConflictException? _allergyRefusal(PostgrestException e, {String? medicationName}) =>
      e.hint == AllergyConflictException.serverHint
          ? AllergyConflictException.fromServerDetail(e.details?.toString(), fallbackName: medicationName)
          : null;

  // ===========================================================================
  // `actions` table adapter — the collapsed target for 11 of the 12
  // ActionCategory kinds (medication stays in medication_orders; see
  // actions_and_fluids.sql). Splits/rebuilds around the 14 common
  // ClinicalAction fields; everything else lives in `details` jsonb.
  String? get _currentUserId {
    if (Get.isRegistered<AuthService>()) {
      final uid = Get.find<AuthService>().currentUser?.uid;
      if (uid != null && uid.isNotEmpty) return uid;
    }
    return _db.auth.currentUser?.id;
  }

  static const List<String> _actionCommonKeys = [
    'id',
    'patientId',
    'encounterId',
    'planId',
    'diagnosisId',
    'requestedById',
    'createdAt',
    'updatedAt',
    'priority',
    'status',
    'actionCategory',
    'title',
    'description',
    'urgency',
  ];

  static const List<String> _actionExcludedFromDetails = [
    'requestedBy',
    'procedures',
    'operativeReport',
    'anesthesiaRecord',
    'nursingRecord',
    'operatingSurgeon',
    'assistantSurgeon',
    'anesthesiaDoctor',
    'anesthesiaTechnician',
    'scrubNurse',
    'circulatingNurse',
    'preOpDiagnosis',
    'postOpDiagnosis',
    'patientPosition',
    'procedureDescription',
    'findings',
    'surgicalNotes',
    'postOpPlan',
    'anesthesiaType',
  ];

  Map<String, dynamic> _actionToRow(ClinicalAction action) {
    final full = {...action.toMap(), ...action.carriedDetails};
    final details = <String, dynamic>{};
    full.forEach((key, value) {
      if (!_actionCommonKeys.contains(key) &&
          !_actionExcludedFromDetails.contains(key)) {
        details[key] = value;
      }
    });
    return {
      'patient_id': action.patientId,
      'encounter_id': action.encounterId,
      'plan_id': action.planId,
      'diagnosis_id': action.diagnosisId,
      'requested_by_id': action.requestedById ?? _currentUserId,
      'created_at': AppDateTimeUtils.toUtcIsoRequired(action.createdAt),
      'updated_at': AppDateTimeUtils.toUtcIsoRequired(action.updatedAt),
      'priority': action.actionCategory == ActionCategory.surgery
          ? null
          : action.priority.name,
      'status': action.status,
      'category': action.actionCategory.name,
      'title': action.title,
      'description': action.description,
      'urgency': action is SurgeryActionOrder ? action.urgency : null,
      'details': details,
    };
  }

  /// Merges the common columns back with `details` into one flat map and
  /// hands it to the existing [parseClinicalActionFromMap] dispatcher —
  /// per-category parsing is never reimplemented here.
  static ClinicalAction _actionFromRow(Map<String, dynamic> row) {
    final details = Map<String, dynamic>.from(row['details'] as Map? ?? {});
    final category = row['category'] as String;
    final merged = <String, dynamic>{
      ...details,
      'id': row['id'],
      'patientId': row['patient_id'],
      'encounterId': row['encounter_id'],
      'planId': row['plan_id'],
      'diagnosisId': row['diagnosis_id'],
      'requestedById': row['requested_by_id'],
      'requestedBy': row['requested_by_id'] ?? 'Clinician',
      'createdAt': row['created_at'],
      'updatedAt': row['updated_at'],
      'priority': row['priority'],
      'status': row['status'],
      'actionCategory': category,
      'title': row['title'],
      'description': row['description'],
      'urgency': row['urgency'],
      'acknowledgedAt': row['acknowledged_at'],
      'acknowledgedById': row['acknowledged_by'],
      'acknowledgedBy': row['acknowledged_by_name'],
    };
    return parseClinicalActionFromMap(
      merged,
      docId: row['id'] as String,
      categoryName: category,
    );
  }

  // ===========================================================================
  // `clinical_entries` adapter — consolidates 8 mutually-exclusive nullable
  // payload fields into one `payload jsonb` column tagged by `type`.
  // ===========================================================================

  // Every top-level key of ClinicalEntry.toMap(). What is NOT in this list
  // falls through to the payload column, so a field added to the model and
  // forgotten here would be silently buried inside the note body.
  static const List<String> _clinicalEntryCommonKeys = [
    'id',
    'encounterId',
    'patientId',
    'type',
    'authorId',
    'authorName',
    'authorRole',
    'authorDepartment',
    'createdAt',
    'updatedAt',
    'version',
    'previousVersionId',
    'narrativeProvenance',
    ..._clinicalEntryServerOwnedKeys,
  ];

  // Read from the row, never written back to it. The lifecycle belongs to
  // sign_clinical_note() and its two siblings; guard_clinical_entry_write()
  // raises on any other path, so sending these would at best be pointless and
  // at worst refuse an otherwise valid save on stale client state.
  static const List<String> _clinicalEntryServerOwnedKeys = [
    'status',
    'authorProfileId',
    'signedBy',
    'signedById',
    'signedAt',
    'cosignedBy',
    'cosignedById',
    'cosignedAt',
    'errorReason',
    'parentNoteId',
    'addendumReason',
    'createdFromId',
  ];

  static Map<String, dynamic> _clinicalEntryToRow(ClinicalEntry entry) {
    final full = entry.toMap();
    final remaining = Map<String, dynamic>.from(full)
      ..removeWhere((key, _) => _clinicalEntryCommonKeys.contains(key));
    // Exactly one of the 8 payload keys survives (they're mutually
    // exclusive and toMap() strips nulls) — take its value directly rather
    // than needing to know its key name for storage.
    final payload = remaining.isNotEmpty
        ? remaining.values.first
        : <String, dynamic>{};
    return {
      'encounter_id': entry.encounterId,
      'patient_id': entry.patientId,
      'type': entry.typeCode,
      'author_id': entry.authorId,
      'author_name': entry.authorName,
      'author_role': entry.authorRole,
      'author_department': entry.authorDepartment,
      'created_at': AppDateTimeUtils.toUtcIsoRequired(entry.createdAt),
      'updated_at': AppDateTimeUtils.toUtcIso(entry.updatedAt),
      'version': entry.version,
      'previous_version_id': entry.previousVersionId,
      'payload': payload,
      // Written by the client, unlike the server-owned keys below: only the
      // client knows whether a sentence was typed, dictated, generated or
      // drafted by a model. The guard trigger freezes it once the note is
      // signed, which is the property that matters.
      'narrative_provenance': entry.narrativeProvenance,
    };
    // Deliberately absent: every key in _clinicalEntryServerOwnedKeys.
  }

  static ClinicalEntry _clinicalEntryFromRow(Map<String, dynamic> row) {
    final type = row['type'] as String;
    final merged = <String, dynamic>{
      'id': row['id'],
      'encounterId': row['encounter_id'],
      'patientId': row['patient_id'],
      'type': type,
      'authorId': row['author_id'],
      'authorName': row['author_name'],
      'authorRole': row['author_role'],
      'authorDepartment': row['author_department'],
      'createdAt': row['created_at'],
      'updatedAt': row['updated_at'],
      'version': row['version'],
      'previousVersionId': row['previous_version_id'],
      'status': row['status'],
      'authorProfileId': row['author_profile_id'],
      'signedBy': row['signed_by'],
      'signedById': row['signed_by_id'],
      'signedAt': row['signed_at'],
      'cosignedBy': row['cosigned_by'],
      'cosignedById': row['cosigned_by_id'],
      'cosignedAt': row['cosigned_at'],
      'errorReason': row['error_reason'],
      'parentNoteId': row['parent_note_id'],
      'addendumReason': row['addendum_reason'],
      'createdFromId': row['created_from_id'],
      'narrativeProvenance': row['narrative_provenance'],
      // The payload's original field key equals ClinicalEntryType's .name
      // exactly (verified against clinical_entry.dart), so `type` doubles
      // as the key to restore it under.
      type: row['payload'],
    };
    return ClinicalEntry.fromMap(merged, docId: row['id'] as String);
  }

  // ===========================================================================
  // Generic N-stream "combine latest, flatten, sort" merge — same shape as
  // FirebaseDatabaseService's private _combineActionCategoryStreams, reused
  // here for the actions+medication_orders 2-way merge (was a 12-way merge
  // across Firestore collections; now 2, across two Postgres tables).
  // ===========================================================================

  Stream<List<ClinicalAction>> _combineActionStreams(
    List<Stream<List<ClinicalAction>>> streams,
  ) {
    late StreamController<List<ClinicalAction>> controller;
    final latest = List.generate(streams.length, (_) => <ClinicalAction>[]);
    final received = List.filled(streams.length, false);
    final subs = <StreamSubscription<List<ClinicalAction>>>[];
    var scheduled = false;

    controller = StreamController<List<ClinicalAction>>.broadcast(
      onListen: () {
        received.fillRange(0, received.length, false);
        for (var i = 0; i < streams.length; i++) {
          subs.add(
            streams[i].listen((actions) {
              latest[i] = actions;
              received[i] = true;
              // Hold the first merge until every source has reported. Merging
              // as soon as one had published a list missing the other table -
              // medication orders without the actions, so no disposition order
              // and no Disposition tab until the rest arrived.
              if (received.contains(false)) return;
              if (!scheduled) {
                scheduled = true;
                scheduleMicrotask(() {
                  scheduled = false;
                  if (!controller.isClosed) {
                    final allRaw = latest.expand((l) => l).toList();
                    final deduplicated = <ClinicalAction>[];
                    final seenIds = <String>{};
                    for (final a in allRaw) {
                      if (seenIds.add(a.id)) {
                        deduplicated.add(a);
                      }
                    }
                    deduplicated.sort(
                      (a, b) => b.createdAt.compareTo(a.createdAt),
                    );
                    controller.add(deduplicated);
                  }
                });
              }
            }, onError: controller.addError),
          );
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
        subs.clear();
      },
    );
    return controller.stream;
  }

  // ===========================================================================
  // Patients
  // ===========================================================================

  /// Every patient, read in pages: a table stream returns at most
  /// [_pageSize] rows, and the patients past that went missing from search
  /// and the lists, inviting a second registration.
  @override
  Stream<List<Patient>> getPatientsStream() {
    return _scoped.watchGroup('caseload', ['patients'], () async {
      final rows = await _allPages(
        (from, to) => _db.from('patients').select().order('updated_at', ascending: false).order('id').range(from, to),
      );
      return [for (final r in rows) Patient.fromMap(_toModelMap(r), docId: r['id'] as String)];
    });
  }

  @override
  Future<List<Patient>> getPatientsOnce() async {
    final rows = await _allPages(
      (from, to) => _db.from('patients').select().order('name').order('id').range(from, to),
    );
    return [for (final r in rows) Patient.fromMap(_toModelMap(r), docId: r['id'] as String)];
  }

  @override
  Future<String> addPatient(Patient patient) async {
    final effectiveCreatedBy = patient.createdBy ?? _db.auth.currentUser?.id;
    final patientToInsert = patient.createdBy != effectiveCreatedBy
        ? patient.copyWith(createdBy: effectiveCreatedBy)
        : patient;
    final row = _toRow(patientToInsert.toMap(), drop: _patientServerKeys);
    final inserted = await _db
        .from('patients')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updatePatient(Patient patient) async {
    final row = _toRow(patient.toMap(), drop: _patientServerKeys);
    await _db.from('patients').update(row).eq('id', patient.id);
  }

  // What a patient row never takes from the app: its id, its record number
  // (issued on insert, never changed: 20261223100000), the allergy status
  // the database derives from patient_allergies (20260928100000), and who
  // the patient is - identification and merge set those (20261226200000).
  static const Set<String> _patientServerKeys = {
    'id',
    'mrn',
    'allergyStatus',
    'allergyHighRisk',
    'allergyReviewedAt',
    'allergyReviewedById',
    'allergyReviewedByName',
    'is_unidentified',
    'identity_status',
    'identified_at',
    'identified_by_id',
    'is_merged',
    'merged_into_id',
    'merged_at',
    'merged_by_id',
    'merge_notes',
  };

  // What an allergy row never takes from the app: the guard stamps who
  // recorded and verified it, and keeps its history.
  static const Set<String> _patientAllergyServerKeys = {
    'id',
    'recordedAt',
    'recordedById',
    'verifiedAt',
    'verifiedByName',
    'updatedAt',
    'history',
    'legacyText',
  };

  StateError _allergyError(PostgrestException e, PatientAllergy allergy) => StateError(
        e.code == '23505' ? '${allergy.substance} is already on the record.' : e.message,
      );

  @override
  Stream<List<PatientAllergy>> getPatientAllergiesStream(String patientId) {
    return _scopedRows('patient_allergies', 'patient_id', patientId)
        .map((rows) => [
              for (final r in rows) PatientAllergy.fromMap(_toModelMap(r), docId: r['id'] as String),
            ]..sort((a, b) => a.recordedAt.compareTo(b.recordedAt)));
  }

  @override
  Future<List<PatientAllergy>> getPatientAllergiesOnce(String patientId) async {
    final rows = await _db.from('patient_allergies').select().eq('patient_id', patientId);
    return [
      for (final r in rows) PatientAllergy.fromMap(_toModelMap(r), docId: r['id'] as String),
    ];
  }

  @override
  Future<String> addPatientAllergy(PatientAllergy allergy) async {
    final row = _toRow(allergy.toMap(), drop: _patientAllergyServerKeys);
    if (allergy.recordedByName == null) row.remove('recorded_by_name');
    try {
      final inserted = await _db.from('patient_allergies').insert(row).select('id').single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      throw _allergyError(e, allergy);
    }
  }

  @override
  Future<void> updatePatientAllergy(PatientAllergy allergy) async {
    final row = _toRow(allergy.toMap(), drop: {..._patientAllergyServerKeys, 'recordedByName'});
    try {
      await _db.from('patient_allergies').update(row).eq('id', allergy.id);
    } on PostgrestException catch (e) {
      throw _allergyError(e, allergy);
    }
  }

  @override
  Future<void> setPatientAllergyStatus(String patientId, PatientAllergyStatus status) async {
    try {
      await _db.rpc('set_patient_allergy_status', params: {
        'p_patient_id': patientId,
        'p_status': status.name,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> reviewPatientAllergies(String patientId) async {
    try {
      await _db.rpc('review_patient_allergies', params: {'p_patient_id': patientId});
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  // ===========================================================================
  // Patient history (20261229100000): read with the chart, written by RPC
  // ===========================================================================

  @override
  Stream<List<PatientHistoryEntry>> getPatientHistoryEntriesStream(String patientId) =>
      _scopedRows('patient_history_entries', 'patient_id', patientId, orderBy: 'recorded_at').map((rows) => [
            for (final r in rows) PatientHistoryEntry.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]);

  @override
  Stream<List<PatientHistoryReview>> getPatientHistoryReviewsStream(String patientId) =>
      _scopedRows('patient_history_reviews', 'patient_id', patientId, orderBy: 'reviewed_at', ascending: false)
          .map((rows) => [
                for (final r in rows) PatientHistoryReview.fromMap(_toModelMap(r), docId: r['id'] as String),
              ].whereType<PatientHistoryReview>().toList());

  @override
  Stream<List<SurgeryActionOrder>> getSurgeriesForPatientStream(String patientId) =>
      _scopedRows('actions', 'patient_id', patientId, also: const {'category': 'surgery'})
          .map((rows) => [for (final r in rows) _actionFromRow(r) as SurgeryActionOrder]);

  @override
  Future<String> savePatientHistoryEntry(PatientHistoryEntry entry, {String? encounterId}) async {
    try {
      final id = await _db.rpc('save_patient_history_entry', params: {
        'p_id': entry.id.isEmpty ? null : entry.id,
        'p_patient_id': entry.patientId,
        'p_section': entry.section.wire,
        'p_summary': entry.summary,
        'p_details': entry.details,
        'p_occurred_on': AppDateTimeUtils.toDateOnlyIso(entry.occurredOn),
        'p_occurred_precision': entry.occurredPrecision?.wire,
        'p_occurred_note': entry.occurredNote,
        'p_source': entry.source.wire,
        'p_status': entry.status.wire,
        'p_status_reason': entry.statusReason,
        'p_notes': entry.notes,
        'p_encounter_id': encounterId,
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> strikePatientHistoryEntry(String entryId, String reason) async {
    try {
      await _db.rpc('strike_patient_history_entry', params: {'p_id': entryId, 'p_reason': reason});
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> addReportedCondition({
    required String patientId,
    required String name,
    String? icd10Code,
    String? icd10Title,
    DateTime? onsetDate,
    bool resolved = false,
    HistorySource source = HistorySource.patient,
    String? notes,
  }) async {
    try {
      final id = await _db.rpc('add_reported_condition', params: {
        'p_patient_id': patientId,
        'p_name': name,
        'p_icd10_code': icd10Code,
        'p_icd10_title': icd10Title,
        'p_onset_date': AppDateTimeUtils.toDateOnlyIso(onsetDate),
        'p_resolved': resolved,
        'p_source': source.wire,
        'p_notes': notes,
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> reviewPatientHistory(
    String patientId,
    Set<HistorySection> sections, {
    String? encounterId,
    Set<HistorySection> nothingToReport = const {},
  }) async {
    try {
      await _db.rpc('review_patient_history', params: {
        'p_patient_id': patientId,
        'p_sections': [for (final s in sections) s.wire],
        'p_encounter_id': encounterId,
        'p_nothing_to_report': [for (final s in nothingToReport) s.wire],
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<HistoryReviewPolicy> getHistoryReviewPolicy() async {
    final row = await _db.from('hospital_settings').select('history_review_days').maybeSingle();
    return HistoryReviewPolicy.fromJson(row?['history_review_days']);
  }

  @override
  Future<ClinicalEntry?> getLatestHistoryNote(String patientId) async {
    final rows = await _db
        .from('clinical_entries')
        .select()
        .eq('patient_id', patientId)
        .inFilter('type', ['initialAssessment', 'fullHxEx'])
        .eq('status', 'signed')
        .order('created_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : _clinicalEntryFromRow(rows.first);
  }

  @override
  Stream<List<MedicationReconciliation>> getMedicationReconciliationsStream(String encounterId) =>
      _scopedRows('medication_reconciliations', 'encounter_id', encounterId, orderBy: 'completed_at')
          .map((rows) => [
                for (final r in rows) MedicationReconciliation.fromMap(_toModelMap(r), docId: r['id'] as String),
              ]);

  @override
  Future<void> recordMedicationReconciliation(
    String encounterId,
    ReconciliationKind kind,
    List<ReconciledMedicine> decisions, {
    String? note,
  }) async {
    try {
      await _db.rpc('record_medication_reconciliation', params: {
        'p_encounter_id': encounterId,
        'p_kind': kind.wire,
        'p_decisions': [for (final d in decisions) d.toJson()],
        'p_note': note,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> setHistoryReviewDays(Map<HistorySection, int> days) async {
    try {
      await _db.rpc('set_history_review_days', params: {
        'p_days': {for (final e in days.entries) e.key.wire: e.value},
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  // ===========================================================================
  // Encounters
  // ===========================================================================

  @override
  Stream<List<ClinicalService>> getEncountersStream(String patientId) {
    return _scopedRows('encounters', 'patient_id', patientId)
        .map((rows) {
          final list = rows
              .map(
                (r) => ClinicalService.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  // What an encounter row never takes from the app: its id; is_outlier,
  // which the encounters_sync_unit trigger derives; attending_id, which
  // only set_encounter_attending changes - a stale copy written back by an
  // unrelated edit would otherwise undo a handover; and an OPD visit's call
  // and cancellation, which only set_opd_visit_state changes, for the same
  // reason.
  static const Set<String> _encounterReadOnly = {
    'id',
    'isOutlier',
    'attendingId',
    'consultStartedAt',
    'cancelledAt',
    'cancelReason',
    'readyAt',
    'opdRoom',
    // Its place in the queue (20261223200005): set_opd_priority's.
    'opdPriority',
    'noShowAt',
    'modules',
    'moduleSources',
    // Kept from the injuries rows (20261231600000): a stale copy written
    // back must not undo an injury (the database ignores it anyway).
    'anatomicalInjuries',
    // When it was triaged and seen (20261222200005): the database's.
    'triagedAt',
    'seenAt',
    'seenBy',
    'seenByName',
  };

  /// An insert may name the attending (the booking dialog does); the
  /// server's guard checks they write plans, or names the creator. After
  /// that it changes only through set_encounter_attending. The same for the
  /// modules: an insert may name them (left out, the database resolves the
  /// line's), and after that only setEncounterModules changes them.
  static final Set<String> _encounterInsertReadOnly =
      _encounterReadOnly.difference(
          {'attendingId', 'modules', 'moduleSources', 'anatomicalInjuries'});

  @override
  Future<String> addEncounter(ClinicalService encounter) async {
    final row = _toRow(encounter.toMap(), drop: _encounterInsertReadOnly);
    final inserted = await _db
        .from('encounters')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> moveErRoom({
    required String encounterId,
    required String? roomId,
    String? reason,
    bool allowFull = false,
  }) async {
    try {
      await _db.rpc('move_er_room', params: {
        'p_encounter_id': encounterId,
        'p_room_id': roomId,
        'p_reason': reason,
        'p_allow_full': allowFull,
      });
    } on PostgrestException catch (e) {
      if (e.hint == 'room_full') throw ErRoomFull(e.message);
      throw StateError(e.message);
    }
  }

  @override
  Future<void> moveBed({
    required String encounterId,
    required String wardId,
    String? bed,
    String? reason,
  }) async {
    try {
      await _db.rpc('move_bed', params: {
        'p_encounter_id': encounterId,
        'p_ward_id': wardId,
        'p_bed': bed,
        'p_reason': reason,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> checkInAdmission({
    required String encounterId,
    String? wardId,
    String? bed,
  }) async {
    try {
      await _db.rpc('check_in_admission', params: {
        'p_encounter_id': encounterId,
        'p_ward_id': wardId,
        'p_bed': bed,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> addWardHandover({required String wardId, required String note}) async {
    try {
      final id = await _db.rpc('add_ward_handover', params: {'p_ward_id': wardId, 'p_note': note});
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<List<String>> getMyCurrentWardIds() async {
    final rows = await _db.rpc('my_current_ward_ids');
    return [for (final r in rows as List) '$r'];
  }

  @override
  Stream<List<WardHandover>> getWardHandoversStream(String wardId) {
    // Notes are never updated, so a realtime filter cannot go stale.
    return _db
        .from('ward_handovers')
        .stream(primaryKey: ['id'])
        .eq('ward_id', wardId)
        .map((rows) => [
              for (final r in rows) WardHandover.fromMap(_toModelMap(r), docId: r['id'] as String),
            ]..sort((a, b) => b.writtenAt.compareTo(a.writtenAt)));
  }

  @override
  Stream<List<BedMove>> getBedMovesStream(String encounterId) {
    // Moves are never updated, so a realtime filter cannot go stale.
    return _db
        .from('bed_moves')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) => [
              for (final r in rows) BedMove.fromMap(_toModelMap(r), docId: r['id'] as String),
            ]..sort((a, b) => a.movedAt.compareTo(b.movedAt)));
  }

  @override
  Future<void> markErSeen(String encounterId) async {
    try {
      await _db.rpc('mark_er_seen', params: {'p_encounter_id': encounterId});
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Stream<List<ErRoomMove>> getErRoomMovesStream(String encounterId) {
    // Moves are never updated, so a realtime filter cannot go stale.
    return _db
        .from('er_room_moves')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) => [
              for (final r in rows) ErRoomMove.fromMap(_toModelMap(r), docId: r['id'] as String),
            ]..sort((a, b) => a.movedAt.compareTo(b.movedAt)));
  }

  @override
  Future<String> startErVisit({
    required ClinicalService visit,
    VitalEntry? vitals,
    AnthropometricMeasurement? measurement,
    bool secondVisit = false,
    List<EncounterComplaint> complaints = const [],
    List<ClinicalModule> complaintModules = const [],
  }) async {
    final params = {
      'p_visit': {
        ..._toRow({
          ...visit.toMap(),
          'timestamp': visit.timestamp.toUtc().toIso8601String(),
        }, drop: _encounterInsertReadOnly),
        if (complaints.isNotEmpty) ...{
          'complaints': [for (final c in complaints) c.toMap()],
          'modules': [for (final m in complaintModules) m.wire],
        },
      },
      'p_vitals': vitals == null
          ? null
          : {
              ..._toRow(vitals.toMap(), drop: {'id'}),
              ..._criticalityColumns(vitals),
            },
      'p_measurements':
          measurement == null ? null : _toRow(measurement.toMap(), drop: {'id'}),
      'p_second_visit': secondVisit,
      // One id for the call and its retry: a retry after a lost answer
      // returns the visit the first one made.
      'p_request_id': _newRequestId(),
    };
    Future<dynamic> send() => _db.rpc('start_er_visit', params: params);
    try {
      dynamic result;
      try {
        result = await send();
      } on PostgrestException {
        rethrow;
      } catch (_) {
        result = await send();
      }
      return (result as Map)['id'] as String;
    } on PostgrestException catch (e) {
      if (e.hint == 'open_er_visit' && e.details != null) {
        throw OpenErVisitExists('${e.details}');
      }
      throw StateError(e.message);
    }
  }

  @override
  Future<void> patchEncounter(String encounterId, Map<String, dynamic> changes) async {
    if (changes.containsKey('triageLevel')) {
      throw ArgumentError('Triage changes through retriageEncounter, which keeps the reason.');
    }
    final row = _toRow(changes, drop: _encounterReadOnly);
    if (row.isEmpty) return;
    await _db.from('encounters').update(row).eq('id', encounterId);
  }

  @override
  Future<void> setEncounterModules(
    String encounterId,
    List<ClinicalModule> modules,
    Map<String, ModuleSource> sources,
    Map<String, String> reasons,
  ) async {
    // encounters_take_modules makes the two agree and encounters_audit_modules
    // records the change, whoever wrote it.
    await _db
        .from('encounters')
        .update({
          'modules': ClinicalModule.toWire(modules),
          'module_sources': ModuleSource.toWireMap(sources),
          'module_reasons': reasons,
        })
        .eq('id', encounterId);
  }

  @override
  Future<void> setEncounterAnatomicalInjuries(
    String encounterId,
    List<AnatomicalInjury> injuries, {
    String? removalReason,
  }) async {
    try {
      await _db.rpc('set_encounter_injuries', params: {
        'p_encounter_id': encounterId,
        'p_injuries': AnatomicalInjury.toWire(injuries),
        'p_removal_reason': removalReason,
      });
    } on PostgrestException catch (e) {
      if (e.code == 'TR001') throw InjuryRemovalNeedsReason(e.message);
      rethrow;
    }
  }

  @override
  Future<void> setEncounterAttending(String encounterId, String attendingId) async {
    try {
      await _db.rpc('set_encounter_attending', params: {
        'p_encounter_id': encounterId,
        'p_attending_id': attendingId,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<OpdVisitState> setOpdVisitState(
    String encounterId,
    OpdVisitState state, {
    String? reason,
    String? room,
    OpdVisitState? expected,
  }) async {
    try {
      final result = await _db.rpc('set_opd_visit_state', params: {
        'p_encounter_id': encounterId,
        'p_state': state.wire,
        'p_reason': reason,
        'p_room': room,
        'p_expected': expected?.wire,
      });
      return OpdVisitState.fromWire(result as String?) ?? state;
    } on PostgrestException catch (e) {
      if (e.hint == 'opd_state_changed') throw OpdVisitMoved(e.message);
      throw StateError(e.message);
    }
  }

  @override
  Future<void> setOpdPriority(String encounterId, OpdPriority? priority) async {
    try {
      await _db.rpc('set_opd_priority', params: {
        'p_encounter_id': encounterId,
        'p_priority': priority?.wire,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> markEncounterOpenedInError(String encounterId, String reason) async {
    try {
      await _db.rpc('mark_encounter_opened_in_error', params: {
        'p_encounter_id': encounterId,
        'p_reason': reason,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> restoreEncounterOpenedInError(String encounterId) async {
    try {
      await _db.rpc('restore_encounter_opened_in_error', params: {
        'p_encounter_id': encounterId,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<Map<String, String>> getOpdVisitReasons(List<String> encounterIds) async {
    if (encounterIds.isEmpty) return const {};
    final rows = await _db.rpc('opd_visit_reasons', params: {'p_encounter_ids': encounterIds});
    return {
      for (final r in rows as List)
        (r as Map)['encounter_id'].toString(): r['reason'].toString(),
    };
  }

  @override
  Future<OpdVisitState> restoreOpdVisit(
    String encounterId, {
    OpdVisitState? expected,
  }) async {
    try {
      final result = await _db.rpc('set_opd_visit_state', params: {
        'p_encounter_id': encounterId,
        'p_state': 'restore',
        'p_expected': expected?.wire,
      });
      return OpdVisitState.fromWire(result as String?) ?? OpdVisitState.waiting;
    } on PostgrestException catch (e) {
      if (e.hint == 'opd_state_changed') throw OpdVisitMoved(e.message);
      throw StateError(e.message);
    }
  }

  @override
  Future<void> deleteEncounter(String encounterId) async {
    await _db.from('encounters').delete().eq('id', encounterId);
  }

  @override
  Stream<List<ClinicalService>> getAllEncountersStream() {
    return _db
        .from('encounters')
        .stream(primaryKey: ['id'])
        .map(
          (rows) => rows
              .map(
                (r) => ClinicalService.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Stream<List<ClinicalService>> getWorkingEncountersStream(DateTime since) {
    return _db
        .from('encounters')
        .stream(primaryKey: ['id'])
        .gte('active_until', since.toUtc().toIso8601String())
        .map(
          (rows) => rows
              .map(
                (r) => ClinicalService.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<ClinicalService?> getEncounterById(String encounterId) async {
    final row = await _db.from('encounters').select().eq('id', encounterId).maybeSingle();
    return row == null
        ? null
        : ClinicalService.fromMap(_toModelMap(row), docId: row['id'] as String);
  }

  // ===========================================================================
  // Clinical entries
  // ===========================================================================

  @override
  Stream<List<ClinicalEntry>> getClinicalEntriesStream(String encounterId) {
    return _db
        .from('clinical_entries')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) {
          final list = rows.map(_clinicalEntryFromRow).toList();
          list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
          return list;
        });
  }

  @override
  Stream<List<ClinicalEntry>> getClinicalEntriesForPatientStream(String patientId) {
    return _scopedRows('clinical_entries', 'patient_id', patientId)
        .map((rows) {
          final list = rows.map(_clinicalEntryFromRow).toList();
          list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
          return list;
        });
  }

  /// Refuses a note that names nobody.
  ///
  /// Authoring screens used to invent an author when nobody was signed in, so
  /// the record could carry a note by `clinician`, `staff`, or the seed
  /// identity `user_doc_1`. A note attributed to a person who does not exist
  /// reads as somebody's clinical judgement while being impossible to question
  /// or follow up, which is worse than the note not existing.
  ///
  /// Checked here as well as at each screen because this is the only place
  /// every one of them passes through.
  static void _requireRealAuthor(ClinicalEntry entry) {
    if (ClinicalAuthor.isRealAuthorId(entry.authorId)) return;
    throw ArgumentError(
      'This note names no author that can be identified '
      '("${entry.authorId}"). ${ClinicalAuthor.refusalMessage}',
    );
  }

  @override
  Future<String> addClinicalEntry(ClinicalEntry entry) async {
    _requireRealAuthor(entry);
    final row = _clinicalEntryToRow(entry);
    final inserted = await _db
        .from('clinical_entries')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) async {
    _requireRealAuthor(entry);

    // An unsaved note has no id, and `id = ''` against a uuid column is a
    // Postgres syntax error rather than an empty result — so this used to
    // fail in a way that read as "the server refused the note". Saying so
    // plainly beats inserting here: this returns void, so a silent insert
    // would hand the caller no id and duplicate the note on the next save.
    if (entry.id.isEmpty) {
      throw ArgumentError(
        'Cannot update a clinical note that has never been saved. '
        'Use addClinicalEntry() for a new note and keep the id it returns.',
      );
    }

    // The version snapshot is no longer assembled here. 20260923300000 moved
    // it into snapshot_clinical_entry_version(), which writes it from the row
    // the database committed — so what a client sends can no longer decide
    // what the history says. The read-back survives only to carry the version
    // counter forward, which is display state on the note itself.
    final existingRow = await _db
        .from('clinical_entries')
        .select('version')
        .eq('id', entry.id)
        .maybeSingle();

    if (existingRow != null) {
      final newVersionEntry = entry.copyWith(
        version: ((existingRow['version'] as num?)?.toInt() ?? 1) + 1,
        previousVersionId: entry.id,
        updatedAt: DateTime.now(),
      );
      await _db
          .from('clinical_entries')
          .update(_clinicalEntryToRow(newVersionEntry))
          .eq('id', entry.id);
    } else {
      await _db.from('clinical_entries').insert(_clinicalEntryToRow(entry));
    }
  }

  // The four lifecycle transitions are RPCs, not updates. The server stamps
  // the actor from auth.uid() and the time from its own clock — a signature
  // carrying a tablet's idea of the time is not one, because the order in
  // which two clinicians signed is evidentiary.

  @override
  Future<ClinicalEntry> signClinicalNote(String noteId) async {
    final row = await _db.rpc(
      'sign_clinical_note',
      params: {'p_note_id': noteId},
    );
    return _clinicalEntryFromRow(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<List<NoteAwaitingCosign>> getNotesAwaitingCosign() async {
    final rows = await _db
        .from('clinical_notes_awaiting_cosign')
        .select()
        .order('signed_at', ascending: true);
    return [for (final r in rows) NoteAwaitingCosign.fromRow(Map<String, dynamic>.from(r))];
  }

  @override
  Future<ClinicalEntry> cosignClinicalNote(String noteId) async {
    final row = await _db.rpc(
      'cosign_clinical_note',
      params: {'p_note_id': noteId},
    );
    return _clinicalEntryFromRow(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<ClinicalEntry> markNoteEnteredInError(
    String noteId,
    String reason,
  ) async {
    final row = await _db.rpc(
      'mark_note_entered_in_error',
      params: {'p_note_id': noteId, 'p_reason': reason},
    );
    return _clinicalEntryFromRow(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<ClinicalEntry> addNoteAddendum({
    required String parentNoteId,
    required String reason,
    ClinicalEntry? content,
  }) async {
    // Only the payload travels: the child's identity, author and status are
    // the server's to decide, and add_note_addendum takes them from the parent
    // and from auth.uid().
    final payload = content == null
        ? <String, dynamic>{}
        : (_clinicalEntryToRow(content)['payload'] as Map<String, dynamic>? ??
              <String, dynamic>{});

    final row = await _db.rpc(
      'add_note_addendum',
      params: {
        'p_parent_id': parentNoteId,
        'p_reason': reason,
        'p_payload': payload,
      },
    );
    return _clinicalEntryFromRow(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<List<ClinicalNoteVersion>> getClinicalNoteVersions(
    ClinicalEntry note,
  ) async {
    final rows = await _db
        .from('clinical_note_versions')
        .select()
        .eq('note_id', note.id)
        .order('version_number');

    return (rows as List)
        .map(
          (row) => ClinicalNoteVersion.fromRow(
            Map<String, dynamic>.from(row as Map),
            parent: note,
          ),
        )
        .toList();
  }

  @override
  Future<void> deleteClinicalEntry(String entryId) async {
    await _db.from('clinical_entries').delete().eq('id', entryId);
  }

  // ===========================================================================
  // Vitals
  // ===========================================================================

  @override
  Stream<List<VitalEntry>> getVitalsForEncounterStream(String encounterId) {
    return _db
        .from('vitals')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map(
                (r) => VitalEntry.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  @override
  Stream<List<VitalEntry>> getVitalsForPatientStream(String patientId) {
    return _scopedRows('vitals', 'patient_id', patientId)
        .map((rows) {
          final list = rows
              .map(
                (r) => VitalEntry.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  /// The vitals in play - every open visit's, and any from the last 48
  /// hours (live_vitals, 20261225200002) - newest first, read in pages. A
  /// whole-table stream stopped at [_pageSize] rows, and the boards, NEWS
  /// and the hold-parameter check read "no reading" for the rest.
  @override
  Stream<List<VitalEntry>> getAllVitalsStream() {
    return _scoped.watchGroup('caseload', ['vitals'], () async {
      final rows = await _allPages(
        (from, to) async => await _db.rpc('live_vitals').range(from, to) as List,
      );
      return [for (final r in rows) VitalEntry.fromMap(_toModelMap(r), docId: r['id'] as String)];
    });
  }

  // ===========================================================================
  // Vitals criticality
  //
  // Classified on the way in rather than by a Postgres trigger. The thresholds
  // live in ClinicalThresholds and already drive every colour the clinician
  // sees on the chart; a second copy in plpgsql would drift from this one, and
  // a chart showing a value in red while the database thinks it unremarkable
  // is worse than either behaviour alone.
  //
  // The database still owns everything that follows from the flag: who is told
  // about it, and the record that they were.
  // ===========================================================================
  static Map<String, dynamic> _criticalityColumns(VitalEntry entry) => {
    'is_critical': VitalCriticality.isCritical(entry),
    'critical_summary': VitalCriticality.summarise(entry),
  };

  @override
  Future<String> addVitalEntry(VitalEntry entry) async {
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final row = _toRow(
      entry
          .copyWith(
            createdBy: entry.createdBy ?? user?.uid,
            takenBy: entry.takenBy ?? entry.createdBy ?? user?.uid,
          )
          .toMap(),
      drop: {'id'},
    );
    row.addAll(_criticalityColumns(entry));
    final inserted = await _db.from('vitals').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateVitalEntry(VitalEntry entry) async {
    final row = _toRow(
      entry.copyWith(updatedAt: DateTime.now()).toMap(),
      drop: {'id'},
    );
    // Recomputed rather than carried over: a corrected reading that is no
    // longer critical must stop being flagged as one.
    row.addAll(_criticalityColumns(entry));
    await _db.from('vitals').update(row).eq('id', entry.id);
  }

  @override
  Future<void> deleteVitalEntry(String vitalId) async {
    await _db.from('vitals').delete().eq('id', vitalId);
  }

  // ===========================================================================
  // Surgery — actions table filtered to category = 'surgery'
  // ===========================================================================

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalQueueStream() {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('category', 'surgery')
        .map((rows) {
          final list = rows
              .map((r) => _actionFromRow(r) as SurgeryActionOrder)
              .toList();
          list.sort(
            (a, b) => b.scheduledDateTime.compareTo(a.scheduledDateTime),
          );
          return list;
        });
  }

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalRecordsForEncounter(
    String encounterId,
  ) {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .eq('category', 'surgery')
        .map(
          (rows) =>
              rows.map((r) => _actionFromRow(r) as SurgeryActionOrder).toList(),
        );
  }

  @override
  Stream<List<SurgicalProcedure>> getSurgeryProceduresStream(String surgeryId) {
    return _db
        .from('surgery_procedures')
        .stream(primaryKey: ['id'])
        .eq('surgery_id', surgeryId)
        .map((rows) => rows.map((r) => SurgicalProcedure.fromMap(r)).toList());
  }

  @override
  Stream<List<SurgicalProcedure>> getEncounterProceduresStream(
    String encounterId,
  ) {
    return _db
        .from('surgery_procedures')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) => rows.map((r) => SurgicalProcedure.fromMap(r)).toList());
  }

  @override
  Future<String> addSurgicalRecord(SurgeryActionOrder record) async {
    // The operative record is a legal document; it is not written under a
    // name nobody has. Notes already refuse this, and so does this now.
    final authorId = record.requestedById ?? _currentUserId;
    if (!ClinicalAuthor.isRealAuthorId(authorId)) {
      throw StateError(
        'A surgery cannot be booked without a signed-in clinician to record it.',
      );
    }
    final inserted = await _db
        .from('actions')
        .insert(_actionToRow(record))
        .select('id')
        .single();
    final surgId = inserted['id'] as String;

    try {
      await _insertBookingProcedures(record, surgId, authorId!);
    } catch (e) {
      // Two inserts, no transaction: a surgery action with no procedure row
      // would sit in the queue with the booking's diagnosis and plan lost.
      // Take the action back out and let the caller see the failure.
      await _db.from('actions').delete().eq('id', surgId);
      rethrow;
    }
    return surgId;
  }

  Future<void> _insertBookingProcedures(
    SurgeryActionOrder record,
    String surgId,
    String authorId,
  ) async {
    if (record.procedures.isNotEmpty) {
      final rows = record.procedures.map((p) {
        final m = p.toMap();
        m['surgery_id'] = surgId;
        if (m['id'] == null || m['id'].toString().isEmpty) {
          m.remove('id');
        }
        return m;
      }).toList();
      await _db.from('surgery_procedures').insert(rows);
    } else {
      final primaryProc = SurgicalProcedure(
        id: '',
        surgeryId: surgId,
        patientId: record.patientId,
        encounterId: record.encounterId,
        procedureName: record.procedureName.isNotEmpty
            ? record.procedureName
            : 'Surgical Procedure',
        isPrimary: true,
        surgeonName: record.operatingSurgeon,
        assistantName: record.assistantSurgeon,
        preOpDiagnosis: record.preOpDiagnosis,
        postOpDiagnosis: record.postOpDiagnosis,
        patientPosition: record.patientPosition,
        procedureDescription: record.procedureDescription,
        findings: record.findings,
        surgicalNotes: record.surgicalNotes,
        postOpPlan: record.postOpPlan,
        createdBy: record.requestedBy.trim().isNotEmpty ? record.requestedBy : 'Clinician',
        createdById: authorId,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final m = primaryProc.toMap()..remove('id');
      await _db.from('surgery_procedures').insert(m);
    }
  }

  @override
  Future<void> updateSurgicalRecord(SurgeryActionOrder record) async {
    await _db.from('actions').update(_actionToRow(record)).eq('id', record.id);
  }

  @override
  Future<String> addSurgeryProcedure(SurgicalProcedure procedure) async {
    final map = procedure.toMap();
    if (map['id'] == null || map['id'].toString().isEmpty) {
      map.remove('id');
    }
    final inserted = await _db
        .from('surgery_procedures')
        .insert(map)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateSurgeryProcedure(SurgicalProcedure procedure) async {
    await _db
        .from('surgery_procedures')
        .update(procedure.toMap())
        .eq('id', procedure.id);
  }

  @override
  Future<void> deleteSurgeryProcedure(String procedureId) async {
    await _db.from('surgery_procedures').delete().eq('id', procedureId);
  }

  @override
  Future<void> updateSurgeryAnesthesia(
    String surgeryId,
    AnesthesiaRecord record,
  ) async {
    final existing = await _db
        .from('anesthesia_records')
        .select('id')
        .eq('surgery_id', surgeryId)
        .limit(1);

    if (existing.isNotEmpty) {
      await _db
          .from('anesthesia_records')
          .update({
            'anesthetist_name': record.providerName,
            'primary_technique':
                record.anesthesiaType ?? 'General Anesthesia (ETT)',
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', existing.first['id']);
    }
  }

  @override
  Future<void> updateSurgeryNursing(
    String surgeryId,
    NursingRecord record,
  ) async {
    final existing = await _db
        .from('perioperative_nurse_records')
        .select('id')
        .eq('surgery_id', surgeryId)
        .limit(1);

    if (existing.isNotEmpty) {
      await _db
          .from('perioperative_nurse_records')
          .update({
            'scrub_nurse_name': record.scrubNurse,
            'circulating_nurse_name': record.circulatingNurse,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', existing.first['id']);
    }
  }

  @override
  Future<void> updateSurgeryOpReport(
    String surgeryId,
    OperativeReport report,
  ) async {
    final existing = await _db
        .from('surgery_procedures')
        .select()
        .eq('surgery_id', surgeryId)
        .order('is_primary', ascending: false)
        .limit(1);

    final payload = <String, dynamic>{
      'surgeon_name': report.primarySurgeon,
      'assistant_name': report.assistantSurgeon,
      'pre_op_diagnosis': report.preOpDiagnosis,
      'post_op_diagnosis': report.postOpDiagnosis,
      'patient_position': report.patientPosition,
      'findings': report.findings,
      'procedure_description': report.procedureDescription,
      'surgical_notes': report.surgicalNotes,
      'post_op_plan': report.postOpPlan,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    if (existing.isNotEmpty) {
      await _db
          .from('surgery_procedures')
          .update(payload)
          .eq('id', existing.first['id']);
    } else {
      final actionRow = await _db
          .from('actions')
          .select('patient_id, encounter_id, requested_by, requested_by_id')
          .eq('id', surgeryId)
          .single();
      final authorId = (actionRow['requested_by_id'] as String?) ?? _currentUserId;
      if (!ClinicalAuthor.isRealAuthorId(authorId)) {
        throw StateError(
          'An operative report cannot be started without a signed-in clinician to record it.',
        );
      }
      payload['surgery_id'] = surgeryId;
      payload['patient_id'] = actionRow['patient_id'];
      payload['encounter_id'] = actionRow['encounter_id'];
      payload['procedure_name'] = 'Surgical Procedure';
      payload['is_primary'] = true;
      payload['created_by'] =
          (actionRow['requested_by'] as String?)?.trim().isNotEmpty == true
              ? actionRow['requested_by']
              : 'Clinician';
      payload['created_by_id'] = authorId;
      payload['created_at'] = DateTime.now().toUtc().toIso8601String();
      await _db.from('surgery_procedures').insert(payload);
    }
  }

  @override
  Future<void> deleteSurgicalRecord(String recordId) async {
    await _db.from('actions').delete().eq('id', recordId);
  }

  // ===========================================================================
  // Surgical Case Dossier (WHO Checklist, Anesthesia, Nurse, PACU)
  // ===========================================================================

  @override
  Stream<WhoSurgicalChecklist?> getWhoChecklistStream(String surgeryId) {
    return _db
        .from('who_surgical_checklists')
        .stream(primaryKey: ['id'])
        .eq('surgery_id', surgeryId)
        .map((rows) {
          if (rows.isEmpty) return null;
          // Raw row, not _toModelMap: the dossier models read the same
          // snake_case keys their toMap writes, which are the column
          // names. Converting them to camelCase matched nothing, so
          // every record loaded blank — no surgery id, no phases, all
          // flags false — and the dossier showed its empty state.
          return WhoSurgicalChecklist.fromMap(rows.first);
        });
  }

  @override
  Future<void> saveWhoChecklist(WhoSurgicalChecklist checklist) async {
    final map = checklist.toMap();
    if (map['id'] == null || map['id'].toString().isEmpty) {
      map.remove('id');
    }
    await _db.from('who_surgical_checklists').upsert(map, onConflict: 'id');
  }

  @override
  Stream<SurgicalAnesthesiaRecord?> getSurgicalAnesthesiaRecordStream(
    String surgeryId,
  ) {
    return _db
        .from('anesthesia_records')
        .stream(primaryKey: ['id'])
        .eq('surgery_id', surgeryId)
        .map((rows) {
          if (rows.isEmpty) return null;
          // Raw row, not _toModelMap: the dossier models read the same
          // snake_case keys their toMap writes, which are the column
          // names. Converting them to camelCase matched nothing, so
          // every record loaded blank — no surgery id, no phases, all
          // flags false — and the dossier showed its empty state.
          return SurgicalAnesthesiaRecord.fromMap(rows.first);
        });
  }

  @override
  Future<void> saveSurgicalAnesthesiaRecord(
    SurgicalAnesthesiaRecord record,
  ) async {
    final map = record.toMap();
    if (map['id'] == null || map['id'].toString().isEmpty) {
      map.remove('id');
    }
    await _db.from('anesthesia_records').upsert(map, onConflict: 'id');
  }

  @override
  Stream<PerioperativeNurseRecord?> getPerioperativeNurseRecordStream(
    String surgeryId,
  ) {
    return _db
        .from('perioperative_nurse_records')
        .stream(primaryKey: ['id'])
        .eq('surgery_id', surgeryId)
        .map((rows) {
          if (rows.isEmpty) return null;
          // Raw row, not _toModelMap: the dossier models read the same
          // snake_case keys their toMap writes, which are the column
          // names. Converting them to camelCase matched nothing, so
          // every record loaded blank — no surgery id, no phases, all
          // flags false — and the dossier showed its empty state.
          return PerioperativeNurseRecord.fromMap(rows.first);
        });
  }

  @override
  Future<void> savePerioperativeNurseRecord(
    PerioperativeNurseRecord record,
  ) async {
    final map = record.toMap();
    if (map['id'] == null || map['id'].toString().isEmpty) {
      map.remove('id');
    }
    await _db.from('perioperative_nurse_records').upsert(map, onConflict: 'id');
  }

  @override
  Stream<PacuRecoveryRecord?> getPacuRecoveryRecordStream(String surgeryId) {
    return _db
        .from('pacu_records')
        .stream(primaryKey: ['id'])
        .eq('surgery_id', surgeryId)
        .map((rows) {
          if (rows.isEmpty) return null;
          // Raw row, not _toModelMap: the dossier models read the same
          // snake_case keys their toMap writes, which are the column
          // names. Converting them to camelCase matched nothing, so
          // every record loaded blank — no surgery id, no phases, all
          // flags false — and the dossier showed its empty state.
          return PacuRecoveryRecord.fromMap(rows.first);
        });
  }

  @override
  Future<void> savePacuRecoveryRecord(PacuRecoveryRecord record) async {
    final map = record.toMap();
    if (map['id'] == null || map['id'].toString().isEmpty) {
      map.remove('id');
    }
    await _db.from('pacu_records').upsert(map, onConflict: 'id');
  }

  // ===========================================================================
  // Wards / Operation Theaters / Outpatient Clinics
  // ===========================================================================

  @override
  Stream<List<Ward>> getWardsStream() {
    return _groupRows('catalogue', 'wards', orderBy: 'created_at', ascending: false)
        .map(
          (rows) => rows
              .map(
                (r) => Ward.fromMap(_toModelMap(r), docId: r['id'] as String),
              )
              .toList(),
        );
  }

  @override
  Future<String> addWard(Ward ward) async {
    final row = _toRow(ward.toMap(), drop: {'id'});
    final inserted = await _db.from('wards').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateWard(Ward ward) async {
    await _db
        .from('wards')
        .update(_toRow(ward.toMap(), drop: {'id'}))
        .eq('id', ward.id);
  }

  @override
  Future<void> deleteWard(String wardId) async {
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final row = await _db.from('wards').select().eq('id', wardId).maybeSingle();
    if (row != null) {
      final ward = Ward.fromMap(_toModelMap(row), docId: row['id'] as String);
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'archive',
        reason: 'Archived via administrative action',
      );
      final updated = ward.copyWith(
        isActive: false,
        history: [...ward.history, audit],
      );
      await updateWard(updated);
    } else {
      await _db.from('wards').delete().eq('id', wardId);
    }
  }

  @override
  Stream<List<OperationTheater>> getOTsStream() {
    return _groupRows('catalogue', 'operation_theaters', orderBy: 'created_at', ascending: false)
        .map(
          (rows) => rows
              .map(
                (r) => OperationTheater.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<String> addOT(OperationTheater ot) async {
    final row = _toRow(ot.toMap(), drop: {'id'});
    final inserted = await _db
        .from('operation_theaters')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateOT(OperationTheater ot) async {
    await _db
        .from('operation_theaters')
        .update(_toRow(ot.toMap(), drop: {'id'}))
        .eq('id', ot.id);
  }

  @override
  Future<void> deleteOT(String otId) async {
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final row = await _db
        .from('operation_theaters')
        .select()
        .eq('id', otId)
        .maybeSingle();
    if (row != null) {
      final ot = OperationTheater.fromMap(
        _toModelMap(row),
        docId: row['id'] as String,
      );
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'archive',
        reason: 'Archived via administrative action',
      );
      final updated = ot.copyWith(
        isActive: false,
        history: [...ot.history, audit],
      );
      await updateOT(updated);
    } else {
      await _db.from('operation_theaters').delete().eq('id', otId);
    }
  }

  @override
  Stream<List<FluidProduct>> getFluidProductsStream() {
    return _groupRows('catalogue', 'fluid_products')
        .map(
          (rows) => [
            for (final r in rows)
              FluidProduct.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]..sort(FluidProduct.compare),
        );
  }

  StateError _fluidProductError(PostgrestException e, FluidProduct product) =>
      StateError(
        e.code == '23505'
            ? 'A fluid called "${product.name}" is already in the formulary.'
            : e.message,
      );

  @override
  Future<String> addFluidProduct(FluidProduct product) async {
    final row = _toRow(product.toMap(), drop: {'id', 'createdAt'});
    try {
      final inserted = await _db
          .from('fluid_products')
          .insert(row)
          .select('id')
          .single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      throw _fluidProductError(e, product);
    }
  }

  @override
  Future<void> updateFluidProduct(FluidProduct product) async {
    final row = _toRow(product.toMap(), drop: {'id', 'createdAt'});
    try {
      await _db.from('fluid_products').update(row).eq('id', product.id);
    } on PostgrestException catch (e) {
      throw _fluidProductError(e, product);
    }
  }

  @override
  Stream<List<ClinicalNoteTypeDefinition>> getClinicalNoteTypesStream() {
    return _groupRows('catalogue', 'clinical_note_types')
        .map(
          (rows) => [
            for (final r in rows)
              ClinicalNoteTypeDefinition.fromMap(
                _toModelMap(r),
                docId: r['id'] as String,
              ),
          ]..sort(ClinicalNoteTypeDefinition.compare),
        );
  }

  StateError _noteTypeError(
    PostgrestException e,
    ClinicalNoteTypeDefinition type,
  ) => StateError(
    e.code == '23505'
        ? 'A note type with the code "${type.code}" already exists.'
        : e.message,
  );

  @override
  Future<String> addClinicalNoteType(ClinicalNoteTypeDefinition type) async {
    final row = _toRow(type.toMap(), drop: {'id', 'createdAt', 'updatedAt'});
    try {
      final inserted = await _db
          .from('clinical_note_types')
          .insert(row)
          .select('id')
          .single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      throw _noteTypeError(e, type);
    }
  }

  @override
  Future<void> updateClinicalNoteType(ClinicalNoteTypeDefinition type) async {
    // The code is the key notes carry; it is not offered for update.
    final row = _toRow(
      type.copyWith(updatedAt: DateTime.now()).toMap(),
      drop: {'id', 'code', 'createdAt'},
    );
    try {
      await _db.from('clinical_note_types').update(row).eq('id', type.id);
    } on PostgrestException catch (e) {
      throw _noteTypeError(e, type);
    }
  }

  @override
  Stream<List<CheckpointForm>> getCheckpointFormsStream() {
    return _groupRows('catalogue', 'checkpoint_forms')
        .map(
          (rows) => [
            for (final r in rows)
              CheckpointForm.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]..sort(CheckpointForm.compare),
        );
  }

  // checkpoint_forms_guard and the field checks raise 22023 with a sentence
  // an administrator can act on; the unique code is the one constraint
  // that needs words.
  StateError _checkpointFormError(PostgrestException e, CheckpointForm form) =>
      StateError(
        e.code == '23505'
            ? 'A form with the code "${form.code}" already exists.'
            : e.message,
      );

  @override
  Future<String> addCheckpointForm(CheckpointForm form) async {
    final row = _toRow(form.toMap(), drop: {'id'});
    try {
      final inserted = await _db
          .from('checkpoint_forms')
          .insert(row)
          .select('id')
          .single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      throw _checkpointFormError(e, form);
    }
  }

  @override
  Future<void> updateCheckpointForm(CheckpointForm form) async {
    // The code is what responses are filed under; the guard bumps the
    // version and stamps updated_at. Only over the version the editor
    // opened: a save made from an older one would undo someone's change.
    final row = _toRow(form.toMap(), drop: {'id', 'code'});
    final List<dynamic> saved;
    try {
      var update = _db.from('checkpoint_forms').update(row).eq('id', form.id);
      final seen = form.updatedAt;
      if (seen != null) {
        update = update.eq('updated_at', seen.toUtc().toIso8601String());
      }
      saved = await update.select('id');
    } on PostgrestException catch (e) {
      throw _checkpointFormError(e, form);
    }
    if (saved.isEmpty) {
      throw StateError(
        'Someone else saved this care prompt since you opened it. Close it '
        'and open it again to see their changes.',
      );
    }
  }

  @override
  Future<void> setCheckpointFormActive(String formId, bool active) async {
    try {
      await _db
          .from('checkpoint_forms')
          .update({'active': active})
          .eq('id', formId);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<bool> checkpointFormHasResponses(String formId) async {
    // Asked of the server (20261230600000): read under the caller's own
    // policy, an administrator without the chart saw no answers.
    final has = await _db.rpc(
      'checkpoint_form_has_responses',
      params: {'p_form_id': formId},
    );
    return has == true;
  }

  @override
  Stream<List<CheckpointFormResponse>> getCheckpointFormResponsesStream(
    String encounterId,
  ) {
    return _scopedRows('checkpoint_form_responses', 'encounter_id', encounterId)
        .map(
          (rows) => [
            for (final r in rows)
              CheckpointFormResponse.fromMap(
                _toModelMap(r),
                docId: r['id'] as String,
              ),
          ]..sort((a, b) => (a.enteredAt ?? DateTime(0))
              .compareTo(b.enteredAt ?? DateTime(0))),
        );
  }

  @override
  Stream<Map<String, CheckpointDueSummary>> watchCheckpointDueSummaries(
    List<String> encounterIds,
  ) => _streamByIds(encounterIds, _checkpointDueSummaryChunk).map(
    (rows) => {for (final s in rows) s.encounterId: s},
  );

  /// One board chunk's summaries, asked again a moment after its answers,
  /// its orders or the prompts change: channels the board already holds,
  /// with the answers' table on the board's channel.
  Stream<List<CheckpointDueSummary>> _checkpointDueSummaryChunk(
    List<String> chunk,
  ) {
    Future<List<Map<String, dynamic>>> nothing() async => const [];
    final signals = <Stream<Object?>>[
      _scoped.watchAny(
        'checkpoint_form_responses',
        'encounter_id',
        chunk,
        nothing,
      ),
      _scoped.watchAny('actions', 'encounter_id', chunk, nothing),
      _scoped.watchGroup('catalogue', const ['checkpoint_forms'], nothing),
    ];
    final subs = <StreamSubscription<Object?>>[];
    Timer? soon;
    var asked = 0;
    late final StreamController<List<CheckpointDueSummary>> out;
    Future<void> read() async {
      final ask = ++asked;
      try {
        final rows = await _db.rpc(
          'checkpoint_forms_due_summary',
          params: {'p_encounter_ids': chunk},
        );
        if (ask != asked || out.isClosed) return;
        out.add([
          for (final r in rows as List)
            CheckpointDueSummary.fromMap(Map<String, dynamic>.from(r as Map)),
        ]);
      } catch (e) {
        if (!out.isClosed) out.addError(e);
      }
    }

    out = StreamController<List<CheckpointDueSummary>>(
      onListen: () {
        for (final s in signals) {
          subs.add(
            s.listen((_) {
              soon?.cancel();
              soon = Timer(const Duration(milliseconds: 300), read);
            }, onError: out.addError),
          );
        }
      },
      onCancel: () async {
        soon?.cancel();
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }

  @override
  Stream<void> watchCheckpointFormsDueChanges(
    String encounterId,
    String patientId,
  ) {
    // Only a signal: the reader asks checkpoint_forms_due again. Every
    // channel here is one the chart or the sign-in already holds: the
    // patient's (the visit itself, its orders), the visit's (the answers),
    // the caseload's (the pathways) and the catalogue's (the prompts).
    Future<List<Map<String, dynamic>>> nothing() async => const [];
    final sources = <Stream<Object?>>[
      _scoped.watch('encounters', 'patient_id', patientId, nothing),
      _scoped.watch('actions', 'patient_id', patientId, nothing),
      _scoped.watch(
        'checkpoint_form_responses',
        'encounter_id',
        encounterId,
        nothing,
      ),
      _scoped.watchGroup('caseload', const [
        'pregnancies',
        'stoma_pathways',
        'stump_pathways',
        'fractures',
        'physio_episodes',
        'mhpss_episodes',
      ], nothing),
      _scoped.watchGroup('catalogue', const ['checkpoint_forms'], nothing),
    ];
    final subs = <StreamSubscription<Object?>>[];
    late final StreamController<void> out;
    out = StreamController<void>(
      onListen: () {
        for (final s in sources) {
          subs.add(s.listen((_) => out.add(null), onError: out.addError));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }

  @override
  Future<List<CheckpointFormDue>> getCheckpointFormsDue(
    String encounterId,
  ) async {
    // Worked out by the server from the encounter, its orders, operations
    // and pathways (20261115100000); the same answer holds discharge.
    final rows = await _db.rpc(
      'checkpoint_forms_due',
      params: {'p_encounter_id': encounterId},
    );
    return [
      for (final r in rows as List)
        CheckpointFormDue.fromMap(Map<String, dynamic>.from(r as Map)),
    ];
  }

  @override
  Future<String> saveCheckpointFormResponse({
    required String formId,
    required String encounterId,
    required Map<String, dynamic> values,
    bool sign = false,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    DateTime? basedOn,
    String? reason,
  }) async {
    // The only way in (20261230600000): the function checks each value
    // against its field, the version it was based on, and what a closed
    // visit still owes, and stamps who and when.
    try {
      final id = await _db.rpc('save_checkpoint_form_response', params: {
        'p_form_id': formId,
        'p_encounter_id': encounterId,
        'p_values': values,
        'p_sign': sign,
        'p_source_type': sourceType.name,
        'p_source_id': sourceId,
        'p_based_on': basedOn?.toUtc().toIso8601String(),
        'p_reason': reason,
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> waiveCheckpointForm({
    required String formId,
    required String encounterId,
    required String reason,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    DateTime? basedOn,
  }) async {
    try {
      final id = await _db.rpc('waive_checkpoint_form', params: {
        'p_form_id': formId,
        'p_encounter_id': encounterId,
        'p_reason': reason,
        'p_source_type': sourceType.name,
        'p_source_id': sourceId,
        'p_based_on': basedOn?.toUtc().toIso8601String(),
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> markCheckpointResponseInError({
    required String responseId,
    required String reason,
    DateTime? basedOn,
  }) async {
    try {
      await _db.rpc('mark_checkpoint_form_response_in_error', params: {
        'p_response_id': responseId,
        'p_reason': reason,
        'p_based_on': basedOn?.toUtc().toIso8601String(),
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Stream<List<ConsentTemplate>> getConsentTemplatesStream() {
    return _groupRows('catalogue', 'consent_templates')
        .map(
          (rows) => [
            for (final r in rows)
              ConsentTemplate.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]..sort(ConsentTemplate.compare),
        );
  }

  @override
  Stream<List<ConsentRecord>> getEncounterConsentsStream(String encounterId) {
    return _scopedRows('consents', 'encounter_id', encounterId)
        .map(
          (rows) => [
            for (final r in rows)
              ConsentRecord.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]..sort(ConsentRecord.compare),
        );
  }

  @override
  Stream<List<ConsentRecord>> getConsentsForEncountersStream(
    List<String> encounterIds,
  ) {
    if (encounterIds.isEmpty) return Stream.value(const []);
    return _db
        .from('consents')
        .stream(primaryKey: ['id'])
        .inFilter('encounter_id', encounterIds)
        .map(
          (rows) => [
            for (final r in rows)
              ConsentRecord.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]..sort(ConsentRecord.compare),
        );
  }

  @override
  Future<int> getConsentOverrideConfirmHours() async {
    try {
      final row = await _db
          .from('hospital_settings')
          .select('consent_override_confirm_hours')
          .maybeSingle();
      return (row?['consent_override_confirm_hours'] as num?)?.toInt() ?? 24;
    } on PostgrestException {
      // A database without 20261117100000 yet: the default.
      return 24;
    }
  }

  @override
  Future<String> recordConsent(ConsentDraft draft) async {
    // The only way in (20261116100000): the function copies the text shown
    // from the template, checks the evidence is in the bucket, and stamps
    // who and when.
    try {
      final id = await _db.rpc(
        'record_consent',
        params: {'p_consent': draft.toRpc()},
      );
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> cosignEmergencyConsent(String consentId) async {
    try {
      await _db.rpc(
        'cosign_emergency_consent',
        params: {'p_consent_id': consentId},
      );
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Stream<List<DrugProduct>> getDrugProductsStream() {
    return _groupRows('catalogue', 'drug_products')
        .map(
          (rows) => [
            for (final r in rows)
              DrugProduct.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]..sort(DrugProduct.compare),
        );
  }

  StateError _drugProductError(PostgrestException e, DrugProduct product) =>
      StateError(
        e.code == '23505'
            ? '${product.label} is already in the formulary.'
            : e.message,
      );

  @override
  Future<String> addDrugProduct(DrugProduct product) async {
    // reorderLevel is set only by set_reorder_level (20260912300000).
    final row = _toRow(
      product.toMap(),
      drop: {'id', 'createdAt', 'reorderLevel'},
    );
    try {
      final inserted = await _db
          .from('drug_products')
          .insert(row)
          .select('id')
          .single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      throw _drugProductError(e, product);
    }
  }

  @override
  Future<void> updateDrugProduct(DrugProduct product) async {
    final row = _toRow(
      product.toMap(),
      drop: {'id', 'createdAt', 'reorderLevel'},
    );
    try {
      await _db.from('drug_products').update(row).eq('id', product.id);
    } on PostgrestException catch (e) {
      throw _drugProductError(e, product);
    }
  }

  @override
  Stream<List<Drug>> getDrugsStream() {
    return _groupRows('catalogue', 'drugs').map(
          (rows) => [
            for (final r in rows) Drug.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]..sort((a, b) => a.key.compareTo(b.key)),
        );
  }

  StateError _drugError(PostgrestException e, Drug drug) => StateError(
        e.code == '23505' ? '${drug.name.trim()} is already in the formulary.' : e.message,
      );

  @override
  Future<String> addDrug(Drug drug) async {
    final row = _toRow(drug.toMap(), drop: {'id', 'createdAt'});
    try {
      final inserted = await _db.from('drugs').insert(row).select('id').single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      throw _drugError(e, drug);
    }
  }

  @override
  Future<void> updateDrug(Drug drug) async {
    final row = _toRow(drug.toMap(), drop: {'id', 'createdAt'});
    try {
      await _db.from('drugs').update(row).eq('id', drug.id);
    } on PostgrestException catch (e) {
      throw _drugError(e, drug);
    }
  }

  @override
  Stream<List<Allergen>> getAllergensStream() {
    return _groupRows('catalogue', 'allergens', key: const ['code']).map(
          (rows) => [
            for (final r in rows) Allergen.fromMap(_toModelMap(r)),
          ]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
        );
  }

  @override
  Stream<List<AllergenCrossReactivity>> getAllergenCrossReactivityStream() {
    return _groupRows('catalogue', 'allergen_cross_reactivity', key: const ['from_code', 'to_code'])
        .map((rows) => [
              for (final r in rows) AllergenCrossReactivity.fromMap(_toModelMap(r)),
            ]);
  }

  @override
  Stream<Map<String, List<String>>> getDrugProductAllergensStream() {
    return _groupRows('catalogue', 'drug_product_allergens', key: const ['drug_product_id', 'allergen_code'])
        .map((rows) {
      final byProduct = <String, List<String>>{};
      for (final r in rows) {
        (byProduct[r['drug_product_id'] as String] ??= []).add(r['allergen_code'] as String);
      }
      return byProduct;
    });
  }

  @override
  Future<void> setDrugProductAllergens(String drugProductId, List<String> codes) async {
    try {
      await _db.rpc('set_drug_product_allergens', params: {
        'p_drug_product_id': drugProductId,
        'p_codes': codes,
      });
    } on PostgrestException catch (e) {
      if (e.code == '22023') throw ArgumentError(e.message);
      throw StateError(e.message);
    }
  }

  @override
  Stream<Map<String, List<String>>> getDrugAllergensStream() {
    return _groupRows('catalogue', 'drug_allergens', key: const ['drug_id', 'allergen_code'])
        .map((rows) {
      final byDrug = <String, List<String>>{};
      for (final r in rows) {
        (byDrug[r['drug_id'] as String] ??= []).add(r['allergen_code'] as String);
      }
      return byDrug;
    });
  }

  @override
  Future<void> setDrugAllergens(String drugId, List<String> codes) async {
    try {
      await _db.rpc('set_drug_allergens', params: {'p_drug_id': drugId, 'p_codes': codes});
    } on PostgrestException catch (e) {
      if (e.code == '22023') throw ArgumentError(e.message);
      throw StateError(e.message);
    }
  }

  @override
  Future<void> addAllergen(Allergen allergen) async {
    try {
      await _db.from('allergens').insert(_toRow(allergen.toMap()));
    } on PostgrestException catch (e) {
      throw StateError(
        e.code == '23505' ? '${allergen.code} is already in the catalog.' : e.message,
      );
    }
  }

  @override
  Future<void> updateAllergen(Allergen allergen) async {
    try {
      await _db
          .from('allergens')
          .update(_toRow(allergen.toMap(), drop: {'code'}))
          .eq('code', allergen.code);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Stream<List<PresentingComplaint>> getPresentingComplaintsStream() {
    return _groupRows('catalogue', 'presenting_complaints', key: const ['code']).map(
          (rows) => [for (final r in rows) PresentingComplaint.fromMap(_toModelMap(r))],
        );
  }

  @override
  Stream<List<ComplaintModuleLink>> getComplaintModuleLinksStream() {
    return _groupRows('catalogue', 'presenting_complaint_modules',
            key: const ['complaint_code', 'module_key'])
        .map((rows) => [for (final r in rows) ComplaintModuleLink.fromMap(_toModelMap(r))]);
  }

  @override
  Future<void> addPresentingComplaint(PresentingComplaint complaint) async {
    try {
      await _db.from('presenting_complaints').insert(_toRow(complaint.toMap()));
    } on PostgrestException catch (e) {
      throw StateError(
        e.code == '23505' ? '${complaint.code} is already on the list.' : e.message,
      );
    }
  }

  @override
  Future<void> updatePresentingComplaint(PresentingComplaint complaint) async {
    try {
      await _db
          .from('presenting_complaints')
          .update(_toRow(complaint.toMap(), drop: {'code'}))
          .eq('code', complaint.code);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Stream<List<EncounterComplaint>> getEncounterComplaintsStream(String encounterId) {
    return _scopedRows('encounter_complaints', 'encounter_id', encounterId, orderBy: 'position')
        .map((rows) => [for (final r in rows) EncounterComplaint.fromMap(_toModelMap(r))]);
  }

  @override
  Future<String?> setEncounterComplaints(
    String encounterId,
    List<EncounterComplaint> complaints, {
    List<ClinicalModule> addModules = const [],
  }) async {
    try {
      final line = await _db.rpc('set_encounter_complaints', params: {
        'p_encounter': encounterId,
        'p_complaints': [for (final c in complaints) c.toMap()],
        'p_modules': [for (final m in addModules) m.wire],
      });
      return line as String?;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> setComplaintModuleLinks(String complaintCode, List<ComplaintModuleLink> links) async {
    // Upsert what stays, then delete what went: each row change is audited
    // by the table's trigger, so an unchanged link writes nothing.
    final keep = {for (final l in links) l.moduleKey};
    try {
      if (links.isNotEmpty) {
        await _db.from('presenting_complaint_modules').upsert(
          [
            for (final l in links)
              {'complaint_code': complaintCode, 'module_key': l.moduleKey, 'mode': l.mode.wire},
          ],
          onConflict: 'complaint_code,module_key',
        );
      }
      var gone = _db.from('presenting_complaint_modules').delete().eq('complaint_code', complaintCode);
      if (keep.isNotEmpty) {
        gone = gone.not('module_key', 'in', '(${keep.map((k) => '"$k"').join(',')})');
      }
      await gone;
    } on PostgrestException catch (e) {
      if (e.code == '23514') throw ArgumentError('A complaint never adds MHPSS; it may suggest it.');
      throw StateError(e.message);
    }
  }

  @override
  Stream<List<MedicationOrder>> getActiveMedicationOrdersStream() {
    // Live orders, and stopped ones still holding stock on the ward,
    // filtered by the database (pharmacy_live_orders) and read in pages.
    return _liveQuery(['medication_orders'], () async {
      final rows = await _allPages((from, to) async => await _db.rpc('pharmacy_live_orders').range(from, to) as List);
      return [
        for (final r in rows)
          MedicationOrder.fromMap(_toModelMap(r, overrides: _medOrderToModel), docId: r['id'] as String),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    });
  }

  @override
  Future<List<MedicationOrder>> getMedicationOrdersByIds(List<String> ids) async {
    final result = <MedicationOrder>[];
    // A hundred at a time: the ids ride in the URL.
    for (var i = 0; i < ids.length; i += 100) {
      final chunk = ids.sublist(i, i + 100 > ids.length ? ids.length : i + 100);
      final rows = await _db.from('medication_orders').select().inFilter('id', chunk);
      result.addAll([
        for (final r in rows) MedicationOrder.fromMap(_toModelMap(r, overrides: _medOrderToModel), docId: r['id'] as String),
      ]);
    }
    return result;
  }

  @override
  Future<void> verifyMedicationOrder({
    required String orderId,
    required VerificationStatus status,
    String? note,
    String? performedBy,
    String? performedById,
  }) async {
    if (status != VerificationStatus.verified &&
        status != VerificationStatus.queried) {
      throw ArgumentError.value(
        status,
        'status',
        'A check is either verified or queried',
      );
    }
    try {
      await _db.rpc(
        'verify_medication_order',
        params: {
          'p_order_id': orderId,
          'p_status': status.name,
          'p_note': note,
        },
      );
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> dispenseMedication({
    required String orderId,
    required DispenseKind kind,
    required double quantity,
    required String unit,
    int? daysSupply,
    String? batchNumber,
    DateTime? expiryDate,
    String? receivedBy,
    String? notes,
    bool settle = false,
    String? stockItemId,
    String? witnessAttestationId,
    bool reusable = true,
    String? unfitReason,
    bool? counselled,
    String? dispensedBy,
    String? dispensedById,
  }) async {
    final id = await _writeOnce(
      'dispense_medication_order',
      {
        'p_stock_item_id': stockItemId,
        'p_witness_attestation_id': witnessAttestationId,
        'p_order_id': orderId,
        'p_kind': kind.dbValue,
        'p_quantity': quantity,
        'p_unit': unit,
        'p_days_supply': daysSupply,
        'p_batch_number': batchNumber,
        'p_expiry_date': expiryDate == null
            ? null
            : DateTime(
                expiryDate.year,
                expiryDate.month,
                expiryDate.day,
              ).toIso8601String().substring(0, 10),
        'p_received_by': receivedBy,
        'p_notes': notes,
        'p_settle': settle,
        'p_reusable': reusable,
        'p_unfit_reason': unfitReason,
        'p_counselled': counselled,
      },
    );
    return id as String;
  }

  @override
  Stream<List<DispenseEvent>> getDispenseEventsSinceStream(DateTime since) {
    final from = since.toUtc().toIso8601String();
    return _liveQuery(['dispense_events'], () async {
      final rows = await _allPages(
        (a, b) => _db.from('dispense_events').select().gte('dispensed_at', from).order('id').range(a, b),
      );
      return [
        for (final r in rows) DispenseEvent.fromMap(_toModelMap(r), docId: r['id'] as String),
      ]..sort((a, b) => b.dispensedAt.compareTo(a.dispensedAt));
    });
  }

  // --- Pharmacy stock (20260912300000): read by stream, written by RPC ---

  /// The most rows one read returns (supabase/config.toml max_rows): a
  /// longer list is read page by page.
  static const _pageSize = 1000;

  /// Every row [page] gives, a page at a time, in a stable order.
  static Future<List<Map<String, dynamic>>> _allPages(
    Future<List<dynamic>> Function(int from, int to) page,
  ) async {
    final rows = <Map<String, dynamic>>[];
    for (var from = 0;; from += _pageSize) {
      final chunk = await page(from, from + _pageSize - 1);
      rows.addAll(chunk.whereType<Map>().map((r) => Map<String, dynamic>.from(r)));
      if (chunk.length < _pageSize) return rows;
    }
  }

  /// Every list about one patient, or one encounter, shares one realtime
  /// channel instead of opening its own (ScopedChannels): a chart opened
  /// about a dozen, and the server refuses a client's 101st.
  late final ScopedChannels _scoped = ScopedChannels(() => _db);

  /// The rows of [table] where [column] = [value] (and each of [also]),
  /// read in pages and read again when the patient's or encounter's shared
  /// channel reports a change to [table].
  Stream<List<Map<String, dynamic>>> _scopedRows(
    String table,
    String column,
    String value, {
    Map<String, Object> also = const {},
    String? orderBy,
    bool ascending = true,
  }) =>
      _scoped.watch(table, column, value, () => _allPages((a, b) {
            var q = _db.from(table).select().eq(column, value);
            for (final e in also.entries) {
              q = q.eq(e.key, e.value);
            }
            final ordered = orderBy == null ? q.order('id') : q.order(orderBy, ascending: ascending).order('id');
            return ordered.range(a, b);
          }));

  /// The rows of [table] whose [column] is any of [values] (a hundred at
  /// most), kept current through one channel shared by every list on those
  /// rows: the ward board's orders, checks, diagnoses and doses.
  Stream<List<Map<String, dynamic>>> _scopedAnyRows(String table, String column, List<String> values) =>
      _scoped.watchAny(table, column, values,
          () => _allPages((a, b) => _db.from(table).select().inFilter(column, values).order('id').range(a, b)));

  /// Every row of [table], read in pages ordered by [orderBy] then [key],
  /// kept current through [group]'s shared channel.
  Stream<List<Map<String, dynamic>>> _groupRows(
    String group,
    String table, {
    List<String> key = const ['id'],
    String? orderBy,
    bool ascending = true,
  }) =>
      _scoped.watchGroup(group, [table], () => _allPages((a, b) {
            final q = _db.from(table).select();
            var ordered = orderBy == null ? q.order(key.first) : q.order(orderBy, ascending: ascending).order(key.first);
            for (final k in key.skip(1)) {
              ordered = ordered.order(k);
            }
            return ordered.range(a, b);
          }));

  /// [fetch] now, and again a moment after any change to [tables]: a
  /// filtered read that is never cut short, kept up to date without
  /// streaming whole tables (20261220200007). A table stream returns at
  /// most [_pageSize] rows and filters on the device, so the rows past that
  /// silently went missing.
  Stream<List<T>> _liveQuery<T>(List<String> tables, Future<List<T>> Function() fetch) {
    late final StreamController<List<T>> out;
    RealtimeChannel? channel;
    Timer? soon;
    var loading = false;
    var again = false;

    Future<void> load() async {
      if (loading) {
        again = true;
        return;
      }
      loading = true;
      try {
        final rows = await fetch();
        if (!out.isClosed) out.add(rows);
      } catch (e, s) {
        if (!out.isClosed) out.addError(e, s);
      } finally {
        loading = false;
        if (again && !out.isClosed) {
          again = false;
          unawaited(load());
        }
      }
    }

    out = StreamController<List<T>>(
      onListen: () {
        var ch = _db.channel('live:${tables.join('+')}:${_newRequestId()}');
        for (final t in tables) {
          ch = ch.onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: t,
            callback: (_) {
              soon?.cancel();
              soon = Timer(const Duration(milliseconds: 300), load);
            },
          );
        }
        channel = ch.subscribe();
        unawaited(load());
      },
      onCancel: () async {
        soon?.cancel();
        final ch = channel;
        channel = null;
        if (ch != null) await _db.removeChannel(ch);
        await out.close();
      },
    );
    return out.stream;
  }

  Future<dynamic> _pharmacyRpc(
    String function,
    Map<String, dynamic> params,
  ) async {
    try {
      return await _db.rpc(function, params: params);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  /// A step the database takes at most once (pharmacy_requests,
  /// 20261220200001; record_lab_results uses it too): sent with a request id, and asked again with the same
  /// id when the answer was lost rather than refused, which returns what
  /// the first one did instead of receiving, issuing or moving stock twice.
  Future<dynamic> _writeOnce(
    String function,
    Map<String, dynamic> params,
  ) {
    final withId = {...params, 'p_request_id': _newRequestId()};
    Future<dynamic> send() => _db.rpc(function, params: withId);
    return () async {
      try {
        try {
          return await send();
        } on PostgrestException {
          rethrow;
        } catch (_) {
          return await send();
        }
      } on PostgrestException catch (e) {
        throw StateError(e.message);
      }
    }();
  }

  @override
  Stream<List<StockItem>> getStockItemsStream() {
    return _liveQuery(['stock_items'], () async {
      final rows = await _allPages((a, b) => _db.from('stock_items').select().order('id').range(a, b));
      return [
        for (final r in rows) StockItem.fromMap(_toModelMap(r), docId: r['id'] as String),
      ]..sort(StockItem.compare);
    });
  }

  @override
  Stream<List<StockMovement>> getStockMovementsStream(
    List<String> stockItemIds,
  ) {
    if (stockItemIds.isEmpty) return Stream.value(const <StockMovement>[]);
    // Movements are never updated, so a realtime filter cannot go stale.
    return _db
        .from('stock_movements')
        .stream(primaryKey: ['id'])
        .inFilter('stock_item_id', stockItemIds)
        .map(
          (rows) => [
            for (final r in rows)
              StockMovement.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]..sort((a, b) => a.performedAt.compareTo(b.performedAt)),
        );
  }

  // --- Blood bank (docs/blood-bank-design.md phase 1) ---

  @override
  Stream<List<BloodUnit>> getBloodUnitsStream() {
    return _db
        .from('blood_units')
        .stream(primaryKey: ['id'])
        .map(
          (rows) =>
              [for (final r in rows) BloodUnit.fromMap(_toModelMap(r))]
                ..sort((a, b) => a.useBy.compareTo(b.useBy)),
        );
  }

  @override
  Future<String> receiveBloodUnit({
    required String donationNumber,
    required BloodComponent component,
    required AboGroup abo,
    required RhD rh,
    required double volumeMl,
    DateTime? collectedAt,
    DateTime? expiresAt,
    bool isFresh = false,
    String locationCode = bloodBankLocation,
    String? donorId,
    String? supplierRef,
    Map<BloodScreeningAssay, BloodScreening> screening = const {},
    ScreeningSource screeningSource = ScreeningSource.supplier,
  }) async {
    final id = await _pharmacyRpc('receive_blood_unit', {
      'p_donation_number': donationNumber,
      'p_component': component.name,
      'p_abo': abo.name,
      'p_rh': rh.name,
      'p_volume_ml': volumeMl,
      'p_collected_at': AppDateTimeUtils.toUtcIsoRequired(
        collectedAt ?? DateTime.now(),
      ),
      'p_expires_at': AppDateTimeUtils.toUtcIso(expiresAt),
      'p_is_fresh': isFresh,
      'p_location_code': locationCode,
      'p_donor_id': donorId,
      'p_supplier_ref': supplierRef,
      'p_screening': {
        for (final e in screening.entries) e.key.name: e.value.toMap(),
      },
      'p_screening_source': screeningSource.name,
    });
    return id as String;
  }

  @override
  Future<BloodUnitStatus> recordBloodUnitScreening(
    String bloodUnitId,
    Map<BloodScreeningAssay, BloodScreening> screening,
  ) async {
    final status = await _pharmacyRpc('record_blood_unit_screening', {
      'p_blood_unit_id': bloodUnitId,
      'p_screening': {
        for (final e in screening.entries) e.key.name: e.value.toMap(),
      },
    });
    // The server decides; this only names what it decided.
    return BloodUnitStatus.fromName(status as String?);
  }

  @override
  Future<void> discardBloodUnit(String bloodUnitId, String reason) async {
    await _pharmacyRpc('discard_blood_unit', {
      'p_blood_unit_id': bloodUnitId,
      'p_reason': reason,
    });
  }

  @override
  Stream<List<BloodGroupResult>> getBloodGroupsStream() {
    return _db
        .from('patient_blood_groups')
        .stream(primaryKey: ['id'])
        .map(
          (rows) => [
            for (final r in rows)
              // A voided grouping is not this patient's (20261230300000).
              if (r['voided_at'] == null) BloodGroupResult.fromMap(_toModelMap(r)),
          ]..sort((a, b) => b.determinedAt.compareTo(a.determinedAt)),
        );
  }

  @override
  Future<PatientBloodGroupRecord> getPatientBloodGroupRecord(String patientId) async {
    final groupings = await _db
        .from('patient_blood_groups')
        .select()
        .eq('patient_id', patientId)
        .order('determined_at', ascending: false);
    final changes = await _db
        .from('patient_blood_group_changes')
        .select()
        .eq('patient_id', patientId)
        .order('changed_at', ascending: false);
    return PatientBloodGroupRecord(
      determinations: [
        for (final r in groupings) BloodGroupResult.fromMap(_toModelMap(r)),
      ],
      changes: [
        for (final r in changes) BloodGroupChange.fromMap(_toModelMap(r)),
      ],
    );
  }

  @override
  Future<void> changePatientBloodGroup({
    required String patientId,
    required String? group,
    required String reason,
  }) async {
    await _pharmacyRpc('change_patient_blood_group', {
      'p_patient_id': patientId,
      'p_group': group,
      'p_reason': reason,
    });
  }

  @override
  Future<String> recordBloodGroup({
    required String patientId,
    required AboGroup abo,
    required RhD rh,
    required String specimenId,
    bool antibodyScreenPositive = false,
    String? antibodySpecificity,
    String? notes,
  }) async {
    final id = await _pharmacyRpc('record_blood_group', {
      'p_patient_id': patientId,
      'p_abo': abo.name,
      'p_rh': rh.name,
      'p_specimen_id': specimenId,
      'p_antibody_screen_positive': antibodyScreenPositive,
      'p_antibody_specificity': antibodySpecificity,
      'p_notes': notes,
    });
    return id as String;
  }

  @override
  Stream<List<BloodCrossmatch>> getBloodCrossmatchesStream() {
    return _db
        .from('blood_crossmatches')
        .stream(primaryKey: ['id'])
        .map(
          (rows) =>
              [for (final r in rows) BloodCrossmatch.fromMap(_toModelMap(r))]
                ..sort((a, b) => b.performedAt.compareTo(a.performedAt)),
        );
  }

  @override
  Future<void> reserveBloodUnit(String bloodUnitId, String patientId) async {
    await _pharmacyRpc('reserve_blood_unit', {
      'p_blood_unit_id': bloodUnitId,
      'p_patient_id': patientId,
    });
  }

  @override
  Future<void> releaseBloodUnit(String bloodUnitId, {String? reason}) async {
    await _pharmacyRpc('release_blood_unit', {
      'p_blood_unit_id': bloodUnitId,
      'p_reason': reason,
    });
  }

  @override
  Future<String> recordCrossmatch({
    required String bloodUnitId,
    required String patientId,
    required String specimenId,
    required DateTime specimenCollectedAt,
    required bool compatible,
    String? method,
    String? notes,
  }) async {
    final id = await _pharmacyRpc('record_crossmatch', {
      'p_blood_unit_id': bloodUnitId,
      'p_patient_id': patientId,
      'p_specimen_id': specimenId,
      'p_specimen_collected_at': AppDateTimeUtils.toUtcIsoRequired(
        specimenCollectedAt,
      ),
      'p_compatible': compatible,
      'p_method': method,
      'p_notes': notes,
    });
    return id as String;
  }

  @override
  Future<void> issueBloodUnit({
    required String bloodUnitId,
    required String patientId,
    String? destination,
  }) async {
    await _pharmacyRpc('issue_blood_unit', {
      'p_blood_unit_id': bloodUnitId,
      'p_patient_id': patientId,
      'p_destination': destination,
    });
  }

  @override
  Future<BloodUnitStatus> returnBloodUnit(
    String bloodUnitId, {
    String? reason,
  }) async {
    final status = await _pharmacyRpc('return_blood_unit', {
      'p_blood_unit_id': bloodUnitId,
      'p_reason': reason,
    });
    return BloodUnitStatus.fromName(status as String?);
  }

  @override
  Stream<List<StandingOrderCheck>> getStandingOrderChecksForEncounterStream(
    String encounterId,
  ) {
    return _db
        .from('standing_order_checks')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) => rows.map(StandingOrderCheck.fromMap).toList());
  }

  /// One live query per hundred of [ids] - the most a realtime `in` filter
  /// takes - merged into one list, first emitted once every query has
  /// answered. For columns a row never changes (an order's encounter, a
  /// result's order), so a filtered stream cannot go stale.
  Stream<List<T>> _streamByIds<T>(
    List<String> ids,
    Stream<List<T>> Function(List<String> chunk) open,
  ) {
    final distinct = ids.toSet().toList();
    if (distinct.isEmpty) return Stream.value(<T>[]);
    const size = 100;
    final chunks = [
      for (var i = 0; i < distinct.length; i += size)
        distinct.sublist(i, i + size > distinct.length ? distinct.length : i + size),
    ];
    if (chunks.length == 1) return open(chunks.single);
    final latest = List<List<T>?>.filled(chunks.length, null);
    final subs = <StreamSubscription<List<T>>>[];
    late StreamController<List<T>> controller;
    controller = StreamController<List<T>>(
      onListen: () {
        for (var i = 0; i < chunks.length; i++) {
          subs.add(open(chunks[i]).listen(
            (rows) {
              latest[i] = rows;
              if (latest.every((l) => l != null)) {
                controller.add([for (final l in latest) ...l!]);
              }
            },
            onError: controller.addError,
          ));
        }
      },
      onCancel: () async {
        for (final sub in subs) {
          await sub.cancel();
        }
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<ClinicalAction>> getActionsForEncountersStream(List<String> encounterIds) =>
      _streamByIds(
        encounterIds,
        (chunk) => _scopedAnyRows('actions', 'encounter_id', chunk)
            .map((rows) => rows.map(_actionFromRow).toList()),
      );

  @override
  Stream<List<StandingOrderCheck>> getStandingOrderChecksForEncountersStream(
    List<String> encounterIds,
  ) =>
      _streamByIds(
        encounterIds,
        (chunk) => _scopedAnyRows('standing_order_checks', 'encounter_id', chunk)
            .map((rows) => rows.map(StandingOrderCheck.fromMap).toList()),
      );

  @override
  Stream<List<LabResult>> getLabResultsForActionsStream(List<String> actionIds) =>
      _streamByIds(
        actionIds,
        (chunk) => _db
            .from('lab_results')
            .stream(primaryKey: ['id'])
            .inFilter('action_id', chunk)
            .map((rows) => rows.map((r) => LabResult.fromMap(r)).toList()),
      );

  @override
  Future<List<ActionEvent>> getActionEvents(String actionId) async {
    final rows = await _db
        .from('action_events')
        .select()
        .eq('action_id', actionId)
        .order('at');
    return [for (final r in rows) ActionEvent.fromMap(r)];
  }

  @override
  Future<void> completeFollowUp(String actionId, {String? note}) async {
    try {
      await _db.rpc('complete_follow_up', params: {
        'p_action_id': actionId,
        'p_note': note,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<int> stopLabSeries(String seriesId, String reason) async {
    try {
      final n = await _db.rpc('stop_lab_series', params: {
        'p_series_id': seriesId,
        'p_reason': reason,
      });
      return (n as num?)?.toInt() ?? 0;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<LabRoundTimes> getLabRoundTimes() async {
    final row = await _db
        .from('hospital_settings')
        .select('morning_round, evening_round')
        .maybeSingle();
    return LabRoundTimes.fromMap(row);
  }

  @override
  Future<String> getFacilityTimeZone() async {
    final row = await _db.from('hospital_settings').select('time_zone').maybeSingle();
    return row?['time_zone']?.toString() ?? 'UTC';
  }

  @override
  Future<void> setFacilityTimeZone(String timeZone) async {
    try {
      await _db.rpc('set_facility_time_zone', params: {'p_time_zone': timeZone});
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> getFacilityName() async {
    final row = await _db.from('hospital_settings').select('facility_name').maybeSingle();
    final name = row?['facility_name']?.toString().trim();
    return (name == null || name.isEmpty) ? 'Field Hospital' : name;
  }

  @override
  Future<void> setFacilityName(String name) async {
    try {
      await _db.rpc('set_facility_name', params: {'p_name': name});
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> setLabRoundTimes(LabRoundTimes times) async {
    try {
      await _db.rpc('set_lab_round_times', params: {
        'p_morning': times.morning,
        'p_evening': times.evening,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> cancelFollowUp(String actionId, String reason) async {
    try {
      await _db.rpc('cancel_follow_up', params: {
        'p_action_id': actionId,
        'p_reason': reason,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> discontinueOrder(String actionId, String reason) async {
    try {
      await _db.rpc('discontinue_order', params: {
        'p_action_id': actionId,
        'p_reason': reason,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> cancelOrder(String actionId, String reason) async {
    try {
      await _db.rpc('cancel_order', params: {
        'p_action_id': actionId,
        'p_reason': reason,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> enterVerbalOrder({
    required String encounterId,
    required ClinicalAction order,
    required String mode,
    required String orderedById,
  }) async {
    try {
      final id = await _db.rpc('enter_verbal_order', params: {
        'p_encounter_id': encounterId,
        'p_order': _actionToRow(order),
        'p_mode': mode,
        'p_ordered_by': orderedById,
        'p_read_back': true,
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> cosignOrder(String actionId, {String? reason}) async {
    try {
      await _db.rpc('cosign_order', params: {'p_action_id': actionId, 'p_reason': reason});
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<int> releaseOrders(List<String> actionIds) async {
    if (actionIds.isEmpty) return 0;
    try {
      final count = await _db.rpc('release_orders', params: {'p_action_ids': actionIds});
      return (count as num?)?.toInt() ?? 0;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> replaceOrder(
    String actionId,
    String reason,
    ClinicalAction replacement,
  ) async {
    try {
      final id = await _db.rpc('replace_order', params: {
        'p_action_id': actionId,
        'p_reason': reason,
        'p_replacement': _actionToRow(replacement),
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<int> acknowledgeOrders(List<String> actionIds) async {
    if (actionIds.isEmpty) return 0;
    final count = await _db.rpc('acknowledge_orders', params: {'p_action_ids': actionIds});
    return (count as num?)?.toInt() ?? 0;
  }

  @override
  Future<void> recordStandingOrderCheck(String actionId, {String? note}) async {
    await _db.rpc('record_standing_order_check', params: {
      'p_action_id': actionId,
      'p_note': ?note,
    });
  }

  @override
  Future<void> reviewResult(String actionId, {String? criticalResponse}) async {
    await _db.rpc('review_result', params: {
      'p_action_id': actionId,
      'p_critical_response': ?criticalResponse,
    });
  }

  @override
  Future<void> advanceLabSpecimen({
    required String labRequestId,
    required LabSpecimenStage to,
    String? notes,
  }) async {
    await _pharmacyRpc('advance_lab_specimen', {
      'p_action_id': labRequestId,
      'p_to_state': to.serverName,
      'p_notes': notes,
    });
  }

  @override
  Future<void> startLabRun({required String labRequestId}) async {
    await _pharmacyRpc('start_lab_run', {'p_action_id': labRequestId});
  }

  @override
  Future<void> rejectLabSpecimen({
    required String labRequestId,
    required String reason,
    String? notes,
  }) async {
    await _pharmacyRpc('reject_lab_specimen', {
      'p_action_id': labRequestId,
      'p_reason': reason,
      'p_notes': notes,
    });
  }

  @override
  Future<void> recordLabCriticalCallback({
    required String labRequestId,
    required String recipientName,
    required bool readBackConfirmed,
    String? notes,
  }) async {
    await _pharmacyRpc('record_lab_critical_callback', {
      'p_action_id': labRequestId,
      'p_recipient_name': recipientName,
      'p_read_back_confirmed': readBackConfirmed,
      'p_notes': notes,
    });
  }

  @override
  Stream<List<BloodDonor>> getBloodDonorsStream() => _combineLatest2(
    _db.from('blood_donors').stream(primaryKey: ['id']),
    _db.from('blood_donations').stream(primaryKey: ['id']),
    (
      List<Map<String, dynamic>> donorRows,
      List<Map<String, dynamic>> donationRows,
    ) {
      final lastDonationByDonor = <String, DateTime>{};
      for (final row in donationRows) {
        final dMap = _toModelMap(row);
        final donorId = dMap['donorId'] as String?;
        final collectedAt = AppDateTimeUtils.parseToLocal(dMap['collectedAt']);
        if (donorId != null && collectedAt != null) {
          final prev = lastDonationByDonor[donorId];
          if (prev == null || collectedAt.isAfter(prev)) {
            lastDonationByDonor[donorId] = collectedAt;
          }
        }
      }
      return [
        for (final r in donorRows)
          () {
            final dMap = _toModelMap(r);
            final id = dMap['id'] as String? ?? '';
            final lastDonated = lastDonationByDonor[id];
            return BloodDonor.fromMap({
              ...dMap,
              if (lastDonated != null)
                'lastDonatedAt': AppDateTimeUtils.toUtcIso(lastDonated),
            });
          }(),
      ]..sort((a, b) => a.name.compareTo(b.name));
    },
    defaultA: const <Map<String, dynamic>>[],
    defaultB: const <Map<String, dynamic>>[],
  );

  @override
  Future<String> saveBloodDonor(BloodDonor donor) async {
    final payload = {
      'name': donor.name,
      'abo': donor.abo.name,
      'rh': donor.rh.name,
      'contact': donor.contact,
      'is_deferred': donor.isDeferred,
      'deferral_reason': donor.deferralReason,
      'deferred_until': AppDateTimeUtils.toUtcIso(donor.deferredUntil),
      'notes': donor.notes,
      'updated_at': AppDateTimeUtils.toUtcIsoRequired(DateTime.now()),
    };
    try {
      if (donor.id.isEmpty) {
        final row = await _db
            .from('blood_donors')
            .insert(payload)
            .select('id')
            .single();
        return row['id'] as String;
      }
      await _db.from('blood_donors').update(payload).eq('id', donor.id);
      return donor.id;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> recordBloodDonation({
    required String donorId,
    double? volumeMl,
    DateTime? collectedAt,
    List<String> bloodUnitIds = const [],
    String? notes,
  }) async {
    try {
      final row = await _db
          .from('blood_donations')
          .insert({
            'donor_id': donorId,
            'volume_ml': volumeMl,
            'collected_at': AppDateTimeUtils.toUtcIsoRequired(
              collectedAt ?? DateTime.now(),
            ),
            'notes': notes,
          })
          .select('id')
          .single();
      final id = row['id'] as String;
      if (bloodUnitIds.isNotEmpty) {
        await _db
            .from('blood_units')
            .update({'donation_id': id})
            .inFilter('id', bloodUnitIds);
      }
      return id;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<List<({String patientId, String patientName, String donationNumber})>>
  bloodLookbackRecipients(String donorId) async {
    final rows = await _pharmacyRpc('blood_lookback_recipients', {
      'p_donor_id': donorId,
    });
    return [
      for (final r in (rows as List? ?? const []))
        (
          patientId: '${r['patient_id'] ?? ''}',
          patientName: '${r['patient_name'] ?? 'Unknown patient'}',
          donationNumber: '${r['donation_number'] ?? ''}',
        ),
    ];
  }

  @override
  Future<List<String>> emergencyRelease({
    required String patientId,
    required BloodComponent component,
    required int count,
    required String reason,
  }) async {
    final rows = await _pharmacyRpc('emergency_release', {
      'p_patient_id': patientId,
      'p_component': component.name,
      'p_count': count,
      'p_reason': reason,
    });
    return [for (final r in (rows as List? ?? const [])) '$r'];
  }

  @override
  Future<Map<BloodComponent, ({int released, int wanted})>> activateMtp({
    required String patientId,
    required String reason,
  }) async {
    final rows = await _pharmacyRpc('activate_mtp', {
      'p_patient_id': patientId,
      'p_reason': reason,
    });
    return {
      for (final r in (rows as List? ?? const []))
        BloodComponent.fromString(r['component'] as String?) ??
            BloodComponent.prbc: (
          released: (r['units_released'] as num?)?.toInt() ?? 0,
          wanted: (r['units_wanted'] as num?)?.toInt() ?? 0,
        ),
    };
  }

  @override
  Future<String?> transfusionStartRefusal({
    required String bloodUnitId,
    required String patientId,
  }) async {
    final reason = await _pharmacyRpc('transfusion_start_refusal_reason', {
      'p_blood_unit_id': bloodUnitId,
      'p_patient_id': patientId,
    });
    return reason as String?;
  }

  @override
  Future<int> expireBloodUnits() async {
    final swept = await _pharmacyRpc('expire_blood_units', {});
    return (swept as num?)?.toInt() ?? 0;
  }

  @override
  Future<String> receiveStock({
    required String drugProductId,
    required String batchNumber,
    required DateTime expiryDate,
    required double quantity,
    String? unit,
    String location = pharmacyLocation,
    String? reason,
    String? witnessAttestationId,
    String? performedBy,
    String? performedById,
  }) async {
    final id = await _writeOnce('receive_stock', {
      'p_drug_product_id': drugProductId,
      'p_batch_number': batchNumber,
      'p_expiry_date': stockDate(expiryDate),
      'p_quantity': quantity,
      'p_unit': unit,
      'p_location': location,
      'p_reason': reason,
      'p_witness_attestation_id': witnessAttestationId,
    });
    return id as String;
  }

  @override
  Future<void> adjustStock({
    required String stockItemId,
    required StockMovementKind kind,
    required double quantity,
    required String reason,
    String? witnessAttestationId,
    CountReason? reasonCode,
    String? performedBy,
    String? performedById,
  }) async {
    await _writeOnce('adjust_stock', {
      'p_stock_item_id': stockItemId,
      'p_kind': kind.dbValue,
      'p_quantity': quantity,
      'p_reason': reason,
      'p_witness_attestation_id': witnessAttestationId,
      'p_reason_code': reasonCode?.dbValue,
    });
  }

  @override
  Stream<List<StockCountDiscrepancy>> getStockDiscrepanciesStream() {
    return _db.from('stock_count_discrepancies').stream(primaryKey: ['id']).map(
          (rows) => [
            for (final r in rows) StockCountDiscrepancy.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]..sort((a, b) => b.countedAt.compareTo(a.countedAt)),
        );
  }

  @override
  Future<void> resolveStockDiscrepancy(String id, {required bool approve, String? note}) async {
    await _pharmacyRpc('resolve_stock_discrepancy', {'p_id': id, 'p_approve': approve, 'p_note': note});
  }

  @override
  Future<void> releaseControlledProduct(String productId, {required String reason, required String witnessAttestationId}) async {
    await _pharmacyRpc('release_controlled_product', {
      'p_product_id': productId,
      'p_reason': reason,
      'p_witness_attestation_id': witnessAttestationId,
    });
  }

  @override
  Future<String> transferStock({
    required String stockItemId,
    required String toLocation,
    required double quantity,
    String? reason,
    String? witnessAttestationId,
    String? performedBy,
    String? performedById,
  }) async {
    final id = await _writeOnce('transfer_stock', {
      'p_stock_item_id': stockItemId,
      'p_to_location': toLocation,
      'p_quantity': quantity,
      'p_reason': reason,
      'p_witness_attestation_id': witnessAttestationId,
    });
    return id as String;
  }

  @override
  Future<void> setReorderLevel(String drugProductId, double? level) async {
    await _pharmacyRpc('set_reorder_level', {
      'p_drug_product_id': drugProductId,
      'p_level': level,
    });
  }

  // --- Ward stock and requisitions (20260915100000) -----------------------

  /// Combines two realtime streams the way the requisitions view needs:
  /// every time either side emits, the pair's latest values are combined.
  /// Neither side ever completes (Supabase realtime), so the result stays
  /// open until the listener goes away, and cancelling it cancels both.
  Stream<T> _combineLatest2<A, B, T>(
    Stream<A> a,
    Stream<B> b,
    T Function(A, B) combine, {
    required A defaultA,
    required B defaultB,
  }) {
    late final StreamController<T> ctrl;
    StreamSubscription<A>? subA;
    StreamSubscription<B>? subB;
    var hasA = false;
    var hasB = false;
    A lastA = defaultA;
    B lastB = defaultB;

    var scheduled = false;
    void emitIfReady() {
      if (hasA && hasB && !ctrl.isClosed) {
        if (!scheduled) {
          scheduled = true;
          scheduleMicrotask(() {
            scheduled = false;
            if (!ctrl.isClosed) {
              ctrl.add(combine(lastA, lastB));
            }
          });
        }
      }
    }

    ctrl = StreamController<T>.broadcast(
      onListen: () {
        subA ??= a.listen(
          (v) {
            lastA = v;
            hasA = true;
            emitIfReady();
          },
          onError: (Object e, StackTrace s) {
            if (!ctrl.isClosed) ctrl.addError(e, s);
          },
        );
        subB ??= b.listen(
          (v) {
            lastB = v;
            hasB = true;
            emitIfReady();
          },
          onError: (Object e, StackTrace s) {
            if (!ctrl.isClosed) ctrl.addError(e, s);
          },
        );
      },
      onCancel: () async {
        if (!ctrl.hasListener) {
          await subA?.cancel();
          await subB?.cancel();
          subA = null;
          subB = null;
          hasA = false;
          hasB = false;
        }
      },
    );
    return ctrl.stream;
  }

  @override
  Stream<List<StockLocation>> getStockLocationsStream() {
    return _db
        .from('stock_locations')
        .stream(primaryKey: ['code'])
        .map(
          (rows) =>
              [for (final r in rows) StockLocation.fromMap(_toModelMap(r))]
                ..sort((a, b) => a.name.compareTo(b.name)),
        );
  }

  @override
  Stream<List<StockRequisition>> getStockRequisitionsStream() =>
      // Open ones, the last 90 days', and deliveries still to be received
      // (pharmacy_recent_requisitions), with their lines.
      _liveQuery(['stock_requisitions', 'stock_requisition_lines'], () async {
        final requisitions = await _allPages(
          (a, b) async => await _db.rpc('pharmacy_recent_requisitions').range(a, b) as List,
        );
        final lines = await _allPages(
          (a, b) async => await _db.rpc('pharmacy_recent_requisition_lines').range(a, b) as List,
        );
        return StockRequisition.withLines(
          [for (final r in requisitions) StockRequisition.fromMap(_toModelMap(r), docId: r['id'] as String)],
          [for (final r in lines) StockRequisitionLine.fromMap(_toModelMap(r), docId: r['id'] as String)],
        );
      });

  @override
  Future<String> createStockRequisition({
    required String location,
    required List<StockRequisitionLineDraft> lines,
    RequisitionPriority priority = RequisitionPriority.routine,
    String? note,
  }) async {
    final id = await _writeOnce('create_stock_requisition', {
      'p_location': location,
      'p_lines': [for (final l in lines) l.toMap()],
      'p_priority': priority.dbValue,
      'p_note': note,
    });
    return id as String;
  }

  @override
  Future<void> decideStockRequisition({
    required String id,
    required bool approve,
    String? note,
  }) async {
    await _writeOnce('decide_stock_requisition', {
      'p_requisition_id': id,
      'p_approve': approve,
      'p_note': note,
    });
  }

  @override
  Future<void> closeStockRequisition({required String id, required String note}) async {
    await _pharmacyRpc('close_stock_requisition', {'p_requisition_id': id, 'p_note': note});
  }

  @override
  Future<void> cancelStockRequisition({required String id, required String reason}) async {
    await _pharmacyRpc('cancel_stock_requisition', {'p_requisition_id': id, 'p_reason': reason});
  }

  @override
  Future<void> confirmRequisitionReceipt({required String id, String? note}) async {
    await _pharmacyRpc('confirm_requisition_receipt', {'p_requisition_id': id, 'p_note': note});
  }

  @override
  Future<void> deliverStockRequisition({
    required String id,
    required List<StockRequisitionDelivery> deliveries,
    String? witnessAttestationId,
  }) async {
    await _writeOnce('deliver_stock_requisition', {
      'p_requisition_id': id,
      'p_deliveries': [for (final d in deliveries) d.toMap()],
      'p_witness_attestation_id': witnessAttestationId,
    });
  }

  @override
  Stream<List<DispositionActionOrder>> getDispositionOrdersStream() {
    // Every disposition order the pharmacy can still act on: those of the
    // last 30 days, read in pages. All of them, ever, was a table that only
    // grows.
    return _liveQuery(['actions'], () async {
      final since = DateTime.now().subtract(const Duration(days: 30)).toUtc().toIso8601String();
      final rows = await _allPages(
        (a, b) => _db
            .from('actions')
            .select()
            .eq('category', 'disposition')
            .gte('updated_at', since)
            .order('id')
            .range(a, b),
      );
      return rows.map(_actionFromRow).whereType<DispositionActionOrder>().toList();
    });
  }

  @override
  Stream<List<StockMovement>> getStockMovementsSinceStream(DateTime since) {
    final from = since.toUtc().toIso8601String();
    return _liveQuery(['stock_movements'], () async {
      final rows = await _allPages(
        (a, b) => _db.from('stock_movements').select().gte('performed_at', from).order('id').range(a, b),
      );
      return [
        for (final r in rows) StockMovement.fromMap(_toModelMap(r), docId: r['id'] as String),
      ]..sort((a, b) => a.performedAt.compareTo(b.performedAt));
    });
  }

  // ===========================================================================
  // Service lines / ER rooms (20260915300000)
  // ===========================================================================

  @override
  Stream<List<ServiceLine>> getServiceLinesStream() {
    return _groupRows('catalogue', 'service_lines', orderBy: 'sort_order')
        .map(
          (rows) => rows
              .map(
                (r) => ServiceLine.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  // What a service line row never takes from the app: its id, and
  // uses_maternity_records, which the service_lines_sync_capabilities trigger
  // derives from capabilities.
  static const Set<String> _serviceLineReadOnly = {
    'id',
    'usesMaternityRecords',
  };

  @override
  Future<String> addServiceLine(ServiceLine line) async {
    final row = _toRow(line.toMap(), drop: _serviceLineReadOnly);
    final inserted = await _db
        .from('service_lines')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateServiceLine(ServiceLine line) async {
    await _db
        .from('service_lines')
        .update(_toRow(line.toMap(), drop: _serviceLineReadOnly))
        .eq('id', line.id);
  }

  // ===========================================================================
  // Clinical modules (20261125200000)
  // ===========================================================================

  @override
  Stream<List<ClinicalModuleRecord>> getClinicalModulesStream() {
    return _groupRows('catalogue', 'clinical_modules', key: const ['key'], orderBy: 'sort_order')
        .map(
          (rows) => rows
              .map((r) => ClinicalModuleRecord.fromMap(_toModelMap(r)))
              .toList(),
        );
  }

  // createdAt is the column's default (an explicit null would be refused).
  // On update the key is the row's identity and the guard refuses a change
  // to it or to isBuiltIn, so neither is sent; updated_at is the guard's.
  static const Set<String> _clinicalModuleInsertDrop = {'createdAt'};
  static const Set<String> _clinicalModuleUpdateDrop = {
    'key',
    'isBuiltIn',
    'createdAt',
  };

  @override
  Future<String> addClinicalModule(ClinicalModuleRecord module) async {
    final inserted = await _db
        .from('clinical_modules')
        .insert(_toRow(module.toMap(), drop: _clinicalModuleInsertDrop))
        .select('key')
        .single();
    return inserted['key'] as String;
  }

  @override
  Future<void> updateClinicalModule(ClinicalModuleRecord module) async {
    await _db
        .from('clinical_modules')
        .update(_toRow(module.toMap(), drop: _clinicalModuleUpdateDrop))
        .eq('key', module.key);
  }

  @override
  Stream<List<ErRoom>> getErRoomsStream() {
    return _groupRows('catalogue', 'er_rooms', orderBy: 'sort_order')
        .map(
          (rows) => rows
              .map(
                (r) => ErRoom.fromMap(_toModelMap(r), docId: r['id'] as String),
              )
              .toList(),
        );
  }

  @override
  Future<String> addErRoom(ErRoom room) async {
    final row = _toRow(room.toMap(), drop: {'id'});
    final inserted = await _db
        .from('er_rooms')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateErRoom(ErRoom room) async {
    await _db
        .from('er_rooms')
        .update(_toRow(room.toMap(), drop: {'id'}))
        .eq('id', room.id);
  }

  // ===========================================================================
  // Maternity: pregnancies, labour and the partograph (20260915700000)
  // ===========================================================================

  // --- Longitudinal pathways -------------------------------------------

  List<StomaPathway> _stomaPathwayRows(List<Map<String, dynamic>> rows) =>
      rows
          .map(
            (r) =>
                StomaPathway.fromMap(_toModelMap(r), docId: r['id'] as String),
          )
          .toList()
        ..sort((a, b) => b.creationDate.compareTo(a.creationDate));

  @override
  Stream<List<StomaPathway>> getStomaPathwaysForPatientStream(
    String patientId,
  ) => _db
      .from('stoma_pathways')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .map(_stomaPathwayRows);

  // The open set, chosen by the database. A whole-table stream sent every
  // pathway ever opened to every device and stopped at [_pageSize] rows, so
  // past that open ones went missing.
  @override
  Stream<List<StomaPathway>> getOpenStomaPathwaysStream() => _scoped.watchGroup('caseload', ['stoma_pathways'], () async {
        final rows = await _allPages(
          (a, b) => _db.from('stoma_pathways').select().neq('status', StomaStatus.closed.name).order('id').range(a, b),
        );
        return _stomaPathwayRows(rows).where((p) => p.isOpen).toList();
      });

  @override
  Future<String> addStomaPathway(StomaPathway pathway) async {
    final row = _toRow(pathway.toMap(), drop: {'id'});
    final inserted = await _db
        .from('stoma_pathways')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateStomaPathway(StomaPathway pathway) async {
    await _db
        .from('stoma_pathways')
        .update(_toRow(pathway.toMap(), drop: {'id'}))
        .eq('id', pathway.id);
  }

  @override
  Stream<List<StomaObservation>> getStomaObservationsStream(String pathwayId) =>
      _db
          .from('stoma_observations')
          .stream(primaryKey: ['id'])
          .eq('pathway_id', pathwayId)
          .order('observed_at')
          .map(
            (rows) => rows
                .map(
                  (r) => StomaObservation.fromMap(
                    _toModelMap(r),
                    docId: r['id'] as String,
                  ),
                )
                .toList(),
          );

  @override
  Future<String> addStomaObservation(StomaObservation observation) async {
    final row = _toRow(observation.toMap(), drop: {'id'});
    final inserted = await _db
        .from('stoma_observations')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  List<StumpPathway> _stumpPathwayRows(List<Map<String, dynamic>> rows) =>
      rows
          .map(
            (r) =>
                StumpPathway.fromMap(_toModelMap(r), docId: r['id'] as String),
          )
          .toList()
        ..sort((a, b) => b.amputationDate.compareTo(a.amputationDate));

  @override
  Stream<List<StumpPathway>> getStumpPathwaysForPatientStream(
    String patientId,
  ) => _db
      .from('stump_pathways')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .map(_stumpPathwayRows);

  @override
  Stream<List<StumpPathway>> getOpenStumpPathwaysStream() => _scoped.watchGroup('caseload', ['stump_pathways'], () async {
        final rows = await _allPages(
          (a, b) => _db.from('stump_pathways').select().isFilter('ended_at', null).order('id').range(a, b),
        );
        return _stumpPathwayRows(rows).where((p) => p.isOpen).toList();
      });

  @override
  Future<String> addStumpPathway(StumpPathway pathway) async {
    final row = _toRow(pathway.toMap(), drop: {'id'});
    final inserted = await _db
        .from('stump_pathways')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateStumpPathway(StumpPathway pathway) async {
    await _db
        .from('stump_pathways')
        .update(_toRow(pathway.toMap(), drop: {'id'}))
        .eq('id', pathway.id);
  }

  @override
  Stream<List<StumpObservation>> getStumpObservationsStream(String pathwayId) =>
      _db
          .from('stump_observations')
          .stream(primaryKey: ['id'])
          .eq('pathway_id', pathwayId)
          .order('observed_at')
          .map(
            (rows) => rows
                .map(
                  (r) => StumpObservation.fromMap(
                    _toModelMap(r),
                    docId: r['id'] as String,
                  ),
                )
                .toList(),
          );

  @override
  Future<String> addStumpObservation(StumpObservation observation) async {
    final row = _toRow(observation.toMap(), drop: {'id'});
    final inserted = await _db
        .from('stump_observations')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  // ===========================================================================
  // Fractures (20261128200000)
  // ===========================================================================

  @override
  Stream<List<ModuleEpisode>> getOpenModuleEpisodesStream() => _scoped.watchGroup('caseload', ['module_episodes'], () async {
        final ended = [for (final s in ModuleEpisodeStatus.values) if (s.isEnd) s.name];
        final rows = await _allPages(
          (a, b) => _db
              .from('module_episodes')
              .select()
              .not('status', 'in', '(${ended.join(',')})')
              .order('id')
              .range(a, b),
        );
        return rows
            .map((r) => ModuleEpisode.fromMap(_toModelMap(r), docId: r['id'] as String))
            .where((e) => e.isOpen)
            .toList();
      });

  @override
  Future<String> addModuleEpisode(ModuleEpisode episode) async {
    final inserted = await _db
        .from('module_episodes')
        .insert(_toRow(episode.toMap()))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateModuleEpisode(ModuleEpisode episode) async {
    // An entry stays with its patient and module (module_episodes_guard).
    await _db
        .from('module_episodes')
        .update(_toRow(episode.toMap(),
            drop: {'patientId', 'module', 'encounterId', 'createdByName'}))
        .eq('id', episode.id);
  }

  List<Fracture> _fractureRows(List<Map<String, dynamic>> rows) => rows
      .map((r) => Fracture.fromMap(_toModelMap(r), docId: r['id'] as String))
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Stream<List<Fracture>> getFracturesForPatientStream(String patientId) => _db
      .from('fractures')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .map(_fractureRows);

  @override
  Stream<List<Fracture>> getOpenFracturesStream() => _scoped.watchGroup('caseload', ['fractures'], () async {
        final rows = await _allPages(
          (a, b) => _db.from('fractures').select().isFilter('ended_at', null).order('id').range(a, b),
        );
        return _fractureRows(rows).where((f) => f.isActive).toList();
      });

  @override
  Future<String> addFracture(Fracture fracture) async {
    final inserted = await _db
        .from('fractures')
        .insert(_toRow(fracture.toMap(), drop: {'id'}))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateFracture(Fracture fracture) async {
    // The patient a fracture belongs to is not something an edit changes.
    await _db
        .from('fractures')
        .update(_toRow(fracture.toMap(), drop: {'id', 'patientId'}))
        .eq('id', fracture.id);
  }

  @override
  Stream<List<FractureFixation>> getFractureFixationsForPatientStream(
    String patientId,
  ) => _db
      .from('fracture_fixations')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .order('applied_at')
      .map(
        (rows) => rows
            .map((r) => FractureFixation.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ))
            .toList(),
      );

  @override
  Future<String> addFractureFixation(FractureFixation fixation) async {
    final inserted = await _db
        .from('fracture_fixations')
        .insert(_toRow(fixation.toMap(), drop: {'id'}))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateFractureFixation(FractureFixation fixation) async {
    await _db
        .from('fracture_fixations')
        .update(_toRow(fixation.toMap(),
            drop: {'id', 'fractureId', 'patientId'}))
        .eq('id', fixation.id);
  }

  @override
  Stream<List<FractureObservation>> getFractureObservationsForPatientStream(
    String patientId,
  ) => _db
      .from('fracture_observations')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .order('observed_at')
      .map(
        (rows) => rows
            .map((r) => FractureObservation.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ))
            .toList(),
      );

  @override
  Future<String> addFractureObservation(FractureObservation observation) async {
    final inserted = await _db
        .from('fracture_observations')
        .insert(_toRow(observation.toMap(), drop: {'id'}))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Stream<List<PrimarySurvey>> getPrimarySurveysStream(String encounterId) =>
      _scopedRows('primary_surveys', 'encounter_id', encounterId, orderBy: 'surveyed_at')
          .map((rows) => [
                for (final r in rows) PrimarySurvey.fromMap(_toModelMap(r), docId: r['id'] as String),
              ]);

  @override
  Future<String> recordPrimarySurvey(PrimarySurvey survey) async {
    final id = await _db.rpc('record_primary_survey', params: {
      'p_survey': {
        ...survey.toRpc(),
        'id': survey.id.isEmpty ? _newRequestId() : survey.id,
      },
    });
    return id as String;
  }

  @override
  Stream<Map<String, PrimarySurvey>> watchLatestPrimarySurveys(
    List<String> encounterIds,
  ) => _streamByIds(
        encounterIds,
        (chunk) => _scopedAnyRows('primary_surveys', 'encounter_id', chunk).map(
          (rows) => [
            for (final r in rows) PrimarySurvey.fromMap(_toModelMap(r), docId: r['id'] as String),
          ],
        ),
      ).map(latestSurveyByEncounter);

  @override
  Future<void> markPrimarySurveyEnteredInError(String surveyId, String reason) async {
    await _db.rpc('primary_survey_entered_in_error', params: {
      'p_survey_id': surveyId,
      'p_reason': reason,
    });
  }

  // Devices come off and never go back on, so the open set stays small; the
  // query asks for it ("is null" is beyond a realtime filter, not a select).
  @override
  Stream<List<FractureFixation>> getPinnedFixationsStream() => _scoped.watchGroup('caseload', ['fracture_fixations'], () async {
        final rows = await _allPages(
          (a, b) => _db.from('fracture_fixations').select().isFilter('removed_at', null).order('id').range(a, b),
        );
        return [
          for (final r in rows) FractureFixation.fromMap(_toModelMap(r), docId: r['id'] as String),
        ].where((x) => x.owesPinCare).toList();
      });

  List<PhysioEpisode> _physioEpisodeRows(List<Map<String, dynamic>> rows) =>
      rows
          .map(
            (r) =>
                PhysioEpisode.fromMap(_toModelMap(r), docId: r['id'] as String),
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Stream<List<PhysioEpisode>> getPhysioEpisodesForPatientStream(
    String patientId,
  ) => _db
      .from('physio_episodes')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .map(_physioEpisodeRows);

  @override
  Stream<List<PhysioEpisode>> getOpenPhysioEpisodesStream() => _scoped.watchGroup('caseload', ['physio_episodes'], () async {
        final rows = await _allPages(
          (a, b) => _db.from('physio_episodes').select().isFilter('ended_at', null).order('id').range(a, b),
        );
        return _physioEpisodeRows(rows).where((e) => e.isOpen).toList();
      });

  @override
  Future<String> addPhysioEpisode(PhysioEpisode episode) async {
    // updatedAt and endedAt are the guard trigger's to set: it stamps them
    // when a status moves, and clears endedAt when a finished course reopens.
    final row = _toRow(episode.toMap(), drop: _physioEpisodeServerKeys);
    final inserted = await _db
        .from('physio_episodes')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updatePhysioEpisode(PhysioEpisode episode) async {
    await _db
        .from('physio_episodes')
        .update(_toRow(episode.toMap(), drop: _physioEpisodeServerKeys))
        .eq('id', episode.id);
  }

  @override
  Stream<List<PhysioSession>> getPhysioSessionsStream(String episodeId) => _db
      .from('physio_sessions')
      .stream(primaryKey: ['id'])
      .eq('episode_id', episodeId)
      .order('session_at')
      .map(
        (rows) => rows
            .map(
              (r) => PhysioSession.fromMap(
                _toModelMap(r),
                docId: r['id'] as String,
              ),
            )
            .toList(),
      );

  @override
  Future<String> addPhysioSession(PhysioSession session) async {
    final row = _toRow(session.toMap(), drop: {'id'});
    final inserted = await _db
        .from('physio_sessions')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Stream<List<PhysioGoal>> getPhysioGoalsStream(String episodeId) => _db
      .from('physio_goals')
      .stream(primaryKey: ['id'])
      .eq('episode_id', episodeId)
      .order('set_at')
      .map(
        (rows) => rows
            .map(
              (r) =>
                  PhysioGoal.fromMap(_toModelMap(r), docId: r['id'] as String),
            )
            .toList(),
      );

  @override
  Future<String> addPhysioGoal(PhysioGoal goal) async {
    final row = _toRow(goal.toMap(), drop: {'id'});
    final inserted = await _db
        .from('physio_goals')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updatePhysioGoal(PhysioGoal goal) async {
    await _db
        .from('physio_goals')
        .update(_toRow(goal.toMap(), drop: {'id'}))
        .eq('id', goal.id);
  }

  List<Pregnancy> _pregnancyRows(List<Map<String, dynamic>> rows) =>
      rows
          .map(
            (r) => Pregnancy.fromMap(_toModelMap(r), docId: r['id'] as String),
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Stream<List<Pregnancy>> getPregnanciesForPatientStream(String patientId) =>
      _db
          .from('pregnancies')
          .stream(primaryKey: ['id'])
          .eq('patient_id', patientId)
          .map(_pregnancyRows);

  @override
  Stream<List<Pregnancy>> getCurrentPregnanciesStream() => _scoped
      .watchGroup(
        'caseload',
        ['pregnancies'],
        () => _allPages(
          (a, b) => _db.from('pregnancies').select().inFilter('status', ['active', 'delivered']).order('id').range(a, b),
        ),
      )
      .map(_pregnancyRows);

  @override
  Future<String> addPregnancy(Pregnancy pregnancy) async {
    final inserted = await _db
        .from('pregnancies')
        .insert(_toRow(pregnancy.toMap(), drop: {'id'}))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updatePregnancy(Pregnancy pregnancy) async {
    await _db
        .from('pregnancies')
        .update(_toRow(pregnancy.toMap(), drop: {'id', 'patientId'}))
        .eq('id', pregnancy.id);
  }

  @override
  Stream<List<LabourRecord>> getLabourRecordsForPatientStream(
    String patientId,
  ) => _db
      .from('labour_records')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .map(
        (rows) =>
            rows
                .map(
                  (r) => LabourRecord.fromMap(
                    _toModelMap(r),
                    docId: r['id'] as String,
                  ),
                )
                .toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );

  @override
  Stream<List<LabourRecord>> getOpenLabourRecordsStream() => _scoped
      .watchGroup(
        'caseload',
        ['labour_records'],
        () => _allPages((a, b) => _db.from('labour_records').select().eq('status', 'active').order('id').range(a, b)),
      )
      .map(
        (rows) => rows
            .map(
              (r) => LabourRecord.fromMap(
                _toModelMap(r),
                docId: r['id'] as String,
              ),
            )
            .toList(),
      );

  @override
  Future<String> addLabourRecord(LabourRecord record) async {
    final inserted = await _db
        .from('labour_records')
        .insert(_toRow(record.toMap(), drop: {'id'}))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateLabourRecord(LabourRecord record) async {
    await _db
        .from('labour_records')
        .update(
          _toRow(
            record.toMap(),
            drop: {'id', 'pregnancyId', 'encounterId', 'patientId'},
          ),
        )
        .eq('id', record.id);
  }

  @override
  Stream<List<PartographObservation>> getPartographObservationsStream(
    String labourId,
  ) => _db
      .from('partograph_observations')
      .stream(primaryKey: ['id'])
      .eq('labour_id', labourId)
      .map(
        (rows) =>
            rows
                .map(
                  (r) => PartographObservation.fromMap(
                    _toModelMap(r),
                    docId: r['id'] as String,
                  ),
                )
                .toList()
              ..sort((a, b) => a.observedAt.compareTo(b.observedAt)),
      );

  @override
  Future<String> addPartographObservation(
    PartographObservation observation,
  ) async {
    final inserted = await _db
        .from('partograph_observations')
        .insert(_toRow(observation.toMap(), drop: {'id'}))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updatePartographObservation(
    PartographObservation observation,
  ) async {
    await _db
        .from('partograph_observations')
        .update(_toRow(observation.toMap(), drop: {'id', 'labourId'}))
        .eq('id', observation.id);
  }

  // --- Deliveries and newborns (20260915800000) -----------------------------

  @override
  Stream<List<Delivery>> getDeliveriesForPatientStream(String patientId) => _db
      .from('deliveries')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .map(
        (rows) =>
            rows
                .map(
                  (r) => Delivery.fromMap(
                    _toModelMap(r),
                    docId: r['id'] as String,
                  ),
                )
                .toList()
              ..sort((a, b) => b.deliveredAt.compareTo(a.deliveredAt)),
      );

  @override
  Future<String> addDelivery(Delivery delivery) async {
    final inserted = await _db
        .from('deliveries')
        .insert(_toRow(delivery.toMap(), drop: {'id'}))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateDelivery(Delivery delivery) async {
    await _db
        .from('deliveries')
        .update(
          _toRow(delivery.toMap(), drop: {'id', 'pregnancyId', 'patientId'}),
        )
        .eq('id', delivery.id);
  }

  @override
  Stream<List<Newborn>> getNewbornsForMotherStream(String motherPatientId) =>
      _db
          .from('newborns')
          .stream(primaryKey: ['id'])
          .eq('mother_patient_id', motherPatientId)
          .map(
            (rows) =>
                rows
                    .map(
                      (r) => Newborn.fromMap(
                        _toModelMap(r),
                        docId: r['id'] as String,
                      ),
                    )
                    .toList()
                  ..sort((a, b) => a.birthOrder.compareTo(b.birthOrder)),
          );

  @override
  Future<String> addNewborn(Newborn newborn) async {
    final inserted = await _db
        .from('newborns')
        .insert(_toRow(newborn.toMap(), drop: {'id'}))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateNewborn(Newborn newborn) async {
    await _db
        .from('newborns')
        .update(
          _toRow(
            newborn.toMap(),
            drop: {'id', 'deliveryId', 'motherPatientId'},
          ),
        )
        .eq('id', newborn.id);
  }

  @override
  Future<String> registerNewborn(
    String newbornId, {
    required String name,
    String? nationalId,
    DateTime? dateOfBirth,
  }) async {
    final id = await _db.rpc(
      'register_newborn',
      params: {
        'p_newborn_id': newbornId,
        'p_name': name,
        'p_national_id': nationalId,
        'p_date_of_birth': dateOfBirth == null
            ? null
            : AppDateTimeUtils.toDateOnlyIsoRequired(dateOfBirth),
      },
    );
    return id as String;
  }

  // --- Antenatal visits (20260915900000) ------------------------------------

  @override
  Stream<List<AntenatalVisit>> getAntenatalVisitsForPatientStream(
    String patientId,
  ) => _db
      .from('antenatal_visits')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .map(
        (rows) =>
            rows
                .map(
                  (r) => AntenatalVisit.fromMap(
                    _toModelMap(r),
                    docId: r['id'] as String,
                  ),
                )
                .toList()
              ..sort((a, b) => b.visitedAt.compareTo(a.visitedAt)),
      );

  @override
  Future<String> addAntenatalVisit(AntenatalVisit visit) async {
    final inserted = await _db
        .from('antenatal_visits')
        .insert(_toRow(visit.toMap(), drop: {'id'}))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Stream<List<Immunisation>> getImmunisationsForPatientStream(String patientId) =>
      _scopedRows('immunisations', 'patient_id', patientId).map((rows) => [
            for (final r in rows) Immunisation.fromMap(_toModelMap(r), docId: r['id'] as String),
          ]);

  @override
  Future<String> addImmunisation(Immunisation immunisation) async {
    try {
      final row = await _db
          .from('immunisations')
          .insert(_toRow(immunisation.toMap(), drop: {'id'}))
          .select('id')
          .single();
      return row['id'] as String;
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw StateError('That dose is already recorded for this patient.');
      throw StateError(e.message);
    }
  }

  @override
  Future<void> updateAntenatalVisit(AntenatalVisit visit) async {
    await _db
        .from('antenatal_visits')
        .update(
          _toRow(
            visit.toMap(),
            drop: {'id', 'pregnancyId', 'patientId', 'encounterId'},
          ),
        )
        .eq('id', visit.id);
  }

  @override
  Stream<List<OutpatientClinic>> getOutpatientClinicsStream() {
    return _groupRows('catalogue', 'outpatient_clinics', orderBy: 'created_at', ascending: false)
        .map(
          (rows) => rows
              .map(
                (r) => OutpatientClinic.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<String> addOutpatientClinic(OutpatientClinic clinic) async {
    final row = _toRow(clinic.toMap(), drop: {'id'});
    final inserted = await _db
        .from('outpatient_clinics')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateOutpatientClinic(OutpatientClinic clinic) async {
    await _db
        .from('outpatient_clinics')
        .update(_toRow(clinic.toMap(), drop: {'id'}))
        .eq('id', clinic.id);
  }

  @override
  Future<void> deleteOutpatientClinic(String clinicId) async {
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final row = await _db
        .from('outpatient_clinics')
        .select()
        .eq('id', clinicId)
        .maybeSingle();
    if (row != null) {
      final clinic = OutpatientClinic.fromMap(
        _toModelMap(row),
        docId: row['id'] as String,
      );
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'archive',
        reason: 'Archived via administrative action',
      );
      final updated = clinic.copyWith(
        isActive: false,
        history: [...clinic.history, audit],
      );
      await updateOutpatientClinic(updated);
    } else {
      await _db.from('outpatient_clinics').delete().eq('id', clinicId);
    }
  }

  // ===========================================================================
  // Anthropometrics
  // ===========================================================================

  @override
  Stream<List<AnthropometricMeasurement>> getAnthropometricsStream(
    String patientId,
  ) {
    return _scopedRows('anthropometrics', 'patient_id', patientId)
        .map((rows) {
          final list = rows
              .map(
                (r) => AnthropometricMeasurement.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  @override
  Stream<List<AnthropometricMeasurement>> getEncounterAnthropometricsStream(
    String encounterId,
  ) {
    return _scopedRows('anthropometrics', 'encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map(
                (r) => AnthropometricMeasurement.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  @override
  Future<String> addAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  ) async {
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final row = _toRow(
      measurement
          .copyWith(
            createdBy: measurement.createdBy ?? user?.uid,
            recordedById:
                measurement.recordedById ?? measurement.createdBy ?? user?.uid,
          )
          .toMap(),
      drop: {'id'},
    );
    final inserted = await _db
        .from('anthropometrics')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  ) async {
    await _db
        .from('anthropometrics')
        .update(_toRow(measurement.toMap(), drop: {'id'}))
        .eq('id', measurement.id);
  }

  @override
  Future<void> deleteAnthropometricMeasurement(String id) async {
    await _db.from('anthropometrics').delete().eq('id', id);
  }

  // ===========================================================================
  // Lab requests — actions table, category = 'laboratory'
  // ===========================================================================

  @override
  Stream<List<LabActionOrder>> getAllLabRequestsStream() => _labWorklist.stream;

  /// The laboratory orders the app works from (lab_live_orders,
  /// 20261221200006): open ones, finished ones still needing the
  /// laboratory or a sign-off, the working set's encounters and the last
  /// few days, each with its patient's identity - filtered by the database,
  /// read in pages and again when actions change. It streamed every
  /// laboratory order ever placed, cut short at 1000 rows, and the
  /// dashboard and the patient controller each opened their own copy; one
  /// query now serves both.
  late final SharedReplayStream<List<LabActionOrder>> _labWorklist = SharedReplayStream(
    () => _scoped.watchGroup('caseload', ['actions'], () async {
      final rows = await _allPages(
        (from, to) async => await _db.rpc('lab_live_orders').range(from, to) as List,
      );
      return [
        for (final r in rows)
          _actionFromRow({
            ...r,
            'details': {
              ...?(r['details'] as Map?)?.cast<String, dynamic>(),
              'patient': r['patient'],
            },
          }) as LabActionOrder,
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }),
  );

  @override
  Stream<List<LabActionOrder>> getLabRequestsForEncounterStream(
    String encounterId,
  ) {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .eq('category', 'laboratory')
        .map((rows) {
          final list = rows
              .map((r) => _actionFromRow(r) as LabActionOrder)
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<LabActionOrder>> getLabRequestsForPatientStream(
    String patientId,
  ) {
    return _scopedRows('actions', 'patient_id', patientId, also: const {'category': 'laboratory'})
        .map((rows) {
          final list = rows
              .map((r) => _actionFromRow(r) as LabActionOrder)
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<String> addLabRequest(LabActionOrder request) async {
    final inserted = await _db
        .from('actions')
        .insert(_actionToRow(request))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateLabRequest(LabActionOrder request) async {
    await _db
        .from('actions')
        .update(_actionToRow(request))
        .eq('id', request.id);
  }

  @override
  Future<void> deleteLabRequest(String requestId) async {
    await _db.from('actions').delete().eq('id', requestId);
  }

  // ===========================================================================
  // Lab Catalog & Results
  // ===========================================================================

  @override
  Stream<List<LabTest>> getLabCatalogStream({bool activeOnly = true}) async* {
    try {
      yield* _scoped
          .watchGroup('catalogue', ['lab_tests', 'lab_test_components'], () => getLabCatalog(activeOnly: activeOnly))
          .handleError((e) {
            debugPrint('lab_tests stream error: $e');
          });
    } catch (e) {
      debugPrint('lab_tests stream subscription error: $e');
    }
  }

  @override
  Future<String> saveLabTest(LabTest test) async {
    final row = test.toMap()..remove('id');
    try {
      String id;
      if (test.id.isEmpty) {
        final inserted =
            await _db.from('lab_tests').insert(row).select('id').single();
        id = inserted['id'] as String;
      } else {
        id = test.id;
        // Touched even when only a component changed: the catalog stream
        // watches lab_tests, so this is what tells every open screen.
        row['updated_at'] = DateTime.now().toUtc().toIso8601String();
        await _db.from('lab_tests').update(row).eq('id', id);
      }

      final keep = {for (final c in test.components) c.code};
      final existing = await _db
          .from('lab_test_components')
          .select('id, code, name')
          .eq('lab_test_id', id);
      for (final r in existing) {
        if (keep.contains(r['code'])) continue;
        try {
          await _db.from('lab_test_components').delete().eq('id', r['id'] as String);
        } on PostgrestException catch (e) {
          if (e.code == '23503') {
            throw StateError(
              '${r['name']} has results recorded against it and cannot be '
              'removed. Keep it in the test, or add a new test without it.',
            );
          }
          rethrow;
        }
      }

      var order = 0;
      final rows = [
        for (final c in test.components)
          (c.toMap()
            ..remove('id')
            ..['lab_test_id'] = id
            ..['sort_order'] = order++
            ..['options'] = c.options.isEmpty ? null : c.options),
      ];
      if (rows.isNotEmpty) {
        await _db
            .from('lab_test_components')
            .upsert(rows, onConflict: 'lab_test_id,code');
      }

      // The age bands: replaced as a set, keyed by the component's code so
      // a band survives its component being re-created.
      final saved = await _db
          .from('lab_test_components')
          .select('id, code')
          .eq('lab_test_id', id);
      final idByCode = {for (final r in saved) r['code'] as String: r['id'] as String};
      final bandRows = <Map<String, dynamic>>[];
      for (final c in test.components) {
        final componentId = idByCode[c.code];
        if (componentId == null) continue;
        for (final r in c.ranges) {
          bandRows.add(r.toMap()
            ..remove('id')
            ..['component_id'] = componentId);
        }
      }
      if (idByCode.isNotEmpty) {
        await _db
            .from('lab_component_ranges')
            .delete()
            .inFilter('component_id', idByCode.values.toList());
      }
      if (bandRows.isNotEmpty) {
        await _db.from('lab_component_ranges').insert(bandRows);
      }
      return id;
    } on PostgrestException catch (e) {
      throw StateError(
        e.code == '23505'
            ? 'Code ${test.code} is already used by another test.'
            : e.message,
      );
    }
  }

  String? _labCatalogFallbackReason;

  @override
  String? get labCatalogFallbackReason => _labCatalogFallbackReason;

  @override
  Future<List<LabTest>> getLabCatalog({bool activeOnly = true}) async {
    try {
      var query = _db.from('lab_tests').select('*, lab_test_components(*, lab_component_ranges(*))');
      if (activeOnly) {
        query = query.eq('is_active', true);
      }
      final rows = await query.order('sort_order', ascending: true);
      if (rows.isNotEmpty) {
        _labCatalogFallbackReason = null;
        return rows.map<LabTest>((r) {
          final rawComponents = (r['lab_test_components'] as List?) ?? [];
          final components =
              rawComponents
                  .map(
                    (c) =>
                        LabTestComponent.fromMap(Map<String, dynamic>.from(c)),
                  )
                  .toList()
                ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
          return LabTest.fromMap(
            Map<String, dynamic>.from(r),
            components: components,
          );
        }).toList();
      }
      _labCatalogFallbackReason = 'No tests are configured in the site catalog.';
    } catch (e) {
      _labCatalogFallbackReason = 'The site catalog could not be read: $e';
      debugPrint('getLabCatalog fallback to BuiltInLabCatalog: $e');
    }
    final fallback = BuiltInLabCatalog.standard;
    return activeOnly ? fallback.where((t) => t.isActive).toList() : fallback;
  }

  // ===========================================================================
  // Imaging study catalog (20261224300000)
  // ===========================================================================

  @override
  Stream<List<ImagingStudy>> getImagingCatalogStream({bool activeOnly = true}) async* {
    try {
      yield* _scoped
          .watchGroup('catalogue', ['imaging_studies'], () => getImagingCatalog(activeOnly: activeOnly))
          .handleError((e) {
            debugPrint('imaging_studies stream error: $e');
          });
    } catch (e) {
      debugPrint('imaging_studies stream subscription error: $e');
    }
  }

  String? _imagingCatalogFallbackReason;

  @override
  String? get imagingCatalogFallbackReason => _imagingCatalogFallbackReason;

  @override
  Future<List<ImagingStudy>> getImagingCatalog({bool activeOnly = true}) async {
    try {
      var query = _db.from('imaging_studies').select();
      if (activeOnly) {
        query = query.eq('is_active', true);
      }
      final rows = await query.order('sort_order', ascending: true);
      if (rows.isNotEmpty) {
        _imagingCatalogFallbackReason = null;
        return [for (final r in rows) ImagingStudy.fromMap(Map<String, dynamic>.from(r))];
      }
      _imagingCatalogFallbackReason = 'No imaging studies are configured in the site catalog.';
    } catch (e) {
      _imagingCatalogFallbackReason = 'The imaging catalog could not be read: $e';
      debugPrint('getImagingCatalog fallback to BuiltInImagingCatalog: $e');
    }
    const fallback = BuiltInImagingCatalog.standard;
    return activeOnly ? fallback.where((s) => s.isActive).toList() : fallback;
  }

  @override
  Future<String> recordBedsideImaging({
    required String patientId,
    required String encounterId,
    required RadiologyActionOrder order,
    String? criticalResponse,
  }) async {
    try {
      final id = await _db.rpc(
        'record_bedside_imaging',
        params: {
          'p_encounter_id': encounterId,
          'p_action': _actionToRow(order),
          'p_critical_response': criticalResponse,
        },
      );
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> saveImagingStudy(ImagingStudy study) async {
    // The server stamps updated_at (imaging_studies_touch_updated_at).
    final row = study.toMap()..remove('id');
    try {
      if (study.id.isEmpty) {
        final inserted = await _db.from('imaging_studies').insert(row).select('id').single();
        return inserted['id'] as String;
      }
      final updated = await _db.from('imaging_studies').update(row).eq('id', study.id).select('id');
      if (updated.isEmpty) {
        // RLS refuses an update by changing no row rather than by an error.
        throw StateError('${study.name} was not saved: the imaging catalog is not yours to change.');
      }
      return study.id;
    } on PostgrestException catch (e) {
      throw StateError(
        e.code == '23505'
            ? 'Code ${study.code} is already used by another study.'
            : e.message,
      );
    }
  }

  @override
  Stream<List<LabResult>> getLabResultsForActionStream(String actionId) {
    return _db
        .from('lab_results')
        .stream(primaryKey: ['id'])
        .eq('action_id', actionId)
        .map((rows) {
          final list = rows.map((r) => LabResult.fromMap(r)).toList();
          list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
          return list;
        });
  }

  @override
  Stream<List<LabResult>> getLabResultsForEncounterStream(String encounterId) {
    return _db
        .from('lab_results')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) => rows.map((r) => LabResult.fromMap(r)).toList());
  }

  @override
  Stream<List<LabResult>> getLabResultsForPatientStream(String patientId) {
    return _db
        .from('lab_results')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) {
          final list = rows.map((r) => LabResult.fromMap(r)).toList();
          list.sort((a, b) => b.reportedAt.compareTo(a.reportedAt));
          return list;
        });
  }

  static final _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  static bool _isUuid(Object? value) =>
      value is String && _uuidPattern.hasMatch(value);

  /// A result as lab_results takes it.
  ///
  /// The lab form names its rows itself ("res_<time>_<code>") and the
  /// built-in catalog's components have ids like "cmp_hb". Neither is a uuid,
  /// and one such value failed the whole insert - silently, since the form
  /// swallowed it. The table makes its own ids, a component id is kept only
  /// when it is a real one, and the result is reported by whoever saves it.
  @visibleForTesting
  static Map<String, dynamic> labResultRow(LabResult result, {String? reportedBy}) {
    final row = result.toMap()..remove('id');
    // An outside result has no order yet: record_outside_lab_results makes
    // one and files the values under it, and "" is no uuid.
    if (!_isUuid(row['action_id'])) row.remove('action_id');
    if (!_isUuid(row['component_id'])) row['component_id'] = null;
    if (!_isUuid(row['reported_by'])) {
      row['reported_by'] = _isUuid(reportedBy) ? reportedBy : null;
    }
    return row;
  }

  @override
  Future<bool> recordLabResults({
    required LabActionOrder order,
    required List<LabResult> results,
    Map<String, String>? basedOn,
    String? correctionReason,
  }) async {
    final answer = await _writeOnce('record_lab_results', {
      'p_action_id': order.id,
      'p_results': [for (final r in results) labResultRow(r)],
      'p_order': {
        'testResults': order.testResults,
        'result': order.result,
        'technicianNotes': order.technicianNotes,
        'attachments': order.attachments,
        'preliminaryTests': order.preliminaryTests,
        'incompleteTests': order.incompleteTests,
      },
      'p_based_on': basedOn,
      'p_correction_reason': ?correctionReason,
    });
    return answer is Map && answer['completed'] == true;
  }

  @override
  Future<int> checkLabResults(String actionId) async {
    try {
      final n = await _db.rpc('check_lab_results', params: {'p_action_id': actionId});
      return (n as num?)?.toInt() ?? 0;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> recordOutsideLabResults({
    required String patientId,
    required String encounterId,
    required String externalFacility,
    required DateTime externalCollectedAt,
    required List<String> tests,
    required List<LabResult> results,
    List<String> attachments = const [],
    String? clinicalNotes,
  }) async {
    final now = DateTime.now();
    final order = LabActionOrder(
      id: '',
      patientId: patientId,
      encounterId: encounterId,
      // The function files it under the encounter's "Outside results" plan.
      planId: '',
      requestedBy: 'Clinician',
      requestedById: _currentUserId,
      createdAt: now,
      updatedAt: now,
      priority: ActionPriority.routine,
      status: 'completed',
      tests: tests,
      completedAt: externalCollectedAt,
      collectedAt: externalCollectedAt,
      receivedAt: externalCollectedAt,
      attachments: attachments,
      clinicalNotes: clinicalNotes,
      isExternal: true,
      externalFacility: externalFacility,
      externalCollectedAt: externalCollectedAt,
      title: 'Outside Lab: ${tests.join(", ")}',
    );
    // One call: the order, its plan and its values are saved together or
    // not at all (record_outside_lab_results, 20261102100000), which also
    // sets who, where and when.
    final id = await _db.rpc('record_outside_lab_results', params: {
      'p_action': _actionToRow(order),
      'p_results': [
        for (final r in results)
          labResultRow(r.copyWith(
            patientId: patientId,
            encounterId: encounterId,
            isExternal: true,
            externalFacility: externalFacility,
            externalCollectedAt: externalCollectedAt,
            reportedAt: externalCollectedAt,
          )),
      ],
    });
    return id as String;
  }

  // ===========================================================================
  // Radiology requests — actions table, category = 'radiology'
  // ===========================================================================

  @override
  Stream<List<RadiologyActionOrder>> getAllRadiologyRequestsStream() => _radiologyWorklist.stream;

  /// The imaging orders the app works from (radiology_live_orders,
  /// 20261224300004): open ones, finished ones still to be signed off, the
  /// working set's encounters and the last few days - filtered by the
  /// database, read in pages and again when actions change. It streamed
  /// every imaging order ever placed, which the API cuts at 1000 rows, so
  /// past that open studies would have dropped out of the worklist; and the
  /// dashboard and the patient controller each opened their own copy.
  late final SharedReplayStream<List<RadiologyActionOrder>> _radiologyWorklist = SharedReplayStream(
    () => _scoped.watchGroup('caseload', ['actions'], () async {
      final rows = await _allPages(
        (from, to) async => await _db.rpc('radiology_live_orders').range(from, to) as List,
      );
      return [
        for (final r in rows) _actionFromRow(Map<String, dynamic>.from(r as Map)) as RadiologyActionOrder,
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }),
  );

  @override
  Future<RadiologyActionOrder?> getRadiologyRequest(String id) async {
    final row = await _db.from('actions').select().eq('id', id).eq('category', 'radiology').maybeSingle();
    return row == null ? null : _actionFromRow(row) as RadiologyActionOrder;
  }

  @override
  Future<List<RadiologyActionOrder>> getRadiologyDoneBetween(DateTime from, DateTime to) async {
    final rows = await _allPages(
      (a, b) async => await _db.rpc('radiology_done_between', params: {
        'p_from': from.toUtc().toIso8601String(),
        'p_to': to.toUtc().toIso8601String(),
      }).range(a, b) as List,
    );
    return [for (final r in rows) _actionFromRow(Map<String, dynamic>.from(r as Map)) as RadiologyActionOrder];
  }

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForEncounterStream(
    String encounterId,
  ) {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .eq('category', 'radiology')
        .map((rows) {
          final list = rows
              .map((r) => _actionFromRow(r) as RadiologyActionOrder)
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForPatientStream(
    String patientId,
  ) {
    return _scopedRows('actions', 'patient_id', patientId, also: const {'category': 'radiology'})
        .map((rows) {
          final list = rows
              .map((r) => _actionFromRow(r) as RadiologyActionOrder)
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<String> addRadiologyRequest(RadiologyActionOrder request) async {
    final inserted = await _db
        .from('actions')
        .insert(_actionToRow(request))
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateRadiologyRequest(RadiologyActionOrder request) async {
    // A refused write changes no row and raises nothing: say so, rather than
    // let a report, a referral or an outside report pass for saved.
    final updated = await _db
        .from('actions')
        .update(_actionToRow(request))
        .eq('id', request.id)
        .select('id');
    _requireActionUpdated(updated);
  }

  @override
  Future<void> deleteRadiologyRequest(String requestId) async {
    await _db.from('actions').delete().eq('id', requestId);
  }

  // ===========================================================================
  // Diagnosis module
  // ===========================================================================

  DiagnosisModel _diagnosisFromRow(Map<String, dynamic> row) =>
      DiagnosisModel.fromMap(_toModelMap(row), documentId: row['id'] as String);

  @override
  Stream<List<DiagnosisModel>> getDiagnosesForEncountersStream(List<String> encounterIds) =>
      _streamByIds(
        encounterIds,
        (chunk) => _scopedAnyRows('diagnoses', 'encounter_id', chunk)
            .map((rows) => rows.map(_diagnosisFromRow).toList()),
      );

  @override
  Stream<List<DiagnosisModel>> getDiagnosesForEncounterStream(
    String encounterId,
  ) {
    return _scopedRows('diagnoses', 'encounter_id', encounterId).map((rows) {
      final list = rows.map(_diagnosisFromRow).toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Stream<List<DiagnosisModel>> getDiagnosesForPatientStream(String patientId) {
    return _scopedRows('diagnoses', 'patient_id', patientId).map((rows) {
      final list = rows.map(_diagnosisFromRow).toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Stream<List<DiagnosisModel>> getChronicProblemsForPatientStream(
    String patientId,
  ) {
    // `scope` was a client-side filter over Firestore's patientId-only
    // query; it's a real WHERE clause here (see diagnoses table comment in
    // clinical_tables.sql).
    return _scopedRows('diagnoses', 'patient_id', patientId, also: const {'scope': 'chronicProblem'}).map((rows) {
      final list = rows.map(_diagnosisFromRow).toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Future<DiagnosisModel?> getDiagnosisById(String id) async {
    final row = await _db.from('diagnoses').select().eq('id', id).maybeSingle();
    if (row == null) return null;
    return _diagnosisFromRow(row);
  }

  @override
  Future<String> addDiagnosis(DiagnosisModel diagnosis) async {
    final now = DateTime.now();
    final initialEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: diagnosis.diagnosedById,
      userName: diagnosis.diagnosedByName,
      userRole: diagnosis.diagnosedByRole,
      action: 'created',
      toStage: diagnosis.stage.name,
      toStatus: diagnosis.status.name,
      note: 'Initial diagnosis logged',
    );
    final modelToSave = diagnosis.copyWith(
      createdAt: now,
      updatedAt: now,
      history: [...diagnosis.history, initialEvent],
    );
    final row = _toRow(modelToSave.toMap(), drop: {'id'});
    final inserted = await _db
        .from('diagnoses')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateDiagnosis(DiagnosisModel diagnosis) async {
    final modelToSave = diagnosis.copyWith(updatedAt: DateTime.now());
    final row = _toRow(modelToSave.toMap(), drop: {'id'});
    await _db.from('diagnoses').update(row).eq('id', diagnosis.id);
  }

  @override
  Future<void> updateDiagnosisLifecycle(
    String diagnosisId, {
    DiagnosisStage? stage,
    DiagnosisClinicalStatus? status,
    required String userId,
    required String userName,
    String? userRole,
    String? note,
  }) async {
    final row = await _db
        .from('diagnoses')
        .select()
        .eq('id', diagnosisId)
        .maybeSingle();
    if (row == null) return;
    final current = _diagnosisFromRow(row);
    final newStage = stage ?? current.stage;
    final newStatus = status ?? current.status;
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      userRole: userRole,
      action: 'lifecycle_changed',
      fromStage: current.stage.name,
      toStage: newStage.name,
      fromStatus: current.status.name,
      toStatus: newStatus.name,
      note: note ?? 'Stage/Status modified',
    );

    final isResolving =
        newStatus == DiagnosisClinicalStatus.resolved ||
        newStage == DiagnosisStage.ruledOut;

    final updatedModel = current.copyWith(
      stage: newStage,
      status: newStatus,
      updatedAt: now,
      resolutionDate: isResolving
          ? (current.resolutionDate ?? now)
          : current.resolutionDate,
      resolvedById: isResolving
          ? (current.resolvedById ?? userId)
          : current.resolvedById,
      resolvedByName: isResolving
          ? (current.resolvedByName ?? userName)
          : current.resolvedByName,
      resolvedAt: isResolving
          ? (current.resolvedAt ?? now)
          : current.resolvedAt,
      history: [...current.history, auditEvent],
    );

    await _db
        .from('diagnoses')
        .update(_toRow(updatedModel.toMap(), drop: {'id'}))
        .eq('id', diagnosisId);
  }

  @override
  Future<void> attachChronicProblemToEncounter(
    String diagnosisId,
    String encounterId,
    String userId,
    String userName,
  ) async {
    final row = await _db
        .from('diagnoses')
        .select()
        .eq('id', diagnosisId)
        .maybeSingle();
    if (row == null) return;
    final current = _diagnosisFromRow(row);
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      action: 'attached_to_encounter',
      note: 'Attached to encounter: $encounterId',
    );

    final updated = current.copyWith(
      encounterId: encounterId,
      updatedAt: now,
      history: [...current.history, auditEvent],
    );
    await _db
        .from('diagnoses')
        .update(_toRow(updated.toMap(), drop: {'id'}))
        .eq('id', diagnosisId);
  }

  @override
  Future<void> convertEncounterToChronicProblem(
    String diagnosisId,
    String userId,
    String userName,
  ) async {
    final row = await _db
        .from('diagnoses')
        .select()
        .eq('id', diagnosisId)
        .maybeSingle();
    if (row == null) return;
    final current = _diagnosisFromRow(row);
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      action: 'converted_to_chronic',
      note:
          'Converted encounter diagnosis to patient problem list (chronic condition)',
    );

    final updated = current.copyWith(
      scope: DiagnosisScope.chronicProblem,
      stage: DiagnosisStage.chronicCondition,
      updatedAt: now,
      history: [...current.history, auditEvent],
    );
    await _db
        .from('diagnoses')
        .update(_toRow(updated.toMap(), drop: {'id'}))
        .eq('id', diagnosisId);
  }

  @override
  Future<void> linkActivityToDiagnosis(
    String diagnosisId,
    String activityType,
    String activityId,
  ) async {
    final row = await _db
        .from('diagnoses')
        .select()
        .eq('id', diagnosisId)
        .maybeSingle();
    if (row == null) return;
    final current = _diagnosisFromRow(row);
    final now = DateTime.now();

    final labs = List<String>.from(current.linkedLabRequestIds);
    final rads = List<String>.from(current.linkedRadiologyRequestIds);
    final meds = List<String>.from(current.linkedMedicationOrderIds);
    final procs = List<String>.from(current.linkedProcedureIds);
    final consults = List<String>.from(current.linkedConsultationIds);
    final surgeries = List<String>.from(current.linkedSurgicalRecordIds);
    final notes = List<String>.from(current.linkedClinicalEntryIds);

    switch (activityType.toLowerCase()) {
      case 'lab':
        if (!labs.contains(activityId)) labs.add(activityId);
        break;
      case 'radiology':
        if (!rads.contains(activityId)) rads.add(activityId);
        break;
      case 'medication':
        if (!meds.contains(activityId)) meds.add(activityId);
        break;
      case 'procedure':
        if (!procs.contains(activityId)) procs.add(activityId);
        break;
      case 'consultation':
        if (!consults.contains(activityId)) consults.add(activityId);
        break;
      case 'surgery':
        if (!surgeries.contains(activityId)) surgeries.add(activityId);
        break;
      case 'note':
        if (!notes.contains(activityId)) notes.add(activityId);
        break;
    }

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: 'system',
      userName: 'Clinician',
      action: 'linked_activity',
      note: 'Linked $activityType order/activity ($activityId)',
    );

    final updated = current.copyWith(
      linkedLabRequestIds: labs,
      linkedRadiologyRequestIds: rads,
      linkedMedicationOrderIds: meds,
      linkedProcedureIds: procs,
      linkedConsultationIds: consults,
      linkedSurgicalRecordIds: surgeries,
      linkedClinicalEntryIds: notes,
      updatedAt: now,
      history: [...current.history, auditEvent],
    );

    await _db
        .from('diagnoses')
        .update(_toRow(updated.toMap(), drop: {'id'}))
        .eq('id', diagnosisId);
  }

  @override
  Future<void> deleteDiagnosis(String id) async {
    await _db.from('diagnoses').delete().eq('id', id);
  }

  // ===========================================================================
  // Clinical plans & actions
  // ===========================================================================

  @override
  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId) {
    return _db
        .from('plans')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map(
                (r) => ClinicalPlan.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<ClinicalPlan>> getPlansForPatientStream(String patientId) {
    return _db
        .from('plans')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) {
          final list = rows
              .map(
                (r) => ClinicalPlan.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
    String? requestId,
  }) async {
    // One transaction: create_clinical_plan writes the plan, its actions and
    // every medication change, or none of them. Anything refused - a second
    // open disposition order, an action this role may not place, an order it
    // may not change - no longer leaves the plan saved without the rest.
    // Dose times are still calculated here, by the same scheduler as
    // everywhere else; the function stamps each new order's id onto them.
    //
    // Disposition actions in a plan are orders only; they do not discharge
    // the encounter. executeEncounterDischarge carries them out.
    final now = DateTime.now();
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;

    final planRow = _toRow(
      plan
          .copyWith(
            createdById: plan.createdById ?? user?.uid,
            createdAt: now,
            updatedAt: now,
          )
          .toMap(),
      drop: {'id'},
    );

    final (actionRows, medicationOps) = _planItemRows(actions, user);

    try {
      final planId = await _db.rpc(
        'create_clinical_plan',
        params: {
          // The save's own id, when the app made one: a retry after a lost
          // answer returns this plan rather than making a second.
          'p_plan': requestId == null ? planRow : {...planRow, 'id': requestId},
          'p_actions': actionRows,
          'p_medication_ops': medicationOps,
        },
      );
      return planId as String;
    } on PostgrestException catch (e) {
      // The allergy gate refused one of the plan's drugs: the plan was not
      // saved, and the app asks for the reason it needs.
      final refusal = _allergyRefusal(e);
      if (refusal != null) throw refusal;
      throw StateError('${e.message} The plan was not saved.');
    }
  }

  @override
  Future<String> addToClinicalPlan({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) async {
    // add_to_clinical_plan: the same rows, in one transaction, into a plan
    // that is still open. Everything or nothing, as a new plan is.
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final (actionRows, medicationOps) = _planItemRows(actions, user);
    try {
      await _db.rpc(
        'add_to_clinical_plan',
        params: {
          'p_plan_id': plan.id,
          'p_actions': actionRows,
          'p_medication_ops': medicationOps,
        },
      );
      return plan.id;
    } on PostgrestException catch (e) {
      final refusal = _allergyRefusal(e);
      if (refusal != null) throw refusal;
      throw StateError('${e.message} Nothing was added to the plan.');
    }
  }

  /// A plan's orders as create_clinical_plan and add_to_clinical_plan take
  /// them: the non-medication actions as rows, and each medication change as
  /// an op.
  (List<Map<String, dynamic>>, List<Map<String, dynamic>>) _planItemRows(
    List<ClinicalAction> actions,
    UserProfile? user,
  ) {
    final actionRows = <Map<String, dynamic>>[];
    final medicationOps = <Map<String, dynamic>>[];
    for (final action in actions) {
      if (action is MedicationActionOrder) {
        final op = _medicationPlanOp(
          action,
          clinicianName: user?.name ?? 'Clinician',
        );
        if (op != null) medicationOps.add(op);
        continue;
      }
      final row = _actionToRow(action);
      row['requested_by_id'] =
          action.requestedById ?? user?.uid ?? _currentUserId;
      actionRows.add(row);
    }
    return (actionRows, medicationOps);
  }

  /// One medication change in a plan, as create_clinical_plan applies it -
  /// the five kinds that used to be written one request at a time. Returns
  /// null for a hold, resume or stop with no order to act on, which was
  /// skipped then too.
  Map<String, dynamic>? _medicationPlanOp(
    MedicationActionOrder action, {
    required String clinicianName,
  }) {
    final kind = action.planKind;
    final order = action.toMedicationOrder();
    final targetOrderId = order.id.isNotEmpty ? order.id : action.id;

    // A new order's row and its doses. The doses are calculated against a
    // placeholder id; the function stamps the real one on.
    Map<String, dynamic> newOrder(MedicationOrder o) => {
      'order': _toRow(
        o.toMap(),
        overrides: _medOrderToRow,
        drop: _orderServerKeys,
      ),
      'occurrences':
          MedicationSchedulerService.calculateDoseOccurrences(
                o.copyWith(id: 'preview'),
              )
              .map((d) => _toRow(d.toMap(), drop: {'id', 'medicationOrderId'}))
              .toList(),
    };

    switch (kind) {
      case 'start':
        return {
          'kind': 'start',
          ...newOrder(order),
          'medication_name': order.medicationName,
          'reason': 'Prescription added via clinical plan',
        };
      case 'adjust':
        final parentId = order.parentOrderId ?? targetOrderId;
        return {
          'kind': 'adjust',
          ...newOrder(order),
          'target_order_id': parentId.isNotEmpty ? parentId : null,
          'medication_name': order.medicationName,
          'reason': action.indication ?? 'Regimen adjusted in clinical plan',
          'discontinue_reason': 'Adjusted in clinical plan',
          'clinician_name': clinicianName,
        };
      case 'hold':
      case 'resume':
      case 'stop':
        if (targetOrderId.isEmpty) return null;
        const defaultReasons = {
          'hold': 'Placed on hold via clinical plan',
          'resume': 'Resumed via clinical plan',
          'stop': 'Discontinued via clinical plan',
        };
        return {
          'kind': kind,
          'target_order_id': targetOrderId,
          'medication_name': action.medication,
          'reason': action.indication ?? defaultReasons[kind],
          'clinician_name': clinicianName,
        };
      default:
        // Skipping it would save the plan without the change and tell
        // nobody, which is how new drugs from the plan form went missing.
        throw ArgumentError(
          'Unknown medication change "${action.orderType}" for '
          '${action.medication}.',
        );
    }
  }

  @override
  Future<void> signOffOpdVisit({
    required String encounterId,
    required String patientId,
    required DispositionActionOrder order,
    DateTime? dischargeDateTime,
    String? dischargeSummary,
    String? clinicId,
    String? clinicName,
    DateTime? opdFollowUpDate,
    String? opdReason,
    DispositionExecution? execution,
    required String executedById,
    List<ClinicalAction> nextVisitOrders = const [],
  }) async {
    // sign_off_opd_visit: the order as place_orders takes it, then the
    // discharge, in one transaction.
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final (actionRows, _) = _planItemRows([order], user);
    final (nextRows, _) = _planItemRows(nextVisitOrders, user);
    try {
      await _db.rpc(
        'sign_off_opd_visit',
        params: {
          'p_encounter_id': encounterId,
          'p_disposition': order.disposition.name,
          'p_order': actionRows.single,
          'p_discharged_at': AppDateTimeUtils.toUtcIso(dischargeDateTime),
          'p_discharge_summary': dischargeSummary,
          'p_execution': execution?.toMap(),
          'p_clinic_id': clinicId,
          'p_clinic_name': clinicName,
          'p_opd_follow_up_at': AppDateTimeUtils.toUtcIso(opdFollowUpDate),
          'p_opd_reason': opdReason,
          'p_next_visit_orders': nextRows,
        },
      );
    } on PostgrestException catch (e) {
      final refusal = _allergyRefusal(e);
      if (refusal != null) throw refusal;
      throw StateError('${e.message} The visit was not signed off.');
    }
  }

  @override
  Future<void> executeEncounterDischarge({
    required String encounterId,
    required String patientId,
    required String dispositionOrderId,
    required EncounterDisposition disposition,
    DateTime? dischargeDateTime,
    String? dischargeSummary,
    bool isDaycare = false,
    bool isImmediate = true,
    DateTime? scheduledAdmissionDate,
    String? targetDepartment,
    String? wardId,
    String? wardName,
    String? bedNumber,
    String? transferReason,
    String? clinicId,
    String? clinicName,
    DateTime? opdFollowUpDate,
    String? opdReason,
    String? receivingFacility,
    DispositionExecution? execution,
    required String executedById,
  }) async {
    // One transaction in the database: execute_encounter_discharge executes
    // the disposition order if there is one, reconciles the follow-up
    // encounter, writes the notes and stamps the discharge - completely or not
    // at all, which the separate requests this replaced could not promise. It
    // takes the patient from the encounter and the author from auth.uid(), so
    // patientId and executedById are not sent.
    //
    // What was confirmed at the bedside travels as p_execution and is kept on
    // the order beside what was ordered.
    try {
      await _db.rpc(
        'execute_encounter_discharge',
        params: {
          'p_encounter_id': encounterId,
          'p_disposition': disposition.name,
          'p_disposition_order_id': dispositionOrderId,
          'p_discharged_at': AppDateTimeUtils.toUtcIso(dischargeDateTime),
          'p_discharge_summary': dischargeSummary,
          'p_execution': execution?.toMap(),
          'p_is_daycare': isDaycare,
          'p_is_immediate': isImmediate,
          'p_scheduled_admission_at': AppDateTimeUtils.toUtcIso(
            scheduledAdmissionDate,
          ),
          'p_ward': wardName ?? targetDepartment ?? wardId,
          'p_bed_number': bedNumber,
          'p_transfer_reason': transferReason,
          'p_clinic_id': clinicId,
          'p_clinic_name': clinicName,
          'p_opd_follow_up_at': AppDateTimeUtils.toUtcIso(opdFollowUpDate),
          'p_opd_reason': opdReason,
          'p_receiving_facility': receivingFacility,
        },
      );
    } on PostgrestException catch (e) {
      throw StateError('${e.message} The discharge was not carried out.');
    }
  }

  @override
  Future<void> dispatchDispositionOrder(String dispositionOrderId) async {
    // Through dispatch_disposition_order: nurses dispatch referrals, and
    // actions_update would silently ignore the status change from them.
    try {
      await _db.rpc(
        'dispatch_disposition_order',
        params: {'p_action_id': dispositionOrderId},
      );
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> revertEncounterDischarge(String encounterId, {required String reason}) async {
    // One transaction: revert_encounter_discharge clears the discharge,
    // removes the follow-up it created and reopens the order it carried out.
    try {
      await _db.rpc(
        'revert_encounter_discharge',
        params: {'p_encounter_id': encounterId, 'p_reason': reason},
      );
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> updateClinicalPlan(ClinicalPlan plan) async {
    final updated = plan.copyWith(updatedAt: DateTime.now());
    final rows = await _db
        .from('plans')
        .update(_toRow(updated.toMap(), drop: {'id'}))
        .eq('id', plan.id)
        .select('id');
    // As with orders: a refused update matches no row and raises no error.
    if (rows.isEmpty) throw StateError(kPlanNotUpdatedMessage);
  }

  @override
  Future<void> setClinicalPlanStatus(String planId, PlanStatus status) async {
    try {
      final rows = await _db
          .from('plans')
          .update({
            'status': status.name,
            'updated_at': AppDateTimeUtils.toUtcIsoRequired(DateTime.now()),
          })
          .eq('id', planId)
          .select('id');
      if (rows.isEmpty) throw StateError(kPlanNotUpdatedMessage);
    } on PostgrestException catch (e) {
      // plans_guard_close names what is still open.
      throw StateError(e.message);
    }
  }

  @override
  Future<void> deleteClinicalPlan(String planId) async {
    await _db.from('plans').delete().eq('id', planId);
  }

  @override
  Future<ClinicalPlan?> getClinicalPlan(String planId) async {
    final res = await _db.from('plans').select().eq('id', planId).maybeSingle();
    if (res == null) return null;
    return ClinicalPlan.fromMap(_toModelMap(res), docId: res['id'] as String);
  }

  @override
  Future<ClinicalPlan> orderListForEncounter({
    required String patientId,
    required String encounterId,
  }) async {
    // The server makes it, so a prescriber who may not write plans can
    // still start it, and two at once share one.
    try {
      final id = await _db.rpc(
        'order_list_for_encounter',
        params: {'p_encounter_id': encounterId},
      );
      final row = await _db.from('plans').select().eq('id', id as String).single();
      return ClinicalPlan.fromMap(_toModelMap(row), docId: row['id'] as String);
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> placeProtocolOrder({
    required String encounterId,
    required String quickOrderId,
  }) async {
    try {
      final id = await _db.rpc('place_protocol_order', params: {
        'p_encounter_id': encounterId,
        'p_quick_order_id': quickOrderId,
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> placeOrders({
    required String patientId,
    required String encounterId,
    required List<ClinicalAction> actions,
  }) async {
    // place_orders: the encounter's list of orders outside a plan, then the
    // same rows add_to_clinical_plan takes, in one transaction.
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final (actionRows, medicationOps) = _planItemRows(actions, user);
    try {
      final listId = await _db.rpc(
        'place_orders',
        params: {
          'p_encounter_id': encounterId,
          'p_actions': actionRows,
          'p_medication_ops': medicationOps,
        },
      );
      return listId as String;
    } on PostgrestException catch (e) {
      final refusal = _allergyRefusal(e);
      if (refusal != null) throw refusal;
      throw StateError('${e.message} No orders were placed.');
    }
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) {
    final actionsStream = _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('plan_id', planId)
        .map((rows) => rows.map(_actionFromRow).toList());
    final medOrderActionsStream =
        _medicationOrderActionsAsClinicalActionsStream(planId);
    final medStream = _medicationOrdersAsActionsStream(
      eqColumn: 'plan_id',
      eqValue: planId,
    );
    return _combinePlanActionStreams(
      actionsStream,
      medOrderActionsStream,
      medStream,
    );
  }

  Stream<List<ClinicalAction>> _combinePlanActionStreams(
    Stream<List<ClinicalAction>> actionsStream,
    Stream<List<ClinicalAction>> medOrderActionsStream,
    Stream<List<ClinicalAction>> medOrdersStream,
  ) {
    late StreamController<List<ClinicalAction>> controller;
    List<ClinicalAction> latestActions = [];
    List<ClinicalAction> latestMedOrderActions = [];
    List<ClinicalAction> latestMedOrders = [];
    final subs = <StreamSubscription<List<ClinicalAction>>>[];
    var scheduled = false;

    void emitLatest() {
      if (controller.isClosed) return;
      final combined = <ClinicalAction>[...latestActions];
      final seenOrderIdsWithActions = <String>{};

      for (final a in latestMedOrderActions) {
        if (a is MedicationActionOrder && a.underlyingOrder != null) {
          seenOrderIdsWithActions.add(a.underlyingOrder!.id);
        } else {
          seenOrderIdsWithActions.add(a.id);
        }
        combined.add(a);
      }

      for (final m in latestMedOrders) {
        if (!seenOrderIdsWithActions.contains(m.id)) {
          combined.add(m);
        }
      }

      combined.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(combined);
    }

    controller = StreamController<List<ClinicalAction>>.broadcast(
      onListen: () {
        subs.add(
          actionsStream.listen((list) {
            latestActions = list;
            if (!scheduled) {
              scheduled = true;
              scheduleMicrotask(() {
                scheduled = false;
                emitLatest();
              });
            }
          }, onError: controller.addError),
        );

        subs.add(
          medOrderActionsStream.listen((list) {
            latestMedOrderActions = list;
            if (!scheduled) {
              scheduled = true;
              scheduleMicrotask(() {
                scheduled = false;
                emitLatest();
              });
            }
          }, onError: controller.addError),
        );

        subs.add(
          medOrdersStream.listen((list) {
            latestMedOrders = list;
            if (!scheduled) {
              scheduled = true;
              scheduleMicrotask(() {
                scheduled = false;
                emitLatest();
              });
            }
          }, onError: controller.addError),
        );
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
        subs.clear();
      },
    );

    return controller.stream;
  }

  Stream<List<ClinicalAction>> _medicationOrderActionsAsClinicalActionsStream(
    String planId,
  ) {
    return _db
        .from('medication_order_actions')
        .stream(primaryKey: ['id'])
        .eq('plan_id', planId)
        .map(
          (rows) => rows.map((r) {
            final log = MedicationOrderActionLog.fromMap(
              _toModelMap(r),
              docId: r['id'] as String,
            );
            return MedicationActionOrder.fromOrderActionLog(log)
                as ClinicalAction;
          }).toList(),
        );
  }

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(
    String encounterId,
  ) =>
      _encounterActions
          .putIfAbsent(
            encounterId,
            () => SharedReplayStream(() => _openEncounterActions(encounterId)),
          )
          .stream;

  /// One shared query per encounter's orders: the chart, its consults,
  /// consents, checkpoint forms and tabs all read the same rows, and each
  /// used to open its own copy of the query.
  final Map<String, SharedReplayStream<List<ClinicalAction>>> _encounterActions = {};

  Stream<List<ClinicalAction>> _openEncounterActions(String encounterId) {
    final actionsStream = _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) => rows.map(_actionFromRow).toList());
    final medStream = _medicationOrdersAsActionsStream(
      eqColumn: 'encounter_id',
      eqValue: encounterId,
    );
    return _combineActionStreams([actionsStream, medStream]);
  }

  @override
  Stream<List<FollowUpActionOrder>> getOpenFollowUpsForPatientStream(String patientId) {
    // One filter per realtime stream: the patient's, then the category here.
    return _scopedRows('actions', 'patient_id', patientId)
        .map((rows) => rows
            .where((r) => r['category'] == ActionCategory.followUp.name)
            .map(_actionFromRow)
            .whereType<FollowUpActionOrder>()
            .where((f) => !actionStanding(f).isClosed)
            .toList()
          ..sort(compareFollowUps));
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPatientStream(String patientId) {
    final actionsStream = _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) => rows.map(_actionFromRow).toList());
    final medStream = _medicationOrdersAsActionsStream(
      eqColumn: 'patient_id',
      eqValue: patientId,
    );
    return _combineActionStreams([actionsStream, medStream]);
  }

  @override
  Stream<List<ConsultationActionOrder>> getDisciplineReferralsStream(
    String specialtyWire,
  ) {
    final wire = specialtyWire.trim().toLowerCase();
    // .stream() takes a single .eq, so the specialty is matched here rather
    // than in the query. actions_discipline_referral_idx serves the
    // server-side counts; this stream is already narrowed to consultations,
    // which is a small slice of the table.
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('category', 'consultation')
        .map(
          (rows) =>
              rows
                  .map(_actionFromRow)
                  .whereType<ConsultationActionOrder>()
                  .where((c) => c.specialty.trim().toLowerCase() == wire)
                  .toList()
                ..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
        );
  }

  @override
  Stream<List<PhysioSession>> getRecentPhysioSessionsStream(DateTime since) =>
      _db
          .from('physio_sessions')
          .stream(primaryKey: ['id'])
          .gte('session_at', since.toUtc().toIso8601String())
          .order('session_at', ascending: false)
          .map(
            (rows) => rows
                .map(
                  (r) => PhysioSession.fromMap(
                    _toModelMap(r),
                    docId: r['id'] as String,
                  ),
                )
                .where((s) => !s.sessionAt.isBefore(since))
                .toList(),
          );

  List<MhpssEpisode> _mhpssEpisodeRows(List<Map<String, dynamic>> rows) =>
      rows
          .map(
            (r) =>
                MhpssEpisode.fromMap(_toModelMap(r), docId: r['id'] as String),
          )
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Stream<List<MhpssEpisode>> getMhpssEpisodesForPatientStream(
    String patientId,
  ) => _db
      .from('mhpss_episodes')
      .stream(primaryKey: ['id'])
      .eq('patient_id', patientId)
      .map(_mhpssEpisodeRows);

  // A confidential episode is not filtered out here. It never arrives: the
  // select policy in 20260922300000 decides, so a client that skipped this
  // filter would still see nothing.
  @override
  Stream<List<MhpssEpisode>> getOpenMhpssEpisodesStream() => _scoped.watchGroup('caseload', ['mhpss_episodes'], () async {
        final rows = await _allPages(
          (a, b) => _db.from('mhpss_episodes').select().isFilter('ended_at', null).order('id').range(a, b),
        );
        return _mhpssEpisodeRows(rows).where((e) => e.isOpen).toList();
      });

  @override
  Future<String> addMhpssEpisode(MhpssEpisode episode) async {
    final row = _toRow(episode.toMap(), drop: _mhpssEpisodeServerKeys);
    final inserted = await _db
        .from('mhpss_episodes')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateMhpssEpisode(MhpssEpisode episode) async {
    await _db
        .from('mhpss_episodes')
        .update(_toRow(episode.toMap(), drop: _mhpssEpisodeServerKeys))
        .eq('id', episode.id);
  }

  @override
  Stream<List<MhpssSession>> getMhpssSessionsStream(String episodeId) => _db
      .from('mhpss_sessions')
      .stream(primaryKey: ['id'])
      .eq('episode_id', episodeId)
      .order('contact_at')
      .map(
        (rows) => rows
            .map(
              (r) => MhpssSession.fromMap(
                _toModelMap(r),
                docId: r['id'] as String,
              ),
            )
            .toList(),
      );

  @override
  Future<String> addMhpssSession(MhpssSession session) async {
    final row = _toRow(session.toMap(), drop: {'id'});
    final inserted = await _db
        .from('mhpss_sessions')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Stream<List<MhpssSafetyPlan>> getMhpssSafetyPlansStream(String episodeId) =>
      _db
          .from('mhpss_safety_plans')
          .stream(primaryKey: ['id'])
          .eq('episode_id', episodeId)
          .order('created_at', ascending: false)
          .map(
            (rows) => rows
                .map(
                  (r) => MhpssSafetyPlan.fromMap(
                    _toModelMap(r),
                    docId: r['id'] as String,
                  ),
                )
                .toList(),
          );

  @override
  Future<String> addMhpssSafetyPlan(MhpssSafetyPlan plan) async {
    final row = _toRow(plan.toMap(), drop: {'id'});
    final inserted = await _db
        .from('mhpss_safety_plans')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateMhpssSafetyPlan(MhpssSafetyPlan plan) async {
    await _db
        .from('mhpss_safety_plans')
        .update(_toRow(plan.toMap(), drop: {'id'}))
        .eq('id', plan.id);
  }

  @override
  Future<String> recordMhpssContact({
    required MhpssSession contact,
    MhpssSessionNote? note,
  }) async {
    // An RPC rather than two inserts, so the open row and the sealed note
    // either both land or neither does.
    final id = await _db.rpc(
      'record_mhpss_contact',
      params: {
        'p_contact': _toRow(contact.toMap(), drop: {'id'}),
        'p_note': note?.toRpcPayload(),
      },
    );
    return id as String;
  }

  @override
  Future<MhpssSessionNote> readMhpssNote(
    String noteId, {
    String context = 'chart',
  }) async {
    // Deliberately not a .stream() and not a .select(). The function logs the
    // read; reaching the table directly would not.
    final row = await _db.rpc(
      'read_mhpss_note',
      params: {'p_note_id': noteId, 'p_context': context},
    );
    return MhpssSessionNote.fromRpc(Map<String, dynamic>.from(row as Map));
  }

  @override
  Future<MhpssSessionNote> readMhpssNoteForContact(
    String sessionId, {
    String context = 'chart',
  }) async {
    final row = await _db.rpc(
      'read_mhpss_note_for_contact',
      params: {'p_session_id': sessionId, 'p_context': context},
    );
    return MhpssSessionNote.fromRpc(Map<String, dynamic>.from(row as Map));
  }

  @override
  Stream<List<TherapyGroupSession>> getTherapyGroupSessionsStream(
    TherapyDiscipline discipline, {
    DateTime? since,
  }) => _db
      .from('therapy_group_sessions')
      .stream(primaryKey: ['id'])
      .eq('discipline', discipline.wire)
      .order('held_at', ascending: false)
      .map(
        (rows) => rows
            .map(
              (r) => TherapyGroupSession.fromMap(
                _toModelMap(r),
                docId: r['id'] as String,
              ),
            )
            .where((g) => since == null || !g.heldAt.isBefore(since))
            .toList(),
      );

  @override
  Future<String> addTherapyGroupSession(TherapyGroupSession session) async {
    final row = _toRow(session.toMap(), drop: {'id', 'updatedAt'});
    final inserted = await _db
        .from('therapy_group_sessions')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateTherapyGroupSession(TherapyGroupSession session) async {
    await _db
        .from('therapy_group_sessions')
        .update(_toRow(session.toMap(), drop: {'id', 'createdAt'}))
        .eq('id', session.id);
  }

  // An MHPSS roster returns nothing to a caller outside MHPSS. That is the
  // select policy, not a filter here: a client that skipped this call would
  // still see no rows.
  @override
  Stream<List<TherapyGroupAttendance>> getTherapyGroupAttendanceStream(
    String groupSessionId,
  ) => _db
      .from('therapy_group_attendance')
      .stream(primaryKey: ['id'])
      .eq('group_session_id', groupSessionId)
      .map(
        (rows) => rows
            .map(
              (r) => TherapyGroupAttendance.fromMap(
                _toModelMap(r),
                docId: r['id'] as String,
              ),
            )
            .toList(),
      );

  @override
  Future<String?> addGroupAttendee({
    required String groupSessionId,
    required String patientId,
    String? episodeId,
    MhpssRiskLevel? riskLevel,
  }) async {
    // An RPC rather than two inserts: the roster entry and the patient's own
    // contact land together or not at all.
    final id = await _db.rpc(
      'add_group_attendee',
      params: {
        'p_group_session_id': groupSessionId,
        'p_patient_id': patientId,
        'p_episode_id': episodeId,
        'p_risk_level': riskLevel?.name,
      },
    );
    return id as String?;
  }

  Stream<List<ClinicalAction>> _medicationOrdersAsActionsStream({
    required String eqColumn,
    required String eqValue,
  }) {
    return _db
        .from('medication_orders')
        .stream(primaryKey: ['id'])
        .eq(eqColumn, eqValue)
        .map(
          (rows) => rows
              .map(
                (r) =>
                    MedicationActionOrder.fromMap(
                          _toModelMap(r, overrides: _medOrderToModel),
                          docId: r['id'] as String,
                        )
                        as ClinicalAction,
              )
              .toList(),
        );
  }

  @override
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
    DateTime? scheduledAt,
  }) async {
    final now = AppDateTimeUtils.toUtcIsoRequired(DateTime.now());
    if (collectionName == 'medication_orders') {
      // A medication's status is the database's to change: a dose is
      // charted, an order held, resumed or stopped, and the course ends
      // when it has (medication_orders_guard_status, 20261216200000).
      throw StateError('A medication is completed by charting its dose on the MAR, '
          'or held, resumed or stopped from the Medication tab.');
    }

    // A disposition order is executed by discharging through it
    // (executeEncounterDischarge), which also creates the follow-up and
    // records the discharge. Setting its status here would mark it done with
    // none of that; actions_guard_disposition_status refuses it as well.
    if (collectionName == ActionCategory.disposition.collectionName &&
        (newStatus == 'executed' || newStatus == 'completed')) {
      throw StateError(
        'A disposition order is carried out by discharging through it, not by '
        'setting its status.',
      );
    }

    final updated = await _db
        .from('actions')
        .update({'status': newStatus, 'updated_at': now})
        .eq('id', actionId)
        .select('id');
    _requireActionUpdated(updated);

    if (['completed', 'reviewed', 'performed'].contains(newStatus)) {
      await _db.rpc(
        'merge_action_details',
        params: {
          'p_action_id': actionId,
          'p_patch': {'completedAt': now},
        },
      );
    }
    if (notes != null && notes.isNotEmpty) {
      await _db.rpc(
        'merge_action_details',
        params: {
          'p_action_id': actionId,
          'p_patch': {'technicianNotes': notes, 'consultantNotes': notes},
        },
      );
    }
    if (scheduledAt != null) {
      await _db.rpc(
        'merge_action_details',
        params: {
          'p_action_id': actionId,
          'p_patch': {'scheduledAt': AppDateTimeUtils.toUtcIsoRequired(scheduledAt)},
        },
      );
    }
  }

  /// An update the row-level policies refuse matches no row and raises no
  /// error, so without this a refused status change reported success.
  void _requireActionUpdated(List<Map<String, dynamic>> updated) {
    if (updated.isEmpty) throw StateError(kActionNotUpdatedMessage);
  }

  // ===========================================================================
  // Medication orders & MAR
  // ===========================================================================

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncounterStream(
    String encounterId,
  ) =>
      // One query for every reader of an encounter's medication orders.
      _encounterMedicationOrders
          .putIfAbsent(encounterId, () => SharedReplayStream(() => _openEncounterMedicationOrders(encounterId)))
          .stream;

  final Map<String, SharedReplayStream<List<MedicationOrder>>> _encounterMedicationOrders = {};

  Stream<List<MedicationOrder>> _openEncounterMedicationOrders(String encounterId) {
    return _scopedRows('medication_orders', 'encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map(
                (r) => MedicationOrder.fromMap(
                  _toModelMap(r, overrides: _medOrderToModel),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<List<MedicationOrder>> getMedicationOrdersForEncounterOnce(
    String encounterId,
  ) async {
    final rows = await _db
        .from('medication_orders')
        .select()
        .eq('encounter_id', encounterId);
    final list = rows
        .map(
          (r) => MedicationOrder.fromMap(
            _toModelMap(r, overrides: _medOrderToModel),
            docId: r['id'] as String,
          ),
        )
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(
    String patientId,
  ) {
    return _scopedRows('medication_orders', 'patient_id', patientId)
        .map((rows) {
          final list = rows
              .map(
                (r) => MedicationOrder.fromMap(
                  _toModelMap(r, overrides: _medOrderToModel),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<String> createMedicationOrder(MedicationOrder order) async {
    var planId = order.planId;
    if (planId.isEmpty) {
      final plan = await orderListForEncounter(
        patientId: order.patientId,
        encounterId: order.encounterId,
      );
      planId = plan.id;
    }
    final row = _toRow(
      order.copyWith(planId: planId).toMap(),
      overrides: _medOrderToRow,
      drop: _orderServerKeys,
    );
    try {
      final inserted = await _db
          .from('medication_orders')
          .insert(row)
          .select('id')
          .single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      throw _allergyRefusal(e, medicationName: order.medicationName) ?? e;
    }
  }

  @override
  Future<void> updateMedicationOrder(MedicationOrder order) async {
    final row = _toRow(
      order.toMap(),
      overrides: _medOrderToRow,
      drop: _orderServerKeys,
    );
    try {
      await _db.from('medication_orders').update(row).eq('id', order.id);
    } on PostgrestException catch (e) {
      throw _allergyRefusal(e, medicationName: order.medicationName) ?? e;
    }
  }

  @override
  Future<String> recordInfusionEvent({
    required MedicationAdministrationRecord administration,
    required MedicationOrderActionLog actionLog,
    required DateTime eventTime,
    required List<MedicationOrderStatus> requiredCurrentStatuses,
    required MedicationOrderStatus nextStatus,
    required MedicationInfusionState nextState,
    bool newBag = false,
    double? pumpReadingMl,
    bool stop = false,
    String? discontinuedBy,
    String? discontinuedById,
    String? discontinueReason,
  }) async {
    // One transaction: record_infusion_event checks the order's status,
    // counts the volume infused, moves the order on, and writes the MAR
    // record and the trail entry.
    final administrationRow = _toRow(
      administration.toMap(),
      drop: {'id', 'createdAt'},
    );
    final occurrenceId = administration.doseOccurrenceId;
    if (occurrenceId != null && !_uuidRegex.hasMatch(occurrenceId)) {
      administrationRow['dose_occurrence_id'] = null;
    }
    try {
      final id = await _db.rpc(
        'record_infusion_event',
        params: {
          'p_order_id': administration.medicationOrderId,
          'p_event_time': AppDateTimeUtils.toUtcIsoRequired(eventTime),
          'p_required_statuses': [
            for (final s in requiredCurrentStatuses) s.name,
          ],
          'p_next_status': nextStatus.name,
          'p_next_state': {
            ...nextState.toMap(),
            if (newBag) 'newBag': true,
            'pumpReadingMl': ?pumpReadingMl,
          },
          'p_administration': administrationRow,
          'p_action': _toRow(actionLog.toMap(), drop: {'id'}),
          'p_stop': stop
              ? {
                  'discontinued_by': discontinuedBy,
                  'discontinued_by_id': discontinuedById,
                  'discontinue_reason': discontinueReason,
                }
              : null,
        },
      );
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> recordTransfusionEvent({
    required String medicationOrderId,
    required TransfusionObservation observation,
    MedicationAdministrationRecord? administration,
    VitalEntry? vitals,
    String? holdReason,
  }) async {
    // One transaction: record_transfusion_event checks the order and the
    // second nurse, and writes the vitals, the MAR record, the observation
    // and - after a reaction - the hold.
    Map<String, dynamic>? administrationRow;
    if (administration != null) {
      administrationRow = _toRow(
        administration.toMap(),
        drop: {'id', 'createdAt'},
      );
      final occurrenceId = administration.doseOccurrenceId;
      if (occurrenceId != null && !_uuidRegex.hasMatch(occurrenceId)) {
        administrationRow['dose_occurrence_id'] = null;
      }
    }
    Map<String, dynamic>? vitalsRow;
    if (vitals != null) {
      final user = Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser
          : null;
      vitalsRow = _toRow(
        vitals
            .copyWith(
              createdBy: vitals.createdBy ?? user?.uid,
              takenBy: vitals.takenBy ?? vitals.createdBy ?? user?.uid,
            )
            .toMap(),
        drop: {'id'},
      )..addAll(_criticalityColumns(vitals));
    }
    try {
      final id = await _db.rpc(
        'record_transfusion_event',
        params: {
          'p_order_id': medicationOrderId,
          'p_observation': _toRow(
            observation.toMap(),
            drop: {'id', 'createdAt'},
          ),
          'p_administration': administrationRow,
          'p_vitals': vitalsRow,
          'p_hold_reason': holdReason,
        },
      );
      return id as String;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Stream<List<TransfusionObservation>>
  getTransfusionObservationsForPatientStream(String patientId) {
    return _scopedRows('transfusion_observations', 'patient_id', patientId)
        .map(
          (rows) => [
            for (final r in rows)
              TransfusionObservation.fromMap(
                _toModelMap(r),
                docId: r['id'] as String,
              ),
          ]..sort((a, b) => a.observedAt.compareTo(b.observedAt)),
        );
  }

  @override
  Future<void> setMedicationOrderStatus(
    String orderId,
    MedicationOrderStatus to, {
    String? reason,
    String? planId,
  }) async {
    try {
      await _db.rpc('set_medication_order_status', params: {
        'p_order_id': orderId,
        'p_to': to.name,
        'p_reason': reason,
        'p_plan_id': planId != null && _uuidRegex.hasMatch(planId) ? planId : null,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<WitnessCheckResult> attestWitness({
    required String orderId,
    required String purpose,
    required BadgeCredential credential,
    required String pin,
    String deviceId = '',
  }) async {
    final body = credential.toRequest();
    try {
      final result = await _db.rpc('attest_witness', params: {
        'p_order_id': orderId,
        'p_purpose': purpose,
        'p_badge_token': body['badgeToken'],
        'p_badge_no': body['badgeNo'],
        'p_manual_code': body['manualCode'],
        'p_pin': pin,
        'p_device_id': deviceId,
      });
      return WitnessCheckResult.fromMap(Map<String, dynamic>.from(result as Map));
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> prescribeMedicationOrder(
    MedicationOrder order, {
    required String planId,
    List<DoseOccurrence> occurrences = const [],
    String? reason,
  }) async {
    final row = _toRow(order.toMap(), overrides: _medOrderToRow, drop: _orderServerKeys);
    try {
      final id = await _db.rpc('prescribe_medication_order', params: {
        'p_plan_id': planId,
        'p_order': row,
        'p_occurrences': [
          for (final d in occurrences) _toRow(d.toMap(), drop: {'id', 'medicationOrderId'}),
        ],
        'p_reason': reason,
      });
      return id as String;
    } on PostgrestException catch (e) {
      throw _allergyRefusal(e, medicationName: order.medicationName) ?? e;
    }
  }

  @override
  Future<bool> completeMedicationCourse(String orderId) async {
    try {
      return (await _db.rpc('complete_medication_course', params: {'p_order_id': orderId})) == true;
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<String> modifyMedicationOrder({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
  }) async {
    final row = _toRow(
      newOrder.toMap(),
      overrides: _medOrderToRow,
      drop: _orderServerKeys,
    );
    final result = await _db.rpc(
      'modify_medication_order',
      params: {
        'p_original_order_id': originalOrderId,
        'p_new_order': row,
        'p_effective_date': AppDateTimeUtils.toUtcIsoRequired(effectiveDate),
      },
    );
    return result as String;
  }

  @override
  Future<String> commitMedicationChanges({
    required ClinicalPlan plan,
    required List<StagedMedicationChange> changes,
  }) async {
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final now = DateTime.now();
    final planRow = _toRow(
      plan
          .copyWith(
            createdById: plan.createdById ?? user?.uid,
            createdAt: now,
            updatedAt: now,
          )
          .toMap(),
      drop: {'id'},
    );
    Map<String, dynamic> orderRow(MedicationOrder o) =>
        _toRow(o.toMap(), overrides: _medOrderToRow, drop: _orderServerKeys);
    List<Map<String, dynamic>> doses(MedicationOrder preview) =>
        MedicationSchedulerService.calculateDoseOccurrences(preview)
            .map((d) => _toRow(d.toMap(), drop: {'id', 'medicationOrderId'}))
            .toList();

    // In the order staged: each may depend on the one before.
    final ops = <Map<String, dynamic>>[
      for (final c in changes)
        switch (c.changeType) {
          StagedMedicationChangeType.add => {
              'kind': 'start',
              'order': orderRow(c.newOrder!),
              'occurrences': doses(c.newOrder!.copyWith(id: 'preview')),
              'medication_name': c.newOrder!.medicationName,
              'reason': c.newOrder!.indication ?? 'Prescription added via clinical plan',
            },
          // As modifyMedicationOrderAtomic: its effective time, its lock,
          // a running infusion settled.
          StagedMedicationChangeType.adjust => {
              'kind': 'adjust_at',
              'target_order_id': c.originalOrder!.id,
              'order': orderRow(c.newOrder!),
              'occurrences': doses(c.newOrder!.copyWith(
                id: 'preview',
                parentOrderId: c.originalOrder!.id,
                startAt: c.effectiveDate,
                status: MedicationOrderStatus.active,
              )),
              'effective_at': AppDateTimeUtils.toUtcIsoRequired(c.effectiveDate),
              'reason': c.reason ?? 'Regimen adjusted via clinical plan',
              'changes': c.changes,
              'clinician_name': c.clinicianName,
              'medication_name': c.newOrder!.medicationName,
            },
          StagedMedicationChangeType.hold ||
          StagedMedicationChangeType.resume ||
          StagedMedicationChangeType.stop => {
              'kind': c.changeType.name,
              'target_order_id': c.originalOrder!.id,
              'medication_name': c.originalOrder!.medicationName,
              'reason': c.reason ??
                  switch (c.changeType) {
                    StagedMedicationChangeType.hold => 'Placed on hold via clinical plan',
                    StagedMedicationChangeType.resume => 'Resumed via clinical plan',
                    _ => 'Discontinued via clinical plan',
                  },
              'clinician_name': c.clinicianName,
            },
        },
    ];

    try {
      final planId = await _db.rpc(
        'commit_medication_changes',
        params: {'p_plan': planRow, 'p_changes': ops},
      );
      return planId as String;
    } on PostgrestException catch (e) {
      final refusal = _allergyRefusal(e);
      if (refusal != null) throw refusal;
      throw StateError('${e.message} Nothing was changed.');
    }
  }

  @override
  Future<String> modifyMedicationOrderAtomic({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
    required String adjustmentReason,
    Map<String, Map<String, String>>? changes,
    String? planTitle,
  }) async {
    final newOrderRow = _toRow(
      newOrder.toMap(),
      overrides: _medOrderToRow,
      drop: _orderServerKeys,
    );

    // Dose occurrences are computed the same way the Firebase implementation
    // did, against a preview of the final order — the RPC assigns the real
    // id server-side and stamps it onto each occurrence row, so the id used
    // here for calculation purposes doesn't need to be real.
    final previewOrder = newOrder.copyWith(
      id: 'preview',
      parentOrderId: originalOrderId,
      startAt: effectiveDate,
      status: MedicationOrderStatus.active,
    );
    final occurrences = MedicationSchedulerService.calculateDoseOccurrences(
      previewOrder,
    );
    final occurrenceRows = occurrences
        .map((o) => _toRow(o.toMap(), drop: {'id', 'medicationOrderId'}))
        .toList();

    try {
      final result = await _db.rpc(
        'modify_medication_order_atomic',
        params: {
          'p_original_order_id': originalOrderId,
          'p_new_order': newOrderRow,
          'p_effective_date': AppDateTimeUtils.toUtcIsoRequired(effectiveDate),
          'p_adjustment_reason': adjustmentReason,
          'p_prescribing_clinician': 'Clinician',
          'p_changes': changes,
          'p_new_occurrences': occurrenceRows,
          'p_prescribing_clinician_id': _currentUserId,
        },
      );
      return result as String;
    } on PostgrestException catch (e) {
      throw _allergyRefusal(e, medicationName: newOrder.medicationName) ?? e;
    }
  }

  @override
  Stream<List<MedicationAdministrationRecord>>
  getMedicationAdministrationsForEncounterStream(String encounterId) =>
      // One query per encounter: the chart and the encounter view each
      // opened their own copy of the same rows.
      _encounterAdministrations
          .putIfAbsent(encounterId, () => SharedReplayStream(() => _openEncounterAdministrations(encounterId)))
          .stream;

  final Map<String, SharedReplayStream<List<MedicationAdministrationRecord>>> _encounterAdministrations = {};

  Stream<List<MedicationAdministrationRecord>> _openEncounterAdministrations(String encounterId) {
    return _scopedRows('medication_administration', 'encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map(
                (r) => MedicationAdministrationRecord.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<MedicationAdministrationRecord>>
  getMedicationAdministrationsForPatientStream(String patientId) {
    return _scopedRows('medication_administration', 'patient_id', patientId)
        .map((rows) {
          final list = rows
              .map(
                (r) => MedicationAdministrationRecord.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  @override
  Future<String> recordMedicationAdministration(
    MedicationAdministrationRecord record, {
    MedicationDoseOverrides overrides = const MedicationDoseOverrides(),
    String? requestId,
  }) async {
    final validDoseOccurrenceId =
        record.doseOccurrenceId != null &&
            _uuidRegex.hasMatch(record.doseOccurrenceId!)
        ? record.doseOccurrenceId
        : null;
    // Only what the nurse decides. Patient, encounter, drug name and who
    // gave it are the database's to fill in, from the order and the session.
    final dose = <String, dynamic>{
      'doseOccurrenceId': validDoseOccurrenceId,
      'scheduledTime': AppDateTimeUtils.toUtcIso(record.scheduledTime),
      'administeredTime': AppDateTimeUtils.toUtcIso(record.administeredTime),
      'doseGiven': record.doseGiven,
      'administeredDoseUnit': record.administeredDoseUnit,
      'routeUsed': record.routeUsed,
      'status': record.status.name,
      'reasonNotGiven': record.reasonNotGiven,
      'notes': record.notes,
      'witnessAttestationId': record.witnessAttestationId,
      'injectionSite': record.lineSite,
      'prnReason': record.prnReason,
      'preDoseAssessment': record.preDoseAssessment,
      'eventType': record.eventType,
      'volumeMl': record.volumeMl,
      'lotNumber': record.lotNumber,
    }..removeWhere((_, v) => v == null);
    final params = {
      'p_order_id': record.medicationOrderId,
      'p_dose': dose,
      'p_overrides': overrides.toJson(),
      'p_request_id': requestId ?? _newRequestId(),
    };
    Future<String> send() async => (await _db.rpc('record_medication_administration', params: params)) as String;
    try {
      try {
        return await send();
      } on PostgrestException {
        rethrow;
      } catch (_) {
        // The answer was lost, not refused: ask again with the same request
        // id, which returns the dose if it was charted, and charts it once if
        // it was not.
        return await send();
      }
    } on PostgrestException catch (e) {
      final allergy = e.hint == 'allergy_reason'
          ? AllergyConflictException.fromServerDetail(e.details?.toString(),
              fallbackName: record.medicationName)
          : _allergyRefusal(e, medicationName: record.medicationName);
      if (allergy != null) throw allergy;
      throw DoseChartingRefused(
        e.message,
        kind: e.hint,
        existingId: e.hint == 'duplicate_dose' ? e.details?.toString() : null,
      );
    }
  }

  /// A fresh v4 uuid, for a request the database must take at most once.
  static String _newRequestId() => newUuidV4();

  @override
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncounterStream(
    String encounterId,
  ) {
    return _scopedRows('medication_occurrences', 'encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map(
                (r) => DoseOccurrence.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort(
            (a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime),
          );
          return list;
        });
  }

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncountersStream(List<String> encounterIds) =>
      _streamByIds(
        encounterIds,
        (chunk) => _scopedAnyRows('medication_orders', 'encounter_id', chunk).map(
              (rows) => [
                for (final r in rows)
                  MedicationOrder.fromMap(_toModelMap(r, overrides: _medOrderToModel), docId: r['id'] as String),
              ],
            ),
      );

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForEncountersStream(
          List<String> encounterIds) =>
      _streamByIds(
        encounterIds,
        (chunk) => _scopedAnyRows('medication_administration', 'encounter_id', chunk).map(
              (rows) => [
                for (final r in rows) MedicationAdministrationRecord.fromMap(_toModelMap(r), docId: r['id'] as String),
              ],
            ),
      );

  @override
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncountersStream(List<String> encounterIds) =>
      _streamByIds(
        encounterIds,
        (chunk) => _scopedAnyRows('medication_occurrences', 'encounter_id', chunk).map(
              (rows) => [
                for (final r in rows) DoseOccurrence.fromMap(_toModelMap(r), docId: r['id'] as String),
              ],
            ),
      );

  @override
  Future<void> saveDoseOccurrences(List<DoseOccurrence> occurrences) async {
    if (occurrences.isEmpty) return;
    // Firestore used a deterministic string id (`${orderId}_${epochMs}`) as
    // its uniqueness/merge key. Postgres has a real
    // unique(medication_order_id, scheduled_date_time) constraint instead
    // (see medication_tables.sql) — dropping 'id' here lets the DB assign a
    // fresh uuid, and upsert's onConflict target reproduces the same
    // "same order + same time = same row, merged" semantics as
    // Firestore's SetOptions(merge: true).
    final rows = occurrences
        .map((o) => _toRow(o.toMap(), drop: {'id'}))
        .toList();
    await _db
        .from('medication_occurrences')
        .upsert(rows, onConflict: 'medication_order_id,scheduled_date_time');
  }

  @override
  Future<void> amendMedicationAdministration(
    String adminId, {
    required AdministrationStatus to,
    required String reason,
    String? doseGiven,
  }) async {
    try {
      await _db.rpc('amend_medication_administration', params: {
        'p_administration_id': adminId,
        'p_to_status': to.name,
        'p_reason': reason,
        'p_dose_given': doseGiven,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> recordPrnReassessment(String adminId, String reassessment) async {
    try {
      await _db.rpc('record_prn_reassessment', params: {
        'p_administration_id': adminId,
        'p_reassessment': reassessment,
      });
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<List<DoseAmendment>> getDoseAmendments(String adminId) async {
    final rows = await _db
        .from('medication_administration_amendments')
        .select()
        .eq('administration_id', adminId)
        .order('amended_at');
    return [for (final r in rows) DoseAmendment.fromMap(_toModelMap(r))];
  }

  @override
  Future<String> logMedicationOrderAction(
    MedicationOrderActionLog actionLog,
  ) async {
    final row = _toRow(actionLog.toMap(), drop: {'id'});
    final inserted = await _db
        .from('medication_order_actions')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForPlanStream(
    String planId,
  ) => _medicationOrderActionLogs('plan_id', planId);

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsStream(
    String medicationOrderId,
  ) => _medicationOrderActionLogs('medication_order_id', medicationOrderId);

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForOrdersStream(
    List<String> medicationOrderIds,
  ) {
    final ids = [for (final id in medicationOrderIds.toSet()) if (_uuidRegex.hasMatch(id)) id];
    if (ids.isEmpty) return Stream.value(const []);
    return _db
        .from('medication_order_actions')
        .stream(primaryKey: ['id'])
        .inFilter('medication_order_id', ids)
        .map((rows) {
          final list = rows
              .map((r) => MedicationOrderActionLog.fromMap(_toModelMap(r), docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.performedAt.compareTo(a.performedAt));
          return list;
        });
  }

  Stream<List<MedicationOrderActionLog>> _medicationOrderActionLogs(
    String column,
    String value,
  ) {
    return _db
        .from('medication_order_actions')
        .stream(primaryKey: ['id'])
        .eq(column, value)
        .map((rows) {
          final list = rows
              .map(
                (r) => MedicationOrderActionLog.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => b.performedAt.compareTo(a.performedAt));
          return list;
        });
  }

  // ===========================================================================
  // Fluid balance records
  // ===========================================================================

  @override
  Stream<List<FluidRecord>> getFluidRecordsForEncounterStream(
    String encounterId,
  ) {
    return _scopedRows('fluid_records', 'encounter_id', encounterId, orderBy: 'timestamp', ascending: false)
        .map(
          (rows) => rows
              .map(
                (r) => FluidRecord.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<String> addFluidRecord(FluidRecord record) async {
    final row = _toRow(record.toMap(), drop: {'id'});
    final inserted = await _db
        .from('fluid_records')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateFluidRecord(FluidRecord record) async {
    final row = _toRow(record.toMap(), drop: {'id'});
    await _db.from('fluid_records').update(row).eq('id', record.id);
  }

  @override
  Future<void> deleteFluidRecord(String id) async {
    await _db.from('fluid_records').delete().eq('id', id);
  }

  // ===========================================================================
  // Duty Roster
  //
  // Realtime streams here filter one column on the base table — that is all
  // Supabase's stream API supports, and the reason shift_assignments carries a
  // denormalised shift_id maintained by a database trigger. Date-range
  // narrowing uses the one available server-side bound and trims the other end
  // in Dart.
  // ===========================================================================

  @override
  Stream<List<Department>> getDepartmentsStream() {
    return _groupRows('catalogue', 'departments', orderBy: 'sort_order', ascending: true)
        .map(
          (rows) => rows
              .map(
                (r) => Department.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<String> addDepartment(Department department) async {
    final row = _toRow(department.toMap(), drop: {'id'});
    final inserted = await _db
        .from('departments')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateDepartment(Department department) async {
    await _db
        .from('departments')
        .update(_toRow(department.toMap(), drop: {'id'}))
        .eq('id', department.id);
  }

  @override
  Future<void> archiveDepartment(String departmentId, {String? reason}) async {
    await _archiveMasterRow(
      table: 'departments',
      id: departmentId,
      reason: reason ?? 'Archived via roster configuration',
    );
  }

  @override
  Stream<List<ShiftType>> getShiftTypesStream() {
    return _groupRows('catalogue', 'shift_types', orderBy: 'sort_order', ascending: true)
        .map(
          (rows) => rows
              .map(
                (r) =>
                    ShiftType.fromMap(_toModelMap(r), docId: r['id'] as String),
              )
              .toList(),
        );
  }

  @override
  Stream<List<DutyRole>> getDutyRolesStream() {
    return _groupRows('catalogue', 'duty_roles', orderBy: 'name', ascending: true)
        .map(
          (rows) => rows
              .map(
                (r) =>
                    DutyRole.fromMap(_toModelMap(r), docId: r['id'] as String),
              )
              .toList(),
        );
  }

  @override
  Future<String> addDutyRole(DutyRole role) async {
    final row = _toRow(role.toMap(), drop: {'id'});
    final inserted = await _db
        .from('duty_roles')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateDutyRole(DutyRole role) async {
    await _db
        .from('duty_roles')
        .update(_toRow(role.toMap(), drop: {'id'}))
        .eq('id', role.id);
  }

  @override
  Future<void> archiveDutyRole(String dutyRoleId, {String? reason}) async {
    await _archiveMasterRow(
      table: 'duty_roles',
      id: dutyRoleId,
      reason: reason ?? 'Archived via roster configuration',
    );
  }

  /// Flips is_active off and appends an audit event, rather than deleting.
  ///
  /// A department or duty role named by a historical roster must keep
  /// resolving, so these are never hard-deleted — the foreign keys from
  /// shift_departments and shift_assignments are `on delete restrict` for the
  /// same reason. The history append is picked up by the audit_events trigger.
  Future<void> _archiveMasterRow({
    required String table,
    required String id,
    required String reason,
  }) async {
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final row = await _db.from(table).select().eq('id', id).maybeSingle();
    if (row == null) return;

    final existing = (row['history'] is List)
        ? List<dynamic>.from(row['history'] as List)
        : <dynamic>[];
    final audit = MasterDataAuditEvent(
      eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
      timestamp: DateTime.now(),
      userId: user?.uid ?? 'system',
      userName: user?.name ?? 'System',
      action: 'archive',
      reason: reason,
    );

    await _db
        .from(table)
        .update({
          'is_active': false,
          'history': [...existing, audit.toMap()],
        })
        .eq('id', id);
  }

  @override
  Stream<List<DepartmentRole>> getDepartmentRolesStream() {
    return _groupRows('catalogue', 'department_roles', orderBy: 'sort_order', ascending: true)
        .map(
          (rows) => rows
              .map(
                (r) => DepartmentRole.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<String> addDepartmentRole(DepartmentRole template) async {
    final row = _toRow(template.toMap(), drop: {'id'});
    final inserted = await _db
        .from('department_roles')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateDepartmentRole(DepartmentRole template) async {
    await _db
        .from('department_roles')
        .update(_toRow(template.toMap(), drop: {'id'}))
        .eq('id', template.id);
  }

  @override
  Future<void> deleteDepartmentRole(String id) async {
    await _db.from('department_roles').delete().eq('id', id);
  }

  // --- Shifts ---------------------------------------------------------------

  @override
  Stream<List<DutyShift>> getShiftsStream({DateTime? from, DateTime? to}) {
    var stream = _db.from('shifts').stream(primaryKey: ['id']);
    if (from != null) {
      stream = stream.gte(
        'shift_date',
        AppDateTimeUtils.toDateOnlyIsoRequired(from),
      );
    }
    return stream.order('starts_at', ascending: false).map((rows) {
      final shifts = rows
          .map(
            (r) => DutyShift.fromMap(_toModelMap(r), docId: r['id'] as String),
          )
          .toList();
      if (to == null) return shifts;
      // The server bound above consumed the single filter a realtime stream
      // allows, so the closing bound is applied here.
      final cutoff = DateTime(to.year, to.month, to.day, 23, 59, 59);
      return shifts.where((s) => !s.shiftDate.isAfter(cutoff)).toList();
    });
  }

  @override
  Future<DutyShift?> getShift(String shiftId) async {
    final row = await _db
        .from('shifts')
        .select()
        .eq('id', shiftId)
        .maybeSingle();
    if (row == null) return null;
    return DutyShift.fromMap(_toModelMap(row), docId: row['id'] as String);
  }

  @override
  Future<String> addShift(DutyShift shift) async {
    final row = _toRow(shift.toMap(), drop: {'id'});
    row['created_by'] ??= _currentUserId;
    final inserted = await _db.from('shifts').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateShift(DutyShift shift) async {
    // status moves through setShiftStatus, which the publish trigger guards.
    final row = _toRow(shift.toMap(), drop: {'id', 'createdAt', 'createdBy'});
    await _db.from('shifts').update(row).eq('id', shift.id);
  }

  @override
  Future<void> deleteShift(String shiftId) async {
    await _db.from('shifts').delete().eq('id', shiftId);
  }

  @override
  Future<void> setShiftStatus(String shiftId, ShiftStatus status) async {
    await _db.from('shifts').update({'status': status.wire}).eq('id', shiftId);
  }

  // --- Shift composition ----------------------------------------------------

  @override
  Stream<List<ShiftDepartment>> getShiftDepartmentsStream(String shiftId) {
    return _db
        .from('shift_departments')
        .stream(primaryKey: ['id'])
        .eq('shift_id', shiftId)
        .order('sort_order', ascending: true)
        .map(
          (rows) => rows
              .map(
                (r) => ShiftDepartment.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<String> addShiftDepartment(ShiftDepartment shiftDepartment) async {
    final row = _toRow(shiftDepartment.toMap(), drop: {'id'});
    final inserted = await _db
        .from('shift_departments')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateShiftDepartment(ShiftDepartment shiftDepartment) async {
    await _db
        .from('shift_departments')
        .update(_toRow(shiftDepartment.toMap(), drop: {'id', 'shiftId'}))
        .eq('id', shiftDepartment.id);
  }

  @override
  Future<void> removeShiftDepartment(String shiftDepartmentId) async {
    await _db.from('shift_departments').delete().eq('id', shiftDepartmentId);
  }

  @override
  Stream<List<ShiftAssignment>> getShiftAssignmentsStream(String shiftId) {
    return _db
        .from('shift_assignments')
        .stream(primaryKey: ['id'])
        .eq('shift_id', shiftId)
        .order('sort_order', ascending: true)
        .map(
          (rows) => rows
              .map(
                (r) => ShiftAssignment.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<String> addShiftAssignment(ShiftAssignment assignment) async {
    final row = _assignmentRow(assignment);
    final inserted = await _db
        .from('shift_assignments')
        .insert(row)
        .select('id')
        .single();
    return inserted['id'] as String;
  }

  @override
  Future<void> addShiftAssignments(List<ShiftAssignment> assignments) async {
    if (assignments.isEmpty) return;
    await _db
        .from('shift_assignments')
        .insert(assignments.map(_assignmentRow).toList());
  }

  @override
  Future<void> updateShiftAssignment(
    ShiftAssignment assignment, {
    String? changeReason,
  }) async {
    final row = _assignmentRow(assignment, drop: {'createdAt', 'createdBy'});
    // Consumed and blanked by the audit trigger; never persisted on the row.
    row['change_reason'] = changeReason;
    await _db.from('shift_assignments').update(row).eq('id', assignment.id);
  }

  @override
  Future<void> deleteShiftAssignment(
    String assignmentId, {
    String? reason,
  }) async {
    // Stamped first so the BEFORE DELETE trigger has a reason to record. A
    // single delete cannot carry one, and losing the reason on a published
    // roster is exactly what requirement 12 forbids.
    if (reason != null && reason.trim().isNotEmpty) {
      await _db
          .from('shift_assignments')
          .update({'change_reason': reason})
          .eq('id', assignmentId);
    }
    await _db.from('shift_assignments').delete().eq('id', assignmentId);
  }

  Map<String, dynamic> _assignmentRow(
    ShiftAssignment assignment, {
    Set<String> drop = const {},
  }) {
    final row = _toRow(
      assignment.toMap(),
      drop: {'id', 'changeReason', ...drop},
    );
    row['created_by'] ??= _currentUserId;
    return row;
  }

  // --- Queries --------------------------------------------------------------

  @override
  Stream<List<ShiftAssignment>> getAssignmentsForStaffStream(
    String staffId, {
    DateTime? from,
    DateTime? to,
  }) {
    return _db
        .from('shift_assignments')
        .stream(primaryKey: ['id'])
        .eq('staff_id', staffId)
        .map(
          (rows) => rows
              .map(
                (r) => ShiftAssignment.fromMap(
                  _toModelMap(r),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<List<StaffConflict>> findStaffConflicts({
    required String staffId,
    required DateTime startsAt,
    required DateTime endsAt,
    String? excludeShiftId,
  }) async {
    final rows = await _db.rpc(
      'roster_staff_conflicts',
      params: {
        'p_staff_id': staffId,
        'p_starts_at': startsAt.toUtc().toIso8601String(),
        'p_ends_at': endsAt.toUtc().toIso8601String(),
        'p_exclude_shift': excludeShiftId,
      },
    );
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map(
          (r) => StaffConflict.fromRpc(
            Map<String, dynamic>.from(r),
            staffId: staffId,
          ),
        )
        .toList();
  }

  @override
  Future<List<UserProfile>> getEligibleStaff(String dutyRoleId) async {
    final rows = await _db.rpc(
      'roster_eligible_staff',
      params: {'p_duty_role_id': dutyRoleId},
    );
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((r) => UserProfile.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  @override
  Future<List<ShiftAssignmentHistoryEntry>> getAssignmentHistory({
    String? shiftId,
    String? assignmentId,
    int limit = 200,
  }) async {
    var query = _db.from('shift_assignment_history').select();
    if (shiftId != null) query = query.eq('shift_id', shiftId);
    if (assignmentId != null) query = query.eq('assignment_id', assignmentId);
    final rows = await query.order('changed_at', ascending: false).limit(limit);
    return (rows as List)
        .map(
          (r) => ShiftAssignmentHistoryEntry.fromMap(
            _toModelMap(Map<String, dynamic>.from(r as Map)),
            docId: r['id'] as String,
          ),
        )
        .toList();
  }

  // ===========================================================================
  // Mass Casualty Incident (MCI Mode)
  // ===========================================================================

  @override
  Stream<MciIncident?> getLiveMciIncidentStream() {
    return _db.from('mci_incidents').stream(primaryKey: ['id']).map((rows) {
      final live = rows.where((r) => r['stood_down_at'] == null).toList();
      if (live.isEmpty) return null;
      return MciIncident.fromMap(
        _toModelMap(Map<String, dynamic>.from(live.first)),
        docId: live.first['id'] as String,
      );
    });
  }

  @override
  Stream<List<MciIncident>> getAllMciIncidentsStream() {
    return _db.from('mci_incidents').stream(primaryKey: ['id']).map((rows) {
      final list = rows
          .map(
            (r) => MciIncident.fromMap(
              _toModelMap(Map<String, dynamic>.from(r)),
              docId: r['id'] as String,
            ),
          )
          .toList();
      list.sort((a, b) => b.declaredAt.compareTo(a.declaredAt));
      return list;
    });
  }

  @override
  Stream<List<ClinicalService>> getIncidentEncountersStream(String incidentId) {
    return _db
        .from('encounters')
        .stream(primaryKey: ['id'])
        .eq('mci_incident_id', incidentId)
        .map(
          (rows) => rows
              .map(
                (r) => ClinicalService.fromMap(
                  _toModelMap(Map<String, dynamic>.from(r)),
                  docId: r['id'] as String,
                ),
              )
              .toList(),
        );
  }

  @override
  Stream<List<MciEvent>> getMciEventsStream(String mciIncidentId) {
    return _db
        .from('mci_events')
        .stream(primaryKey: ['id'])
        .eq('mci_incident_id', mciIncidentId)
        .map((rows) {
          final list = rows
              .map(
                (r) => MciEvent.fromMap(
                  _toModelMap(Map<String, dynamic>.from(r)),
                  docId: r['id'] as String,
                ),
              )
              .toList();
          list.sort((a, b) => a.declaredAt.compareTo(b.declaredAt));
          return list;
        });
  }

  @override
  Future<String> addMciEvent({
    required String name,
    String incidentType = 'other',
    String? notes,
  }) async {
    final res = await _db.rpc(
      'add_mci_event',
      params: {
        'p_name': name,
        'p_incident_type': incidentType,
        'p_notes': notes,
      },
    );
    return res.toString();
  }

  @override
  Future<String> declareMciIncident({
    required String name,
    String incidentType = 'other',
    String? notes,
    String? tagPrefix,
    List<Map<String, dynamic>>? events,
  }) async {
    final res = await _db.rpc(
      'declare_mci_incident',
      params: {
        'p_name': name,
        'p_incident_type': incidentType,
        if (notes != null && notes.isNotEmpty) 'p_notes': notes,
        if (tagPrefix != null && tagPrefix.trim().isNotEmpty)
          'p_tag_prefix': tagPrefix.trim(),
        if (events != null && events.isNotEmpty) 'p_events': events,
      },
    );
    return res.toString();
  }

  @override
  Future<void> standDownMciIncident(String incidentId) async {
    await _db.rpc(
      'stand_down_mci_incident',
      params: {'p_incident_id': incidentId},
    );
  }

  @override
  Future<MciIntakeResult> rapidIntake(MciIntakeDraft draft) async {
    final res = await _db.rpc(
      'mci_rapid_intake',
      params: {
        if (draft.incidentId != null) 'p_incident_id': draft.incidentId,
        if (draft.eventId != null) 'p_event_id': draft.eventId,
        if (draft.tag != null && draft.tag!.isNotEmpty) 'p_tag': draft.tag,
        'p_gender': draft.gender.name,
        'p_age_years': draft.effectiveAge,
        if (draft.unidentifiedLabel != null)
          'p_unidentified_label': draft.unidentifiedLabel,
        'p_triage_level': draft.triageLevel.name,
        if (draft.chiefComplaint != null)
          'p_chief_complaint': draft.chiefComplaint,
        if (draft.systolic != null) 'p_systolic': draft.systolic,
        if (draft.diastolic != null) 'p_diastolic': draft.diastolic,
        if (draft.heartRate != null) 'p_heart_rate': draft.heartRate,
        if (draft.respiratoryRate != null)
          'p_respiratory_rate': draft.respiratoryRate,
        if (draft.spo2 != null) 'p_spo2': draft.spo2,
        if (draft.consciousLevel != null)
          'p_conscious_level': draft.consciousLevel,
        if (draft.injuries.isNotEmpty)
          'p_injuries': AnatomicalInjury.toWire(draft.injuries),
      },
    );
    return MciIntakeResult.fromMap(Map<String, dynamic>.from(res as Map));
  }

  @override
  Future<Patient> registerUnidentifiedPatient({
    required Gender gender,
    required int ageYears,
    String? description,
    String? reservedMrn,
  }) async {
    final res = await _identityCall(() => _db.rpc(
      'register_unidentified_patient',
      params: {
        'p_gender': gender.name,
        'p_age_years': ageYears,
        if (description != null && description.trim().isNotEmpty)
          'p_description': description.trim(),
        if (reservedMrn != null && reservedMrn.trim().isNotEmpty) 'p_reserved_mrn': reservedMrn.trim(),
      },
    ));
    final id = (res as Map)['patient_id'] as String;
    final row = await _db.from('patients').select().eq('id', id).single();
    return Patient.fromMap(_toModelMap(row), docId: id);
  }

  @override
  Future<PatientIdentityProposal?> getPendingIdentityProposal(String patientId) async {
    final row = await _db
        .from('patient_identity_proposals')
        .select()
        .eq('patient_id', patientId)
        .eq('status', 'pending')
        .maybeSingle();
    return row == null ? null : PatientIdentityProposal.fromMap(row);
  }

  @override
  Future<PatientMerge?> getUndoableMerge(String sourcePatientId) async {
    final row = await _db
        .from('patient_merges')
        .select()
        .eq('source_patient_id', sourcePatientId)
        .eq('status', 'done')
        .order('merged_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null ? null : PatientMerge.fromMap(row);
  }

  @override
  Future<Map<String, dynamic>> unmergePatients(String mergeId, {required String reason}) async {
    final res = await _identityCall(
        () => _db.rpc('unmerge_patients', params: {'p_merge_id': mergeId, 'p_reason': reason}));
    return Map<String, dynamic>.from(res as Map);
  }

  @override
  Future<List<MciTagBatch>> getMciTagBatches() async {
    final rows = await _db.from('mci_tag_batch_summary').select().order('created_at', ascending: false);
    return [for (final r in rows) MciTagBatch.fromMap(r)];
  }

  @override
  Future<List<String>> getAvailableMciTags(String batchId) async {
    final rows = await _allPages(
      (from, to) => _db
          .from('mci_tag_stock')
          .select('mrn')
          .eq('batch_id', batchId)
          .eq('status', 'available')
          .order('mrn')
          .range(from, to),
    );
    return [for (final r in rows) r['mrn'] as String];
  }

  @override
  Future<String> generateMciTagBatch({required int count, required String label}) async {
    final res = await _identityCall(
        () => _db.rpc('generate_mci_tag_batch', params: {'p_count': count, 'p_label': label}));
    return res as String;
  }

  @override
  Future<int> cancelMciTags(List<String> mrns, {required String reason}) async {
    final res = await _identityCall(
        () => _db.rpc('cancel_mci_tags', params: {'p_mrns': mrns, 'p_reason': reason}));
    return (res as num).toInt();
  }

  @override
  Future<List<IdentityCandidate>> getIdentityCandidates(String patientId) async {
    final rows = await _db
        .from('identity_candidates')
        .select()
        .eq('status', 'open')
        .or('unknown_patient_id.eq.$patientId,candidate_patient_id.eq.$patientId')
        .order('score', ascending: false);
    return [for (final r in rows) IdentityCandidate.fromMap(r)];
  }

  @override
  Future<int> findIdentityCandidates(String patientId) async {
    final res = await _identityCall(() => _db.rpc('find_identity_candidates', params: {'p_patient_id': patientId}));
    return (res as num?)?.toInt() ?? 0;
  }

  @override
  Future<void> dismissIdentityCandidate(String candidateId, {required String note}) async {
    await _identityCall(() => _db.rpc(
          'dismiss_identity_candidate',
          params: {'p_candidate_id': candidateId, 'p_note': note},
        ));
  }

  @override
  Future<List<PatientCodeMatch>> findPatientsByCode(String code) async {
    if (code.trim().isEmpty) return const [];
    final rows = await _db.rpc('find_patients_by_code', params: {'p_code': code});
    return [for (final r in (rows as List)) PatientCodeMatch.fromMap(Map<String, dynamic>.from(r as Map))];
  }

  @override
  Future<String> proposePatientIdentity({
    required String patientId,
    required String name,
    required DateTime dateOfBirth,
    required bool dobIsEstimated,
    required Gender gender,
    String? nationalId,
    List<String> phoneNumbers = const [],
    required IdentitySource source,
    required String evidence,
  }) async {
    final res = await _identityCall(() => _db.rpc(
      'propose_patient_identity',
      params: {
        'p_patient_id': patientId,
        'p_name': name,
        'p_date_of_birth': AppDateTimeUtils.toDateOnlyIsoRequired(dateOfBirth),
        'p_dob_is_estimated': dobIsEstimated,
        'p_gender': gender.name,
        'p_national_id': nationalId,
        'p_phone_numbers': phoneNumbers,
        'p_source': source.wire,
        'p_evidence': evidence,
      },
    ));
    return res as String;
  }

  /// The identification functions refuse in words meant for the person at
  /// the screen (a national ID another record holds, no second person).
  Future<T> _identityCall<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e) {
      throw StateError(e.message);
    }
  }

  @override
  Future<void> confirmPatientIdentity(String proposalId, {String? note}) async {
    await _identityCall(() => _db.rpc(
      'confirm_patient_identity',
      params: {'p_proposal_id': proposalId, 'p_note': note},
    ));
  }

  @override
  Future<void> rejectPatientIdentity(String proposalId, {required String reason, bool disputed = false}) async {
    await _identityCall(() => _db.rpc(
      'reject_patient_identity',
      params: {'p_proposal_id': proposalId, 'p_reason': reason, 'p_disputed': disputed},
    ));
  }

  @override
  Stream<List<TriageEvent>> getTriageEventsStream(String encounterId) {
    return _db
        .from('triage_events')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .order('recorded_at', ascending: false)
        .map(
          (rows) => rows
              .map(
                (r) => TriageEvent.fromJson(
                  _toModelMap(Map<String, dynamic>.from(r)),
                ),
              )
              .toList(),
        );
  }

  @override
  Future<void> retriageEncounter({
    required String encounterId,
    required ErTriageLevel newLevel,
    String? reason,
  }) async {
    await _db.rpc(
      'retriage_encounter',
      params: {
        'p_encounter_id': encounterId,
        'p_new_level': newLevel.name,
        if (reason != null && reason.isNotEmpty) 'p_reason': reason,
      },
    );
  }

  @override
  Future<Map<String, dynamic>> mergePatients({
    required String sourcePatientId,
    required String targetPatientId,
    required String reason,
  }) async {
    final res = await _identityCall(() => _db.rpc(
      'merge_patients',
      params: {
        'p_source_id': sourcePatientId,
        'p_target_id': targetPatientId,
        'p_reason': reason,
      },
    ));
    return Map<String, dynamic>.from(res as Map);
  }

  @override
  Future<Map<String, dynamic>> enrollEncounterInMci({
    required String encounterId,
    String? incidentId,
    String? tag,
  }) async {
    final res = await _db.rpc(
      'enroll_encounter_in_mci',
      params: {
        'p_encounter_id': encounterId,
        if (incidentId != null && incidentId.isNotEmpty)
          'p_incident_id': incidentId,
        if (tag != null && tag.isNotEmpty) 'p_tag': tag,
      },
    );
    return Map<String, dynamic>.from(res as Map);
  }

  // ===========================================================================
  // Smart Phrases (SmartTools Phase 3)
  // ===========================================================================

  @override
  Stream<List<SmartPhrase>> getSmartPhrasesStream() {
    return _db
        .from('smart_phrases')
        .stream(primaryKey: ['id'])
        .order('code')
        .map(
          (rows) => rows
              .map((r) => SmartPhrase.fromMap(Map<String, dynamic>.from(r)))
              .toList(),
        );
  }

  @override
  Future<List<SmartPhrase>> getSmartPhrasesOnce() async {
    final rows = await _db.from('smart_phrases').select().order('code');
    return (rows as List)
        .map((r) => SmartPhrase.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  StateError _smartPhraseError(PostgrestException e, SmartPhrase phrase) =>
      StateError(
        e.code == '23505'
            ? (phrase.isSystem
                  ? 'The hospital already has a ${phrase.trigger} phrase.'
                  : 'You already have a ${phrase.trigger} phrase.')
            : e.message,
      );

  @override
  Future<String> addSmartPhrase(SmartPhrase phrase) async {
    // Who wrote it and when are stamped by smart_phrases_stamp().
    try {
      final res = await _db
          .from('smart_phrases')
          .insert(phrase.toWriteRow(inserting: true))
          .select('id')
          .single();
      return res['id'] as String;
    } on PostgrestException catch (e) {
      throw _smartPhraseError(e, phrase);
    }
  }

  @override
  Future<void> updateSmartPhrase(SmartPhrase phrase) async {
    try {
      await _db
          .from('smart_phrases')
          .update(phrase.toWriteRow())
          .eq('id', phrase.id);
    } on PostgrestException catch (e) {
      throw _smartPhraseError(e, phrase);
    }
  }

  @override
  Future<void> deleteSmartPhrase(String id) async {
    await _db.from('smart_phrases').delete().eq('id', id);
  }

  // ===========================================================================
  // Spellcheck dictionary (20261001100000_dictionary_words.sql)
  // ===========================================================================

  @override
  Stream<List<DictionaryWord>> getDictionaryWordsStream() {
    return _db
        .from('dictionary_words')
        .stream(primaryKey: ['id'])
        .order('word')
        .map(
          (rows) => rows
              .map((r) => DictionaryWord.fromMap(Map<String, dynamic>.from(r)))
              .toList(),
        );
  }

  @override
  Future<void> addDictionaryWord(
    String word, {
    DictionaryScope scope = DictionaryScope.personal,
  }) async {
    final normalized = DictionaryWord.normalize(word);
    if (normalized == null) {
      throw ArgumentError.value(word, 'word', 'not one word');
    }
    try {
      // created_by defaults to auth.uid() in the table.
      await _db.from('dictionary_words').insert({
        'word': normalized,
        'scope': scope.name,
      });
    } on PostgrestException catch (e) {
      // Already in the list: what was asked for is true.
      if (e.code == '23505') return;
      rethrow;
    }
  }

  @override
  Future<void> removeDictionaryWord(String id) async {
    await _db.from('dictionary_words').delete().eq('id', id);
  }

  @override
  Future<List<PopularWord>> getPopularPersonalWords() async {
    final rows = await _db.rpc('popular_personal_words');
    return [
      for (final r in rows as List)
        PopularWord.fromMap(Map<String, dynamic>.from(r as Map)),
    ];
  }

  // --- CUSTOMISABLE WIDGET SURFACES ---
  // docs/customisable-widget-surfaces-design.md §3.8. Cosmetic rows: widget ids
  // and grid spans. RLS scopes every one of these to auth.uid(), so the eq on
  // created_by is belt to the policy's braces rather than the protection itself.

  @override
  Future<SurfaceLayout?> getSurfaceLayout(String surfaceKey) async {
    final user = _db.auth.currentUser;
    // No session means no arrangement to fetch. Returning null lands the caller
    // on the role default, which is the right answer rather than an error.
    if (user == null) return null;

    final row = await _db
        .from('user_surface_layouts')
        .select('layout, schema_version, updated_at')
        .eq('surface_key', surfaceKey)
        .eq('created_by', user.id)
        .maybeSingle();
    if (row == null) return null;

    final blob = row['layout'];
    final updatedAt = row['updated_at'];
    return SurfaceLayout.fromMap(
      surfaceKey,
      blob is Map ? Map<String, dynamic>.from(blob) : const {},
      schemaVersionColumn: row['schema_version'] as int?,
      updatedAt: updatedAt is String ? DateTime.tryParse(updatedAt) : null,
    );
  }

  @override
  Future<void> upsertSurfaceLayout(SurfaceLayout layout) async {
    final user = _db.auth.currentUser;
    // Silently dropping the write is correct here: this runs debounced, and a
    // save landing as the session ends is not worth an error a clinician would
    // have to read.
    if (user == null) return;

    final nowIso = AppDateTimeUtils.toUtcIsoRequired(DateTime.now());
    await _db.from('user_surface_layouts').upsert(
      {
        'surface_key': layout.surfaceKey,
        'layout': layout.toMap(),
        'schema_version': layout.schemaVersion,
        'created_by': user.id,
        'updated_at': nowIso,
      },
      // The unique index from 20260923900000. Without naming it, a second save
      // would insert a duplicate row rather than replace the arrangement.
      onConflict: 'created_by,surface_key',
    );
  }

  @override
  Future<void> deleteSurfaceLayout(String surfaceKey) async {
    final user = _db.auth.currentUser;
    if (user == null) return;

    await _db
        .from('user_surface_layouts')
        .delete()
        .eq('surface_key', surfaceKey)
        .eq('created_by', user.id);
  }

  // ===========================================================================
  // Clinical plan templates / order sets (20261012200000_dynamic_clinical_plan_templates.sql)
  // ===========================================================================

  @override
  Stream<List<ClinicalPlanTemplate>> getClinicalPlanTemplatesStream() {
    return _db
        .from('clinical_plan_templates')
        .stream(primaryKey: ['id'])
        .order('title')
        .map(
          (rows) => rows
              .map((r) => ClinicalPlanTemplate.fromMap(Map<String, dynamic>.from(r)))
              .toList(),
        );
  }

  @override
  Future<List<ClinicalPlanTemplate>> getClinicalPlanTemplatesOnce() async {
    final rows = await _db
        .from('clinical_plan_templates')
        .select()
        .order('title');
    return (rows as List)
        .map((r) => ClinicalPlanTemplate.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  @override
  Future<String> addClinicalPlanTemplate(ClinicalPlanTemplate template) async {
    final map = template.toMap();
    if (template.id.isEmpty) {
      map.remove('id');
    }
    final res = await _db
        .from('clinical_plan_templates')
        .insert(map)
        .select('id')
        .single();
    return res['id'] as String;
  }

  @override
  Future<void> updateClinicalPlanTemplate(ClinicalPlanTemplate template) async {
    final map = template.toMap();
    await _db
        .from('clinical_plan_templates')
        .update(map)
        .eq('id', template.id);
  }

  @override
  Future<void> deleteClinicalPlanTemplate(String id) async {
    await _db.from('clinical_plan_templates').delete().eq('id', id);
  }
}
