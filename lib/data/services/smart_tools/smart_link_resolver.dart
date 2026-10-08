import '../../models/lab_models.dart';
import '../../models/patient.dart';
import '../../models/patient_allergy.dart';
import '../../models/vital_entry.dart';
import 'smart_link_tables.dart';

/// Context provided to [SmartLinkResolver] to dynamically interpolate live
/// patient and encounter data into templates.
class SmartLinkContext {
  final Patient? patient;
  final VitalEntry? latestVitals;

  /// Observations over time, for @VITALS_TABLE@.
  ///
  /// Separate from [latestVitals] because a trend is the point of a table: one
  /// reading is a sentence, several are a chart.
  final List<VitalEntry> recentVitals;

  /// Reported results, for @LABS_TABLE@.
  final List<LabResult> recentLabs;
  final String? triageCategory;
  final String? chiefComplaint;
  final List<String> allergies;

  /// The structured allergy record, when the host has it. What
  /// @ALLERGIES@ says, ahead of [allergies] and the patient's summary text.
  final PatientAllergyProfile? allergyProfile;
  final List<String> activeMedications;
  final String? clinicianName;
  final DateTime? now;

  const SmartLinkContext({
    this.patient,
    this.latestVitals,
    this.recentVitals = const [],
    this.recentLabs = const [],
    this.triageCategory,
    this.chiefComplaint,
    this.allergies = const [],
    this.allergyProfile,
    this.activeMedications = const [],
    this.clinicianName,
    this.now,
  });

  /// Formats all available vitals into a concise single-line or multi-line summary.
  String formatVitalsSummary() {
    final v = latestVitals;
    if (v == null) return 'No vitals recorded';

    final parts = <String>[];
    if (v.bloodPressure != null && v.bloodPressure!.isNotEmpty) {
      parts.add('BP: ${v.bloodPressure} mmHg');
    }
    if (v.heartRate != null) {
      parts.add('HR: ${v.heartRate} bpm');
    }
    if (v.respiratoryRate != null) {
      parts.add('RR: ${v.respiratoryRate}/min');
    }
    if (v.spo2 != null) {
      parts.add('SpO2: ${v.spo2}%');
    }
    if (v.temperature != null) {
      parts.add('Temp: ${v.temperature!.toStringAsFixed(1)}°C');
    }
    if (v.painLevel != null) {
      parts.add('Pain: ${v.painLevel}/10');
    }
    if (v.bloodGlucoseLevel != null) {
      parts.add('Glucose: ${v.bloodGlucoseLevel} mg/dL');
    }
    if (v.consciousLevel != null && v.consciousLevel!.isNotEmpty) {
      parts.add('AVPU: ${v.consciousLevel}');
    }

    return parts.isEmpty ? 'Vitals pending' : parts.join(' | ');
  }
}

/// Dynamic token interpolation engine (§SmartLinks).
///
/// Converts `@TOKEN@` tokens (e.g. `@NAME@`, `@VITALS@`, `@AGE@`) into current
/// live clinical data without manual copying and pasting.
abstract final class SmartLinkResolver {
  static final RegExp _tokenRegex = RegExp(r'@([A-Z0-9_]+)@');

  /// Interpolates all recognized `@TOKEN@` strings in [template] using [context].
  static String resolve(String template, SmartLinkContext context) {
    if (!template.contains('@')) return template;

    final currentTime = context.now ?? DateTime.now();

    return template.replaceAllMapped(_tokenRegex, (match) {
      final token = match.group(1);
      switch (token) {
        case 'NAME':
          final p = context.patient;
          if (p == null) return 'Patient';
          if (p.isUnidentified) {
            return p.unidentifiedLabel ?? 'Unidentified Casualty';
          }
          return p.name.isEmpty ? 'Unknown Name' : p.name;

        case 'MRN':
          final p = context.patient;
          if (p == null) return 'MRN unknown';
          return MedicalRecordNumber.value(p.mrn);

        case 'AGE':
          final p = context.patient;
          if (p == null) return 'Age unknown';
          return p.ageString;

        case 'GENDER':
          final p = context.patient;
          if (p == null) return 'Gender unknown';
          return p.gender.displayName;

        case 'DOB':
          final p = context.patient;
          if (p == null) return 'DOB unknown';
          final d = p.dateOfBirth;
          final formatted =
              '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
          return p.dobIsEstimated ? '~$formatted (est.)' : formatted;

        case 'BLOOD_GROUP':
          final bg = context.patient?.bloodGroup;
          return (bg != null && bg.isNotEmpty) ? bg : 'Unknown';

        case 'ALLERGIES':
          if (context.allergyProfile != null) {
            return context.allergyProfile!.noteText;
          }
          final pAllergies = context.patient?.allergies;
          if (context.allergies.isNotEmpty) {
            return context.allergies.join(', ');
          }
          if (pAllergies != null && pAllergies.trim().isNotEmpty) {
            return pAllergies.trim();
          }
          // Nothing recorded is not NKDA: a note that says so when nobody
          // asked is a note someone will prescribe from.
          return 'Allergy status not recorded';

        case 'MEDS':
        case 'MEDICATIONS':
          if (context.activeMedications.isNotEmpty) {
            return context.activeMedications.join('; ');
          }
          return 'No active medications';

        case 'VITALS':
          return context.formatVitalsSummary();

        // The table tokens exist so that observations and results reach the
        // narrative from the systems that hold them rather than through
        // somebody retyping them into a grid.
        case 'VITALS_TABLE':
          return context.formatVitalsTable();

        case 'LABS_TABLE':
          return context.formatLabsTable();

        case 'BMP_FISHBONE':
        case 'FISHBONE_BMP':
          return context.formatFishboneBmp();

        case 'CBC_FISHBONE':
        case 'FISHBONE_CBC':
          return context.formatFishboneCbc();

        case 'BP':
          return context.latestVitals?.bloodPressure ?? 'BP pending';

        case 'HR':
          final hr = context.latestVitals?.heartRate;
          return hr != null ? '$hr bpm' : 'HR pending';

        case 'RR':
          final rr = context.latestVitals?.respiratoryRate;
          return rr != null ? '$rr/min' : 'RR pending';

        case 'SPO2':
          final spo2 = context.latestVitals?.spo2;
          return spo2 != null ? '$spo2%' : 'SpO2 pending';

        case 'TEMP':
          final t = context.latestVitals?.temperature;
          return t != null ? '${t.toStringAsFixed(1)}°C' : 'Temp pending';

        case 'TRIAGE':
          return context.triageCategory ?? 'Standard';

        case 'CHIEF_COMPLAINT':
          return (context.chiefComplaint != null &&
                  context.chiefComplaint!.trim().isNotEmpty)
              ? context.chiefComplaint!.trim()
              : 'As reported';

        case 'DATE':
          return '${currentTime.year}-${currentTime.month.toString().padLeft(2, '0')}-${currentTime.day.toString().padLeft(2, '0')}';

        case 'TIME':
          return '${currentTime.hour.toString().padLeft(2, '0')}:${currentTime.minute.toString().padLeft(2, '0')}';

        case 'CLINICIAN':
          return context.clinicianName ?? 'Attending Clinician';

        default:
          // Preserve unrecognized tokens so user or subsequent filters can see them
          return match.group(0)!;
      }
    });
  }
}
