import '../../../../app/routes/app_links.dart';
import 'draft_persistence.dart';

/// How an encounter's chart was left — which tab, how far down the timeline,
/// which of its events — kept per encounter on this device.
///
/// The location owns the tab: a link with a tab slug lands there, and a link
/// without one lands on Overview. What this adds is the second case — a chart
/// opened from a list, a badge, or a back gesture goes to the tab the
/// clinician left it on. A link that names a tab is still obeyed.
///
/// Held in [DraftPersistence], beside the notes list's memory and apart from
/// the patient's form drafts: an encounter id is a trace of whose chart was
/// open, so it goes with the rest on sign-out or a user switch.
class EncounterTabMemory {
  static const _form = 'tab';
  static const _field = 'slug';
  static const _timelineForm = 'timeline';
  static const _scrollField = 'scroll';
  static const _filterField = 'filter';

  static const String defaultTimelineFilter = 'all';

  static String scopeFor(String encounterId) => 'encounter_tab.$encounterId';

  /// The tab to open on, or null for a chart never left on one here. A
  /// composed module's page comes back too while the module exists here;
  /// whether this chart still carries it is the chart's to check.
  static ChartTab? load(String encounterId) {
    final raw = DraftPersistence.instance.read(
      scopeFor(encounterId),
    )[_form]?[_field];
    final tab = raw is String ? ChartTab.fromSlug(raw) : null;
    final module = tab?.module;
    if (module != null && !module.definition.isOffered) return null;
    return tab;
  }

  static void save(String encounterId, ChartTab tab) =>
      _put(encounterId, _form, {_field: tab.slug});

  /// How far the timeline feed was scrolled, or 0.
  static double loadTimelineScroll(String encounterId) {
    final raw = DraftPersistence.instance.read(
      scopeFor(encounterId),
    )[_timelineForm]?[_scrollField];
    return raw is num && raw.isFinite && raw >= 0 ? raw.toDouble() : 0;
  }

  static void saveTimelineScroll(String encounterId, double offset) =>
      _put(encounterId, _timelineForm, {_scrollField: offset});

  /// Which kind of event the timeline was showing, or [defaultTimelineFilter].
  static String loadTimelineFilter(String encounterId) {
    final raw = DraftPersistence.instance.read(
      scopeFor(encounterId),
    )[_timelineForm]?[_filterField];
    return raw is String && raw.isNotEmpty ? raw : defaultTimelineFilter;
  }

  static void saveTimelineFilter(String encounterId, String filter) =>
      _put(encounterId, _timelineForm, {_filterField: filter});

  /// Merge [fields] into one form of the scope, keeping the form's other
  /// fields and the other forms: the store writes a scope whole.
  static void _put(
    String encounterId,
    String form,
    Map<String, Object?> fields,
  ) {
    final scope = scopeFor(encounterId);
    final forms = DraftPersistence.instance.read(scope);
    forms[form] = {...?forms[form], ...fields};
    DraftPersistence.instance.write(scope, forms);
  }
}
