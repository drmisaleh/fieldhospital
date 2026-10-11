import 'package:intl/intl.dart';

import 'medication_models.dart';
import 'patient_allergy.dart';
import 'prescription_sheet.dart';

// The paper an outpatient takes home, in English and Arabic: when to come
// back, their allergies, what was found, the medicines with how to take them,
// the tests ordered, and what they were told. Epic's After Visit Summary for
// a clinic whose patients have no portal: the paper is the portal. Pure, so
// the printout and its tests share it. Diagnoses, test names and the
// clinician's instructions stay as written; the fixed sentences and the
// medicines' directions are given in Arabic too. An Arabic line carries no
// Latin words (allergens, the clinic's name): the PDF sets a line right to
// left whole, which would print them backwards, so they are on the English
// line above it.

/// When the patient comes back.
sealed class VisitSummaryReturn {
  const VisitSummaryReturn();
}

/// A return visit is booked.
class VisitSummaryBooked extends VisitSummaryReturn {
  final DateTime at;
  final String? clinicName;
  final String? location;

  const VisitSummaryBooked(this.at, {this.clinicName, this.location});
}

/// Nothing is booked: come back if needed.
class VisitSummaryAsNeeded extends VisitSummaryReturn {
  const VisitSummaryAsNeeded();
}

class VisitSummarySheet {
  final String patientName;

  /// "Age 34 · Female · Visit 06.10.26.004"; may be empty.
  final String patientDetails;

  /// "Surgical OPD · Tue 6 Oct 2026 · Dr Amal Haddad".
  final String visitLine;

  /// The allergy line, in English and Arabic.
  final String allergies;
  final String allergiesAr;

  final List<String> diagnoses;
  final List<PrescriptionSheetItem> medicines;
  final List<String> tests;
  final String? instructions;

  /// Null before the visit is signed off and nothing is decided.
  final VisitSummaryReturn? nextVisit;

  final String? printedBy;
  final DateTime printedAt;

  const VisitSummarySheet({
    required this.patientName,
    this.patientDetails = '',
    this.visitLine = '',
    required this.allergies,
    this.allergiesAr = '',
    this.diagnoses = const [],
    this.medicines = const [],
    this.tests = const [],
    this.instructions,
    this.nextVisit,
    this.printedBy,
    required this.printedAt,
  });

  static const titleAr = 'ملخص الزيارة';
  static const nextVisitAr = 'الموعد القادم';
  static const allergiesTitleAr = 'الحساسية';
  static const diagnosesAr = 'التشخيص';
  static const medicinesAr = 'الأدوية';
  static const testsAr = 'الفحوصات المطلوبة';
  static const instructionsAr = 'التعليمات';
  static const asNeeded =
      'No return visit is booked. Come back if you are not getting better or you are worried.';
  static const asNeededAr =
      'لا يوجد موعد محدد. عد إلى العيادة إذا لم تتحسن أو شعرت بالقلق.';
  static const bringThis = 'Bring this paper and your medicines to your next visit.';
  static const bringThisAr = 'أحضر هذه الورقة وأدويتك معك في الموعد القادم.';

  static const _weekdaysAr = [
    'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد',
  ];

  /// The allergy line for a patient's [status] and the [entries] named.
  static (String, String) allergyLines(PatientAllergyStatus status, List<String> entries) {
    if (entries.isNotEmpty && status != PatientAllergyStatus.nkda) {
      return ('Allergic to: ${entries.join(', ')}', 'لديك حساسية من المواد المذكورة أعلاه.');
    }
    return switch (status) {
      PatientAllergyStatus.nkda => (
          'No known drug allergies',
          'لا توجد حساسية معروفة للأدوية',
        ),
      _ => (
          'Allergies not recorded. Tell every doctor, nurse and pharmacist about any allergy.',
          'لم تسجل الحساسية بعد. أخبر الطبيب والممرض والصيدلي عن أي حساسية.',
        ),
    };
  }

  static String _place(VisitSummaryBooked r) {
    final clinic = r.clinicName?.trim() ?? '';
    final location = r.location?.trim() ?? '';
    if (clinic.isEmpty) return '';
    return location.isEmpty ? clinic : '$clinic ($location)';
  }

  /// "Wednesday 7 Oct 2026 at 08:30, Surgical OPD (Block B)".
  static String returnLine(VisitSummaryBooked r) => [
        '${DateFormat('EEEE d MMM yyyy').format(r.at)} at ${DateFormat('HH:mm').format(r.at)}',
        if (_place(r).isNotEmpty) _place(r),
      ].join(', ');

  /// "الأربعاء 7 أكتوبر 2026 الساعة 08:30". The clinic is on the English
  /// line, in its own name.
  static String returnLineAr(VisitSummaryBooked r) =>
      '${_weekdaysAr[r.at.weekday - 1]} ${PrescriptionSheet.dateAr(r.at)} '
      'الساعة ${DateFormat('HH:mm').format(r.at)}';

  /// The sheet for a visit. [prescriptions] are filtered to take-home
  /// prescriptions as on the prescription sheet; blank [diagnoses] and
  /// [tests] are dropped, and repeats listed once.
  static VisitSummarySheet build({
    required String patientName,
    String patientDetails = '',
    String visitLine = '',
    required PatientAllergyStatus allergyStatus,
    List<String> allergyEntries = const [],
    Iterable<String> diagnoses = const [],
    Iterable<MedicationOrder> prescriptions = const [],
    Iterable<String> tests = const [],
    String? instructions,
    VisitSummaryReturn? nextVisit,
    String? printedBy,
    required DateTime printedAt,
  }) {
    final (allergies, allergiesAr) = allergyLines(allergyStatus, allergyEntries);
    List<String> distinct(Iterable<String> xs) =>
        {for (final x in xs) if (x.trim().isNotEmpty) x.trim()}.toList();
    return VisitSummarySheet(
      patientName: patientName,
      patientDetails: patientDetails,
      visitLine: visitLine,
      allergies: allergies,
      allergiesAr: allergiesAr,
      diagnoses: distinct(diagnoses),
      medicines: PrescriptionSheet.build(
        patientName: patientName,
        prescriptions: prescriptions,
        printedAt: printedAt,
      ).items,
      tests: distinct(tests),
      instructions: instructions?.trim().isEmpty ?? true ? null : instructions!.trim(),
      nextVisit: nextVisit,
      printedBy: printedBy,
      printedAt: printedAt,
    );
  }

  String get printedLine =>
      'Printed ${DateFormat('d MMM yyyy HH:mm').format(printedAt)}${printedBy == null ? '' : ' by $printedBy'}';

  /// The sheet as plain text, English then Arabic.
  String get text {
    final next = nextVisit;
    return [
      'Visit Summary / $titleAr',
      patientName,
      if (patientDetails.isNotEmpty) patientDetails,
      if (visitLine.isNotEmpty) visitLine,
      printedLine,
      if (next != null) ...[
        '',
        'Next visit / $nextVisitAr',
        ...switch (next) {
          VisitSummaryBooked() => [returnLine(next), returnLineAr(next)],
          VisitSummaryAsNeeded() => [asNeeded, asNeededAr],
        },
      ],
      '',
      'Allergies / $allergiesTitleAr',
      allergies,
      if (allergiesAr.isNotEmpty) allergiesAr,
      if (diagnoses.isNotEmpty) ...['', 'Diagnosis / $diagnosesAr', ...diagnoses],
      if (medicines.isNotEmpty) ...[
        '',
        'Medicines / $medicinesAr',
        for (var i = 0; i < medicines.length; i++) ...[
          '${i + 1}. ${medicines[i].medicine}',
          '   ${medicines[i].howToTake}',
          if (medicines[i].howToTakeAr.isNotEmpty) '   ${medicines[i].howToTakeAr}',
          if (medicines[i].course.isNotEmpty) '   ${medicines[i].course}',
          if (medicines[i].courseAr.isNotEmpty) '   ${medicines[i].courseAr}',
          '   ${medicines[i].supply}',
          if (medicines[i].instructions != null) '   ${medicines[i].instructions}',
        ],
      ],
      if (tests.isNotEmpty) ...['', 'Tests ordered / $testsAr', ...tests],
      if (instructions != null) ...['', 'Instructions / $instructionsAr', instructions!],
      '',
      bringThis,
      bringThisAr,
    ].join('\n');
  }
}
