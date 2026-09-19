import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_banner.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late MciController mciCtrl;

  setUp(() {
    Get.reset();
    mockDb = MockDatabaseService();
    mciCtrl = Get.put<MciController>(MciController(db: mockDb), permanent: true);
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('MciBanner renders nothing when no live incident', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciBanner(),
        ),
      ),
    );

    expect(find.text('MCI ACTIVE'), findsNothing);
  });

  testWidgets('MciBanner renders emergency banner when live incident active', (tester) async {
    await mciCtrl.declareMci(
      name: 'South District Influx',
      incidentType: 'conflict',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MciBanner(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('MCI'), findsWidgets);
    expect(find.textContaining('South District Influx'), findsOneWidget);
    expect(find.text('MCI Board'), findsOneWidget);
    expect(find.text('Stand Down'), findsOneWidget);
    expect(find.text('RED'), findsOneWidget);
    expect(find.text('YELLOW'), findsOneWidget);
    expect(find.text('GREEN'), findsOneWidget);
    expect(find.text('BLACK'), findsOneWidget);
  });
}
