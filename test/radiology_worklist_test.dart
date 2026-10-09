// The radiology portal's lists: each open study in the view its catalog
// entry sends it to, in the order the department works them.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/imaging_models.dart';
import 'package:icrc_fieldhospital/data/models/radiology_worklist.dart';
import 'package:icrc_fieldhospital/ui/features/radiology/widgets/radiology_request_card.dart';

RadiologyActionOrder order(
  String id,
  String code, {
  bool portable = false,
  ActionPriority priority = ActionPriority.routine,
  int minutesAgo = 10,
  String status = 'requested',
  DateTime? scheduledAt,
}) {
  final study = BuiltInImagingCatalog.standard.firstWhere((s) => s.code == code);
  return RadiologyActionOrder.fromStudy(
    study,
    id: id,
    patientId: 'p1',
    encounterId: 'e1',
    createdAt: DateTime(2026, 10, 9, 12).subtract(Duration(minutes: minutesAgo)),
    priority: priority,
    portable: portable,
  ).copyWith(status: status, scheduledAt: scheduledAt);
}

void main() {
  test('each open study is in the view where it is done', () {
    final orders = [
      order('dept', 'xr_chest'),
      order('port', 'xr_chest', portable: true),
      order('us', 'us_abdomen'),
      order('ref', 'ct_head'),
      order('done', 'xr_knee', status: 'completed'),
    ];
    expect(RadiologyWorklist.of(orders, RadiologyView.department).map((o) => o.id), ['dept']);
    expect(RadiologyWorklist.of(orders, RadiologyView.portable).map((o) => o.id), ['port']);
    expect(RadiologyWorklist.of(orders, RadiologyView.ultrasound).map((o) => o.id), ['us']);
    expect(RadiologyWorklist.of(orders, RadiologyView.referrals).map((o) => o.id), ['ref']);
    expect(RadiologyWorklist.counts(orders), {
      RadiologyView.department: 1,
      RadiologyView.portable: 1,
      RadiologyView.ultrasound: 1,
      RadiologyView.referrals: 1,
    });
  });

  test('the most urgent first, then the longest waiting', () {
    final orders = [
      order('new', 'xr_chest', minutesAgo: 5),
      order('old', 'xr_chest', minutesAgo: 90),
      order('stat', 'xr_pelvis', priority: ActionPriority.stat, minutesAgo: 1),
    ];
    expect(RadiologyWorklist.of(orders, RadiologyView.department).map((o) => o.id), ['stat', 'old', 'new']);
  });

  test('a portable round: the ones to book first, then by booked time', () {
    final at = DateTime(2026, 10, 9, 14);
    final orders = [
      order('later', 'xr_chest', portable: true, status: 'scheduled', scheduledAt: at.add(const Duration(hours: 2))),
      order('unbooked', 'xr_pelvis', portable: true),
      order('sooner', 'xr_femur', portable: true, status: 'scheduled', scheduledAt: at),
    ];
    expect(RadiologyWorklist.of(orders, RadiologyView.portable).map((o) => o.id), ['unbooked', 'sooner', 'later']);
  });

  test('a referral not yet sent before one awaiting its report', () {
    final orders = [
      order('sent', 'ct_head', status: 'referred', minutesAgo: 300),
      order('waiting', 'mri_brain'),
    ];
    expect(RadiologyWorklist.of(orders, RadiologyView.referrals).map((o) => o.id), ['waiting', 'sent']);
  });

  testWidgets('the card holds at 200% text on a phone', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(360, 900), textScaler: TextScaler.linear(2)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: RadiologyRequestCard(
              order: order('ref', 'ct_abdomen_pelvis', status: 'referred').copyWith(
                referralFacility: 'Regional Referral Hospital',
                appointmentAt: DateTime(2026, 10, 10, 9),
              ),
              encounter: ClinicalService(id: 'e1', patientId: 'p1', type: ServiceType.admission, timestamp: DateTime(2026, 10, 9), wardNumber: '3', bedNumber: '12'),
              now: DateTime(2026, 10, 9, 12),
              actions: [FilledButton(onPressed: () {}, child: const Text('Enter outside report'))],
            ),
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Referred to Regional Referral Hospital'), findsOneWidget);
  });
}
