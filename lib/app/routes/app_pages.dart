import 'package:get/get.dart';
import '../../ui/features/auth/views/login_view.dart';
import '../../ui/features/dashboard/views/dashboard_view.dart';
import '../../ui/features/patient/views/patient_detail_view.dart';
import '../../ui/features/patient/views/encounter_form_view.dart';
import '../../ui/features/patient/views/encounter_detail_view.dart';
import '../../ui/features/patient/views/patient_timeline_view.dart';
import '../../ui/features/patient/views/er_end_visit_form_view.dart';
import '../../ui/features/surgery/views/surgical_dossier_view.dart';
import '../../../../data/models/clinical_action_models.dart';
import 'app_routes.dart';


class AppPages {
  static const INITIAL = Routes.LOGIN;

  static final routes = [
    GetPage(
      name: Routes.LOGIN,
      page: () => const LoginView(),
      transition: Transition.fadeIn,
    ),
    GetPage(
      name: Routes.DASHBOARD,
      page: () => DashboardView.overview(),
      transition: Transition.noTransition,
    ),
    GetPage(
      name: Routes.PATIENTS,
      page: () => DashboardView.patients(),
      transition: Transition.noTransition,
    ),
    GetPage(
      name: Routes.PATIENT_DETAILS,
      page: () => const PatientDetailView(),
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: Routes.ENCOUNTER_FORM,
      page: () => const EncounterFormView(),
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: Routes.ENCOUNTER_DETAILS,
      page: () => const EncounterDetailView(),
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: Routes.OT_PORTAL,
      page: () => DashboardView.otPortal(),
      transition: Transition.noTransition,
    ),
    GetPage(
      name: '${Routes.DOSSIER}/:id',
      page: () => SurgicalDossierView(
        surgeryId: Get.parameters['id'],
        surgery: Get.arguments as SurgeryActionOrder?,
      ),
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: Routes.OPD_PORTAL,
      page: () => DashboardView.opdPortal(),
      transition: Transition.noTransition,
    ),
    GetPage(
      name: Routes.ER_PORTAL,
      page: () => DashboardView.erPortal(),
      transition: Transition.noTransition,
    ),
    GetPage(
      name: Routes.INPATIENT_PORTAL,
      page: () => DashboardView.inpatientPortal(),
      transition: Transition.noTransition,
    ),
    GetPage(
      name: Routes.SETTINGS,
      page: () => DashboardView.settings(),
      transition: Transition.noTransition,
    ),
    GetPage(
      name: Routes.LAB_PORTAL,
      page: () => DashboardView.labPortal(),
      transition: Transition.noTransition,
    ),
    GetPage(
      name: Routes.RADIOLOGY_PORTAL,
      page: () => DashboardView.radiologyPortal(),
      transition: Transition.noTransition,
    ),
    GetPage(
      name: Routes.PATIENT_TIMELINE,
      page: () => const PatientTimelineView(),
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: Routes.ER_END_VISIT,
      page: () => const ErEndVisitFormView(),
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: Routes.USER_MANAGEMENT,
      page: () => DashboardView.userManagement(),
      transition: Transition.noTransition,
    ),
  ];
}
