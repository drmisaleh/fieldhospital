import 'package:intl/intl.dart';

import 'medication_models.dart';

// The prescription sheet a patient takes away: each medicine, how to take
// it in words, for how long, and where it comes from. Built from the
// prescriptions (MedicationOrderKind.prescription); pure, so the printout
// and its tests share it.

/// One medicine on the sheet.
class PrescriptionSheetItem {
  /// "Amoxicillin 500 mg capsule".
  final String medicine;

  /// "500 mg by mouth, every 8 hours".
  final String howToTake;

  /// "For 7 days (until 21 Sep)"; empty when the course says nothing.
  final String course;

  /// "From the hospital pharmacy", or "Fill at a pharmacy outside the hospital".
  final String supply;

  final String? instructions;

  const PrescriptionSheetItem({
    required this.medicine,
    required this.howToTake,
    required this.course,
    required this.supply,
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

  /// Where the medicine comes from; [supplied] is what the pharmacy gave,
  /// e.g. "21 capsule".
  static String supplyOf(MedicationOrder o, String? supplied) {
    if (o.supplySource == PrescriptionSupply.outside) return 'Fill at a pharmacy outside the hospital';
    return supplied == null ? 'From the hospital pharmacy' : 'Given by the hospital pharmacy: $supplied';
  }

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
            course: courseOf(o),
            supply: supplyOf(o, supplied[o.id]),
            instructions: o.instructions == null || o.instructions!.trim().isEmpty ? null : o.instructions!.trim(),
          ),
      ],
    );
  }

  /// "Printed 14 Sep 2026 12:00 by Dr Salah".
  String get printedLine =>
      'Printed ${DateFormat('d MMM yyyy HH:mm').format(printedAt)}${printedBy == null ? '' : ' by $printedBy'}';

  /// The sheet as plain text.
  String get text => [
        'Prescription',
        patientName,
        if (patientDetails.isNotEmpty) patientDetails,
        if (visit.isNotEmpty) visit,
        printedLine,
        '',
        if (items.isEmpty) 'No medicines are prescribed.',
        for (var i = 0; i < items.length; i++) ...[
          '${i + 1}. ${items[i].medicine}',
          '   ${items[i].howToTake}',
          if (items[i].course.isNotEmpty) '   ${items[i].course}',
          '   ${items[i].supply}',
          if (items[i].instructions != null) '   ${items[i].instructions}',
        ],
      ].join('\n');
}
