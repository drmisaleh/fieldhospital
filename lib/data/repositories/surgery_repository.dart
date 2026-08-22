import '../models/clinical_action_models.dart';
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
}
