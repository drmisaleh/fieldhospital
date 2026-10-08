import 'package:intl/intl.dart';

import 'medication_models.dart';
import 'patient.dart';

// The prescription sheet a patient takes away, in English and Arabic: each
// medicine, how to take it in words, for how long, and where it comes from.
// Built from the prescriptions (MedicationOrderKind.prescription); pure, so
// the printout and its tests share it. The Arabic is built from the order's
// structured fields, not translated from the English, and leaves out short
// vowel marks, which print more reliably. Drug names stay as written.

/// One medicine on the sheet.
class PrescriptionSheetItem {
  /// "Amoxicillin 500 mg capsule".
  final String medicine;

  /// "500 mg by mouth, every 8 hours", and in Arabic.
  final String howToTake;
  final String howToTakeAr;

  /// "For 7 days (until 21 Sep)", and in Arabic; empty when the course says
  /// nothing.
  final String course;
  final String courseAr;

  /// "From the hospital pharmacy", or "Fill at a pharmacy outside the
  /// hospital", and in Arabic.
  final String supply;
  final String supplyAr;

  final String? instructions;

  const PrescriptionSheetItem({
    required this.medicine,
    required this.howToTake,
    this.howToTakeAr = '',
    required this.course,
    this.courseAr = '',
    required this.supply,
    this.supplyAr = '',
    this.instructions,
  });
}

/// A patient's prescription sheet.
class PrescriptionSheet {
  final String patientName;

  /// "Age 34", or whatever else identifies the patient; may be empty.
  final String patientDetails;

  /// "OPD Visit", "Ward 3 · Bed 12"; may be empty.
  final String visit;
  final String? printedBy;
  final DateTime printedAt;
  final List<PrescriptionSheetItem> items;

  const PrescriptionSheet({
    required this.patientName,
    this.patientDetails = '',
    this.visit = '',
    this.printedBy,
    required this.printedAt,
    this.items = const [],
  });

  /// "Prescription", in Arabic.
  static const titleAr = 'وصفة طبية';

  /// "No medicines are prescribed.", in Arabic.
  static const noneAr = 'لا توجد أدوية موصوفة';

  static const _routeWords = {
    'PO': 'by mouth',
    'IV': 'into a vein',
    'IM': 'into a muscle',
    'SC': 'under the skin',
    'Sublingual': 'under the tongue',
    'Inhalation': 'breathed in',
    'Topical': 'on the skin',
    'PR': 'into the rectum',
  };

  static const _routeWordsAr = {
    'PO': 'عن طريق الفم',
    'IV': 'في الوريد',
    'IM': 'في العضل',
    'SC': 'تحت الجلد',
    'Sublingual': 'تحت اللسان',
    'Inhalation': 'استنشاقا',
    'Topical': 'على الجلد',
    'PR': 'عن طريق الشرج',
  };

  /// Dose and dispensing units in Arabic; anything else stays as written.
  static const _unitWordsAr = {
    'mg': 'ملغ',
    'g': 'غ',
    'mcg': 'ميكروغرام',
    'mL': 'مل',
    'units': 'وحدة',
    'tablets': 'قرص',
    'tablet': 'قرص',
    'capsule': 'كبسولة',
    'puffs': 'بخة',
    'drops': 'قطرة',
    'ampoule': 'أمبولة',
    'vial': 'قارورة',
    'bottle': 'زجاجة',
    'sachet': 'كيس',
    'tube': 'أنبوب',
    'inhaler': 'بخاخ',
    'suppository': 'تحميلة',
  };

  static const _monthsAr = [
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
  ];

  static String _dateAr(DateTime d) => '${d.day} ${_monthsAr[d.month - 1]}';

  /// "21 سبتمبر 2026".
  static String dateAr(DateTime d) => '${_dateAr(d)} ${d.year}';
  static String _timesAr(int n) => n == 1 ? 'مرة واحدة يوميا' : (n == 2 ? 'مرتين يوميا' : '$n مرات يوميا');
  static String _hoursAr(int h) => h <= 10 ? 'كل $h ساعات' : 'كل $h ساعة';
  static String _daysAr(int n) => n == 1 ? 'يوم واحد' : (n == 2 ? 'يومين' : (n <= 10 ? '$n أيام' : '$n يوما'));
  static String _dosesAr(int n) => n == 1 ? 'جرعة واحدة' : (n == 2 ? 'جرعتين' : (n <= 10 ? '$n جرعات' : '$n جرعة'));

  /// "500 mg by mouth, every 8 hours": the dose, the route and the timing,
  /// in words a patient can follow.
  static String howToTake(MedicationOrder o) {
    final amount = '${o.dose} ${o.unit}'.trim();
    final route = _routeWords[o.route] ?? o.route;
    final s = o.schedule;
    String times(int n) => n == 1 ? 'once a day' : (n == 2 ? 'twice a day' : '$n times a day');
    final when = switch (s.kind) {
      ScheduleKind.prn => () {
          final reason = s.prnIndication?.trim() ?? '';
          return [
            'when needed',
            if (reason.isNotEmpty && reason.toLowerCase() != 'as needed') 'for ${reason.toLowerCase()}',
            if (s.maxDosesPer24h != null) 'no more than ${s.maxDosesPer24h} times a day',
          ].join(', ');
        }(),
      ScheduleKind.oneTime => 'once',
      ScheduleKind.fixedInterval => switch (s.intervalHours) {
          24 => 'once a day',
          12 => 'twice a day',
          null => o.frequency,
          final h => 'every $h hours',
        },
      ScheduleKind.daily => times(s.timesPerDay ?? 1),
      ScheduleKind.fixedTimes =>
        s.clockTimes == null || s.clockTimes!.isEmpty ? o.frequency : 'at ${s.clockTimes!.join(', ')}',
      ScheduleKind.weekly || ScheduleKind.continuous => o.frequency,
    };
    return '$amount $route, $when';
  }

  /// "500 ملغ عن طريق الفم، كل 8 ساعات". A PRN reason is the prescriber's
  /// own words, so it stays in the English line.
  static String howToTakeAr(MedicationOrder o) {
    final amount = '${o.dose} ${_unitWordsAr[o.unit] ?? o.unit}'.trim();
    final route = _routeWordsAr[o.route] ?? o.route;
    final s = o.schedule;
    final when = switch (s.kind) {
      ScheduleKind.prn => [
          'عند الحاجة',
          if (s.maxDosesPer24h != null) 'بحد أقصى ${_timesAr(s.maxDosesPer24h!)}',
        ].join('، '),
      ScheduleKind.oneTime => 'مرة واحدة',
      ScheduleKind.fixedInterval => switch (s.intervalHours) {
          24 => _timesAr(1),
          12 => _timesAr(2),
          null => o.frequency,
          final h => _hoursAr(h),
        },
      ScheduleKind.daily => _timesAr(s.timesPerDay ?? 1),
      ScheduleKind.fixedTimes =>
        s.clockTimes == null || s.clockTimes!.isEmpty ? o.frequency : 'الساعة ${s.clockTimes!.join('، ')}',
      ScheduleKind.weekly || ScheduleKind.continuous => o.frequency,
    };
    return '$amount $route، $when';
  }

  /// "For 7 days (until 21 Sep)".
  static String courseOf(MedicationOrder o) {
    final ends = o.prescriptionEndsAt;
    final until = ends == null ? '' : ' (until ${DateFormat('d MMM').format(ends)})';
    switch (o.course.kind) {
      case CourseKind.singleDose:
        return 'One dose';
      case CourseKind.untilDiscontinued:
        return 'Until told to stop';
      case CourseKind.endDate:
        return ends == null ? '' : 'Until ${DateFormat('d MMM').format(ends)}';
      case CourseKind.duration:
      case CourseKind.doseCount:
        final length = o.duration;
        return length == null ? '' : 'For $length$until';
    }
  }

  /// "لمدة 7 أيام (حتى 21 سبتمبر)".
  static String courseAr(MedicationOrder o) {
    final ends = o.prescriptionEndsAt;
    final until = ends == null ? '' : ' (حتى ${_dateAr(ends)})';
    switch (o.course.kind) {
      case CourseKind.singleDose:
        return 'جرعة واحدة';
      case CourseKind.untilDiscontinued:
        return 'حتى يطلب الطبيب التوقف';
      case CourseKind.endDate:
        return ends == null ? '' : 'حتى ${_dateAr(ends)}';
      case CourseKind.duration:
        final days = o.course.durationDays ?? 0;
        final hours = o.course.durationHours ?? 0;
        if (days > 0) return 'لمدة ${_daysAr(days)}$until';
        if (hours > 0) return 'لمدة $hours ساعة$until';
        return '';
      case CourseKind.doseCount:
        final count = o.course.maxDoseCount;
        return count == null ? '' : '${_dosesAr(count)}$until';
    }
  }

  /// Where the medicine comes from; [supplied] is what the pharmacy gave,
  /// e.g. "21 capsule".
  static String supplyOf(MedicationOrder o, String? supplied) {
    if (o.supplySource == PrescriptionSupply.outside) return 'Fill at a pharmacy outside the hospital';
    return supplied == null ? 'From the hospital pharmacy' : 'Given by the hospital pharmacy: $supplied';
  }

  /// "صرفت من صيدلية المستشفى: 21 كبسولة".
  static String supplyAr(MedicationOrder o, String? supplied) {
    if (o.supplySource == PrescriptionSupply.outside) return 'تصرف من صيدلية خارج المستشفى';
    if (supplied == null) return 'من صيدلية المستشفى';
    final m = RegExp(r'^(\S+)\s+(.+)$').firstMatch(supplied.trim());
    final amount = m == null ? supplied : '${m.group(1)} ${_unitWordsAr[m.group(2)] ?? m.group(2)}';
    return 'صرفت من صيدلية المستشفى: $amount';
  }

  /// The line under the patient's name: the record number first - the one
  /// the wristband and the chart carry, which a pharmacy elsewhere can
  /// quote back - then age. A patient whose number has not reached this
  /// device prints without one; no patient, no line.
  static String patientDetailsOf(Patient? patient) => patient == null
      ? ''
      : [if (patient.mrn != null) patient.mrnLabel, 'Age ${patient.ageString}'].join(' · ');

  /// The sheet for [prescriptions] (anything else is left off), by drug
  /// name. [supplied] maps an order's id to what the pharmacy gave for it.
  static PrescriptionSheet build({
    required String patientName,
    String patientDetails = '',
    String visit = '',
    String? printedBy,
    required Iterable<MedicationOrder> prescriptions,
    Map<String, String> supplied = const {},
    required DateTime printedAt,
  }) {
    final orders = prescriptions.where((o) => o.isPrescription).toList()
      ..sort((a, b) => a.medicationName.toLowerCase().compareTo(b.medicationName.toLowerCase()));
    return PrescriptionSheet(
      patientName: patientName,
      patientDetails: patientDetails,
      visit: visit,
      printedBy: printedBy,
      printedAt: printedAt,
      items: [
        for (final o in orders)
          PrescriptionSheetItem(
            medicine: [o.medicationName.trim(), if (o.formulation != null) o.formulation!.trim()].join(' '),
            howToTake: howToTake(o),
            howToTakeAr: howToTakeAr(o),
            course: courseOf(o),
            courseAr: courseAr(o),
            supply: supplyOf(o, supplied[o.id]),
            supplyAr: supplyAr(o, supplied[o.id]),
            instructions: o.instructions == null || o.instructions!.trim().isEmpty ? null : o.instructions!.trim(),
          ),
      ],
    );
  }

  /// "Printed 14 Sep 2026 12:00 by Dr Salah".
  String get printedLine =>
      'Printed ${DateFormat('d MMM yyyy HH:mm').format(printedAt)}${printedBy == null ? '' : ' by $printedBy'}';

  /// The sheet as plain text, English then Arabic for each line.
  String get text => [
        'Prescription / $titleAr',
        patientName,
        if (patientDetails.isNotEmpty) patientDetails,
        if (visit.isNotEmpty) visit,
        printedLine,
        '',
        if (items.isEmpty) ...['No medicines are prescribed.', noneAr],
        for (var i = 0; i < items.length; i++) ...[
          '${i + 1}. ${items[i].medicine}',
          '   ${items[i].howToTake}',
          if (items[i].howToTakeAr.isNotEmpty) '   ${items[i].howToTakeAr}',
          if (items[i].course.isNotEmpty) '   ${items[i].course}',
          if (items[i].courseAr.isNotEmpty) '   ${items[i].courseAr}',
          '   ${items[i].supply}',
          if (items[i].supplyAr.isNotEmpty) '   ${items[i].supplyAr}',
          if (items[i].instructions != null) '   ${items[i].instructions}',
        ],
      ].join('\n');
}
