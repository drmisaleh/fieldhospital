import 'dart:async';

import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/anthropometric_measurement.dart';
import '../models/clinical_action_models.dart';
import '../models/surgical_dossier_models.dart';
import '../models/clinical_entry.dart';
import '../models/clinical_plan_model.dart';
import '../models/clinical_value_interpretation.dart';
import '../models/clinical_service.dart';
import '../models/diagnosis_model.dart' hide DiagnosisPriority;
import '../models/fluid_record.dart';
import '../models/roster_models.dart';
import '../models/roster_board.dart';
import '../models/user_profile.dart';
import '../models/operation_theater.dart';
import '../models/outpatient_clinic.dart';
import '../models/patient.dart';
import '../models/ward.dart';
import '../models/master_data_audit_event.dart';
import 'auth_service.dart';
import 'database_service.dart';
import 'follow_up_reconciliation.dart';
import 'medication_scheduler_service.dart';
import '../../app/utils/app_datetime_utils.dart';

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
  // course, payload, details, history, editHistory, metadata, changes) pass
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
    'id', 'patientId', 'encounterId', 'planId', 'diagnosisId',
    'requestedById', 'createdAt', 'updatedAt', 'priority', 'status',
    'actionCategory', 'title', 'description', 'urgency',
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
    final full = action.toMap();
    final details = <String, dynamic>{};
    full.forEach((key, value) {
      if (!_actionCommonKeys.contains(key) && !_actionExcludedFromDetails.contains(key)) {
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
      'priority': action.actionCategory == ActionCategory.surgery ? null : action.priority.name,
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

  static const List<String> _clinicalEntryCommonKeys = [
    'id', 'encounterId', 'patientId', 'type', 'authorId', 'authorName',
    'authorRole', 'authorDepartment', 'createdAt', 'updatedAt', 'version',
    'previousVersionId', 'editHistory',
  ];

  static Map<String, dynamic> _clinicalEntryToRow(ClinicalEntry entry) {
    final full = entry.toMap();
    final remaining = Map<String, dynamic>.from(full)
      ..removeWhere((key, _) => _clinicalEntryCommonKeys.contains(key));
    // Exactly one of the 8 payload keys survives (they're mutually
    // exclusive and toMap() strips nulls) — take its value directly rather
    // than needing to know its key name for storage.
    final payload = remaining.isNotEmpty ? remaining.values.first : <String, dynamic>{};
    return {
      'encounter_id': entry.encounterId,
      'patient_id': entry.patientId,
      'type': entry.type.name,
      'author_id': entry.authorId,
      'author_name': entry.authorName,
      'author_role': entry.authorRole,
      'author_department': entry.authorDepartment,
      'created_at': AppDateTimeUtils.toUtcIsoRequired(entry.createdAt),
      'updated_at': AppDateTimeUtils.toUtcIso(entry.updatedAt),
      'version': entry.version,
      'previous_version_id': entry.previousVersionId,
      'edit_history': entry.editHistory.map((e) => e.toMap()).toList(),
      'payload': payload,
    };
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
      'editHistory': row['edit_history'],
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
          subs.add(streams[i].listen((actions) {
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
                  deduplicated.sort((a, b) => b.createdAt.compareTo(a.createdAt));
                  controller.add(deduplicated);
                }
              });
            }
          }, onError: controller.addError));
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

  @override
  Stream<List<Patient>> getPatientsStream() {
    return _db
        .from('patients')
        .stream(primaryKey: ['id'])
        .order('updated_at', ascending: false)
        .map((rows) => rows
            .map((r) => Patient.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<List<Patient>> getPatientsOnce() async {
    final rows = await _db.from('patients').select().order('name');
    return rows
        .map((r) => Patient.fromMap(_toModelMap(r), docId: r['id'] as String))
        .toList();
  }

  @override
  Future<String> addPatient(Patient patient) async {
    final row = _toRow(patient.toMap(), drop: {'id'});
    final inserted = await _db.from('patients').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updatePatient(Patient patient) async {
    final row = _toRow(patient.toMap(), drop: {'id'});
    await _db.from('patients').update(row).eq('id', patient.id);
  }

  // ===========================================================================
  // Encounters
  // ===========================================================================

  @override
  Stream<List<ClinicalService>> getEncountersStream(String patientId) {
    return _db
        .from('encounters')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) {
          final list = rows
              .map((r) => ClinicalService.fromMap(_toModelMap(r), docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  @override
  Future<String> addEncounter(ClinicalService encounter) async {
    final row = _toRow(encounter.toMap(), drop: {'id'});
    final inserted = await _db.from('encounters').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateEncounter(ClinicalService encounter) async {
    final row = _toRow(encounter.toMap(), drop: {'id'});
    await _db.from('encounters').update(row).eq('id', encounter.id);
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
        .map((rows) => rows
            .map((r) => ClinicalService.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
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
  Future<String> addClinicalEntry(ClinicalEntry entry) async {
    final row = _clinicalEntryToRow(entry);
    final inserted = await _db.from('clinical_entries').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) async {
    final existingRow =
        await _db.from('clinical_entries').select().eq('id', entry.id).maybeSingle();
    if (existingRow != null) {
      final existing = _clinicalEntryFromRow(existingRow);
      final historySnapshot = existing.copyWith(editHistory: []);
      final updatedHistory = [...existing.editHistory, historySnapshot];
      final newVersionEntry = entry.copyWith(
        version: existing.version + 1,
        previousVersionId: existing.id,
        updatedAt: DateTime.now(),
        editHistory: updatedHistory,
      );
      await _db
          .from('clinical_entries')
          .update(_clinicalEntryToRow(newVersionEntry))
          .eq('id', entry.id);
    } else {
      await _db.from('clinical_entries').insert(_clinicalEntryToRow(entry));
    }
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
              .map((r) => VitalEntry.fromMap(_toModelMap(r), docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  @override
  Stream<List<VitalEntry>> getVitalsForPatientStream(String patientId) {
    return _db
        .from('vitals')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) {
          final list = rows
              .map((r) => VitalEntry.fromMap(_toModelMap(r), docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  @override
  Stream<List<VitalEntry>> getAllVitalsStream() {
    return _db.from('vitals').stream(primaryKey: ['id']).map((rows) {
      final list = rows
          .map((r) => VitalEntry.fromMap(_toModelMap(r), docId: r['id'] as String))
          .toList();
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return list;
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
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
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
    final row = _toRow(entry.copyWith(updatedAt: DateTime.now()).toMap(), drop: {'id'});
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
          final list =
              rows.map((r) => _actionFromRow(r) as SurgeryActionOrder).toList();
          list.sort((a, b) => b.scheduledDateTime.compareTo(a.scheduledDateTime));
          return list;
        });
  }

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalRecordsForEncounter(String encounterId) {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .eq('category', 'surgery')
        .map((rows) => rows.map((r) => _actionFromRow(r) as SurgeryActionOrder).toList());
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
  Stream<List<SurgicalProcedure>> getEncounterProceduresStream(String encounterId) {
    return _db
        .from('surgery_procedures')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) => rows.map((r) => SurgicalProcedure.fromMap(r)).toList());
  }

  @override
  Future<String> addSurgicalRecord(SurgeryActionOrder record) async {
    final inserted =
        await _db.from('actions').insert(_actionToRow(record)).select('id').single();
    final surgId = inserted['id'] as String;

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
        procedureName: record.procedureName.isNotEmpty ? record.procedureName : 'Surgical Procedure',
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
        createdBy: record.requestedById ?? _currentUserId ?? 'System',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final m = primaryProc.toMap()..remove('id');
      await _db.from('surgery_procedures').insert(m);
    }
    return surgId;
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
    final inserted =
        await _db.from('surgery_procedures').insert(map).select('id').single();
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
  Future<void> updateSurgeryAnesthesia(String surgeryId, AnesthesiaRecord record) async {
    final existing = await _db
        .from('anesthesia_records')
        .select('id')
        .eq('surgery_id', surgeryId)
        .limit(1);

    if (existing.isNotEmpty) {
      await _db.from('anesthesia_records').update({
        'anesthetist_name': record.providerName,
        'primary_technique': record.anesthesiaType ?? 'General Anesthesia (ETT)',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', existing.first['id']);
    }
  }

  @override
  Future<void> updateSurgeryNursing(String surgeryId, NursingRecord record) async {
    final existing = await _db
        .from('perioperative_nurse_records')
        .select('id')
        .eq('surgery_id', surgeryId)
        .limit(1);

    if (existing.isNotEmpty) {
      await _db.from('perioperative_nurse_records').update({
        'scrub_nurse_name': record.scrubNurse,
        'circulating_nurse_name': record.circulatingNurse,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('id', existing.first['id']);
    }
  }

  @override
  Future<void> updateSurgeryOpReport(String surgeryId, OperativeReport report) async {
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
      await _db.from('surgery_procedures').update(payload).eq('id', existing.first['id']);
    } else {
      final actionRow = await _db.from('actions').select('patient_id, encounter_id, requested_by_id').eq('id', surgeryId).single();
      payload['surgery_id'] = surgeryId;
      payload['patient_id'] = actionRow['patient_id'];
      payload['encounter_id'] = actionRow['encounter_id'];
      payload['procedure_name'] = 'Surgical Procedure';
      payload['is_primary'] = true;
      payload['created_by'] = actionRow['requested_by_id'] ?? _currentUserId ?? 'System';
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
    await _db
        .from('perioperative_nurse_records')
        .upsert(map, onConflict: 'id');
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
    return _db
        .from('wards')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .map((rows) =>
            rows.map((r) => Ward.fromMap(_toModelMap(r), docId: r['id'] as String)).toList());
  }

  @override
  Future<String> addWard(Ward ward) async {
    final row = _toRow(ward.toMap(), drop: {'id'});
    final inserted = await _db.from('wards').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateWard(Ward ward) async {
    await _db.from('wards').update(_toRow(ward.toMap(), drop: {'id'})).eq('id', ward.id);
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
    return _db
        .from('operation_theaters')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .map((rows) => rows
            .map((r) => OperationTheater.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<String> addOT(OperationTheater ot) async {
    final row = _toRow(ot.toMap(), drop: {'id'});
    final inserted = await _db.from('operation_theaters').insert(row).select('id').single();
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
    final row = await _db.from('operation_theaters').select().eq('id', otId).maybeSingle();
    if (row != null) {
      final ot = OperationTheater.fromMap(_toModelMap(row), docId: row['id'] as String);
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
  Stream<List<OutpatientClinic>> getOutpatientClinicsStream() {
    return _db
        .from('outpatient_clinics')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .map((rows) => rows
            .map((r) => OutpatientClinic.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<String> addOutpatientClinic(OutpatientClinic clinic) async {
    final row = _toRow(clinic.toMap(), drop: {'id'});
    final inserted = await _db.from('outpatient_clinics').insert(row).select('id').single();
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
    final row = await _db.from('outpatient_clinics').select().eq('id', clinicId).maybeSingle();
    if (row != null) {
      final clinic = OutpatientClinic.fromMap(_toModelMap(row), docId: row['id'] as String);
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
  Stream<List<AnthropometricMeasurement>> getAnthropometricsStream(String patientId) {
    return _db
        .from('anthropometrics')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) {
          final list = rows
              .map((r) =>
                  AnthropometricMeasurement.fromMap(_toModelMap(r), docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  @override
  Stream<List<AnthropometricMeasurement>> getEncounterAnthropometricsStream(
      String encounterId) {
    return _db
        .from('anthropometrics')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map((r) =>
                  AnthropometricMeasurement.fromMap(_toModelMap(r), docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        });
  }

  @override
  Stream<List<AnthropometricMeasurement>> getAllAnthropometricsStream() {
    return _db.from('anthropometrics').stream(primaryKey: ['id']).map((rows) {
      final list = rows
          .map((r) => AnthropometricMeasurement.fromMap(_toModelMap(r), docId: r['id'] as String))
          .toList();
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return list;
    });
  }

  @override
  Future<String> addAnthropometricMeasurement(AnthropometricMeasurement measurement) async {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    final row = _toRow(
      measurement
          .copyWith(
            createdBy: measurement.createdBy ?? user?.uid,
            recordedById: measurement.recordedById ?? measurement.createdBy ?? user?.uid,
          )
          .toMap(),
      drop: {'id'},
    );
    final inserted = await _db.from('anthropometrics').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateAnthropometricMeasurement(AnthropometricMeasurement measurement) async {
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
  Stream<List<LabActionOrder>> getAllLabRequestsStream() {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('category', 'laboratory')
        .map((rows) {
          final list = rows.map((r) => _actionFromRow(r) as LabActionOrder).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<LabActionOrder>> getLabRequestsForEncounterStream(String encounterId) {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .eq('category', 'laboratory')
        .map((rows) {
          final list = rows.map((r) => _actionFromRow(r) as LabActionOrder).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<LabActionOrder>> getLabRequestsForPatientStream(String patientId) {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .eq('category', 'laboratory')
        .map((rows) {
          final list = rows.map((r) => _actionFromRow(r) as LabActionOrder).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<String> addLabRequest(LabActionOrder request) async {
    final inserted =
        await _db.from('actions').insert(_actionToRow(request)).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateLabRequest(LabActionOrder request) async {
    await _db.from('actions').update(_actionToRow(request)).eq('id', request.id);
  }

  @override
  Future<void> deleteLabRequest(String requestId) async {
    await _db.from('actions').delete().eq('id', requestId);
  }

  // ===========================================================================
  // Radiology requests — actions table, category = 'radiology'
  // ===========================================================================

  @override
  Stream<List<RadiologyActionOrder>> getAllRadiologyRequestsStream() {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('category', 'radiology')
        .map((rows) {
          final list = rows.map((r) => _actionFromRow(r) as RadiologyActionOrder).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForEncounterStream(
      String encounterId) {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .eq('category', 'radiology')
        .map((rows) {
          final list = rows.map((r) => _actionFromRow(r) as RadiologyActionOrder).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForPatientStream(String patientId) {
    return _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .eq('category', 'radiology')
        .map((rows) {
          final list = rows.map((r) => _actionFromRow(r) as RadiologyActionOrder).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<String> addRadiologyRequest(RadiologyActionOrder request) async {
    final inserted =
        await _db.from('actions').insert(_actionToRow(request)).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateRadiologyRequest(RadiologyActionOrder request) async {
    await _db.from('actions').update(_actionToRow(request)).eq('id', request.id);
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
  Stream<List<DiagnosisModel>> getDiagnosesForEncounterStream(String encounterId) {
    return _db
        .from('diagnoses')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) {
          final list = rows.map(_diagnosisFromRow).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<DiagnosisModel>> getDiagnosesForPatientStream(String patientId) {
    return _db
        .from('diagnoses')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) {
          final list = rows.map(_diagnosisFromRow).toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<DiagnosisModel>> getChronicProblemsForPatientStream(String patientId) {
    // `scope` was a client-side filter over Firestore's patientId-only
    // query; it's a real WHERE clause here (see diagnoses table comment in
    // clinical_tables.sql).
    return _db
        .from('diagnoses')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .eq('scope', 'chronicProblem')
        .map((rows) {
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
    final inserted = await _db.from('diagnoses').insert(row).select('id').single();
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
    final row = await _db.from('diagnoses').select().eq('id', diagnosisId).maybeSingle();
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

    final isResolving = newStatus == DiagnosisClinicalStatus.resolved ||
        newStage == DiagnosisStage.ruledOut;

    final updatedModel = current.copyWith(
      stage: newStage,
      status: newStatus,
      updatedAt: now,
      resolutionDate: isResolving ? (current.resolutionDate ?? now) : current.resolutionDate,
      resolvedById: isResolving ? (current.resolvedById ?? userId) : current.resolvedById,
      resolvedByName:
          isResolving ? (current.resolvedByName ?? userName) : current.resolvedByName,
      resolvedAt: isResolving ? (current.resolvedAt ?? now) : current.resolvedAt,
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
    final row = await _db.from('diagnoses').select().eq('id', diagnosisId).maybeSingle();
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
    final row = await _db.from('diagnoses').select().eq('id', diagnosisId).maybeSingle();
    if (row == null) return;
    final current = _diagnosisFromRow(row);
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      action: 'converted_to_chronic',
      note: 'Converted encounter diagnosis to patient problem list (chronic condition)',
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
    final row = await _db.from('diagnoses').select().eq('id', diagnosisId).maybeSingle();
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
              .map((r) => ClinicalPlan.fromMap(_toModelMap(r), docId: r['id'] as String))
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
              .map((r) => ClinicalPlan.fromMap(_toModelMap(r), docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) async {
    final now = DateTime.now();
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;

    final planWithId = plan.copyWith(
      createdById: plan.createdById ?? user?.uid,
      createdAt: now,
      updatedAt: now,
    );

    // Matches the Firebase implementation's own semantics exactly: the plan
    // is committed first and on its own, then each action is processed —
    // medication actions sequentially (each needs the previous state),
    // non-medication actions batched as one insert. This was never fully
    // atomic in Firestore either (medication actions ran outside its batch,
    // per that method's own doc comment), so this isn't a new race.
    final planRow = _toRow(planWithId.toMap(), drop: {'id'});
    final insertedPlan = await _db.from('plans').insert(planRow).select('id').single();
    final planId = insertedPlan['id'] as String;

    final nonMedicationRows = <Map<String, dynamic>>[];
    for (final action in actions) {
      if (action is MedicationActionOrder) {
        await _processMedicationAction(
          action,
          planId,
          user?.name ?? 'Clinician',
          user?.uid,
        );
        continue;
      }
      final row = _actionToRow(action);
      row['plan_id'] = planId;
      row['requested_by_id'] = action.requestedById ?? user?.uid ?? _currentUserId;
      row['created_at'] = AppDateTimeUtils.toUtcIsoRequired(now);
      row['updated_at'] = AppDateTimeUtils.toUtcIsoRequired(now);
      nonMedicationRows.add(row);

      // Note: Disposition actions in clinical plans are orders/intents only.
      // They do NOT prematurely close or discharge the encounter.
      // Bedside nurse executes the disposition via executeEncounterDischarge.
    }
    if (nonMedicationRows.isNotEmpty) {
      await _db.from('actions').insert(nonMedicationRows);
    }

    return planId;
  }

  /// Deletes the follow-up an earlier discharge made, now that the disposition
  /// no longer calls for it. follow_up_encounter_id references it with no ON
  /// DELETE rule, so the pointer has to go first, and it is put back if the
  /// row survives: RLS turns a delete without delete_records into a silent
  /// no-op, and the follow-up's own clinical entries block it outright. Either
  /// way the caller hears about it rather than an orphaned appointment being
  /// left behind.
  Future<void> _removeStaleFollowUp(
    String encounterId,
    ClinicalService followUp, {
    String? previousPointer,
  }) async {
    await _db
        .from('encounters')
        .update({'follow_up_encounter_id': null})
        .eq('id', encounterId);

    String? reason;
    try {
      final deleted = await _db
          .from('encounters')
          .delete()
          .eq('id', followUp.id)
          .select('id');
      if (deleted.isNotEmpty) return;
    } on PostgrestException catch (e) {
      reason = e.message;
    }

    await _db
        .from('encounters')
        .update({'follow_up_encounter_id': previousPointer})
        .eq('id', encounterId);
    throw StateError(
      'The earlier ${followUp.type.displayName} follow-up could not be removed '
      '(it already has clinical records, or you lack permission to delete '
      'records${reason != null ? ': $reason' : ''}). Cancel it from its own '
      'chart, then save again.',
    );
  }

  /// The follow-up an earlier discharge of [encounterId] left: the one the
  /// encounter row points at, else the newest encounter parented to it.
  Future<ClinicalService?> _followUpOf(
    Map<String, dynamic>? encounterRow,
    String encounterId,
  ) async {
    final pointedAt = encounterRow?['follow_up_encounter_id'] as String?;
    Map<String, dynamic>? row;
    if (pointedAt != null) {
      row = await _db.from('encounters').select().eq('id', pointedAt).maybeSingle();
    }
    row ??= await _db
        .from('encounters')
        .select()
        .eq('parent_encounter_id', encounterId)
        .order('timestamp', ascending: false)
        .limit(1)
        .maybeSingle();
    if (row == null) return null;
    return ClinicalService.fromMap(_toModelMap(row), docId: row['id'] as String);
  }

  @override
  Future<void> executeEncounterDischarge({
    required String encounterId,
    required String patientId,
    String? dispositionOrderId,
    required EncounterDisposition disposition,
    DateTime? dischargeDateTime,
    String? dischargeSummary,
    List<String>? takeHomeMedications,
    List<String>? verifiedChecklist,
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
    String? transportMode,
    String? escortPersonnel,
    String? receivingPhysician,
    String? receivingContact,
    required String executedById,
  }) async {
    final now = DateTime.now();

    // 1. If linked to a disposition order, execute it through
    // execute_disposition_order. In one transaction it marks the order
    // executed and, unless this is an internal transfer, stamps the discharge
    // on the encounter - which is what lets a nurse, who may not discharge on
    // their own, discharge on a clinician's order. It refuses before anything
    // is written when the caller may not. The final encounter update below
    // writes the same time and disposition back, which the transition guard
    // allows because nothing changes.
    if (dispositionOrderId != null && dispositionOrderId.isNotEmpty) {
      try {
        await _db.rpc('execute_disposition_order', params: {
          'p_action_id': dispositionOrderId,
          'p_disposition': disposition.name,
          'p_discharged_at': AppDateTimeUtils.toUtcIsoRequired(dischargeDateTime ?? now),
          'p_checklist': verifiedChecklist,
        });
      } on PostgrestException catch (e) {
        throw StateError('${e.message} The discharge was not carried out.');
      }
    }

    // 2. Fetch parent encounter for icrc_id if needed
    Map<String, dynamic>? parentEnc;
    try {
      final res = await _db.from('encounters').select().eq('id', encounterId).maybeSingle();
      if (res != null) parentEnc = res;
    } catch (_) {}

    // 3. Handle Internal Transfer
    if (disposition == EncounterDisposition.internalTransfer) {
      final updateRow = <String, dynamic>{
        'ward_number': wardName ?? targetDepartment ?? wardId,
        'bed_number': bedNumber,
      };
      await _db.from('encounters').update(updateRow).eq('id', encounterId);

      final handoverContent = StringBuffer();
      handoverContent.writeln('Internal Transfer to: ${wardName ?? targetDepartment ?? "Unit"}${bedNumber != null ? " (Bed $bedNumber)" : ""}');
      if (transferReason != null && transferReason.isNotEmpty) {
        handoverContent.writeln('Reason: $transferReason');
      }
      final entryRow = {
        'encounter_id': encounterId,
        'patient_id': patientId,
        'type': 'genericNote',
        'author_id': executedById,
        'author_name': 'Staff',
        'author_role': 'Provider',
        'created_at': AppDateTimeUtils.toUtcIsoRequired(now),
        'generic_note': {
          'title': 'Internal Transfer Handover',
          'content': handoverContent.toString(),
          'category': 'Transfer Handover',
        },
      };
      await _db.from('clinical_entries').insert(entryRow);
      return;
    }

    // 4. Handle Inpatient Admission / OPD / Discharges.
    // A re-saved end-of-visit form runs this again: keep the follow-up an
    // earlier save made if it is still the right kind, remove it if not, and
    // only create one when there is none.
    final followUpKind = FollowUpKind.of(disposition, isImmediate: isImmediate);
    final existingFollowUp = await _followUpOf(parentEnc, encounterId);
    ClinicalService? reusable;
    if (existingFollowUp != null) {
      if (followUpKind.matches(existingFollowUp)) {
        reusable = existingFollowUp;
      } else {
        await _removeStaleFollowUp(
          encounterId,
          existingFollowUp,
          previousPointer: parentEnc?['follow_up_encounter_id'] as String?,
        );
      }
    }

    String? followUpEncId;
    if (reusable != null) {
      // Same kind of follow-up as last time: carry the new details over.
      final ward = wardName ?? targetDepartment ?? wardId;
      final changes = switch (followUpKind) {
        FollowUpKind.opd => <String, dynamic>{
          if (opdFollowUpDate != null)
            'admission_date_time': AppDateTimeUtils.toUtcIsoRequired(opdFollowUpDate),
          if (clinicId != null) 'clinic_id': clinicId,
          if (clinicName != null) 'clinic_name': clinicName,
        },
        FollowUpKind.scheduledAdmission => <String, dynamic>{
          'is_daycare': isDaycare,
          if (scheduledAdmissionDate != null)
            'admission_date_time': AppDateTimeUtils.toUtcIsoRequired(scheduledAdmissionDate),
          if (ward != null) 'ward_number': ward,
        },
        _ => <String, dynamic>{
          'is_daycare': isDaycare,
          if (ward != null) 'ward_number': ward,
          if (bedNumber != null) 'bed_number': bedNumber,
        },
      };
      if (changes.isNotEmpty) {
        await _db.from('encounters').update(changes).eq('id', reusable.id);
      }
      followUpEncId = reusable.id;
    } else if (disposition == EncounterDisposition.inpatientAdmission) {
      if (isImmediate) {
        final admRow = {
          'patient_id': patientId,
          'type': 'admission',
          'is_daycare': isDaycare,
          'timestamp': AppDateTimeUtils.toUtcIsoRequired(now),
          'created_by': executedById,
          'icrc_id': parentEnc?['icrc_id'],
          'admission_date_time': AppDateTimeUtils.toUtcIsoRequired(now),
          'ward_number': wardName ?? targetDepartment ?? wardId,
          'bed_number': bedNumber,
          'parent_encounter_id': encounterId,
          'is_admission_scheduled': false,
        };
        final inserted = await _db.from('encounters').insert(admRow).select('id').single();
        followUpEncId = inserted['id'] as String?;
      } else {
        final schedRow = {
          'patient_id': patientId,
          'type': 'admission',
          'is_daycare': isDaycare,
          'timestamp': AppDateTimeUtils.toUtcIsoRequired(now),
          'created_by': executedById,
          'icrc_id': parentEnc?['icrc_id'],
          'admission_date_time': AppDateTimeUtils.toUtcIsoRequired(
            scheduledAdmissionDate ?? now.add(const Duration(days: 7)),
          ),
          'ward_number': wardName ?? targetDepartment ?? wardId,
          'parent_encounter_id': encounterId,
          'is_admission_scheduled': true,
        };
        final inserted = await _db.from('encounters').insert(schedRow).select('id').single();
        followUpEncId = inserted['id'] as String?;
      }
    } else if (disposition == EncounterDisposition.scheduleOpd) {
      final opdRow = {
        'patient_id': patientId,
        'type': 'opd',
        'timestamp': AppDateTimeUtils.toUtcIsoRequired(now),
        'created_by': executedById,
        'admission_date_time': AppDateTimeUtils.toUtcIsoRequired(
          opdFollowUpDate ?? now.add(const Duration(days: 3)),
        ),
        'parent_encounter_id': encounterId,
        'is_admission_scheduled': true,
        'clinic_id': clinicId,
        'clinic_name': clinicName,
      };
      final inserted = await _db.from('encounters').insert(opdRow).select('id').single();
      followUpEncId = inserted['id'] as String?;

      if (opdReason != null && opdReason.trim().isNotEmpty && followUpEncId != null) {
        final entryRow = {
          'encounter_id': followUpEncId,
          'patient_id': patientId,
          'type': 'initialAssessment',
          'author_id': executedById,
          'author_name': 'Staff',
          'author_role': 'Provider',
          'created_at': AppDateTimeUtils.toUtcIsoRequired(now),
          'initial_assessment': {
            'chiefComplaint': opdReason.trim(),
            'hpi': '',
            'pastMedicalHistory': '',
            'physicalExam': {'generalAppearance': ''},
          },
        };
        await _db.from('clinical_entries').insert(entryRow);
      }
    }

    // 5. Save discharge summary clinical entry
    if (dischargeSummary != null && dischargeSummary.trim().isNotEmpty) {
      final summaryRow = {
        'encounter_id': encounterId,
        'patient_id': patientId,
        'type': 'genericNote',
        'author_id': executedById,
        'author_name': 'Staff',
        'author_role': 'Provider',
        'created_at': AppDateTimeUtils.toUtcIsoRequired(now),
        'generic_note': {
          'title': 'Discharge Summary',
          'content': dischargeSummary.trim(),
          'category': 'Discharge Summary',
        },
      };
      await _db.from('clinical_entries').insert(summaryRow);
    }

    // 6. Update parent encounter. A re-save keeps the time the patient
    // actually left, and the follow-up pointer names whatever step 4 left.
    final dischargedAt = dischargeDateTime ??
        AppDateTimeUtils.parseToLocal(parentEnc?['discharge_date_time']) ??
        now;
    final updateEncRow = <String, dynamic>{
      'discharge_date_time': AppDateTimeUtils.toUtcIsoRequired(dischargedAt),
      'disposition': disposition.name,
      'discharged_by_id': executedById,
      'referred_hospital_name': disposition == EncounterDisposition.referToHospital ? receivingFacility : null,
      'follow_up_encounter_id': followUpEncId,
    };
    await _db.from('encounters').update(updateEncRow).eq('id', encounterId);
  }

  /// Cancels every future 'scheduled' occurrence for a medication order in
  /// one statement — a Postgres single-UPDATE equivalent of the Firebase
  /// implementation's per-row batch (_cancelFutureScheduledOccurrences).
  Future<void> _cancelFutureScheduledOccurrences(String medicationOrderId) async {
    await _db
        .from('medication_occurrences')
        .update({'status': 'cancelled'})
        .eq('medication_order_id', medicationOrderId)
        .eq('status', 'scheduled')
        .gt('scheduled_date_time', AppDateTimeUtils.toUtcIsoRequired(DateTime.now()));
  }

  Future<void> _processMedicationAction(
    MedicationActionOrder action,
    String planId,
    String clinicianName, [
    String? clinicianId,
  ]) async {
    final orderType = action.orderType.toLowerCase();
    final targetOrderId =
        action.toMedicationOrder().id.isNotEmpty ? action.toMedicationOrder().id : action.id;

    if (orderType == 'start') {
      final order = action.toMedicationOrder().copyWith(planId: planId);
      final newId = await createMedicationOrder(order);
      final occurrences =
          MedicationSchedulerService.calculateDoseOccurrences(order.copyWith(id: newId));
      if (occurrences.isNotEmpty) {
        await saveDoseOccurrences(occurrences);
      }
      await logMedicationOrderAction(MedicationOrderActionLog(
        id: '',
        medicationOrderId: newId,
        medicationName: order.medicationName,
        actionType: MedicationOrderActionType.add,
        performedById: clinicianId,
        performedAt: DateTime.now(),
        reason: 'Prescription added via clinical plan',
        planId: planId,
      ));
    } else if (orderType == 'adjust') {
      final newOrder = action.toMedicationOrder().copyWith(planId: planId);
      final parentId = newOrder.parentOrderId ?? targetOrderId;
      if (parentId.isNotEmpty) {
        await updateMedicationOrderStatus(
          parentId,
          MedicationOrderStatus.discontinued,
          clinicianName: clinicianName,
          clinicianId: clinicianId,
          reason: 'Adjusted in clinical plan',
        );
        await _cancelFutureScheduledOccurrences(parentId);
      }
      final newId = await createMedicationOrder(newOrder);
      final occurrences =
          MedicationSchedulerService.calculateDoseOccurrences(newOrder.copyWith(id: newId));
      if (occurrences.isNotEmpty) {
        await saveDoseOccurrences(occurrences);
      }
      await logMedicationOrderAction(MedicationOrderActionLog(
        id: '',
        medicationOrderId: newId,
        medicationName: newOrder.medicationName,
        actionType: MedicationOrderActionType.adjust,
        performedById: clinicianId,
        performedAt: DateTime.now(),
        reason: action.indication ?? 'Regimen adjusted in clinical plan',
        planId: planId,
      ));
    } else if (orderType == 'hold') {
      if (targetOrderId.isNotEmpty) {
        await updateMedicationOrderStatus(
          targetOrderId,
          MedicationOrderStatus.onHold,
          clinicianName: clinicianName,
          clinicianId: clinicianId,
          reason: action.indication ?? 'Placed on hold via clinical plan',
          planId: planId,
        );
        await logMedicationOrderAction(MedicationOrderActionLog(
          id: '',
          medicationOrderId: targetOrderId,
          medicationName: action.medication,
          actionType: MedicationOrderActionType.hold,
          performedById: clinicianId,
          performedAt: DateTime.now(),
          reason: action.indication ?? 'Placed on hold via clinical plan',
          planId: planId,
        ));
      }
    } else if (orderType == 'resume') {
      if (targetOrderId.isNotEmpty) {
        await updateMedicationOrderStatus(
          targetOrderId,
          MedicationOrderStatus.active,
          clinicianName: clinicianName,
          clinicianId: clinicianId,
          reason: action.indication ?? 'Resumed via clinical plan',
          planId: planId,
        );
        await logMedicationOrderAction(MedicationOrderActionLog(
          id: '',
          medicationOrderId: targetOrderId,
          medicationName: action.medication,
          actionType: MedicationOrderActionType.resume,
          performedById: clinicianId,
          performedAt: DateTime.now(),
          reason: action.indication ?? 'Resumed via clinical plan',
          planId: planId,
        ));
      }
    } else if (orderType == 'stop') {
      if (targetOrderId.isNotEmpty) {
        await updateMedicationOrderStatus(
          targetOrderId,
          MedicationOrderStatus.discontinued,
          clinicianName: clinicianName,
          clinicianId: clinicianId,
          reason: action.indication ?? 'Discontinued via clinical plan',
          planId: planId,
        );
        await _cancelFutureScheduledOccurrences(targetOrderId);
        await logMedicationOrderAction(MedicationOrderActionLog(
          id: '',
          medicationOrderId: targetOrderId,
          medicationName: action.medication,
          actionType: MedicationOrderActionType.stop,
          performedById: clinicianId,
          performedAt: DateTime.now(),
          reason: action.indication ?? 'Discontinued via clinical plan',
          planId: planId,
        ));
      }
    }
  }

  @override
  Future<void> updateClinicalPlan(ClinicalPlan plan) async {
    final updated = plan.copyWith(updatedAt: DateTime.now());
    await _db
        .from('plans')
        .update(_toRow(updated.toMap(), drop: {'id'}))
        .eq('id', plan.id);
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
  Future<ClinicalPlan> ensureActivePlanForEncounter({
    required String patientId,
    required String encounterId,
    String? clinicianName,
  }) async {
    // `status = 'active'` promoted to a real server-side filter (was a
    // client-side .where() over an encounterId-only Firestore query) —
    // same outcome, matches the precedent set in getChronicProblemsForPatientStream.
    final rows = await _db
        .from('plans')
        .select()
        .eq('encounter_id', encounterId)
        .eq('status', 'active');

    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    final currentUserId = user?.uid;

    final activePlans = rows
        .map((r) => ClinicalPlan.fromMap(_toModelMap(r), docId: r['id'] as String))
        .toList();

    final userPlan = activePlans.firstWhereOrNull(
        (p) => currentUserId != null && p.createdById == currentUserId);
    if (userPlan != null) return userPlan;
    if (activePlans.isNotEmpty) return activePlans.first;

    final now = DateTime.now();
    final newPlan = ClinicalPlan(
      id: '',
      patientId: patientId,
      encounterId: encounterId,
      title: 'Medication & Clinical Management Plan',
      planType: PlanType.initialManagement,
      summary: 'Auto-generated clinical action plan for encounter management',
      createdById: user?.uid,
      createdAt: now,
      updatedAt: now,
      status: PlanStatus.active,
    );
    final row = _toRow(newPlan.toMap(), drop: {'id'});
    final inserted = await _db.from('plans').insert(row).select('id').single();
    return newPlan.copyWith(id: inserted['id'] as String);
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) {
    final actionsStream = _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('plan_id', planId)
        .map((rows) => rows.map(_actionFromRow).toList());
    final medOrderActionsStream = _medicationOrderActionsAsClinicalActionsStream(planId);
    final medStream = _medicationOrdersAsActionsStream(eqColumn: 'plan_id', eqValue: planId);
    return _combinePlanActionStreams(actionsStream, medOrderActionsStream, medStream);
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
        subs.add(actionsStream.listen((list) {
          latestActions = list;
          if (!scheduled) {
            scheduled = true;
            scheduleMicrotask(() {
              scheduled = false;
              emitLatest();
            });
          }
        }, onError: controller.addError));

        subs.add(medOrderActionsStream.listen((list) {
          latestMedOrderActions = list;
          if (!scheduled) {
            scheduled = true;
            scheduleMicrotask(() {
              scheduled = false;
              emitLatest();
            });
          }
        }, onError: controller.addError));

        subs.add(medOrdersStream.listen((list) {
          latestMedOrders = list;
          if (!scheduled) {
            scheduled = true;
            scheduleMicrotask(() {
              scheduled = false;
              emitLatest();
            });
          }
        }, onError: controller.addError));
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

  Stream<List<ClinicalAction>> _medicationOrderActionsAsClinicalActionsStream(String planId) {
    return _db
        .from('medication_order_actions')
        .stream(primaryKey: ['id'])
        .eq('plan_id', planId)
        .map((rows) => rows
            .map((r) {
              final log = MedicationOrderActionLog.fromMap(
                _toModelMap(r),
                docId: r['id'] as String,
              );
              return MedicationActionOrder.fromOrderActionLog(
                log,
              ) as ClinicalAction;
            })
            .toList());
  }

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId) {
    final actionsStream = _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) => rows.map(_actionFromRow).toList());
    final medStream =
        _medicationOrdersAsActionsStream(eqColumn: 'encounter_id', eqValue: encounterId);
    return _combineActionStreams([actionsStream, medStream]);
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPatientStream(String patientId) {
    final actionsStream = _db
        .from('actions')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) => rows.map(_actionFromRow).toList());
    final medStream =
        _medicationOrdersAsActionsStream(eqColumn: 'patient_id', eqValue: patientId);
    return _combineActionStreams([actionsStream, medStream]);
  }

  Stream<List<ClinicalAction>> _medicationOrdersAsActionsStream({
    required String eqColumn,
    required String eqValue,
  }) {
    return _db
        .from('medication_orders')
        .stream(primaryKey: ['id'])
        .eq(eqColumn, eqValue)
        .map((rows) => rows
            .map((r) => MedicationActionOrder.fromMap(
                  _toModelMap(r, overrides: _medOrderToModel),
                  docId: r['id'] as String,
                ) as ClinicalAction)
            .toList());
  }

  @override
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
  }) async {
    final now = AppDateTimeUtils.toUtcIsoRequired(DateTime.now());
    if (collectionName == 'medication_orders') {
      // medication_orders has no completedAt/technicianNotes/consultantNotes
      // columns (those only exist in the actions table's `details` tail) —
      // Firestore silently tolerated writing them onto a document that
      // never read them back; Postgres would reject the unknown columns
      // outright, so they're intentionally not attempted here.
      await _db
          .from('medication_orders')
          .update({'status': newStatus, 'updated_at': now}).eq('id', actionId);
      return;
    }

    await _db.from('actions').update({'status': newStatus, 'updated_at': now}).eq('id', actionId);

    if (['completed', 'reviewed', 'performed'].contains(newStatus)) {
      await _db.rpc('merge_action_details', params: {
        'p_action_id': actionId,
        'p_patch': {'completedAt': now},
      });
    }
    if (notes != null && notes.isNotEmpty) {
      await _db.rpc('merge_action_details', params: {
        'p_action_id': actionId,
        'p_patch': {'technicianNotes': notes, 'consultantNotes': notes},
      });
    }
  }

  // ===========================================================================
  // Medication orders & MAR
  // ===========================================================================

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncounterStream(String encounterId) {
    return _db
        .from('medication_orders')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map((r) => MedicationOrder.fromMap(_toModelMap(r, overrides: _medOrderToModel),
                  docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<List<MedicationOrder>> getMedicationOrdersForEncounterOnce(String encounterId) async {
    final rows =
        await _db.from('medication_orders').select().eq('encounter_id', encounterId);
    final list = rows
        .map((r) => MedicationOrder.fromMap(_toModelMap(r, overrides: _medOrderToModel),
            docId: r['id'] as String))
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(String patientId) {
    return _db
        .from('medication_orders')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) {
          final list = rows
              .map((r) => MedicationOrder.fromMap(_toModelMap(r, overrides: _medOrderToModel),
                  docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Future<String> createMedicationOrder(MedicationOrder order) async {
    var planId = order.planId;
    if (planId.isEmpty) {
      final plan = await ensureActivePlanForEncounter(
        patientId: order.patientId,
        encounterId: order.encounterId,
      );
      planId = plan.id;
    }
    final row = _toRow(order.copyWith(planId: planId).toMap(),
        overrides: _medOrderToRow, drop: {'id'});
    final inserted = await _db.from('medication_orders').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Future<void> updateMedicationOrder(MedicationOrder order) async {
    final row = _toRow(order.toMap(), overrides: _medOrderToRow, drop: {'id'});
    await _db.from('medication_orders').update(row).eq('id', order.id);
  }

  @override
  Future<void> updateInfusionOrderState({
    required String orderId,
    required List<MedicationOrderStatus> requiredCurrentStatuses,
    required Map<String, dynamic> fields,
  }) async {
    final row =
        await _db.from('medication_orders').select('status').eq('id', orderId).maybeSingle();
    if (row == null) {
      throw StateError('Medication order $orderId no longer exists.');
    }
    if (requiredCurrentStatuses.isNotEmpty) {
      final currentStatus = MedicationOrderStatus.fromString(row['status'] as String?);
      if (!requiredCurrentStatuses.contains(currentStatus)) {
        throw StateError(
          'Medication order status changed to ${currentStatus.displayName} before this '
          'action could be applied — action not applied. Refresh and try again.',
        );
      }
    }
    await _db
        .from('medication_orders')
        .update(_toRow(fields, overrides: _medOrderToRow))
        .eq('id', orderId);
  }

  @override
  Future<void> updateMedicationOrderStatus(
    String orderId,
    MedicationOrderStatus status, {
    String? clinicianName,
    String? clinicianId,
    String? reason,
    String? planId,
  }) async {
    final now = AppDateTimeUtils.toUtcIsoRequired(DateTime.now());
    final data = <String, dynamic>{
      'status': status.name,
      'updated_at': now,
    };
    if (status == MedicationOrderStatus.discontinued ||
        status == MedicationOrderStatus.completed) {
      data['stop_at'] = now;
      data['discontinued_at'] = now;
      if (clinicianName != null && clinicianName.isNotEmpty) {
        data['discontinued_by'] = clinicianName;
      }
      if (clinicianId != null && clinicianId.isNotEmpty) {
        data['discontinued_by_id'] = clinicianId;
      }
      if (reason != null && reason.isNotEmpty) {
        data['discontinue_reason'] = reason;
      }
    } else if (status == MedicationOrderStatus.onHold && reason != null && reason.isNotEmpty) {
      data['discontinue_reason'] = reason;
    }
    if (planId != null && planId.isNotEmpty) {
      data['plan_id'] = planId;
    }
    await _db.from('medication_orders').update(data).eq('id', orderId);
  }

  @override
  Future<String> modifyMedicationOrder({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
  }) async {
    final row = _toRow(newOrder.toMap(), overrides: _medOrderToRow, drop: {'id'});
    final result = await _db.rpc('modify_medication_order', params: {
      'p_original_order_id': originalOrderId,
      'p_new_order': row,
      'p_effective_date': AppDateTimeUtils.toUtcIsoRequired(effectiveDate),
    });
    return result as String;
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
    final newOrderRow = _toRow(newOrder.toMap(), overrides: _medOrderToRow, drop: {'id'});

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
    final occurrences = MedicationSchedulerService.calculateDoseOccurrences(previewOrder);
    final occurrenceRows = occurrences
        .map((o) => _toRow(o.toMap(), drop: {'id', 'medicationOrderId'}))
        .toList();

    final result = await _db.rpc('modify_medication_order_atomic', params: {
      'p_original_order_id': originalOrderId,
      'p_new_order': newOrderRow,
      'p_effective_date': AppDateTimeUtils.toUtcIsoRequired(effectiveDate),
      'p_adjustment_reason': adjustmentReason,
      'p_prescribing_clinician': 'Clinician',
      'p_changes': changes,
      'p_new_occurrences': occurrenceRows,
      'p_prescribing_clinician_id': null,
    });
    return result as String;
  }

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForEncounterStream(
      String encounterId) {
    return _db
        .from('medication_administration')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map((r) => MedicationAdministrationRecord.fromMap(_toModelMap(r),
                  docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForPatientStream(
      String patientId) {
    return _db
        .from('medication_administration')
        .stream(primaryKey: ['id'])
        .eq('patient_id', patientId)
        .map((rows) {
          final list = rows
              .map((r) => MedicationAdministrationRecord.fromMap(_toModelMap(r),
                  docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return list;
        });
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  @override
  Future<String> recordMedicationAdministration(MedicationAdministrationRecord record) async {
    final validDoseOccurrenceId = record.doseOccurrenceId != null &&
            _uuidRegex.hasMatch(record.doseOccurrenceId!)
        ? record.doseOccurrenceId
        : null;

    // No copyWith on this model (matches the Firebase implementation, which
    // also constructs a fresh instance field-by-field here).
    final newRecord = MedicationAdministrationRecord(
      id: record.id,
      medicationOrderId: record.medicationOrderId,
      doseOccurrenceId: validDoseOccurrenceId,
      medicationName: record.medicationName,
      patientId: record.patientId,
      encounterId: record.encounterId,
      scheduledTime: record.scheduledTime,
      administeredTime: record.administeredTime ?? DateTime.now(),
      administeredById: record.administeredById,
      witnessId: record.witnessId,
      doseGiven: record.doseGiven,
      administeredDoseUnit: record.administeredDoseUnit,
      routeUsed: record.routeUsed,
      status: record.status,
      reasonNotGiven: record.reasonNotGiven,
      notes: record.notes,
      createdAt: DateTime.now(),
    );
    final row = _toRow(newRecord.toMap(), drop: {'id'});
    final inserted =
        await _db.from('medication_administration').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncounterStream(String encounterId) {
    return _db
        .from('medication_occurrences')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .map((rows) {
          final list = rows
              .map((r) => DoseOccurrence.fromMap(_toModelMap(r), docId: r['id'] as String))
              .toList();
          list.sort((a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime));
          return list;
        });
  }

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
    final rows = occurrences.map((o) => _toRow(o.toMap(), drop: {'id'})).toList();
    await _db
        .from('medication_occurrences')
        .upsert(rows, onConflict: 'medication_order_id,scheduled_date_time');
  }

  @override
  Future<void> amendMedicationAdministration(
    String adminId, {
    required String newStatus,
    required String reason,
    String? clinicianName,
    String? clinicianId,
  }) async {
    final row = await _db
        .from('medication_administration')
        .select('status')
        .eq('id', adminId)
        .maybeSingle();
    final previousStatus = row?['status'] as String?;
    final data = <String, dynamic>{
      'status': newStatus,
      'is_amended': true,
      if (clinicianId != null && clinicianId.isNotEmpty) 'amended_by_id': clinicianId,
      'amendment_reason': reason,
      'amended_at': AppDateTimeUtils.toUtcIsoRequired(DateTime.now()),
      if (previousStatus != null) 'previous_status': previousStatus,
    };
    await _db.from('medication_administration').update(data).eq('id', adminId);
  }

  @override
  Future<String> logMedicationOrderAction(MedicationOrderActionLog actionLog) async {
    final row = _toRow(actionLog.toMap(), drop: {'id'});
    final inserted =
        await _db.from('medication_order_actions').insert(row).select('id').single();
    return inserted['id'] as String;
  }

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsStream(
      String medicationOrderId) {
    return _db
        .from('medication_order_actions')
        .stream(primaryKey: ['id'])
        .eq('medication_order_id', medicationOrderId)
        .map((rows) {
          final list = rows
              .map((r) =>
                  MedicationOrderActionLog.fromMap(_toModelMap(r), docId: r['id'] as String))
              .toList();
          list.sort((a, b) => b.performedAt.compareTo(a.performedAt));
          return list;
        });
  }

  // ===========================================================================
  // Fluid balance records
  // ===========================================================================

  @override
  Stream<List<FluidRecord>> getFluidRecordsForEncounterStream(String encounterId) {
    return _db
        .from('fluid_records')
        .stream(primaryKey: ['id'])
        .eq('encounter_id', encounterId)
        .order('timestamp', ascending: false)
        .map((rows) => rows
            .map((r) => FluidRecord.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<String> addFluidRecord(FluidRecord record) async {
    final row = _toRow(record.toMap(), drop: {'id'});
    final inserted = await _db.from('fluid_records').insert(row).select('id').single();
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
    return _db
        .from('departments')
        .stream(primaryKey: ['id'])
        .order('sort_order', ascending: true)
        .map((rows) => rows
            .map((r) => Department.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<String> addDepartment(Department department) async {
    final row = _toRow(department.toMap(), drop: {'id'});
    final inserted =
        await _db.from('departments').insert(row).select('id').single();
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
    return _db
        .from('shift_types')
        .stream(primaryKey: ['id'])
        .order('sort_order', ascending: true)
        .map((rows) => rows
            .map((r) => ShiftType.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Stream<List<DutyRole>> getDutyRolesStream() {
    return _db
        .from('duty_roles')
        .stream(primaryKey: ['id'])
        .order('name', ascending: true)
        .map((rows) => rows
            .map((r) => DutyRole.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<String> addDutyRole(DutyRole role) async {
    final row = _toRow(role.toMap(), drop: {'id'});
    final inserted =
        await _db.from('duty_roles').insert(row).select('id').single();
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
    final user =
        Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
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

    await _db.from(table).update({
      'is_active': false,
      'history': [...existing, audit.toMap()],
    }).eq('id', id);
  }

  @override
  Stream<List<DepartmentRole>> getDepartmentRolesStream() {
    return _db
        .from('department_roles')
        .stream(primaryKey: ['id'])
        .order('sort_order', ascending: true)
        .map((rows) => rows
            .map((r) =>
                DepartmentRole.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<String> addDepartmentRole(DepartmentRole template) async {
    final row = _toRow(template.toMap(), drop: {'id'});
    final inserted =
        await _db.from('department_roles').insert(row).select('id').single();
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
      stream = stream.gte('shift_date', AppDateTimeUtils.toDateOnlyIsoRequired(from));
    }
    return stream.order('starts_at', ascending: false).map((rows) {
      final shifts = rows
          .map((r) => DutyShift.fromMap(_toModelMap(r), docId: r['id'] as String))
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
    final row = await _db.from('shifts').select().eq('id', shiftId).maybeSingle();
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
        .map((rows) => rows
            .map((r) =>
                ShiftDepartment.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<String> addShiftDepartment(ShiftDepartment shiftDepartment) async {
    final row = _toRow(shiftDepartment.toMap(), drop: {'id'});
    final inserted =
        await _db.from('shift_departments').insert(row).select('id').single();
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
        .map((rows) => rows
            .map((r) =>
                ShiftAssignment.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<String> addShiftAssignment(ShiftAssignment assignment) async {
    final row = _assignmentRow(assignment);
    final inserted =
        await _db.from('shift_assignments').insert(row).select('id').single();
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
  Future<void> deleteShiftAssignment(String assignmentId, {String? reason}) async {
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
        .map((rows) => rows
            .map((r) =>
                ShiftAssignment.fromMap(_toModelMap(r), docId: r['id'] as String))
            .toList());
  }

  @override
  Future<List<StaffConflict>> findStaffConflicts({
    required String staffId,
    required DateTime startsAt,
    required DateTime endsAt,
    String? excludeShiftId,
  }) async {
    final rows = await _db.rpc('roster_staff_conflicts', params: {
      'p_staff_id': staffId,
      'p_starts_at': startsAt.toUtc().toIso8601String(),
      'p_ends_at': endsAt.toUtc().toIso8601String(),
      'p_exclude_shift': excludeShiftId,
    });
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((r) => StaffConflict.fromRpc(
              Map<String, dynamic>.from(r),
              staffId: staffId,
            ))
        .toList();
  }

  @override
  Future<List<UserProfile>> getEligibleStaff(String dutyRoleId) async {
    final rows = await _db
        .rpc('roster_eligible_staff', params: {'p_duty_role_id': dutyRoleId});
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
    final rows =
        await query.order('changed_at', ascending: false).limit(limit);
    return (rows as List)
        .map((r) => ShiftAssignmentHistoryEntry.fromMap(
              _toModelMap(Map<String, dynamic>.from(r as Map)),
              docId: r['id'] as String,
            ))
        .toList();
  }
}
