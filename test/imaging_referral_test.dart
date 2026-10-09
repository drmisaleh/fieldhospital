// A study the hospital does not do is referred out, and its outside report
// entered here (20261224300002).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/radiology/widgets/imaging_referral.dart';

bool Function(String) roleCan(String roleId) =>
    MockAuthService.mockRoles.firstWhere((r) => r.id == roleId).permissions.contains;

RadiologyActionOrder ctHead({String status = 'requested', Map<String, dynamic> extra = const {}}) =>
    parseClinicalActionFromMap({
      'id': 'ct1',
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': 'radiology',
      'createdAt': '2026-10-09T08:00:00.000Z',
      'updatedAt': '2026-10-09T08:00:00.000Z',
      'status': status,
      'studyCode': 'ct_head',
      'availability': 'referral',
      'referralFacility': 'City Hospital',
      'modality': 'CT',
      'bodySite': 'Head',
      'tests': ['CT head'],
      ...extra,
    }) as RadiologyActionOrder;

void main() {
  group('the steps of a referral', () {
    test('it is referred out, then its outside report entered', () {
      expect(nextActionStep(ctHead())?.kind, ActionStepKind.imagingReferral);
      expect(nextActionStep(ctHead(status: 'referred'))?.kind, ActionStepKind.outsideReport);
      expect(nextActionStep(ctHead(status: 'scheduled')), isNull, reason: 'a referral is never booked here');
    });

    test('by the ordering team or imaging staff, not a nurse', () {
      for (final step in [ActionStep.referImaging, ActionStep.enterOutsideReport]) {
        expect(mayTakeActionStep(step, ActionCategory.radiology, roleCan('doctor')), isTrue);
        expect(mayTakeActionStep(step, ActionCategory.radiology, roleCan('xrayTech')), isTrue);
        expect(mayTakeActionStep(step, ActionCategory.radiology, roleCan('nurse')), isFalse);
      }
    });

    test('where and when it went is kept on the order', () {
      final referred = ctHead().copyWith(
        status: 'referred',
        referralFacility: 'Regional Hospital',
        referredAt: DateTime.utc(2026, 10, 9, 9),
        appointmentAt: DateTime.utc(2026, 10, 10, 11),
      );
      final back = RadiologyActionOrder.fromMap(referred.toMap());
      expect(back.isReferredOut, isTrue);
      expect(back.referralFacility, 'Regional Hospital');
      expect(back.appointmentAt!.toUtc(), DateTime.utc(2026, 10, 10, 11));
      expect(back.isRadiographerWork, isFalse);
    });
  });

  group('the dialogs', () {
    Future<List<Object?>> open(WidgetTester tester, Widget dialog) async {
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final popped = <Object?>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => popped.add(await showDialog<Object?>(context: context, builder: (_) => dialog)),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return popped;
    }

    testWidgets('refer out starts at the usual hospital and needs one', (tester) async {
      final popped = await open(tester, ReferImagingDialog(order: ctHead()));
      expect(tester.widget<TextField>(find.byKey(const Key('refer-imaging-facility'))).controller!.text, 'City Hospital');
      await tester.enterText(find.byKey(const Key('refer-imaging-facility')), '');
      await tester.tap(find.byKey(const Key('refer-imaging-save')));
      await tester.pump();
      expect(find.byKey(const Key('refer-imaging-error')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('refer-imaging-facility')), 'Regional Hospital');
      await tester.tap(find.byKey(const Key('refer-imaging-save')));
      await tester.pumpAndSettle();
      final referral = popped.single as ImagingReferral;
      expect(referral.facility, 'Regional Hospital');
      expect(referral.printLetter, isTrue);
    });

    testWidgets('an outside report needs what it says', (tester) async {
      final popped = await open(
        tester,
        OutsideImagingReportDialog(order: ctHead(status: 'referred'), now: DateTime(2026, 10, 11)),
      );
      await tester.tap(find.byKey(const Key('outside-report-save')));
      await tester.pump();
      expect(find.byKey(const Key('outside-report-error')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('outside-report-findings')), 'No acute intracranial abnormality.');
      await tester.tap(find.byKey(const Key('outside-report-save')));
      await tester.pumpAndSettle();
      final report = popped.single as OutsideImagingReport;
      expect(report.facility, 'City Hospital');
      expect(report.criticalFinding, isNull);
    });
  });

  testWidgets('an outside report is not dated after today', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final order = ctHead(status: 'referred').copyWith(appointmentAt: DateTime(2026, 10, 20, 9));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: OutsideImagingReportDialog(order: order, now: DateTime(2026, 10, 11, 15))),
    ));
    expect(find.text('Done on Sun 11 Oct 2026'), findsOneWidget);
  });

  test('the referral letter is a PDF', () async {
    final bytes = await imagingReferralPdf(ctHead(), facility: 'City Hospital', printedAt: DateTime(2026, 10, 9));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
