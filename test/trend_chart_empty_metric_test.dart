// A trend chart whose chosen metric has no data still shows the metric
// buttons, so the way back to a metric that has data is never lost; and a
// blood pressure with one number is left out rather than breaking the chart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/anthropometric_measurement.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/ui/widgets/anthropometric_trend_chart.dart';
import 'package:icrc_fieldhospital/ui/widgets/vitals_trend_chart.dart';

VitalEntry _vital(int hour, {int? heartRate, String? bloodPressure}) => VitalEntry(
      id: 'v$hour',
      patientId: 'p1',
      encounterId: 'e1',
      timestamp: DateTime(2026, 10, 8, hour),
      heartRate: heartRate,
      bloodPressure: bloodPressure,
    );

Future<void> _pump(WidgetTester tester, Widget chart) => tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: chart))),
    );

void main() {
  testWidgets('vitals: a metric with no data keeps the buttons to leave it', (tester) async {
    await _pump(
      tester,
      VitalsTrendChart(vitals: [_vital(8, heartRate: 80), _vital(9, heartRate: 92)]),
    );

    await tester.ensureVisible(find.text('Pain Score (0-10)'));
    await tester.tap(find.text('Pain Score (0-10)'));
    await tester.pump();
    expect(find.text('No Pain Score (0-10) data logged yet.'), findsOneWidget);
    expect(find.text('Heart Rate (bpm)'), findsOneWidget);

    await tester.ensureVisible(find.text('Heart Rate (bpm)'));
    await tester.tap(find.text('Heart Rate (bpm)'));
    await tester.pump();
    expect(find.text('No Heart Rate (bpm) data logged yet.'), findsNothing);
  });

  testWidgets('vitals: a blood pressure with one number is left out, not a crash', (tester) async {
    await _pump(
      tester,
      VitalsTrendChart(
        vitals: [_vital(8, bloodPressure: '120/'), _vital(9, bloodPressure: '118/76')],
        initialMetric: VitalMetricType.bloodPressure,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('No Blood Pressure (mmHg) data logged yet.'), findsNothing);

    await _pump(
      tester,
      VitalsTrendChart(
        vitals: [_vital(10, bloodPressure: '120/')],
        initialMetric: VitalMetricType.bloodPressure,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('No Blood Pressure (mmHg) data logged yet.'), findsOneWidget);
  });

  testWidgets('growth: no height still offers the way back to weight', (tester) async {
    await _pump(
      tester,
      AnthropometricTrendChart(
        measurements: [
          AnthropometricMeasurement(id: 'm1', patientId: 'p1', timestamp: DateTime(2026, 10, 1), weight: 60),
          AnthropometricMeasurement(id: 'm2', patientId: 'p1', timestamp: DateTime(2026, 10, 8), weight: 61),
        ],
      ),
    );

    await tester.tap(find.text('BMI (kg/m²)'));
    await tester.pump();
    expect(find.text('No BMI (kg/m²) data logged yet.'), findsOneWidget);

    await tester.tap(find.text('Weight (kg)'));
    await tester.pump();
    expect(find.text('No BMI (kg/m²) data logged yet.'), findsNothing);
  });
}
