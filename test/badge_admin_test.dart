import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/staff_credentials.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/admin/controllers/user_management_controller.dart';
import 'package:icrc_fieldhospital/ui/features/admin/widgets/badge_print_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  tearDown(Get.reset);

  group('badge administration', () {
    test('issue, list, revoke, reset and unlock from the staff directory', () async {
      final mock = MockAuthService();
      final repo = AuthRepository(mock);
      Get.put(AuthController(repo));
      final ctrl = Get.put(UserManagementController(repo));
      await pumpEventQueue(times: 50);
      await ctrl.fetchUsers();
      await ctrl.fetchCredentials();

      final nurse = ctrl.users.firstWhere((u) => u.uid == 'nurse1');
      expect(ctrl.staffWithoutBadge.map((u) => u.uid), contains('nurse1'));
      expect(ctrl.staffWithoutBadge.map((u) => u.uid), isNot(contains('tech2')),
          reason: 'disabled accounts are not issued badges');

      final badge = await ctrl.issueBadge(nurse);
      expect(badge, isNotNull);
      expect(ctrl.credentials['nurse1']!.badgeNo, badge!.badgeNo);
      expect(ctrl.staffWithoutBadge.map((u) => u.uid), isNot(contains('nurse1')));

      final pin = await ctrl.resetPin(nurse);
      expect(pin, matches(RegExp(r'^\d{6}$')));
      expect(ctrl.credentials['nurse1']!.mustChangePin, isTrue);

      expect(await ctrl.revokeBadge(nurse, 'Lost'), isTrue);
      expect(ctrl.credentials['nurse1']!.hasBadge, isFalse);

      final all = await ctrl.issueMissingBadges();
      expect(all.map((e) => e.$1.uid), containsAll(['nurse1', 'doctor1', 'admin1']));
      expect(ctrl.staffWithoutBadge, isEmpty);
    });
  });

  group('printing', () {
    // A 1x1 PNG.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
    );

    test('eight credit-card badges fit an A4 page', () {
      expect(BadgeSheetLayout.pageCount(0), 0);
      expect(BadgeSheetLayout.pageCount(8), 1);
      expect(BadgeSheetLayout.pageCount(9), 2);
    });

    test('the sheet is a PDF', () async {
      final bytes = await buildBadgeSheetPdf(List.filled(9, png));
      expect(utf8.decode(bytes.sublist(0, 5)), '%PDF-');
    });

    testWidgets('the card carries the name, number, backup code and QR', (tester) async {
      final badge = IssuedBadge(
        badgeId: 'b1',
        badgeNo: 'B-0012',
        token: 'abcDEF123_-abcDEF123_-abcDEF123_-abcDEF123',
        manualCode: 'KMNP2345',
        issuedAt: DateTime(2026, 9, 12),
        userId: 'u1',
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StaffBadgeCard(
            data: PrintableBadge(badge: badge, name: 'أمينة حسن', role: 'Clinical Nurse'),
          ),
        ),
      ));
      expect(find.text('أمينة حسن'), findsOneWidget);
      expect(find.text('B-0012'), findsOneWidget);
      expect(find.text('Backup code KMNP-2345'), findsOneWidget);
      final qr = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(QrBadgeCredential.tryParse(badge.qrData), isNotNull);
      expect(qr, isNotNull);
    });
  });
}
