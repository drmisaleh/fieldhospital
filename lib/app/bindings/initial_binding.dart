import 'dart:async';
import 'package:get/get.dart';
import '../../data/models/app_permissions.dart';
import '../theme/app_text_scale.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/badge_auth_client.dart';
import '../../data/services/device_settings.dart';
import '../../data/services/facility_identity.dart';
import '../../data/services/database_service.dart';
import '../../data/services/lexicon/lexicon_service.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/storage_service.dart';
import '../../data/services/service_provider.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/surface_layout_repository.dart';
import '../../data/repositories/patient_repository.dart';
import '../../data/repositories/surgery_repository.dart';
import '../../data/repositories/roster_repository.dart';
import '../../ui/features/auth/controllers/auth_controller.dart';
import '../../ui/features/dashboard/widgets/dashboard_home_widgets.dart';
import '../../ui/features/patient/widgets/encounter/overview/encounter_overview_widgets.dart';
import '../../ui/features/workspace/widget_surface/controllers/surface_layout_primer.dart';
import '../../ui/features/workspace/widget_surface/models/surface_widget.dart';
import '../../ui/features/auth/controllers/switch_user_controller.dart';
import '../../ui/features/patient/controllers/patient_controller.dart';
import '../../ui/features/patient/controllers/patient_session_registry.dart';
import '../../ui/features/surgery/controllers/surgery_controller.dart';
import '../../ui/features/dashboard/controllers/dashboard_controller.dart';
import '../../ui/features/notifications/controllers/notification_controller.dart';
import '../../ui/features/workspace/controllers/tabs_controller.dart';
import '../../ui/features/roster/controllers/roster_controller.dart';
import '../../ui/features/mci/controllers/mci_controller.dart';

class InitialBinding extends Bindings {
  @override
  void dependencies() {
    // 1. Service Switcher Provider
    Get.put<ServiceProvider>(ServiceProvider(), permanent: true);

    // 2. Register Proxies for Services
    Get.put<AuthService>(DelegatingAuthService(), permanent: true);
    Get.put<DatabaseService>(DelegatingDatabaseService(), permanent: true);
    Get.put<StorageService>(DelegatingStorageService(), permanent: true);
    Get.put<NotificationService>(
      DelegatingNotificationService(),
      permanent: true,
    );

    // 3. Register Domain Repositories
    Get.put<AuthRepository>(AuthRepository(Get.find<AuthService>()), permanent: true);
    Get.put<PatientRepository>(PatientRepository(Get.find<DatabaseService>()), permanent: true);
    Get.put<SurgeryRepository>(SurgeryRepository(Get.find<DatabaseService>()), permanent: true);
    Get.put<RosterRepository>(RosterRepository(Get.find<DatabaseService>()), permanent: true);
    // Per-user screen arrangements (docs/customisable-widget-surfaces-design.md).
    // Registered app-wide because the store is shared by every surface, while a
    // layout controller is created by the surface that needs it.
    Get.put<SurfaceLayoutRepository>(
      SurfaceLayoutRepository(Get.find<DatabaseService>()),
      permanent: true,
    );

    // 4. Register Feature Controllers
    // Owns one chart session per open tab; both PatientController's legacy
    // shims and TabsController read focus from here.
    //
    // A chart's session opens only for someone who may see the chart; asked
    // lazily, because AuthController is registered just below.
    final sessions = Get.put<PatientSessionRegistry>(
      PatientSessionRegistry(
        mayOpenChart: () =>
            Get.isRegistered<AuthController>() &&
            Get.find<AuthController>().can(AppPermissions.viewPatientChart),
      ),
      permanent: true,
    );
    // Before AuthController, which applies the signed-in user's text size
    // to it from onInit.
    Get.put<AppTextScaleController>(AppTextScaleController(), permanent: true);
    final auth = Get.put<AuthController>(
      AuthController(Get.find<AuthRepository>()),
      permanent: true,
    );
    ever(auth.rolesLoaded, (_) => sessions.reopen());
    ever(auth.user, (_) => sessions.reopen());
    // Shared-device badge sign-in (docs/shared-device-auth-design.md). After
    // AuthController, because switching adopts sessions through it.
    unawaited(Get.put<DeviceSettings>(DeviceSettings(), permanent: true).load());
    // The facility's name, for the title bar and every printout; reads the
    // database once a user signs in.
    Get.put<FacilityIdentity>(FacilityIdentity(), permanent: true);
    Get.put<BadgeAuthClient>(SupabaseBadgeAuthClient(), permanent: true);
    Get.put<SwitchUserController>(SwitchUserController(), permanent: true);

    // Per-user screen arrangements. After AuthController and SwitchUserController,
    // because the primer watches the signed-in user and clears the cache when it
    // changes — which on a shared tablet is a badge switch, not a sign-out.
    SurfaceRegistries.register(EncounterOverviewWidgets.instance);
    SurfaceRegistries.register(DashboardHomeWidgets.instance);
    Get.put<SurfaceLayoutPrimer>(SurfaceLayoutPrimer(), permanent: true);
    // The note composer's spellcheck lexicon. Loads in the background and
    // flags nothing until it has; before PatientController, which feeds it
    // the formulary and the allergen and lab catalogs as they load.
    unawaited(Get.put<LexiconService>(LexiconService(), permanent: true).load());
    Get.put<PatientController>(PatientController(Get.find<PatientRepository>()), permanent: true);
    Get.put<SurgeryController>(SurgeryController(Get.find<SurgeryRepository>()), permanent: true);
    Get.put<DashboardController>(DashboardController(), permanent: true);
    Get.put<MciController>(MciController(), permanent: true);
    // After AuthController: the inbox binds to whoever is signed in, and
    // rebinds on every change of user.
    Get.put<NotificationController>(
      NotificationController(
        Get.find<NotificationService>(),
        Get.find<AuthController>(),
      ),
      permanent: true,
    );
    Get.put<RosterController>(
      RosterController(Get.find<RosterRepository>(), Get.find<AuthRepository>()),
      permanent: true,
    );
    // Registered after PatientController: it titles tabs from the patient corpus.
    Get.put<TabsController>(TabsController(), permanent: true);
  }
}
