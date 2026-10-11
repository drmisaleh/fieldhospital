import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app/bindings/initial_binding.dart';
import 'app/routes/app_router.dart';
import 'app/theme/app_theme.dart';
import 'supabase_options.dart';
import 'ui/features/auth/widgets/shared_device_host.dart';
import 'ui/features/common/widgets/app_toast.dart';
import 'ui/features/patient/controllers/draft_persistence.dart';
import 'data/services/facility_identity.dart';
import 'data/services/realtime_channel_counter.dart';
import 'data/services/secure_session_storage.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();

  // Hide the top status bar to maximize clinical workspace on tablets and mobile devices
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.manual,
    overlays: [SystemUiOverlay.bottom],
  );

  try {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: supabaseAnonKey,
      // Shared ward tablets: the session lives in the keystore, not in plain
      // preferences that a backup or another app can read.
      authOptions: FlutterAuthClientOptions(
        localStorage: SecureSessionStorage.forPlatform(),
      ),
    );
  } catch (e) {
    debugPrint("Supabase configuration not detected or initialized: $e");
  }

  // Debug builds log the realtime channels held, against the server's 100.
  RealtimeChannelCounter.start();

  // Unsaved form input from the last run, read off disk before anything can
  // ask for it: FormDraftStore restores synchronously in its constructor, so
  // the load has to have happened by the time the first chart opens.
  await DraftPersistence.instance.warmUp();

  // Initialize global bindings
  InitialBinding().dependencies();

  runApp(const FieldHospitalApp());
}

class NoStretchScrollBehavior extends ScrollBehavior {
  const NoStretchScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics();
  }

  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class FieldHospitalApp extends StatelessWidget {
  const FieldHospitalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp.router(
      title: FacilityIdentity.defaultName,
      onGenerateTitle: (_) => FacilityIdentity.currentName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      scrollBehavior: const NoStretchScrollBehavior(),
      defaultTransition: Transition.noTransition,
      transitionDuration: Duration.zero,
      routeInformationParser: AppRouter.router.routeInformationParser,
      routerDelegate: AppRouter.router.routerDelegate,
      routeInformationProvider: AppRouter.router.routeInformationProvider,
      // The router's own dispatcher, except that back does nothing while locked.
      backButtonDispatcher: appBackButtonDispatcher,
      // Above every route and dialog: tracks activity for the idle lock and
      // draws the lock itself. See docs/shared-device-auth-design.md §6.5.
      // The user's text size applies above everything else here, so the lock,
      // toasts, dialogs and every route scale together (AppTextScaling).
      builder: (context, child) => AppTextScaling(
        child: SharedDeviceHost(child: ToastHost(child: child ?? const SizedBox.shrink())),
      ),
    );
  }
}
