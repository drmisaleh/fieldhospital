import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/ui/features/common/widgets/app_toast.dart';

void main() {
  setUp(() {
    AppToast.clearAll();
  });

  tearDown(() {
    AppToast.clearAll();
  });

  group('AppToast Core Logic', () {
    test('error toast does not auto-dismiss by default', () {
      AppToast.error('Order Failed', 'Stock depleted');
      expect(AppToast.toasts.length, 1);
      final item = AppToast.toasts.first;
      expect(item.type, ToastType.error);
      expect(item.isPersistent, isTrue);
      expect(item.duration, isNull);
    });

    test('warning toast does not auto-dismiss by default', () {
      AppToast.warning('Dosage Warning', 'Above maximum recommended');
      expect(AppToast.toasts.length, 1);
      final item = AppToast.toasts.first;
      expect(item.type, ToastType.warning);
      expect(item.isPersistent, isTrue);
      expect(item.duration, isNull);
    });

    test('success toast auto-dismisses after 4 seconds', () {
      AppToast.success('Saved', 'Record updated');
      expect(AppToast.toasts.length, 1);
      final item = AppToast.toasts.first;
      expect(item.type, ToastType.success);
      expect(item.isPersistent, isFalse);
      expect(item.duration, const Duration(seconds: 4));
    });

    test('dismiss removes specific toast', () {
      AppToast.error('Error 1', 'Message 1');
      AppToast.error('Error 2', 'Message 2');
      expect(AppToast.toasts.length, 2);

      final firstId = AppToast.toasts.first.id;
      AppToast.dismiss(firstId);

      expect(AppToast.toasts.length, 1);
      expect(AppToast.toasts.first.title, 'Error 2');
    });

    test('clearAll removes all toasts', () {
      AppToast.error('Error 1', 'Message 1');
      AppToast.warning('Warn 1', 'Message 2');
      AppToast.success('Success 1', 'Message 3');
      expect(AppToast.toasts.length, 3);

      AppToast.clearAll();
      expect(AppToast.toasts.isEmpty, isTrue);
    });
  });

  group('ToastHost Widget Rendering', () {
    testWidgets('renders toast card on top-right of the screen and stays within max width', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        const GetMaterialApp(
          home: ToastHost(
            child: Scaffold(
              body: Center(child: Text('Underlying Content')),
            ),
          ),
        ),
      );
      await tester.pump();

      // Initially no toasts visible
      expect(find.text('Underlying Content'), findsOneWidget);
      expect(find.byType(ToastCard), findsNothing);

      // Trigger an error toast
      AppToast.error('Prescription Error', 'Invalid patient MRN');
      await tester.pumpAndSettle();

      expect(find.byType(ToastCard), findsOneWidget);
      expect(find.text('Prescription Error'), findsOneWidget);
      expect(find.text('Invalid patient MRN'), findsOneWidget);
      expect(find.text('ALERT'), findsOneWidget);

      // Verify the toast card does not take the full width of the screen (1200px)
      final cardSize = tester.getSize(find.byType(ToastCard));
      expect(cardSize.width, lessThanOrEqualTo(400.0));

      // Verify top-right positioning
      final cardTopLeft = tester.getTopLeft(find.byType(ToastCard));
      expect(cardTopLeft.dx, greaterThan(700.0)); // Docked to the right side
    });

    testWidgets('error toast remains visible over time until user dismisses it', (tester) async {
      await tester.pumpWidget(
        const GetMaterialApp(
          home: ToastHost(
            child: Scaffold(body: Text('Home')),
          ),
        ),
      );
      await tester.pump();

      AppToast.error('Critical Lab Alert', 'Troponin elevated');
      await tester.pumpAndSettle();

      expect(find.text('Critical Lab Alert'), findsOneWidget);

      // Advance time by 10 seconds (normal snackbars would disappear after 3s)
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('Critical Lab Alert'), findsOneWidget);

      // Clinician taps dismiss '✕'
      await tester.tap(find.byKey(const Key('toast_dismiss_button')));
      await tester.pumpAndSettle();

      // Toast is gone
      expect(find.text('Critical Lab Alert'), findsNothing);
      expect(AppToast.toasts.isEmpty, isTrue);
    });

    testWidgets('success toast auto-dismisses after 4 seconds', (tester) async {
      await tester.pumpWidget(
        const GetMaterialApp(
          home: ToastHost(
            child: Scaffold(body: Text('Home')),
          ),
        ),
      );
      await tester.pump();

      AppToast.success('Saved Successfully', 'Encounter signed');
      await tester.pumpAndSettle();

      expect(find.text('Saved Successfully'), findsOneWidget);

      // Advance time by 4.5 seconds
      await tester.pump(const Duration(milliseconds: 4500));
      await tester.pumpAndSettle();

      // Should be auto-dismissed
      expect(find.text('Saved Successfully'), findsNothing);
      expect(AppToast.toasts.isEmpty, isTrue);
    });

    testWidgets('action button triggers callback and dismisses toast', (tester) async {
      bool actionTriggered = false;

      await tester.pumpWidget(
        const GetMaterialApp(
          home: ToastHost(
            child: Scaffold(body: Text('Home')),
          ),
        ),
      );
      await tester.pump();

      AppToast.error(
        'Sync Failed',
        'Connection timeout',
        actionLabel: 'Retry Now',
        onAction: () => actionTriggered = true,
      );
      await tester.pumpAndSettle();

      expect(find.text('Retry Now'), findsOneWidget);

      await tester.tap(find.text('Retry Now'));
      await tester.pumpAndSettle();

      expect(actionTriggered, isTrue);
      expect(find.text('Sync Failed'), findsNothing);
    });

    testWidgets('works when mounted in MaterialApp.router builder without overlay ancestor', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => ToastHost(child: child ?? const SizedBox.shrink()),
          home: const Scaffold(body: Text('Page Content')),
        ),
      );
      await tester.pumpAndSettle();

      AppToast.error('Builder Test', 'Testing overlay independence');
      await tester.pumpAndSettle();

      expect(find.text('Builder Test'), findsOneWidget);
      await tester.tap(find.byKey(const Key('toast_dismiss_button')));
      await tester.pumpAndSettle();

      expect(find.text('Builder Test'), findsNothing);
    });
  });

  group('AppToast.snackbar Adapter Heuristics', () {
    test('classifies error titles as persistent error toasts', () {
      AppToast.snackbar('Error', 'Failed to save encounter');
      expect(AppToast.toasts.length, 1);
      final toast = AppToast.toasts.first;
      expect(toast.type, ToastType.error);
      expect(toast.isPersistent, isTrue);
      expect(toast.duration, isNull);
    });

    test('classifies validation failures as persistent error toasts', () {
      AppToast.snackbar('Validation Error', 'Body site is required');
      expect(AppToast.toasts.length, 1);
      final toast = AppToast.toasts.first;
      expect(toast.type, ToastType.error);
      expect(toast.isPersistent, isTrue);
      expect(toast.duration, isNull);
    });

    test('classifies warnings as persistent warning toasts', () {
      AppToast.snackbar('Warning', 'Close to maximum cumulative dose');
      expect(AppToast.toasts.length, 1);
      final toast = AppToast.toasts.first;
      expect(toast.type, ToastType.warning);
      expect(toast.isPersistent, isTrue);
      expect(toast.duration, isNull);
    });

    test('classifies success and copied as auto-dismissing success toasts', () {
      AppToast.snackbar('Success', 'Patient admitted to ICU');
      AppToast.snackbar('Copied', 'Document copied to clipboard');
      expect(AppToast.toasts.length, 2);

      final t1 = AppToast.toasts[0];
      final t2 = AppToast.toasts[1];
      expect(t1.type, ToastType.success);
      expect(t1.isPersistent, isFalse);
      expect(t1.duration, const Duration(seconds: 4));

      expect(t2.type, ToastType.success);
      expect(t2.isPersistent, isFalse);
      expect(t2.duration, const Duration(seconds: 4));
    });

    test('classifies general messages as info toasts', () {
      AppToast.snackbar('Notice', 'Shift roster refreshed');
      expect(AppToast.toasts.length, 1);
      final toast = AppToast.toasts.first;
      expect(toast.type, ToastType.info);
      expect(toast.isPersistent, isFalse);
    });
  });

  group('the snackbar adapter believes what it is told', () {
    test('a success whose message says "must" stays a success that goes away', () {
      AppToast.snackbar('Saved', 'Staff must sign the record at handover.');
      final toast = AppToast.toasts.single;
      expect(toast.type, ToastType.success);
      expect(toast.isPersistent, isFalse);
    });

    test('a colour given is the kind meant', () {
      AppToast.snackbar('Role Deleted', 'The role was removed.', backgroundColor: Colors.red.shade700);
      AppToast.snackbar('Heads up', 'Two orders overlap.', backgroundColor: Colors.orange);
      AppToast.snackbar('Done', 'All set.', backgroundColor: Colors.green);
      expect([for (final t in AppToast.toasts) t.type],
          [ToastType.error, ToastType.warning, ToastType.success]);
    });

    test('a past-tense title is a success', () {
      AppToast.snackbar('Order Placed', 'CBC sent to the lab.');
      expect(AppToast.toasts.single.type, ToastType.success);
    });
  });

  group('errors are said plainly', () {
    test('a Postgrest refusal reads as what it means', () {
      AppToast.error('Not saved',
          'Failed to save: PostgrestException(message: new row violates row-level security policy for table "orders", code: 42501, details: Forbidden, hint: null)');
      expect(AppToast.toasts.single.message, 'Failed to save: you do not have permission to do this');
    });

    test('a lost connection says so, keeping what failed', () {
      expect(plainErrorText('Failed to load: ClientException: Failed to fetch, uri=http://x'),
          'Failed to load. Could not reach the server. Check the connection and try again.');
    });

    test('a database message passes through without its wrapper', () {
      expect(plainErrorText('PostgrestException(message: Bed 4 is taken, code: P0001, details: null, hint: null)'),
          'Bed 4 is taken');
      expect(describeError(StateError('No room left')), 'No room left');
      expect(describeError(Exception('Ward is full')), 'Ward is full');
    });

    test('ordinary text is left alone', () {
      expect(plainErrorText('Body site is required'), 'Body site is required');
    });
  });
}
