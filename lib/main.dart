import 'package:flutter/material.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:get/get.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app/bindings/initial_binding.dart';
import 'app/routes/app_router.dart';
import 'app/theme/app_theme.dart';
import 'data/services/service_provider.dart';
import 'firebase_options.dart';
import 'supabase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();

  // Dynamic fail-safe Firebase initialization
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    debugPrint("Firebase configuration not detected or initialized: $e");
    debugPrint("ICRC Field Hospital Patient Management System will proceed utilizing the local mock data engine.");
  }

  // Phase 4: initialize Supabase whenever ServiceProvider.kUseSupabaseBackend
  // is on (build with --dart-define=USE_SUPABASE_BACKEND=true). Off by
  // default — Firebase stays the active backend until the Supabase path has
  // been exercised in a real browser session, not just unit-tested.
  if (ServiceProvider.kUseSupabaseBackend) {
    try {
      await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
    } catch (e) {
      debugPrint("Supabase configuration not detected or initialized: $e");
    }
  }

  // Initialize global bindings
  InitialBinding().dependencies();

  runApp(const ICRCFieldHospitalApp());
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
}

class ICRCFieldHospitalApp extends StatelessWidget {
  const ICRCFieldHospitalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp.router(
      title: 'ICRC Field Hospital Patient Management System',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      scrollBehavior: const NoStretchScrollBehavior(),
      defaultTransition: Transition.noTransition,
      transitionDuration: Duration.zero,
      routeInformationParser: AppRouter.router.routeInformationParser,
      routerDelegate: AppRouter.router.routerDelegate,
      routeInformationProvider: AppRouter.router.routeInformationProvider,
      backButtonDispatcher: AppRouter.router.backButtonDispatcher,
    );
  }
}
