import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';

import '../../ui/features/auth/controllers/auth_controller.dart';
import '../../ui/features/auth/views/login_view.dart';
import '../../ui/features/auth/views/user_profile_view.dart';
import '../../ui/features/dashboard/views/dashboard_view.dart';
import '../../ui/features/dashboard/controllers/dashboard_controller.dart';
import '../../ui/features/patient/views/patient_detail_view.dart';
import '../../ui/features/patient/views/encounter_detail_view.dart';
import '../../ui/features/patient/views/er_encounter_view.dart';
import '../../ui/features/patient/views/opd_encounter_view.dart';
import '../../data/models/clinical_service.dart';
import '../../ui/features/patient/views/encounter_form_view.dart';
import '../../ui/features/patient/views/vitals_form_view.dart';
import '../../ui/features/patient/views/anthropometrics_history_view.dart';
import '../../ui/features/patient/views/clinical_plan_form_view.dart';
import '../../ui/features/lab/views/lab_form_view.dart';
import '../../ui/features/radiology/views/radiology_form_view.dart';
import '../../ui/features/surgery/views/surgical_dossier_view.dart';
import '../../ui/features/roster/views/roster_view.dart';
import '../../ui/features/roster/views/roster_config_view.dart';
import '../../data/models/app_permissions.dart';
import '../../data/models/clinical_action_models.dart';
import '../../data/models/clinical_plan_model.dart';
import '../../ui/features/workspace/views/workspace_shell.dart';
import '../../ui/features/common/views/not_found_view.dart';
import '../../ui/widgets/authorized.dart';
import 'app_links.dart';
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
  /// Landing screens gated as a whole. These match the dashboard tiles exactly,
  /// so an unauthorized user never sees an entry point and a hand-typed URL
  /// lands back on the dashboard.
  ///
  /// Deliberately exact-match, not prefix-match: sub-paths such as
  /// `/er-portal/:id/vital` are reached from patient screens too, so gating
  /// them on the portal permission would block clinicians who legitimately
  /// hold the action permission. Those are gated per-page by [_guard] instead.
  static const Map<String, String> _sectionPermissions = {
    // The register of every patient. Opening one of them is a separate
    // question, asked by the workspace shell of every chart location.
    Routes.PATIENTS: AppPermissions.accessPatientDirectory,
    // Every patient not yet identified: a view of the same register.
    Routes.UNIDENTIFIED: AppPermissions.accessPatientDirectory,
    Routes.USER_MANAGEMENT: AppPermissions.manageUsers,
    // Routes.ROSTER is deliberately absent: reading the roster is open to
    // every signed-in user, matching the database's own select policy.
    Routes.ROSTER_CONFIG: AppPermissions.configureRoster,
    Routes.OT_PORTAL: AppPermissions.accessOtPortal,
    Routes.LAB_PORTAL: AppPermissions.accessLabPortal,
    Routes.RADIOLOGY_PORTAL: AppPermissions.accessRadiologyPortal,
    Routes.PHARMACY_PORTAL: AppPermissions.accessPharmacyPortal,
    Routes.BLOOD_BANK: AppPermissions.accessBloodBank,
    Routes.ER_PORTAL: AppPermissions.accessErPortal,
    Routes.MCI_PORTAL: AppPermissions.accessErPortal,
    Routes.OPD_PORTAL: AppPermissions.accessOpdPortal,
    Routes.INPATIENT_PORTAL: AppPermissions.accessInpatientPortal,
    // The waiting lists are the patients the hospital is carrying between
    // visits, so they ride the permission that already means "see who we are
    // carrying" rather than inventing one the role matrix has never heard of.
    Routes.PATHWAYS_PORTAL: AppPermissions.accessInpatientPortal,
    Routes.PHYSIO_PORTAL: AppPermissions.accessPhysioPortal,
    Routes.MHPSS_PORTAL: AppPermissions.accessMhpssPortal,
    // Results are signed off by whoever may place orders (review_result).
    Routes.RESULTS_INBOX: AppPermissions.createClinicalPlan,
    Routes.SETTINGS: AppPermissions.configureFacility,
  };

  /// Other permissions that open a section too: the radiology portal's
  /// Ultrasound view is the doctors who perform ultrasound's.
  static const Map<String, List<String>> _sectionAlsoOpenedBy = {
    Routes.RADIOLOGY_PORTAL: [AppPermissions.performUltrasound],
  };

  /// Whether someone holding the permissions [can] answers for may open
  /// [location]. A location the table does not gate is open.
  static bool mayOpenSection(String location, bool Function(String permission) can) {
    final required = _sectionPermissions[location];
    if (required == null) return true;
    return can(required) || (_sectionAlsoOpenedBy[location] ?? const []).any(can);
  }

  /// The permission a dashboard section needs, or null when it is open to
  /// anyone signed in. Public so a test can assert a new portal was actually
  /// gated rather than merely routed.
  static String? sectionPermissionFor(String location) =>
      _sectionPermissions[location];

  /// Wraps a form/action screen in a permission gate. Unlike a redirect this
  /// tells the user which permission they are missing instead of silently
  /// returning them to the dashboard.
  static Widget _guard(String permission, Widget child) =>
      Authorized.page(permission: permission, child: child);

  /// One page per lab request. go_router's own page key is the route
  /// pattern, which every request shares.
  @visibleForTesting
  static ValueKey<String> labRequestPageKey(String? requestId) =>
      ValueKey('lab_request_${requestId ?? ''}');

  /// One page per radiology request, likewise.
  @visibleForTesting
  static ValueKey<String> radiologyRequestPageKey(String? requestId) =>
      ValueKey('radiology_request_${requestId ?? ''}');

  /// A portal page's key suffix for its `?line=` (a service line's menu
  /// entry). The portals read their filters from the URL once, when they
  /// open, so moving between a line's entry and the general one must open a
  /// fresh page rather than reuse the old one.
  static String _lineSuffix(GoRouterState state) {
    final line = state.uri.queryParameters['line'];
    return line == null || line.isEmpty ? '' : '?line=$line';
  }

  /// The value of query parameter [name], or null when it is absent or blank.
  ///
  /// Several routes carry a legacy `?encounterId=`/`?patientId=` spelling that
  /// redirects when present and renders its own screen when not, so they need
  /// "named, or stay put" rather than "named, or empty string".
  static String? _named(GoRouterState state, String name) {
    final value = state.uri.queryParameters[name];
    return (value == null || value.isEmpty) ? null : value;
  }

  /// One page key for every encounter chart location, whichever tab it names.
  ///
  /// go_router keys a page by its route pattern, so `/encounters/:id` and
  /// `/encounters/:id/:tab` would be two different pages and clicking a tab
  /// would tear the chart down and rebuild it - streams rebound, scroll lost.
  /// Sharing the key lets the Navigator update the page in place. The value is
  /// the key the bare route already had, so nothing else changes.
  static const _encounterChartKey =
      ValueKey<String>('/encounters/:encounterId');

  static Page<void> _encounterChart(GoRouterState state) {
    final encId = state.pathParameters['encounterId'];
    final tabSlug = state.pathParameters['tab'];
    // An ER or clinic visit is its board, whichever tab a link names: the
    // tab opens beside it. The one exception is a tab of an MCI casualty
    // opened from the MCI portal, whose rapid mode is a view of the full
    // chart. There is no other way to the full chart for those visits: the
    // `?view=full` switch is gone, and an old link carrying it is ignored.
    final forceFullChart =
        tabSlug != null && state.uri.path.startsWith(Routes.MCI_PORTAL);

    return NoTransitionPage<void>(
      key: _encounterChartKey,
      child: EncounterChartDispatcher(
        encounterId: encId,
        tab: ChartTab.fromSlug(tabSlug) ??
            const ChartTab(EncounterTab.overview),
        forceFullChart: forceFullChart,
      ),
    );
  }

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

      // Section-level authorization. Only enforced once the permission matrix
      // has actually loaded: denying on an unfetched cache would bounce a
      // legitimate deep link or page refresh straight to the dashboard. The
      // refreshListenable below re-runs this redirect when the matrix arrives.
      if (authCtrl != null && authCtrl.permissionsReady) {
        if (!mayOpenSection(state.matchedLocation, authCtrl.can)) {
          return Routes.DASHBOARD;
        }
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

      // Every authenticated route lives inside the workspace shell, so the
      // sidebar/header — and, from Stage 2, the patient tab strip — persist
      // across navigation instead of being rebuilt per route.
      // See docs/patient-tabs-design.md.
      ShellRoute(
        builder: (context, state, child) => WorkspaceShell(
          location: state.uri.toString(),
          extra: state.extra,
          child: child,
        ),
        routes: [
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
          path: Routes.UNIDENTIFIED,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: DashboardView.unidentifiedPatients(),
          ),
        ),
        GoRoute(
          path: Routes.OPD_PORTAL,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: ValueKey('${state.pageKey.value}${_lineSuffix(state)}'),
            child: DashboardView.opdPortal(),
          ),
        ),
        GoRoute(
          path: Routes.ER_PORTAL,
          // `?encounterId=` on the portal used to render a chart in the
          // portal's own history slot. Only the bare portal renders here now.
          redirect: (context, state) {
            final encounterId = _named(state, 'encounterId');
            return encounterId == null ? null : AppLinks.encounter(encounterId);
          },
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: ValueKey('er_portal${_lineSuffix(state)}'),
            child: DashboardView.erPortal(),
          ),
        ),
        GoRoute(
          path: '${Routes.ER_PORTAL}/:encounterId',
          redirect: (context, state) =>
              AppLinks.encounter(state.pathParameters['encounterId']),
        ),
        GoRoute(
          path: '${Routes.ER_PORTAL}/:encounterId/patient/:patientId',
          // The ER encounter the clinician came from becomes a query
          // parameter, which is where the patient chart already looks for it.
          redirect: (context, state) => AppLinks.patient(
            state.pathParameters['patientId'],
            parentEncounterId: state.pathParameters['encounterId'],
          ),
        ),
        GoRoute(
          path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/encounter/:encounterId',
          redirect: (context, state) => AppLinks.encounter(
            state.pathParameters['encounterId'],
            parentEncounterId: state.pathParameters['erEncounterId'],
          ),
        ),
        GoRoute(
          path: '${Routes.ER_PORTAL}/:encounterId/vital',
          redirect: (context, state) =>
              AppLinks.encounterVitals(state.pathParameters['encounterId']),
        ),
        GoRoute(
          path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/encounter/:encounterId/vital',
          redirect: (context, state) =>
              AppLinks.encounterVitals(state.pathParameters['encounterId']),
        ),
        GoRoute(
          // No `/encounter/` segment: the ER encounter is the one being
          // charted, which is why this reads erEncounterId and not encounterId.
          path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/vital',
          redirect: (context, state) =>
              AppLinks.encounterVitals(state.pathParameters['erEncounterId']),
        ),
        GoRoute(
          path: Routes.MCI_PORTAL,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: DashboardView.mciPortal(
              initialTab: state.uri.queryParameters['tab'],
            ),
          ),
        ),
        GoRoute(
          path: '${Routes.MCI_PORTAL}/:encounterId',
          pageBuilder: (context, state) => _encounterChart(state),
        ),
        GoRoute(
          path: '${Routes.MCI_PORTAL}/:encounterId/:tab',
          pageBuilder: (context, state) => _encounterChart(state),
        ),
        GoRoute(
          path: Routes.OT_PORTAL,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: DashboardView.otPortal(),
          ),
        ),
        GoRoute(
          path: '${Routes.DOSSIER}/:id',
          pageBuilder: (context, state) {
            final surgeryId = state.pathParameters['id']!;
            final tabIndexStr = state.uri.queryParameters['tab'];
            final initialTabIndex = tabIndexStr != null ? int.tryParse(tabIndexStr) ?? 0 : 0;
            final extraSurgery = state.extra as SurgeryActionOrder?;
            return NoTransitionPage<void>(
              key: ValueKey('surgical_dossier_$surgeryId'),
              child: _guard(AppPermissions.accessOtPortal, SurgicalDossierView(
                surgeryId: surgeryId,
                surgery: extraSurgery,
                initialTabIndex: initialTabIndex,
              )),
            );
          },
        ),
        GoRoute(
          path: '${Routes.OT_PORTAL}/dossier/:id',
          pageBuilder: (context, state) {
            final surgeryId = state.pathParameters['id']!;
            final tabIndexStr = state.uri.queryParameters['tab'];
            final initialTabIndex = tabIndexStr != null ? int.tryParse(tabIndexStr) ?? 0 : 0;
            final extraSurgery = state.extra as SurgeryActionOrder?;
            return NoTransitionPage<void>(
              key: ValueKey('ot_portal_dossier_$surgeryId'),
              child: _guard(AppPermissions.accessOtPortal, SurgicalDossierView(
                surgeryId: surgeryId,
                surgery: extraSurgery,
                initialTabIndex: initialTabIndex,
              )),
            );
          },
        ),
        GoRoute(
          path: Routes.INPATIENT_PORTAL,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: ValueKey('${state.pageKey.value}${_lineSuffix(state)}'),
            child: DashboardView.inpatientPortal(),
          ),
        ),
        GoRoute(
          path: Routes.PATHWAYS_PORTAL,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: DashboardView.pathwaysPortal(),
          ),
        ),
        GoRoute(
          path: Routes.PHYSIO_PORTAL,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: DashboardView.physioPortal(),
          ),
        ),
        GoRoute(
          path: Routes.MHPSS_PORTAL,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: DashboardView.mhpssPortal(),
          ),
        ),
        GoRoute(
          path: Routes.RESULTS_INBOX,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: DashboardView.resultsInbox(),
          ),
        ),
        GoRoute(
          path: Routes.SETTINGS,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: DashboardView.settings(
              section: state.uri.queryParameters['section'],
            ),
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
          path: Routes.BLOOD_BANK,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: DashboardView.bloodBank(),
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
          path: Routes.PHARMACY_PORTAL,
          redirect: (context, state) => '${Routes.PHARMACY_PORTAL}/queue',
        ),
        GoRoute(
          path: '${Routes.PHARMACY_PORTAL}/:tab',
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: const ValueKey<String>('/pharmacy-portal'),
            child: DashboardView.pharmacyPortal(
              initialTab: state.pathParameters['tab'],
            ),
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
          path: Routes.ROSTER,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: const RosterView(),
          ),
        ),
        GoRoute(
          path: Routes.ROSTER_CONFIG,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: const Authorized.page(
              permission: AppPermissions.configureRoster,
              child: RosterConfigView(),
            ),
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
          // A location that says "patient" used to render an encounter chart
          // when `?encounterId=` was along for the ride. It now says so.
          redirect: (context, state) {
            final encounterId = _named(state, 'encounterId');
            return encounterId == null ? null : AppLinks.encounter(encounterId);
          },
          pageBuilder: (context, state) {
            final patientId = state.pathParameters['patientId'];
            return NoTransitionPage<void>(
              key: ValueKey('patient_$patientId'),
              child: PatientDetailView(patientId: patientId),
            );
          },
        ),
        GoRoute(
          // The separate timeline screen is retired: the patient page lists
          // every encounter. Old links and open tabs land there.
          path: '${Routes.PATIENTS}/:patientId/timeline',
          redirect: (context, state) {
            final encounterId = _named(state, 'encounterId');
            if (encounterId != null) return AppLinks.encounter(encounterId);
            return AppLinks.patient(state.pathParameters['patientId']);
          },
        ),
        GoRoute(
          // Legacy query spelling of a timeline; the patient owns the path now.
          path: Routes.PATIENT_TIMELINE,
          redirect: (context, state) {
            final encounterId = _named(state, 'encounterId');
            if (encounterId != null) return AppLinks.encounter(encounterId);
            return AppLinks.patient(_named(state, 'patientId'));
          },
        ),
        GoRoute(
          path: '${Routes.PATIENTS}/:patientId/encounters/new',
          pageBuilder: (context, state) {
            final patientId = state.pathParameters['patientId'];
            return NoTransitionPage<void>(
              key: state.pageKey,
              child: _guard(AppPermissions.createEncounter, EncounterFormView(patientIdParam: patientId)),
            );
          },
        ),
        GoRoute(
          path: Routes.ENCOUNTER_FORM,
          pageBuilder: (context, state) => NoTransitionPage<void>(
            key: state.pageKey,
            child: _guard(AppPermissions.createEncounter, const EncounterFormView()),
          ),
        ),
        GoRoute(
          path: '${Routes.ENCOUNTER}/:encounterId',
          redirect: (context, state) =>
              AppLinks.encounter(state.pathParameters['encounterId']),
        ),
        GoRoute(
          path: '${Routes.PATIENTS}/:patientId/encounter/:encounterId',
          redirect: (context, state) =>
              AppLinks.encounter(state.pathParameters['encounterId']),
        ),
        GoRoute(
          path: '${Routes.PATIENTS}/:patientId/encounter/:encounterId/vital',
          redirect: (context, state) =>
              AppLinks.encounterVitals(state.pathParameters['encounterId']),
        ),
        GoRoute(
          path: '${Routes.ENCOUNTER}/:encounterId/vital',
          redirect: (context, state) =>
              AppLinks.encounterVitals(state.pathParameters['encounterId']),
        ),
        GoRoute(
          path: '/encounters/:encounterId',
          pageBuilder: (context, state) => _encounterChart(state),
        ),
        GoRoute(
          path: '/encounters',
          redirect: (context, state) =>
              AppLinks.encounter(_named(state, 'encounterId')),
        ),
        GoRoute(
          path: '/encounters/:encounterId/vital',
          pageBuilder: (context, state) {
            final encounterId = state.pathParameters['encounterId'];
            return NoTransitionPage<void>(
              key: ValueKey('encounter_vital_$encounterId'),
              child: _guard(AppPermissions.recordVitals, VitalsFormView(encounterIdParam: encounterId)),
            );
          },
        ),
        GoRoute(
          path: '${Routes.ENCOUNTER_DETAILS}/:encounterId/vital',
          redirect: (context, state) =>
              AppLinks.encounterVitals(state.pathParameters['encounterId']),
        ),
        GoRoute(
          path: '${Routes.ENCOUNTER_DETAILS}/:encounterId',
          redirect: (context, state) =>
              AppLinks.encounter(state.pathParameters['encounterId']),
        ),
        GoRoute(
          path: Routes.ENCOUNTER_DETAILS,
          redirect: (context, state) =>
              AppLinks.encounter(_named(state, 'encounterId')),
        ),
        // The ER end-visit form is gone: every visit ends by carrying out a
        // disposition order, from the chart's Disposition / Referral tab.
        GoRoute(
          path: '${Routes.ER_END_VISIT}/:encounterId',
          redirect: (context, state) => AppLinks.encounter(
            state.pathParameters['encounterId'],
            tab: EncounterTab.disposition,
          ),
        ),
        GoRoute(
          path: Routes.ER_END_VISIT,
          redirect: (context, state) => AppLinks.encounter(
            _named(state, 'encounterId'),
            tab: EncounterTab.disposition,
          ),
        ),

        // Lab Request Detail (from Lab Portal)
        //
        // Keyed by the request, not the route pattern: state.pageKey is the
        // same for every request, so two of a patient's requests open in two
        // tabs shared one page, and the form - which reads its request once,
        // when it is first built - showed whichever had been opened last in
        // both.
        GoRoute(
          path: '${Routes.LAB_PORTAL}/:requestId',
          pageBuilder: (context, state) {
            final extra = state.extra as Map<String, dynamic>?;
            return NoTransitionPage<void>(
              key: labRequestPageKey(state.pathParameters['requestId']),
              child: _guard(AppPermissions.enterLabResults, LabFormView(extra: extra)),
            );
          },
        ),

        // Radiology Request Detail (from Radiology Portal); keyed the same way.
        GoRoute(
          path: '${Routes.RADIOLOGY_PORTAL}/:requestId',
          pageBuilder: (context, state) {
            final extra = state.extra as Map<String, dynamic>?;
            return NoTransitionPage<void>(
              key: radiologyRequestPageKey(state.pathParameters['requestId']),
              child: _guard(AppPermissions.uploadImaging, RadiologyFormView(extra: extra)),
            );
          },
        ),

        // Anthropometric History Routes
        GoRoute(
          path: '${Routes.ER_PORTAL}/:encounterId/anthropometric',
          redirect: (context, state) => AppLinks.encounterAnthropometrics(
            state.pathParameters['encounterId'],
            patientId: _named(state, 'patientId'),
          ),
        ),
        GoRoute(
          path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/encounter/:encounterId/anthropometric',
          redirect: (context, state) => AppLinks.encounterAnthropometrics(
            state.pathParameters['encounterId'],
            patientId: state.pathParameters['patientId'],
          ),
        ),
        GoRoute(
          // As with `/vital`, no `/encounter/` segment means the ER encounter
          // is the one being measured.
          path: '${Routes.ER_PORTAL}/:erEncounterId/patient/:patientId/anthropometric',
          redirect: (context, state) => AppLinks.encounterAnthropometrics(
            state.pathParameters['erEncounterId'],
            patientId: state.pathParameters['patientId'],
          ),
        ),
        GoRoute(
          // The patient-scoped form is canonical only when no encounter is
          // named: growth history for a patient with no encounter in hand.
          path: '${Routes.PATIENTS}/:patientId/anthropometric',
          redirect: (context, state) {
            final encounterId = _named(state, 'encounterId');
            return encounterId == null
                ? null
                : AppLinks.encounterAnthropometrics(
                    encounterId,
                    patientId: state.pathParameters['patientId'],
                  );
          },
          pageBuilder: (context, state) {
            final patientId = state.pathParameters['patientId'];
            return NoTransitionPage<void>(
              key: ValueKey('patient_anthropometric_$patientId'),
              child: _guard(AppPermissions.recordAnthropometrics, AnthropometricsHistoryView(
                patientIdParam: patientId,
              )),
            );
          },
        ),
        GoRoute(
          path: '${Routes.ENCOUNTER}/:encounterId/anthropometric',
          redirect: (context, state) => AppLinks.encounterAnthropometrics(
            state.pathParameters['encounterId'],
            patientId: _named(state, 'patientId'),
          ),
        ),
        GoRoute(
          path: '${Routes.PATIENTS}/:patientId/encounter/:encounterId/anthropometric',
          redirect: (context, state) => AppLinks.encounterAnthropometrics(
            state.pathParameters['encounterId'],
            patientId: state.pathParameters['patientId'],
          ),
        ),
        GoRoute(
          path: '/encounters/:encounterId/anthropometric',
          pageBuilder: (context, state) {
            final encounterId = state.pathParameters['encounterId'];
            final patientId = state.uri.queryParameters['patientId'];
            return NoTransitionPage<void>(
              key: ValueKey('encounter_anthropometric_$encounterId'),
              child: _guard(AppPermissions.recordAnthropometrics, AnthropometricsHistoryView(
                encounterIdParam: encounterId,
                patientIdParam: patientId,
              )),
            );
          },
        ),
        GoRoute(
          // Ahead of `:tab` as well, which would otherwise read `plan` as a tab
          // name and send it to the Overview.
          //
          // Gated on createClinicalPlan, like the save it leads to: without it
          // a clinician gets the not-authorized screen rather than a form they
          // could fill in but never save. That includes discharge planning,
          // which is reached through this form.
          path: '/encounters/:encounterId/plan',
          pageBuilder: (context, state) {
            final encounterId = state.pathParameters['encounterId'];
            final planId = _named(state, 'plan');
            return NoTransitionPage<void>(
              // Per encounter and plan, not per section: moving between
              // sections rewrites the URL and must not rebuild the form, but
              // adding to a plan is not the same form as starting one.
              key: ValueKey('encounter_plan_${encounterId}_${planId ?? 'new'}'),
              child: _guard(
                AppPermissions.createClinicalPlan,
                ClinicalPlanFormView(
                  encounterId: encounterId,
                  planId: planId,
                  section: ActionCategory.values
                          .asNameMap()[_named(state, 'section')] ??
                      ActionCategory.laboratory,
                  type: PlanType.values.asNameMap()[_named(state, 'type')] ??
                      (_named(state, 'type') != null
                          ? PlanType.fromString(_named(state, 'type'))
                          : null),
                ),
              ),
            );
          },
        ),
        GoRoute(
          // Orders placed outside any plan: the plan form without the plan.
          // Ahead of `:tab` for the same reason as `/plan`, and gated the same.
          path: '/encounters/:encounterId/order',
          pageBuilder: (context, state) {
            final encounterId = state.pathParameters['encounterId'];
            return NoTransitionPage<void>(
              key: ValueKey('encounter_order_$encounterId'),
              child: _guard(
                AppPermissions.createClinicalPlan,
                ClinicalPlanFormView(
                  encounterId: encounterId,
                  outsidePlan: true,
                  section: ActionCategory.values
                          .asNameMap()[_named(state, 'section')] ??
                      ActionCategory.laboratory,
                ),
              ),
            );
          },
        ),
        GoRoute(
          // An existing visit's form. Ahead of `:tab` for the same reason as
          // `/plan`.
          path: '/encounters/:encounterId/edit',
          pageBuilder: (context, state) {
            final encounterId = state.pathParameters['encounterId']!;
            return NoTransitionPage<void>(
              key: ValueKey('encounter_edit_$encounterId'),
              child: _guard(
                AppPermissions.editEncounter,
                EncounterEditView(encounterId: encounterId),
              ),
            );
          },
        ),
        GoRoute(
          // The selected chart tab. Declared after `/vital` and
          // `/anthropometric` on purpose: go_router takes the first route that
          // matches, and `:tab` would otherwise claim those as tab names.
          path: '/encounters/:encounterId/:tab',
          redirect: (context, state) {
            // A chart tab, or a composed module's key (its page is addressed
            // beside the chart's own tabs).
            final tab = ChartTab.fromSlug(state.pathParameters['tab']);
            if (tab != null && tab.tab != EncounterTab.overview) return null;
            // The default tab has one spelling, the bare chart. An unknown
            // name - a tab since renamed, a mistyped link - lands there too
            // rather than on a not-found page.
            return AppLinks.encounter(
              state.pathParameters['encounterId'],
              parentEncounterId: _named(state, 'parentEncounterId'),
            );
          },
          pageBuilder: (context, state) => _encounterChart(state),
        ),
        GoRoute(
          path: '${Routes.ENCOUNTER_DETAILS}/:encounterId/anthropometric',
          redirect: (context, state) => AppLinks.encounterAnthropometrics(
            state.pathParameters['encounterId'],
            patientId: _named(state, 'patientId'),
          ),
        ),
        GoRoute(
          // Legacy query spelling: the record it belongs to owns the path now.
          path: Routes.ANTHROPOMETRIC,
          redirect: (context, state) => AppLinks.patientAnthropometrics(
            _named(state, 'patientId'),
            encounterId: _named(state, 'encounterId'),
          ),
        ),
        GoRoute(
          // The per-type entry form. Notes are written in the composer on the
          // encounter's notes tab now; a bookmark of the old form still lands
          // on the right chart.
          path: Routes.CLINICAL_ENTRY_FORM,
          redirect: (context, state) => AppLinks.clinicalEntry(
            encounterId: state.uri.queryParameters['encounterId'],
          ),
        ),
        GoRoute(
          path: '${Routes.PATIENTS}/:patientId/encounter/:encounterId/entry',
          redirect: (context, state) => AppLinks.clinicalEntry(
            encounterId: state.pathParameters['encounterId'],
          ),
        ),
        ],
      ),
    ],
    errorBuilder: (context, state) => NotFoundView(path: state.uri.toString()),
  );

  static Listenable _getAuthRefreshListenable() {
    if (Get.isRegistered<AuthController>()) {
      final authCtrl = Get.find<AuthController>();
      // The permission matrix loads after the session does, so the redirect has
      // to re-run when it arrives — otherwise the first evaluation (with
      // permissionsReady still false) is the only one that ever happens.
      return Listenable.merge([
        GoRouterRefreshStream(authCtrl.user.stream),
        GoRouterRefreshStream(authCtrl.rolesLoaded.stream),
      ]);
    }
    return ChangeNotifier();
  }
}

/// Picks the chart a given encounter deserves: the ER and clinic boards for
/// those services, the full record for everything else.
///
/// An ER or clinic visit is one screen whichever link reached it. A link
/// that names a tab - the results inbox's Orders, the pharmacy's
/// Medications, a module - opens that tab in the board's panel rather than
/// swapping the board for the full chart.
///
/// Public so the route tests can assert what a location resolves to — the
/// invariant that every tab is one page carrying its own [tab] is worth
/// holding, and cannot be seen through a private type.
class EncounterChartDispatcher extends StatelessWidget {
  final String? encounterId;
  final ChartTab tab;

  /// The full chart whatever the service: only for a tab of an MCI casualty
  /// opened from the MCI portal, where the chart's rapid mode lives.
  final bool forceFullChart;

  const EncounterChartDispatcher({
    super.key,
    this.encounterId,
    required this.tab,
    required this.forceFullChart,
  });

  @override
  Widget build(BuildContext context) {
    if (forceFullChart) {
      return EncounterDetailView(
        encounterId: encounterId,
        tab: tab,
      );
    }

    final routerState = GoRouterState.of(context);
    final routerExtra = routerState.extra as Map<String, dynamic>?;
    final staticEncounter = routerExtra?['encounter'] as ClinicalService?;

    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    // An encounter older than the working set is fetched as it is opened.
    dashCtrl.requireEncounter(encounterId);

    return Obx(() {
      final enc = (encounterId != null
              ? dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == encounterId)
              : null) ??
          staticEncounter;

      return chartFor(encounterId: encounterId, encounter: enc, tab: tab);
    });
  }

  /// The chart [encounter] is shown in, open on [tab]: an ER visit's board
  /// or a clinic visit's sheet, with any tab but the Overview beside it;
  /// the full record for an admission, or while the encounter is unknown.
  ///
  /// Pure, so the rule - an ER or clinic visit never becomes the full chart
  /// by a link - can be held by a test without building either screen.
  static Widget chartFor({
    required String? encounterId,
    required ClinicalService? encounter,
    required ChartTab tab,
  }) {
    // The Overview is the board itself; any other tab opens beside it.
    final panel = tab.tab == EncounterTab.overview ? null : tab;

    if (encounter != null && encounter.type == ServiceType.er) {
      return ErEncounterView(
        encounterId: encounterId,
        staticEncounter: encounter,
        panel: panel,
      );
    }

    if (encounter != null && encounter.type == ServiceType.opd) {
      return OpdEncounterView(
        encounterId: encounterId,
        staticEncounter: encounter,
        panel: panel,
      );
    }

    return EncounterDetailView(encounterId: encounterId, tab: tab);
  }
}
