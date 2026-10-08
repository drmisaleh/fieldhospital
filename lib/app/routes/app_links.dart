import '../../data/models/clinical_action_models.dart';
import '../../data/models/clinical_module.dart';
import '../../data/models/clinical_plan_model.dart';
import 'app_routes.dart';

/// The one place that builds in-app locations.
///
/// The app accumulated several spellings for each screen — an encounter chart
/// alone was reachable as `/encounter/:id`, `/encounters/:id`,
/// `/encounter-details?encounterId=`, `/er-portal/:id`,
/// `/er-portal/:parent/patient/:patient/encounter/:id`,
/// `/patients/:patient/encounter/:id` and `/patients/:patient?encounterId=`.
/// They all rendered the same view, so nothing looked broken, but the same
/// chart occupied a different history entry and a different `pageKey`
/// depending on how it was reached, tabs keyed off whichever spelling the
/// clinician happened to use, and a link stored outside the app (a
/// notification's `action_route`) had to pick one spelling and hope it
/// survived.
///
/// The router now redirects every legacy spelling onto the canonical form
/// built here. Build links through these methods rather than by hand: when a
/// path moves, this file is the only edit, and the redirect that keeps old
/// links alive sits next to the route it replaces.
///
/// Context that used to live in the path — which ER encounter the clinician
/// came from, which patient an encounter belongs to — is carried as a query
/// parameter instead, so it survives on every link rather than only on the
/// one deeply-nested spelling that had a slot for it.
abstract class AppLinks {
  /// Where a link goes when it names nothing to open.
  static const String dashboard = Routes.DASHBOARD;

  /// The patient list.
  static const String patients = Routes.PATIENTS;

  /// Canonical location of an encounter chart.
  ///
  /// Returns the [dashboard] when no id is supplied, which is the only
  /// sensible destination for a link to an encounter that was not named.
  ///
  /// [tab] selects a chart tab. The default tab has no segment, so every link
  /// written before tabs reached the URL - notification rows included - is
  /// already the canonical spelling of the Overview.
  ///
  /// [parentEncounterId] marks the encounter the clinician arrived from (an ER
  /// visit that spawned this one, say).
  /// Canonical location of an encounter chart.
  ///
  /// Returns the [dashboard] when no id is supplied, which is the only
  /// sensible destination for a link to an encounter that was not named.
  ///
  /// [tab] selects a chart tab. The default tab has no segment, so every link
  /// written before tabs reached the URL - notification rows included - is
  /// already the canonical spelling of the Overview.
  ///
  /// [parentEncounterId] marks the encounter the clinician arrived from (an ER
  /// visit that spawned this one, say).
  ///
  /// [view] `full` opens an ER or clinic visit as the full chart rather than
  /// its board. Without it, a tab of such a visit opens in the board's panel.
  static String encounter(
    String? encounterId, {
    EncounterTab tab = EncounterTab.overview,
    String? parentEncounterId,
    String? view,
  }) => _encounter(
    encounterId,
    suffix: tab == EncounterTab.overview ? '' : '/${tab.slug}',
    query: {'parentEncounterId': parentEncounterId, 'view': view},
  );

  /// Location of an MCI encounter chart opened from the MCI portal.
  /// Produces `/mci-portal/{encounter.id}/` (or with tab `/mci-portal/{encounter.id}/{tab}`).
  static String mciEncounter(
    String? encounterId, {
    EncounterTab tab = EncounterTab.overview,
  }) {
    if (encounterId == null || encounterId.isEmpty) return Routes.MCI_PORTAL;
    final base = '${Routes.MCI_PORTAL}/$encounterId/';
    return tab == EncounterTab.overview
        ? base
        : '${Routes.MCI_PORTAL}/$encounterId/${tab.slug}';
  }

  /// An encounter chart open on [module]'s page: a built-in module's own
  /// tab, or a composed module's, which is addressed by its key.
  static String encounterModule(
    String? encounterId,
    ClinicalModule module, {
    String? parentEncounterId,
  }) => _encounter(
    encounterId,
    suffix: '/${module.definition.tabSlug}',
    query: {'parentEncounterId': parentEncounterId},
  );

  /// [chartTab] of an encounter chart, under the MCI portal when [mci].
  static String encounterChartTab(
    String? encounterId,
    ChartTab chartTab, {
    bool mci = false,
    String? parentEncounterId,
    String? view,
  }) {
    final core = chartTab.tab;
    if (core != null) {
      return mci
          ? mciEncounter(encounterId, tab: core)
          : encounter(
              encounterId,
              tab: core,
              parentEncounterId: parentEncounterId,
              view: view,
            );
    }
    if (mci) {
      if (encounterId == null || encounterId.isEmpty) return Routes.MCI_PORTAL;
      return '${Routes.MCI_PORTAL}/$encounterId/${chartTab.slug}';
    }
    return _encounter(
      encounterId,
      suffix: '/${chartTab.slug}',
      query: {'parentEncounterId': parentEncounterId, 'view': view},
    );
  }

  /// The screen [location] shows, with the parts that only pick a view of it
  /// removed: the chart's tab, the plan form's section.
  ///
  /// Two locations with the same screen are one place. Moving between them
  /// updates where a workspace tab returns to without becoming a step to walk
  /// back through - the same call the browser makes, since both are written
  /// with `Router.neglect`.
  static String screenOf(String location) {
    final uri = Uri.parse(withoutEncounterTab(location));
    final segments = uri.pathSegments;
    if (segments.length == 3 &&
        (segments[0] == 'encounters' || segments[0] == 'mci-portal') &&
        segments[2] == 'plan' &&
        uri.queryParameters.containsKey('section')) {
      final query = Map.of(uri.queryParameters)..remove('section');
      // A fresh Uri, not `replace`: `replace(queryParameters: null)` keeps
      // the old query, so a lone `?section=` would never come off.
      return Uri(
        path: uri.path,
        queryParameters: query.isEmpty ? null : query,
      ).toString();
    }
    return uri.toString();
  }

  /// [location] without an encounter chart tab segment, or [location] itself
  /// when it is not an encounter chart.
  ///
  /// For telling "another tab of this chart" apart from "somewhere else".
  static String withoutEncounterTab(String location) {
    final uri = Uri.parse(location);
    final segments = uri.pathSegments;
    if (segments.length != 3 ||
        (segments[0] != 'encounters' && segments[0] != 'mci-portal') ||
        ChartTab.fromSlug(segments[2]) == null) {
      return location;
    }
    // `path:`, not `pathSegments:` - on a relative URI the latter drops the
    // leading slash, and the result stops comparing equal to a bare chart.
    final prefix = segments[0] == 'mci-portal' ? '/mci-portal' : '/encounters';
    final suffix = segments[0] == 'mci-portal' ? '/' : '';
    return uri
        .replace(path: '$prefix/${Uri.encodeComponent(segments[1])}$suffix')
        .toString();
  }

  /// The new clinical plan form for an encounter.
  ///
  /// [section] is the order section on screen (labs, imaging, surgery...). The
  /// form keeps it in the URL as the clinician moves between sections, the way
  /// the chart keeps its tab. [type] only seeds a new plan: once the clinician
  /// has a draft, the draft's plan type wins. [plan] names an existing plan
  /// to add orders to instead of starting a new one.
  static String encounterPlan(
    String? encounterId, {
    ActionCategory? section,
    PlanType? type,
    String? plan,
  }) => _encounter(
    encounterId,
    suffix: '/plan',
    query: {'section': section?.name, 'type': type?.name, 'plan': plan},
  );

  /// The order form for orders placed outside any plan, on [section].
  static String encounterOrder(String? encounterId, {ActionCategory? section}) =>
      _encounter(
        encounterId,
        suffix: '/order',
        query: {'section': section?.name},
      );

  /// Vitals entry for an encounter.
  static String encounterVitals(String? encounterId) =>
      _encounter(encounterId, suffix: '/vital');

  /// Anthropometric history for an encounter.
  ///
  /// [patientId] is optional: the view resolves the patient from the encounter
  /// when it is absent, but passing it saves that lookup.
  static String encounterAnthropometrics(
    String? encounterId, {
    String? patientId,
  }) => _encounter(
    encounterId,
    suffix: '/anthropometric',
    query: {'patientId': patientId},
  );

  /// Canonical location of a patient chart.
  ///
  /// Returns the patient list when no id is supplied.
  static String patient(String? patientId, {String? parentEncounterId}) =>
      _patient(patientId, query: {'parentEncounterId': parentEncounterId});

  /// Anthropometric history for a patient.
  ///
  /// Resolves to the encounter-scoped location when an encounter is named,
  /// because that is the canonical home of the screen; the patient-scoped
  /// form exists for the growth history of a patient with no encounter in
  /// hand.
  static String patientAnthropometrics(
    String? patientId, {
    String? encounterId,
  }) {
    if (encounterId != null && encounterId.isNotEmpty) {
      return encounterAnthropometrics(encounterId, patientId: patientId);
    }
    return _patient(patientId, suffix: '/anthropometric');
  }

  /// The blank encounter form for a patient.
  static String newEncounter(String? patientId) =>
      _patient(patientId, suffix: '/encounters/new');

  /// Where a clinical note is written: the encounter's notes tab, which
  /// hosts the composer. The per-type form this once opened is gone.
  static String clinicalEntry({String? encounterId}) =>
      encounter(encounterId, tab: EncounterTab.notes);

  /// A surgery request's dossier, where it is scheduled and carried through
  /// theatre. The request's id is the dossier's id.
  static String surgicalDossier(String? surgeryId) =>
      _isEmpty(surgeryId) ? dashboard : '${Routes.DOSSIER}/$surgeryId';

  static String _encounter(
    String? encounterId, {
    String suffix = '',
    Map<String, String?> query = const {},
  }) {
    if (_isEmpty(encounterId)) return dashboard;
    return '/encounters/$encounterId$suffix${_query(query)}';
  }

  static String _patient(
    String? patientId, {
    String suffix = '',
    Map<String, String?> query = const {},
  }) {
    if (_isEmpty(patientId)) return patients;
    return '${Routes.PATIENTS}/$patientId$suffix${_query(query)}';
  }

  /// Renders the non-empty entries of [params] as a query string, or an empty
  /// string when nothing survives. Keeps callers from having to decide whether
  /// they need a `?` this time.
  static String _query(Map<String, String?> params) {
    final parts = <String>[];
    params.forEach((key, value) {
      if (_isEmpty(value)) return;
      parts.add('$key=${Uri.encodeQueryComponent(value!)}');
    });
    return parts.isEmpty ? '' : '?${parts.join('&')}';
  }

  static bool _isEmpty(String? value) => value == null || value.isEmpty;
}

/// The tabs of the encounter chart, in the order the chart shows them.
///
/// Part of the link format: the slug is the URL segment
/// (`/encounters/:id/medications`), so renaming one breaks stored links to it.
/// An unknown slug redirects to the Overview rather than failing, which keeps
/// such a break soft - but add a new slug rather than rename an old one.
///
/// The first six are always on the chart. Everything after them comes and
/// goes - Disposition once there is a disposition order, and one tab per
/// clinical module attached to the encounter - so a tab's position on screen
/// is NOT its enum index. Look it up in the chart's visible-tab list instead.
///
/// A slug is added here only once its tab exists. The route matches any slug
/// this enum knows, so a slug without a tab would build the chart, fail to
/// find its tab and quietly land the clinician on the Overview with a URL
/// that lies - worse than no link at all.
enum EncounterTab {
  overview('overview'),
  timeline('timeline'),
  notes('notes'),
  charts('charts'),
  medications('medications'),
  diagnoses('diagnoses'),
  orders('orders'),
  disposition('disposition'),
  maternity('maternity'),
  stoma('stoma'),
  stump('stump'),
  burns('burns'),
  trauma('trauma'),
  pediatrics('pediatrics'),
  physiotherapy('physio'),
  mhpss('mhpss'),
  orthopaedics('ortho');

  const EncounterTab(this.slug);

  final String slug;

  /// The tab named by [slug], or null when it names none.
  static EncounterTab? fromSlug(String? slug) {
    for (final tab in values) {
      if (tab.slug == slug) return tab;
    }
    return null;
  }
}

/// A tab of the encounter chart: one of [EncounterTab] (the chart's own, and
/// the built-in modules' pages), or the page of a module an administrator
/// added, which no enum can name and which is addressed by its key.
///
/// Equal when the address is, so a list of these compares the way the
/// TabController needs.
class ChartTab {
  /// One of the chart's own tabs, or a built-in module's.
  final EncounterTab? tab;

  /// A composed module's page; null for an [EncounterTab].
  final ClinicalModule? module;

  const ChartTab(EncounterTab this.tab) : module = null;
  const ChartTab._composed(ClinicalModule this.module) : tab = null;

  /// [module]'s page: its built-in tab, or its key.
  factory ChartTab.forModule(ClinicalModule module) {
    final tab = module.definition.tab;
    return tab != null ? ChartTab(tab) : ChartTab._composed(module);
  }

  /// The tab [slug] names, or null when it names none: an [EncounterTab]
  /// slug, or a composed module's key.
  ///
  /// A key the loaded catalogue does not know names nothing - a mistyped
  /// link lands on the chart. Before the catalogue arrives (a link opened as
  /// the app starts) it is given the benefit of the doubt, and the chart
  /// says so if the module turns out not to exist.
  static ChartTab? fromSlug(String? slug) {
    final tab = EncounterTab.fromSlug(slug);
    if (tab != null) return ChartTab(tab);
    final module = ClinicalModuleDefinition.moduleOfSlug(slug);
    if (module == null) return null;
    if (ClinicalModuleCatalog.isLoaded && !module.definition.isKnown) {
      return null;
    }
    return ChartTab._composed(module);
  }

  String get slug => tab?.slug ?? module!.wire;

  /// The module whose page this is, built-in or composed; null for one of
  /// the chart's own tabs.
  ClinicalModule? get pageModule =>
      module ?? (tab == null ? null : ClinicalModuleDefinition.moduleOfTab(tab!));

  @override
  bool operator ==(Object other) => other is ChartTab && other.slug == slug;

  @override
  int get hashCode => slug.hashCode;

  @override
  String toString() => 'ChartTab($slug)';
}
