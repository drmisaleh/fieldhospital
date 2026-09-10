import '../models/clinical_service.dart';

/// The follow-up encounter a disposition leaves behind: none, an OPD
/// appointment, an admission that starts now, or one booked for later.
///
/// executeEncounterDischarge runs again every time an ER visit's end-of-visit
/// form is re-saved, so it has to reconcile with the follow-up an earlier save
/// created rather than add another. [matches] is the test for "this is already
/// the right follow-up, update it in place".
enum FollowUpKind {
  none,
  opd,
  admission,
  scheduledAdmission;

  static FollowUpKind of(
    EncounterDisposition disposition, {
    required bool isImmediate,
  }) {
    switch (disposition) {
      case EncounterDisposition.scheduleOpd:
        return FollowUpKind.opd;
      case EncounterDisposition.inpatientAdmission:
        return isImmediate
            ? FollowUpKind.admission
            : FollowUpKind.scheduledAdmission;
      case EncounterDisposition.dischargeHome:
      case EncounterDisposition.internalTransfer:
      case EncounterDisposition.referToHospital:
      case EncounterDisposition.leftAgainstMedicalAdvice:
      case EncounterDisposition.deceased:
        return FollowUpKind.none;
    }
  }

  bool matches(ClinicalService followUp) {
    switch (this) {
      case FollowUpKind.none:
        return false;
      case FollowUpKind.opd:
        return followUp.type == ServiceType.opd;
      case FollowUpKind.admission:
        return followUp.type == ServiceType.admission &&
            followUp.isAdmissionScheduled != true;
      case FollowUpKind.scheduledAdmission:
        return followUp.type == ServiceType.admission &&
            followUp.isAdmissionScheduled == true;
    }
  }
}
