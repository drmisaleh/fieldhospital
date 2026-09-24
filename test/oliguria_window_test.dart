import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/fluid_integration.dart';
import 'package:icrc_fieldhospital/data/models/fluid_record.dart';

/// Low urine output is judged over six hours of charted urine, not over
/// six hours because some other record happens to be that old.
void main() {
  final now = DateTime(2026, 9, 24, 14);

  FluidRecord rec(String id, DateTime at, FluidDirection dir, FluidCategory cat, double ml) => FluidRecord(
    id: id,
    patientId: 'p1',
    encounterId: 'e1',
    timestamp: at,
    direction: dir,
    category: cat,
    volume: ml,
  );

  test('a catheter placed an hour ago is not six hours of output', () {
    final records = [
      rec('iv', now.subtract(const Duration(hours: 7)), FluidDirection.input, FluidCategory.ivFluid, 500),
      rec('u1', now.subtract(const Duration(hours: 1)), FluidDirection.output, FluidCategory.urine, 60),
    ];
    final alerts = FluidBalanceAlerts.of(records, weightKg: 70, now: now);
    expect(alerts.where((a) => a.message.contains('Urine output')), isEmpty);
  });

  test('six hours of charted urine that is low does alert', () {
    final records = [
      rec('u0', now.subtract(const Duration(hours: 7)), FluidDirection.output, FluidCategory.urine, 20),
      rec('u1', now.subtract(const Duration(hours: 3)), FluidDirection.output, FluidCategory.urine, 30),
      rec('u2', now.subtract(const Duration(hours: 1)), FluidDirection.output, FluidCategory.urine, 30),
    ];
    final alerts = FluidBalanceAlerts.of(records, weightKg: 70, now: now);
    expect(alerts.where((a) => a.message.contains('Urine output')), isNotEmpty);
  });
}
