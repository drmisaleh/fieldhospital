// Fixes from the 2026-10-13 UX review (docs/ux-review-2026-10-13.md), group 1:
// what the screen says has to be true.
import 'package:fieldhospital/data/models/clinical_action_models.dart';
import 'package:fieldhospital/data/models/clinical_service.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/mci/widgets/mci_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final at = DateTime(2026, 10, 13, 9);
  const uid = '7d3f8796-7dfb-4849-80b4-01a9be8b3e94';

  LabActionOrder lab({String? requestedBy, String? requestedById}) => LabActionOrder(
        id: 'l1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: '',
        createdAt: at,
        updatedAt: at,
        status: 'requested',
        tests: const ['CBC'],
        requestedBy: requestedBy,
        requestedById: requestedById,
      );

  group('who asked for an order', () {
    test('an order read back with only its orderer id never shows the id', () {
      // _actionFromRow sets requestedBy to requested_by_id.
      final order = lab(requestedBy: uid, requestedById: uid);
      expect(orderRequesterName(order), isNot(contains(uid)));
    });

    test('a name written on the order is kept', () {
      expect(orderRequesterName(lab(requestedBy: 'Dr Haddad')), 'Dr Haddad');
    });
  });

  group('triage colour', () {
    test('MCI draws every level in the ER shade', () {
      for (final level in ErTriageLevel.values) {
        expect(MciTheme.colorFor(level), level.color, reason: level.name);
      }
    });

    test('text on a triage fill is readable', () {
      for (final level in [...ErTriageLevel.values, null]) {
        final bg = MciTheme.colorFor(level);
        final fg = MciTheme.onColorFor(level);
        final l1 = bg.computeLuminance();
        final l2 = fg.computeLuminance();
        final ratio = (l1 > l2 ? l1 + 0.05 : l2 + 0.05) / (l1 > l2 ? l2 + 0.05 : l1 + 0.05);
        // 3:1, the large/bold text threshold these tags use.
        expect(ratio, greaterThanOrEqualTo(3.0), reason: '$level');
      }
      expect(MciTheme.onColorFor(ErTriageLevel.nonUrgent), Colors.black);
    });
  });
}
