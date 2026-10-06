import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/opd_quick_order.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/data/models/preset_dose_guard.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/clinic_quick_orders_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

/// An administrator sets a clinic's quick orders: a drug from the
/// formulary, a test from the lab catalog, in the order the screen shows.
final _clinic = OutpatientClinic(
  id: 'clinic-1',
  name: 'General OPD',
  code: 'OPD-GEN',
  availableDays: const [1, 2, 3, 4, 5],
  startTime: '08:00',
  endTime: '14:00',
  createdAt: DateTime(2026, 1, 1),
  quickOrders: const [
    OpdQuickOrder(
      id: 'ciprofloxacin-500',
      kind: OpdQuickOrderKind.medication,
      group: 'Antibiotics',
      label: 'Ciprofloxacin 500 mg',
      drug: 'Ciprofloxacin',
      dose: '500 mg',
    ),
    OpdQuickOrder(
      id: 'cxr',
      kind: OpdQuickOrderKind.radiology,
      group: 'Imaging',
      label: 'Chest X-ray',
      modality: 'X-ray',
      bodySite: 'Chest (PA view)',
    ),
  ],
);

class _ClinicDb extends MockDatabaseService {
  final saved = <OutpatientClinic>[];

  @override
  Stream<List<OutpatientClinic>> getOutpatientClinicsStream() => Stream.value([_clinic]);

  @override
  Stream<List<DrugProduct>> getDrugProductsStream() => Stream.value(const [
        DrugProduct(
          id: 'dp-amox',
          genericName: 'Amoxicillin',
          form: DrugForm.capsule,
          strength: '500 mg',
          doseUnit: 'mg',
          routes: ['PO'],
          dispensingUnit: 'capsule',
        ),
      ]);

  @override
  Future<void> updateOutpatientClinic(OutpatientClinic clinic) async => saved.add(clinic);
}

void main() {
  late _ClinicDb db;

  setUp(() {
    db = _ClinicDb();
    Get.put<DatabaseService>(db);
    Get.put(PatientController(PatientRepository(db)));
  });
  tearDown(Get.reset);

  Future<void> open(WidgetTester tester, {double textScale = 1.0, Size size = const Size(1200, 1600)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => ClinicQuickOrdersDialog.show(context, _clinic),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('quick-orders-save')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  testWidgets('lists the clinic\'s quick orders, and flags a drug not stocked', (tester) async {
    await open(tester);
    expect(find.text('Ciprofloxacin 500 mg'), findsOneWidget);
    expect(find.text('Chest X-ray'), findsOneWidget);
    expect(find.text('Not in the formulary'), findsOneWidget);
  });

  testWidgets('adds a medication from the formulary', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('quick-orders-add-medication')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('quick-order-drug-search')), 'amox');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-order-product-dp-amox')));
    await tester.pumpAndSettle();
    // The product's strength is the dose to start from, its route the route.
    expect(find.widgetWithText(TextField, '500 mg'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('quick-order-duration')), '5 days');
    await tester.enterText(find.byKey(const Key('quick-order-group')), 'Antibiotics');
    await tester.enterText(find.byKey(const Key('quick-order-detail')), 'PO OD x 5 days');
    await tester.ensureVisible(find.byKey(const Key('quick-order-not-in-pregnancy')));
    await tester.tap(find.byKey(const Key('quick-order-not-in-pregnancy')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-order-done')));
    await tester.pumpAndSettle();

    expect(find.text('Amoxicillin 500 mg capsule'), findsOneWidget);
    await save(tester);

    final orders = db.saved.single.quickOrders;
    expect(orders.map((q) => q.id), ['ciprofloxacin-500', 'cxr', 'amoxicillin-500-mg-capsule']);
    final amox = orders.last;
    expect(amox.kind, OpdQuickOrderKind.medication);
    expect(amox.drug, 'Amoxicillin');
    expect(amox.drugProductId, 'dp-amox');
    expect(amox.dose, '500 mg');
    expect(amox.route, 'PO');
    expect(amox.frequency, 'QD');
    expect(amox.duration, '5 days');
    expect(amox.group, 'Antibiotics');
    expect(amox.detail, 'PO OD x 5 days');
    expect(amox.cautions, {PresetCaution.notInPregnancy});
  });

  testWidgets('adds a test from the lab catalog by its name', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('quick-orders-add-laboratory')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quick-order-test-search')), 'cbc');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-order-test-Complete Blood Count (CBC)')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-order-done')));
    await tester.pumpAndSettle();
    await save(tester);

    final cbc = db.saved.single.quickOrders.last;
    expect(cbc.kind, OpdQuickOrderKind.laboratory);
    expect(cbc.tests, ['Complete Blood Count (CBC)']);
    expect(cbc.label, 'Complete Blood Count (CBC)');
    expect(cbc.group, 'Labs');
  });

  testWidgets('will not add a medication without a drug', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('quick-orders-add-medication')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quick-order-label')), 'Something');
    await tester.tap(find.byKey(const Key('quick-order-done')));
    await tester.pumpAndSettle();
    expect(find.text('Pick the drug from the formulary.'), findsOneWidget);
  });

  testWidgets('reorders and removes', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Move down').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove').last);
    await tester.pumpAndSettle();
    await save(tester);
    expect(db.saved.single.quickOrders.map((q) => q.id), ['cxr']);
  });

  testWidgets('fits a phone at 200% text', (tester) async {
    await open(tester, textScale: 2.0, size: const Size(360, 800));
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const Key('quick-orders-add-medication')));
    await tester.tap(find.byKey(const Key('quick-orders-add-medication')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
