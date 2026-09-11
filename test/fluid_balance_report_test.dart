import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/fluid_integration.dart';
import 'package:icrc_fieldhospital/data/models/fluid_record.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/charts/fluid_balance_report_dialog.dart';

final _dayStart = DateTime(2026, 9, 11, 7);
final _now = DateTime(2026, 9, 11, 13, 30);

FluidRecord _rec(
  DateTime at,
  double ml,
  FluidCategory category, {
  FluidDirection direction = FluidDirection.input,
  String? fluidClass,
  FluidRecordStatus status = FluidRecordStatus.active,
  FluidRecordSource source = FluidRecordSource.manual,
}) =>
    FluidRecord(
      id: 'f${at.millisecondsSinceEpoch}${category.name}$ml',
      patientId: 'p',
      encounterId: 'e',
      timestamp: at,
      direction: direction,
      category: category,
      volume: ml,
      fluidClass: fluidClass,
      status: status,
      source: source,
    );

List<FluidRecord> _records() => [
      // Earlier in the stay: +600 brought forward.
      _rec(DateTime(2026, 9, 10, 20), 1000, FluidCategory.ivFluid, fluidClass: 'crystalloidIsotonic'),
      _rec(DateTime(2026, 9, 10, 22), 400, FluidCategory.urine, direction: FluidDirection.output),
      // The day.
      _rec(DateTime(2026, 9, 11, 8, 15), 500, FluidCategory.ivFluid, fluidClass: 'crystalloidIsotonic'),
      _rec(DateTime(2026, 9, 11, 9), 150, FluidCategory.urine, direction: FluidDirection.output),
      _rec(DateTime(2026, 9, 11, 9, 40), 250, FluidCategory.ivFluid, source: FluidRecordSource.theatre),
      _rec(DateTime(2026, 9, 11, 9, 40), 400, FluidCategory.other,
          direction: FluidDirection.output, source: FluidRecordSource.theatre),
      _rec(DateTime(2026, 9, 11, 10, 5), 300, FluidCategory.bloodProduct, fluidClass: 'bloodComponent'),
      _rec(DateTime(2026, 9, 11, 10, 30), 200, FluidCategory.oral),
      _rec(DateTime(2026, 9, 11, 11, 59), 100, FluidCategory.nasogastric, direction: FluidDirection.output),
      _rec(DateTime(2026, 9, 11, 11), 999, FluidCategory.oral, status: FluidRecordStatus.cancelled),
      // The next day.
      _rec(DateTime(2026, 9, 12, 7), 800, FluidCategory.oral),
    ];

void main() {
  test('a charting day starts at the chosen hour', () {
    expect(FluidBalanceReport.chartDayStart(DateTime(2026, 9, 11, 6, 30)), DateTime(2026, 9, 10, 7));
    expect(FluidBalanceReport.chartDayStart(DateTime(2026, 9, 11, 7)), DateTime(2026, 9, 11, 7));
    expect(FluidBalanceReport.chartDayStart(DateTime(2026, 9, 11, 23)), DateTime(2026, 9, 11, 7));
    expect(FluidBalanceReport.chartDayStart(DateTime(2026, 9, 11, 23), startHour: 0), DateTime(2026, 9, 11));
  });

  test('the day hour by hour, by group, with what the stay brought forward', () {
    final r = FluidBalanceReport.build(_records(), dayStart: _dayStart, weightKg: 70, now: _now);
    expect(r.dayEnd, DateTime(2026, 9, 12, 7));
    expect(r.hours, hasLength(24));
    expect(r.entries, 7);

    expect(r.hours[1].input, {HourlyIn.iv: 500});
    expect(r.hours[2].input, {HourlyIn.iv: 250});
    expect(r.hours[2].output, {HourlyOut.urine: 150, HourlyOut.other: 400});
    expect(r.hours[3].input, {HourlyIn.blood: 300, HourlyIn.enteral: 200});
    expect(r.hours[4].output, {HourlyOut.gi: 100});
    expect(r.hours[4].running, 600);
    expect(r.hours[6].isFuture, isFalse);
    expect(r.hours[7].isFuture, isTrue);

    expect(r.inputTotals, {
      FluidInputGroup.crystalloid: 500,
      FluidInputGroup.ivUnclassified: 250,
      FluidInputGroup.blood: 300,
      FluidInputGroup.oral: 200,
    });
    expect(r.outputTotals, {
      FluidCategory.urine: 150,
      FluidCategory.other: 400,
      FluidCategory.nasogastric: 100,
    });
    expect(r.totalIn, 1250);
    expect(r.totalOut, 650);
    expect(r.net, 600);
    expect(r.broughtForward, 600);
    expect(r.carriedForward, 1200);
    expect(r.urineMlPerKgPerHr, closeTo(150 / 70 / 6.5, 1e-9));
    expect(r.overloadPercent, closeTo(1200 / 700, 1e-9));
  });

  testWidgets('the report dialog shows the day, steps back a day, and copies the text', (tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final patient = Patient(
      id: 'p',
      name: 'Amina Yusuf',
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: 'N-1',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FluidBalanceReportDialog(patient: patient, records: _records(), weightKg: 70, now: _now),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('FLUID BALANCE CHART'), findsOneWidget);
    expect(find.textContaining('Fri 11 Sep 07:00'), findsWidgets);
    expect(find.text('+600 mL'), findsWidgets);
    expect(find.text('IV fluid, type not recorded'), findsOneWidget);
    expect(tester.widget<IconButton>(find.byKey(const Key('report-next-day'))).onPressed, isNull,
        reason: 'the day after has not started');

    await tester.tap(find.byKey(const Key('report-copy')));
    await tester.pumpAndSettle();
    expect(copied, contains('Balance for the period: +600 mL'));
    expect(copied, contains('Brought forward: +600 mL'));
    expect(copied, contains('Crystalloid: 500 mL'));

    await tester.tap(find.byKey(const Key('report-prev-day')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Thu 10 Sep 07:00'), findsWidgets);
    expect(find.text('+600 mL'), findsWidgets, reason: 'the day before balanced +600');
  });
}
