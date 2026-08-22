import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';

import '../../ui/features/auth/controllers/auth_controller.dart';
import '../../ui/features/auth/views/login_view.dart';
import '../../ui/features/auth/views/user_profile_view.dart';
import '../../ui/features/dashboard/views/dashboard_view.dart';
import '../../ui/features/patient/views/patient_detail_view.dart';
import '../../ui/features/patient/views/patient_timeline_view.dart';
import '../../ui/features/patient/views/encounter_detail_view.dart';
import '../../ui/features/patient/views/encounter_form_view.dart';
import '../../ui/features/patient/views/er_end_visit_form_view.dart';
import '../../ui/features/patient/views/vitals_form_view.dart';
import '../../ui/features/patient/views/anthropometrics_history_view.dart';
import '../../ui/features/patient/views/clinical_entry_form_view.dart';
import '../../ui/features/lab/views/lab_form_view.dart';
import '../../ui/features/radiology/views/radiology_form_view.dart';
import '../../ui/features/common/views/not_found_view.dart';
import 'app_routes.dart';

class GoRouterRefreshStream extends ChangeNotifier {
  late final StreamSubscription<dynamic> _subscription;

  GoRouterRefreshStream(Stream<dynamic> stream) {
    notifyListeners();
    _subscription = stream.listen((_) => notifyListeners());
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

class AppRouter {
  static GlobalKey<NavigatorState> get rootNavigatorKey => Get.key;

  static GoRouter get router => _router;

  static final GoRouter _router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.DASHBOARD,
    refreshListenable: _getAuthRefreshListenable(),
    redirect: (context, state) {
      final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
      final isLoggedIn = authCtrl?.user.value != null;
      final isLoggingIn = state.matchedLocation == Routes.LOGIN;

      if (!isLoggedIn) {
        if (isLoggingIn) return null;
        final requested = state.matchedLocation + (state.uri.query.isNotEmpty ? '?${state.uri.query}' : '');
        return '${Routes.LOGIN}?redirect=${Uri.encodeComponent(requested)}';
      }

      if (isLoggingIn && isLoggedIn) {
        final redirectUrl = state.uri.queryParameters['redirect'];
        if (redirectUrl != null && redirectUrl.isNotEmpty && redirectUrl != Routes.LOGIN) {
          return redirectUrl;
        }
        return Routes.DASHBOARD;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        redirect: (context, state) => Routes.DASHBOARD,
      ),
      GoRoute(
        path: Routes.LOGIN,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const LoginView(),
        ),
      ),

      // Main Shell & Dashboard Navigation
      GoRoute(
        path: Routes.DASHBOARD,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: DashboardView.overview(),
        ),
      ),
      GoRoute(
        path: Routes.PATIENTS,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: DashboardView.patients(),
        ),
      ),
      GoRoute(
        path: Routes.OPD_PORTAL,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: DashboardView.opdPortal(),
        ),
      ),
      GoRoute(
        path: Routes.ER_PORTAL,
        pageBuilder: (context, state) {
          final encounterId = state.uri.queryParameters['encounterId'];
          if (encounterId != null && encounterId.isNotEmpty) {
            return NoTransitionPage<void>(
              key: ValueKey('er_portal_encounter_$encounterId'),
              child: EncounterDetailView(encounterId: encounterId),
            );
          }
          return NoTransitionPage<void>(
            key: const ValueKey('er_portal'),
            child: DashboardView.erPortal(),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ER_PORTAL}/:encounterId',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('er_portal_path_$encounterId'),
            child: EncounterDetailView(encounterId: encounterId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ER_PORTAL}/:encounterId/patient/:patientId',
        pageBuilder: (context, state) {
          final patientId = state.pathParameters['patientId'];
          return NoTransitionPage<void>(
            key: ValueKey('er_portal_enc_${state.pathParameters['encounterId']}_patient_$patientId'),
            child: PatientDetailView(patientId: patientId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/encounter/:encounterId',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('er_portal_enc_${state.pathParameters['erEncounterId']}_patient_${state.pathParameters['patientId']}_encounter_$encounterId'),
            child: EncounterDetailView(encounterId: encounterId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ER_PORTAL}/:encounterId/vital',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('er_portal_vital_$encounterId'),
            child: VitalsFormView(encounterIdParam: encounterId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/encounter/:encounterId/vital',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('er_portal_enc_${state.pathParameters['erEncounterId']}_patient_${state.pathParameters['patientId']}_encounter_${encounterId}_vital'),
            child: VitalsFormView(encounterIdParam: encounterId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/vital',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['erEncounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('er_portal_patient_vital_$encounterId'),
            child: VitalsFormView(encounterIdParam: encounterId),
          );
        },
      ),
      GoRoute(
        path: Routes.OT_PORTAL,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: DashboardView.otPortal(),
        ),
      ),
      GoRoute(
        path: Routes.INPATIENT_PORTAL,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: DashboardView.inpatientPortal(),
        ),
      ),
      GoRoute(
        path: Routes.SETTINGS,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: DashboardView.settings(),
        ),
      ),
      GoRoute(
        path: Routes.LAB_PORTAL,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: DashboardView.labPortal(),
        ),
      ),
      GoRoute(
        path: Routes.RADIOLOGY_PORTAL,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: DashboardView.radiologyPortal(),
        ),
      ),
      GoRoute(
        path: Routes.USER_MANAGEMENT,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: DashboardView.userManagement(),
        ),
      ),
      GoRoute(
        path: '/profile',
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const UserProfileView(),
        ),
      ),

      // Record Details with Path Parameters
      GoRoute(
        path: '${Routes.PATIENTS}/:patientId',
        pageBuilder: (context, state) {
          final patientId = state.pathParameters['patientId'];
          final encounterId = state.uri.queryParameters['encounterId'];
          if (encounterId != null && encounterId.isNotEmpty) {
            return NoTransitionPage<void>(
              key: ValueKey('patient_${patientId}_encounter_$encounterId'),
              child: EncounterDetailView(encounterId: encounterId),
            );
          }
          return NoTransitionPage<void>(
            key: ValueKey('patient_$patientId'),
            child: PatientDetailView(patientId: patientId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.PATIENTS}/:patientId/timeline',
        pageBuilder: (context, state) {
          final patientId = state.pathParameters['patientId'];
          final encounterId = state.uri.queryParameters['encounterId'];
          if (encounterId != null && encounterId.isNotEmpty) {
            return NoTransitionPage<void>(
              key: ValueKey('timeline_${patientId}_encounter_$encounterId'),
              child: EncounterDetailView(encounterId: encounterId),
            );
          }
          return NoTransitionPage<void>(
            key: ValueKey('timeline_$patientId'),
            child: PatientTimelineView(patientId: patientId),
          );
        },
      ),
      GoRoute(
        path: Routes.PATIENT_TIMELINE,
        pageBuilder: (context, state) {
          final patientId = state.uri.queryParameters['patientId'];
          final encounterId = state.uri.queryParameters['encounterId'];
          if (encounterId != null && encounterId.isNotEmpty) {
            return NoTransitionPage<void>(
              key: ValueKey('pt_timeline_enc_$encounterId'),
              child: EncounterDetailView(encounterId: encounterId),
            );
          }
          return NoTransitionPage<void>(
            key: ValueKey('pt_timeline_$patientId'),
            child: PatientTimelineView(patientId: patientId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.PATIENTS}/:patientId/encounters/new',
        pageBuilder: (context, state) {
          final patientId = state.pathParameters['patientId'];
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: EncounterFormView(patientIdParam: patientId),
          );
        },
      ),
      GoRoute(
        path: Routes.ENCOUNTER_FORM,
        pageBuilder: (context, state) => NoTransitionPage<void>(
          key: state.pageKey,
          child: const EncounterFormView(),
        ),
      ),
      GoRoute(
        path: '${Routes.ENCOUNTER}/:encounterId',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('encounter_path_$encounterId'),
            child: EncounterDetailView(encounterId: encounterId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.PATIENTS}/:patientId/encounter/:encounterId',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('patient_enc_path_${state.pathParameters['patientId']}_$encounterId'),
            child: EncounterDetailView(encounterId: encounterId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.PATIENTS}/:patientId/encounter/:encounterId/vital',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('patient_enc_vital_${state.pathParameters['patientId']}_$encounterId'),
            child: VitalsFormView(
              encounterIdParam: encounterId,
            ),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ENCOUNTER}/:encounterId/vital',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('encounter_vital_$encounterId'),
            child: VitalsFormView(encounterIdParam: encounterId),
          );
        },
      ),
      GoRoute(
        path: '/encounters/:encounterId',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: EncounterDetailView(encounterId: encounterId),
          );
        },
      ),
      GoRoute(
        path: '/encounters',
        pageBuilder: (context, state) {
          final encounterId = state.uri.queryParameters['encounterId'];
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: EncounterDetailView(encounterId: encounterId),
          );
        },
      ),
      GoRoute(
        path: '/encounters/:encounterId/vital',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('encounter_vital_$encounterId'),
            child: VitalsFormView(encounterIdParam: encounterId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ENCOUNTER_DETAILS}/:encounterId/vital',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('encounter_details_vital_$encounterId'),
            child: VitalsFormView(encounterIdParam: encounterId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ENCOUNTER_DETAILS}/:encounterId',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: EncounterDetailView(encounterId: encounterId),
          );
        },
      ),
      GoRoute(
        path: Routes.ENCOUNTER_DETAILS,
        pageBuilder: (context, state) {
          final encounterId = state.uri.queryParameters['encounterId'];
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: EncounterDetailView(encounterId: encounterId),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ER_END_VISIT}/:encounterId',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: ErEndVisitFormView(encounterId: encounterId),
          );
        },
      ),
      GoRoute(
        path: Routes.ER_END_VISIT,
        pageBuilder: (context, state) {
          final encounterId = state.uri.queryParameters['encounterId'];
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: ErEndVisitFormView(encounterId: encounterId),
          );
        },
      ),

      // Lab Request Detail (from Lab Portal)
      GoRoute(
        path: '${Routes.LAB_PORTAL}/:requestId',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: LabFormView(extra: extra),
          );
        },
      ),

      // Radiology Request Detail (from Radiology Portal)
      GoRoute(
        path: '${Routes.RADIOLOGY_PORTAL}/:requestId',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: RadiologyFormView(extra: extra),
          );
        },
      ),

      // Anthropometric History Routes
      GoRoute(
        path: '${Routes.ER_PORTAL}/:encounterId/anthropometric',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          final patientId = state.uri.queryParameters['patientId'];
          return NoTransitionPage<void>(
            key: ValueKey('er_portal_anthropometric_$encounterId'),
            child: AnthropometricsHistoryView(
              encounterIdParam: encounterId,
              patientIdParam: patientId,
            ),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/encounter/:encounterId/anthropometric',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          final patientId = state.pathParameters['patientId'];
          return NoTransitionPage<void>(
            key: ValueKey('er_portal_enc_${state.pathParameters['erEncounterId']}_patient_${patientId}_encounter_${encounterId}_anthropometric'),
            child: AnthropometricsHistoryView(
              encounterIdParam: encounterId,
              patientIdParam: patientId,
            ),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/anthropometric',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['erEncounterId'];
          final patientId = state.pathParameters['patientId'];
          return NoTransitionPage<void>(
            key: ValueKey('er_portal_patient_anthropometric_${encounterId}_$patientId'),
            child: AnthropometricsHistoryView(
              encounterIdParam: encounterId,
              patientIdParam: patientId,
            ),
          );
        },
      ),
      GoRoute(
        path: '${Routes.PATIENTS}/:patientId/anthropometric',
        pageBuilder: (context, state) {
          final patientId = state.pathParameters['patientId'];
          final encounterId = state.uri.queryParameters['encounterId'];
          return NoTransitionPage<void>(
            key: ValueKey('patient_anthropometric_$patientId'),
            child: AnthropometricsHistoryView(
              encounterIdParam: encounterId,
              patientIdParam: patientId,
            ),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ENCOUNTER}/:encounterId/anthropometric',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          final patientId = state.uri.queryParameters['patientId'];
          return NoTransitionPage<void>(
            key: ValueKey('encounter_path_anthropometric_$encounterId'),
            child: AnthropometricsHistoryView(
              encounterIdParam: encounterId,
              patientIdParam: patientId,
            ),
          );
        },
      ),
      GoRoute(
        path: '${Routes.PATIENTS}/:patientId/encounter/:encounterId/anthropometric',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          final patientId = state.pathParameters['patientId'];
          return NoTransitionPage<void>(
            key: ValueKey('patient_enc_anthropometric_${patientId}_$encounterId'),
            child: AnthropometricsHistoryView(
              encounterIdParam: encounterId,
              patientIdParam: patientId,
            ),
          );
        },
      ),
      GoRoute(
        path: '/encounters/:encounterId/anthropometric',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          final patientId = state.uri.queryParameters['patientId'];
          return NoTransitionPage<void>(
            key: ValueKey('encounter_anthropometric_$encounterId'),
            child: AnthropometricsHistoryView(
              encounterIdParam: encounterId,
              patientIdParam: patientId,
            ),
          );
        },
      ),
      GoRoute(
        path: '${Routes.ENCOUNTER_DETAILS}/:encounterId/anthropometric',
        pageBuilder: (context, state) {
          final encounterId = state.pathParameters['encounterId'];
          final patientId = state.uri.queryParameters['patientId'];
          return NoTransitionPage<void>(
            key: ValueKey('encounter_details_anthropometric_$encounterId'),
            child: AnthropometricsHistoryView(
              encounterIdParam: encounterId,
              patientIdParam: patientId,
            ),
          );
        },
      ),
      GoRoute(
        path: Routes.ANTHROPOMETRIC,
        pageBuilder: (context, state) {
          final encounterId = state.uri.queryParameters['encounterId'];
          final patientId = state.uri.queryParameters['patientId'];
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: AnthropometricsHistoryView(
              encounterIdParam: encounterId,
              patientIdParam: patientId,
            ),
          );
        },
      ),
      GoRoute(
        path: Routes.CLINICAL_ENTRY_FORM,
        pageBuilder: (context, state) {
          final patientId = state.uri.queryParameters['patientId'];
          final encounterId = state.uri.queryParameters['encounterId'];
          final entryType = state.uri.queryParameters['type'];
          return NoTransitionPage<void>(
            key: state.pageKey,
            child: ClinicalEntryFormView(
              patientIdParam: patientId,
              encounterIdParam: encounterId,
              entryTypeParam: entryType,
            ),
          );
        },
      ),
      GoRoute(
        path: '/patients/:patientId/encounter/:encounterId/entry',
        pageBuilder: (context, state) {
          final patientId = state.pathParameters['patientId'];
          final encounterId = state.pathParameters['encounterId'];
          final entryType = state.uri.queryParameters['type'];
          return NoTransitionPage<void>(
            key: ValueKey('clinical_entry_${encounterId}_$patientId'),
            child: ClinicalEntryFormView(
              patientIdParam: patientId,
              encounterIdParam: encounterId,
              entryTypeParam: entryType,
            ),
          );
        },
      ),
    ],
    errorBuilder: (context, state) => NotFoundView(path: state.uri.toString()),
  );

  static Listenable _getAuthRefreshListenable() {
    if (Get.isRegistered<AuthController>()) {
      return GoRouterRefreshStream(Get.find<AuthController>().user.stream);
    }
    return ChangeNotifier();
  }
}
