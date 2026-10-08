// The ward's stock card: a shelf that could not be read says so, with a
// way to try again, rather than looking like an empty shelf.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_stock.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/ward_stock_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

/// A database whose stock cannot be read until [failing] is cleared.
class _FlakyStockDb extends MockDatabaseService {
  bool failing = true;

  @override
  Stream<List<StockItem>> getStockItemsStream() =>
      failing ? Stream.error(StateError('The pharmacy server did not answer.')) : super.getStockItemsStream();
}

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  Future<_FlakyStockDb> pumpCard(WidgetTester tester, {double scale = 1.0, bool failing = true}) async {
    final db = _FlakyStockDb()..failing = failing;
    Get.put<DatabaseService>(db);
    late Ward ward;
    await tester.runAsync(() async {
      ward = (await db.getWardsStream().first).firstWhere((w) => w.isActive);
    });
    Get.put(PatientController(PatientRepository(db)));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: WardStockCard(ward: ward))),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    return db;
  }

  testWidgets('a shelf that could not be read says so, and is read again on retry', (tester) async {
    final db = await pumpCard(tester);
    expect(find.byKey(const Key('ward-stock-error')), findsOneWidget);
    expect(find.textContaining('The pharmacy server did not answer.'), findsOneWidget);
    expect(find.byKey(const Key('ward-stock-empty')), findsNothing, reason: 'a failure is not an empty shelf');

    db.failing = false;
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('ward-stock-error')), findsNothing);
    expect(find.byKey(const Key('ward-stock-loading')), findsNothing);
  });

  testWidgets('the card holds at 200% text', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpCard(tester, scale: 2.0, failing: false);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('ward-stock-loading')), findsNothing);
  });
}
