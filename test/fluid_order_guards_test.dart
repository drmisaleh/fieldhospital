import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';

void main() {
  test("the burn preset finds Ringer's by its short name", () {
    final p = FluidFormulary.byName("Ringer's Lactate");
    expect(p, isNotNull);
    expect(p!.name, contains("Ringer's Lactate"));
    expect(FluidFormulary.byName('no such fluid'), isNull);
  });

  test('a zero weight blocks a weight-based order like a missing one', () {
    final now = DateTime(2026, 9, 24, 12);
    const draft = FluidOrderDraft(
      purpose: FluidPurpose.deficit,
      weightKg: 0,
      deficitPercent: 5,
      deficitHours: 24,
    );
    final warnings = FluidSafety.check(draft, now: now);
    expect(warnings.where((w) => w.blocks && w.message.contains('weight')), isNotEmpty);
  });
}
