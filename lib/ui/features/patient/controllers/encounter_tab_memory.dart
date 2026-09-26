import '../../../../app/routes/app_links.dart';
import 'draft_persistence.dart';

/// Which tab an encounter's chart was last on, kept per encounter on this
/// device.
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

  static String scopeFor(String encounterId) => 'encounter_tab.$encounterId';

  /// The tab to open on, or null for a chart never left on one here.
  static EncounterTab? load(String encounterId) {
    final raw = DraftPersistence.instance.read(
      scopeFor(encounterId),
    )[_form]?[_field];
    if (raw is! String) return null;
    for (final tab in EncounterTab.values) {
      if (tab.slug == raw) return tab;
    }
    return null;
  }

  static void save(String encounterId, EncounterTab tab) {
    DraftPersistence.instance.write(scopeFor(encounterId), {
      _form: {_field: tab.slug},
    });
  }
}
