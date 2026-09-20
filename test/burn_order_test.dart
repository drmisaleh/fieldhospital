import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';

void main() {
  final burnTime = DateTime.utc(2026, 9, 20, 8);
  final now = burnTime.add(const Duration(hours: 2));

  FluidOrderDraft draft({
    double? weightKg = 70,
    double? tbsa = 30,
    DateTime? when,
    double? given,
    bool paediatric = false,
  }) =>
      FluidOrderDraft(
        purpose: FluidPurpose.burnResuscitation,
        product: FluidFormulary.forPurpose(FluidPurpose.burnResuscitation)
            .firstOrNull,
        weightKg: weightKg,
        tbsaPercent: tbsa,
        burnTime: when ?? burnTime,
        burnFluidGivenMl: given,
        burnPaediatric: paediatric,
      );

  group('the formulary offers the right fluid', () {
    test('only isotonic crystalloid', () {
      final offered =
          FluidFormulary.forPurpose(FluidPurpose.burnResuscitation);
      expect(offered, isNotEmpty);
      for (final p in offered) {
        expect(p.fluidClass, FluidClass.crystalloidIsotonic, reason: p.name);
      }
    });

    test('no dextrose or hypotonic fluid in the first 24 hours', () {
      final classes = FluidFormulary.forPurpose(FluidPurpose.burnResuscitation)
          .map((p) => p.fluidClass);
      expect(classes, isNot(contains(FluidClass.dextrose)));
      expect(classes, isNot(contains(FluidClass.crystalloidHypotonic)));
    });
  });

  group('the draft computes from Parkland', () {
    test('volume is the whole 24-hour requirement', () {
      expect(draft().effectiveVolumeMl, closeTo(4 * 70 * 30, 0.0001));
    });

    test('the rate follows the clock, not the order', () {
      // Two hours in: the first half is due over the remaining six.
      final r = draft().burnResuscitationAt(now);
      expect(r!.currentRateMlPerHr, closeTo(4200 / 6, 0.01));
    });

    test('the day volume is the formula total, not the rate times 24', () {
      // The rate changes when the second phase starts, so extrapolating it
      // would overstate the day.
      final d = draft();
      expect(d.dayVolumeMl, closeTo(8400, 0.0001));
    });

    test('is a continuous infusion', () {
      expect(draft().isContinuous, isTrue);
    });

    test('returns nothing when the formula is missing an input', () {
      expect(draft(weightKg: null).burnResuscitationAt(now), isNull);
      expect(draft(tbsa: null).burnResuscitationAt(now), isNull);
      expect(
        FluidOrderDraft(
          purpose: FluidPurpose.burnResuscitation,
          weightKg: 70,
          tbsaPercent: 30,
        ).burnResuscitationAt(now),
        isNull,
      );
    });

    test('a non-burn order gets no Parkland', () {
      expect(
        const FluidOrderDraft(purpose: FluidPurpose.maintenance)
            .burnResuscitationAt(DateTime.utc(2026)),
        isNull,
      );
    });
  });

  group('safety checks', () {
    List<String> messagesFor(FluidOrderDraft d) =>
        FluidSafety.check(d, now: now).map((w) => w.message).toList();

    test('a missing TBSA blocks the order', () {
      final w = FluidSafety.check(draft(tbsa: null), now: now);
      expect(w.any((x) => x.blocks && x.message.contains('%TBSA')), isTrue);
    });

    test('a missing burn time blocks the order', () {
      final d = FluidOrderDraft(
        purpose: FluidPurpose.burnResuscitation,
        product: FluidFormulary.forPurpose(FluidPurpose.burnResuscitation)
            .firstOrNull,
        weightKg: 70,
        tbsaPercent: 30,
      );
      final w = FluidSafety.check(d, now: now);
      expect(
        w.any((x) => x.blocks && x.message.contains('time of the burn')),
        isTrue,
      );
    });

    test('a missing weight blocks the order', () {
      final w = FluidSafety.check(draft(weightKg: null), now: now);
      expect(w.any((x) => x.blocks && x.message.contains('weight')), isTrue);
    });

    test('it does not demand a typed rate, because the rate is computed', () {
      expect(messagesFor(draft()),
          isNot(contains('Enter a rate in mL/hr.')));
    });

    test("Parkland's own warnings reach the prescriber", () {
      // The clinician must see the catch-up and the titration note in the
      // same list as every other fluid warning.
      final late = draft(when: burnTime.subtract(const Duration(hours: 3)));
      final messages = messagesFor(late);
      expect(messages.any((m) => m.contains('Titrate to urine')), isTrue);
      expect(messages.any((m) => m.contains('that remain')), isTrue);
    });

    test('a child is told it needs maintenance and Lund-Browder', () {
      final messages = messagesFor(draft(paediatric: true, weightKg: 20));
      expect(messages.any((m) => m.contains('maintenance fluid')), isTrue);
      expect(messages.any((m) => m.contains('Lund-Browder')), isTrue);
    });

    test('a complete order is not blocked', () {
      final w = FluidSafety.check(draft(), now: now);
      expect(w.where((x) => x.blocks), isEmpty,
          reason: w.map((x) => x.message).join(' | '));
    });
  });

  group('a saved order reopens intact', () {
    test('TBSA, burn time and fluid given survive the round trip', () {
      final order = draft(given: 500).toOrder(
        id: 'o1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'pl1',
        startAt: now,
      );
      final profile = order.fluidProfile!;
      expect(profile.purpose, FluidPurpose.burnResuscitation);
      expect(profile.tbsaPercent, 30);
      expect(profile.burnTime, burnTime);
      expect(profile.burnFluidGivenMl, 500);

      // Through the wire, as it is stored.
      final rehydrated = FluidProfile.tryFromMap(profile.toMap())!;
      expect(rehydrated.tbsaPercent, 30);
      expect(rehydrated.burnTime?.toUtc(), burnTime);
      expect(rehydrated.burnFluidGivenMl, 500);
    });

    test('reopening for editing restores the formula inputs', () {
      final order = draft(given: 500).toOrder(
        id: 'o1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'pl1',
        startAt: now,
      );
      final reopened = FluidOrderDraft.fromOrder(order);
      expect(reopened.purpose, FluidPurpose.burnResuscitation);
      expect(reopened.tbsaPercent, 30);
      expect(reopened.burnTime, burnTime);
      expect(reopened.burnFluidGivenMl, 500);
      // And therefore still knows what rate to run, which it could not do
      // from the total alone.
      expect(reopened.burnResuscitationAt(now)!.currentRateMlPerHr,
          closeTo((4200 - 500) / 6, 0.01));
    });
  });

  group('instructions', () {
    test('spell out the split and the rate to run now', () {
      final text = draft().instructions;
      expect(text, contains('Parkland'));
      expect(text, contains('% TBSA'));
      expect(text, contains('over 24 h from the burn'));
      expect(text, contains('first 8 h'));
      expect(text, contains('Titrate to urine output'));
    });

    test('say nothing when the formula could not run', () {
      expect(draft(tbsa: null).instructions, isNot(contains('Parkland')));
    });
  });
}
