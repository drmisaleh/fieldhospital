import '../models/clinical_action_models.dart';
import '../models/surgical_dossier_models.dart';
import '../models/operation_theater.dart';
import '../services/database_service.dart';

class SurgeryRepository {
  final DatabaseService _db;

  SurgeryRepository(this._db);

  Stream<List<SurgeryActionOrder>> getSurgicalQueue() {
    return _db.getSurgicalQueueStream();
  }

  Future<String> scheduleSurgery(SurgeryActionOrder surgeryRecord) {
    return _db.addSurgicalRecord(surgeryRecord);
  }

  Future<void> updateSurgery(SurgeryActionOrder surgeryRecord) {
    return _db.updateSurgicalRecord(surgeryRecord);
  }

  Future<void> updateAnesthesiaRecord(
    String surgeryId,
    AnesthesiaRecord record,
  ) {
    return _db.updateSurgeryAnesthesia(surgeryId, record);
  }

  Future<void> updateNursingRecord(
    String surgeryId,
    NursingRecord record,
  ) {
    return _db.updateSurgeryNursing(surgeryId, record);
  }

  Future<void> updateOperativeReport(
    String surgeryId,
    OperativeReport report,
  ) {
    return _db.updateSurgeryOpReport(surgeryId, report);
  }

  Stream<List<SurgicalProcedure>> getSurgeryProcedures(String surgeryId) {
    return _db.getSurgeryProceduresStream(surgeryId);
  }

  Stream<List<SurgicalProcedure>> getEncounterProcedures(String encounterId) {
    return _db.getEncounterProceduresStream(encounterId);
  }

  Future<String> addProcedure(SurgicalProcedure procedure) {
    return _db.addSurgeryProcedure(procedure);
  }

  Future<void> updateProcedure(SurgicalProcedure procedure) {
    return _db.updateSurgeryProcedure(procedure);
  }

  Future<void> deleteProcedure(String procedureId) {
    return _db.deleteSurgeryProcedure(procedureId);
  }

  Stream<List<OperationTheater>> getOTsStream() {
    return _db.getOTsStream();
  }

  Future<String> addOT(OperationTheater ot) {
    return _db.addOT(ot);
  }

  Future<void> updateOT(OperationTheater ot) {
    return _db.updateOT(ot);
  }

  Future<void> deleteOT(String otId) {
    return _db.deleteOT(otId);
  }

  // --- Surgical Case Dossier Methods ---

  Stream<WhoSurgicalChecklist?> getWhoChecklist(String surgeryId) {
    return _db.getWhoChecklistStream(surgeryId);
  }

  Future<void> saveWhoChecklist(WhoSurgicalChecklist checklist) {
    return _db.saveWhoChecklist(checklist);
  }

  Stream<SurgicalAnesthesiaRecord?> getSurgicalAnesthesiaRecord(
    String surgeryId,
  ) {
    return _db.getSurgicalAnesthesiaRecordStream(surgeryId);
  }

  Future<void> saveSurgicalAnesthesiaRecord(SurgicalAnesthesiaRecord record) {
    return _db.saveSurgicalAnesthesiaRecord(record);
  }

  Stream<PerioperativeNurseRecord?> getPerioperativeNurseRecord(
    String surgeryId,
  ) {
    return _db.getPerioperativeNurseRecordStream(surgeryId);
  }

  Future<void> savePerioperativeNurseRecord(PerioperativeNurseRecord record) {
    return _db.savePerioperativeNurseRecord(record);
  }

  Stream<PacuRecoveryRecord?> getPacuRecoveryRecord(String surgeryId) {
    return _db.getPacuRecoveryRecordStream(surgeryId);
  }

  Future<void> savePacuRecoveryRecord(PacuRecoveryRecord record) {
    return _db.savePacuRecoveryRecord(record);
  }
}
