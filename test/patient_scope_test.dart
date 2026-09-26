import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// The scope is published from a post-frame callback, so a screen can build
/// before it exists. Screens read it inside an Obx, and an Obx that reads no
/// observable is rejected by Get outright — so the accessor must never hand
/// back null. See docs/patient-tabs-design.md §3.5.
void main() {
  setUp(
    () => Get.put<PatientRepository>(PatientRepository(MockDatabaseService())),
  );
  tearDown(Get.reset);

  Future<PatientSessionController> resolve(
    WidgetTester tester, {
    String? scopeTo,
  }) async {
    late PatientSessionController resolved;
    final probe = Builder(
      builder: (context) {
        resolved = PatientScope.sessionOrFocused(context);
        return const SizedBox();
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: scopeTo == null
            ? probe
            : PatientScope(patientId: scopeTo, child: probe),
      ),
    );
    return resolved;
  }

  testWidgets('outside any scope it returns the empty session, not null', (
    tester,
  ) async {
    Get.put(PatientSessionRegistry());

    final session = await resolve(tester);

    expect(session.isDetached, isTrue);
    expect(session.selectedPatient.value, isNull);
  });

  testWidgets('inside a scope it returns that chart', (tester) async {
    Get.put(PatientSessionRegistry());

    final session = await resolve(tester, scopeTo: 'p1');

    expect(session.patientId, 'p1');
  });

  testWidgets('two scopes resolve to different charts', (tester) async {
    Get.put(PatientSessionRegistry());

    final a = await resolve(tester, scopeTo: 'p1');
    final b = await resolve(tester, scopeTo: 'p2');

    expect(identical(a, b), isFalse);
  });

  group('TabsController.scopeFor', () {
    late TabsController tabs;

    setUp(() {
      tabs = TabsController(
        rememberTabs: false,
        navigate: (_) {},
        notify: (_, _) {},
        focusSession: (_) {},
        releaseSession: (_) {},
        hasUnsavedWork: (_) => false,
      );
    });

    test('answers immediately for a route naming its patient', () {
      // No syncLocation first: this must not need the published value.
      expect(tabs.scopeFor('/patients/p1'), 'p1');
      expect(tabs.scopeFor('/patients/p1/encounter/e1'), 'p1');
    });

    test('a stale published scope is never applied to another location', () {
      tabs.syncLocation('/encounters/e1');
      tabs.tabs[0] = tabs.tabs[0].copyWith(patientId: 'p1');
      tabs.syncLocation('/encounters/e1');
      expect(tabs.scopeFor('/encounters/e1'), 'p1');

      // Navigating elsewhere: the published answer belongs to the old
      // location, so it must not leak into the new one.
      expect(
        tabs.scopeFor('/encounters/e2'),
        isNull,
        reason: 'an empty scope is safe; the previous patient is not',
      );
    });

    testWidgets('is safe to call inside an Obx on every route shape', (
      tester,
    ) async {
      // scopeFor runs inside the shell's Obx. An Obx whose body reads no
      // observable is rejected by Get outright, so scopeFor must touch the
      // published values even when it can answer from the location alone.
      for (final location in const [
        '/patients/p1',
        '/patients/p1/encounter/e1',
        '/encounters/e1',
        '/dossier/s1',
        '/dashboard',
      ]) {
        await tester.pumpWidget(
          MaterialApp(home: Obx(() => Text('${tabs.scopeFor(location)}'))),
        );
        expect(
          tester.takeException(),
          isNull,
          reason: 'Obx must find something to watch on $location',
        );
      }
    });

    test('workspace screens have no scope', () {
      tabs.syncLocation('/dashboard');
      expect(tabs.scopeFor('/dashboard'), isNull);
    });
  });
}
