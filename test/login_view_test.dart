import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/badge_auth_client.dart';
import 'package:icrc_fieldhospital/data/services/device_settings.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/switch_user_controller.dart';
import 'package:icrc_fieldhospital/ui/features/auth/views/login_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    Get.reset();
    SharedPreferences.setMockInitialValues({});
    final mockAuth = MockAuthService();
    final auth = Get.put(AuthController(AuthRepository(mockAuth)));
    final settings = Get.put(DeviceSettings());
    await settings.load();
    final client = MockBadgeAuthClient(mockAuth);
    Get.put(SwitchUserController(client: client, auth: auth, settings: settings));
  });

  tearDown(() {
    Get.reset();
  });

  testWidgets('LoginView renders desktop hero panel and login card on wide screen', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const GetMaterialApp(
        home: LoginView(),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Brand panel presence
    expect(find.text('ICRC Field Hospital'), findsOneWidget);
    expect(find.text('Rapid Triage & Telemetry'), findsOneWidget);
    expect(find.text('Instant Badge Sign-In'), findsOneWidget);
    expect(find.text('Zero-Trust Audit Security'), findsOneWidget);

    // Verify Login Form Card presence
    expect(find.text('Clinician Workspace'), findsOneWidget);
    expect(find.text('Staff Account'), findsOneWidget);
    expect(find.text('Ward Badge'), findsOneWidget);
    expect(find.text('Email Address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Access Clinician Workspace'), findsOneWidget);
  });

  testWidgets('LoginView adapts to mobile viewport cleanly', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const GetMaterialApp(
        home: LoginView(),
      ),
    );
    await tester.pumpAndSettle();

    // On narrow screens, hero feature tiles should not be rendered
    expect(find.text('Rapid Triage & Telemetry'), findsNothing);

    // Form and mobile header should be present
    expect(find.text('Clinician Workspace'), findsOneWidget);
    expect(find.text('Staff Account'), findsOneWidget);
    expect(find.text('Ward Badge'), findsOneWidget);
  });

  testWidgets('LoginView toggles between Credentials and Ward Badge tabs', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const GetMaterialApp(
        home: LoginView(),
      ),
    );
    await tester.pumpAndSettle();

    // Initially in Staff Account mode
    expect(find.text('Email Address'), findsOneWidget);
    expect(find.text('Fast Ward Badge Sign-In'), findsNothing);

    // Tap Ward Badge tab
    await tester.tap(find.text('Ward Badge'));
    await tester.pumpAndSettle();

    // Now in Ward Badge mode
    expect(find.text('Fast Ward Badge Sign-In'), findsOneWidget);
    expect(find.text('Launch Staff Badge Scanner'), findsOneWidget);
    expect(find.text('Email Address'), findsNothing);

    // Tap Return to email & password login
    await tester.tap(find.text('Return to email & password login'));
    await tester.pumpAndSettle();

    expect(find.text('Email Address'), findsOneWidget);
  });

  testWidgets('LoginView validates email and password before submit', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const GetMaterialApp(
        home: LoginView(),
      ),
    );
    await tester.pumpAndSettle();

    // Tap submit on empty form
    await tester.tap(find.text('Access Clinician Workspace'));
    await tester.pumpAndSettle();

    expect(find.text('Please enter your email'), findsOneWidget);
    expect(find.text('Please enter your password'), findsOneWidget);

    // Enter invalid email
    await tester.enterText(find.byType(TextFormField).first, 'invalid-email');
    await tester.tap(find.text('Access Clinician Workspace'));
    await tester.pumpAndSettle();

    expect(find.text('Please enter a valid clinical email'), findsOneWidget);
  });

  testWidgets('LoginView shows help dialog with field support instructions', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const GetMaterialApp(
        home: LoginView(),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Need Help?
    await tester.tap(find.text('Need Help?'));
    await tester.pumpAndSettle();

    expect(find.text('Field EMR Support'), findsOneWidget);
    expect(find.text('Badge Provisioning'), findsOneWidget);
    expect(find.text('Field IT Officer'), findsOneWidget);

    // Dismiss dialog
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    expect(find.text('Field EMR Support'), findsNothing);
  });

  testWidgets('Pressing Tab cycles focus between email, password, and submit button', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      const GetMaterialApp(
        home: LoginView(),
      ),
    );
    await tester.pumpAndSettle();

    final emailField = find.byType(TextFormField).first;
    final submitButton = find.widgetWithText(ElevatedButton, 'Access Clinician Workspace');

    // Focus email field
    await tester.tap(emailField);
    await tester.pumpAndSettle();

    final emailNode = tester.widget<TextField>(find.byType(TextField).first).focusNode!;
    final passwordNode = tester.widget<TextField>(find.byType(TextField).last).focusNode!;
    final submitNode = tester.widget<ElevatedButton>(submitButton).focusNode!;

    expect(emailNode.hasFocus, isTrue);
    expect(passwordNode.hasFocus, isFalse);
    expect(submitNode.hasFocus, isFalse);

    // Press Tab -> moves to password
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    expect(emailNode.hasFocus, isFalse);
    expect(passwordNode.hasFocus, isTrue);
    expect(submitNode.hasFocus, isFalse);

    // Press Tab -> moves to submit button
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    expect(emailNode.hasFocus, isFalse);
    expect(passwordNode.hasFocus, isFalse);
    expect(submitNode.hasFocus, isTrue);

    // Press Tab -> cycles back to email
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    expect(emailNode.hasFocus, isTrue);
    expect(passwordNode.hasFocus, isFalse);
    expect(submitNode.hasFocus, isFalse);

    // Press Shift+Tab -> cycles in reverse to submit button
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();

    expect(emailNode.hasFocus, isFalse);
    expect(passwordNode.hasFocus, isFalse);
    expect(submitNode.hasFocus, isTrue);
  });
}
