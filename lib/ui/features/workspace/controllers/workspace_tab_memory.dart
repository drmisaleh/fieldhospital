import '../../patient/controllers/draft_persistence.dart';

/// The charts that were open in the workspace, and which was in front, kept
/// on this device so a restart puts them back.
///
/// Tabs are derived from locations, so that is what is kept: the location
/// each tab was last showing, in strip order, which of them were pinned, and
/// the one that was focused. Replaying those locations through
/// `TabsController.syncLocation` rebuilds the strip the same way the router
/// would have.
///
/// Held in [DraftPersistence], apart from the patient form drafts: a set of
/// open charts says whose records someone was reading, so on a shared tablet
/// it goes with the rest on sign-out or a user switch. It therefore survives
/// only a restart that was not a sign-out — a crash, a refresh, a battery —
/// which is exactly when someone wants their charts back.
class WorkspaceTabMemory {
  static const scope = 'workspace_tabs';
  static const _form = 'open';
  static const _locationsField = 'locations';
  static const _pinnedField = 'pinned';
  static const _activeField = 'active';

  final List<String> locations;
  final Set<String> pinned;
  final String? active;

  const WorkspaceTabMemory({
    required this.locations,
    this.pinned = const {},
    this.active,
  });

  bool get isEmpty => locations.isEmpty;

  /// What was open, or an empty memory for a device with nothing kept.
  static WorkspaceTabMemory load() {
    final form = DraftPersistence.instance.read(scope)[_form];
    if (form == null) return const WorkspaceTabMemory(locations: []);
    final locations = _strings(form[_locationsField]);
    final active = form[_activeField];
    return WorkspaceTabMemory(
      locations: locations,
      pinned: _strings(form[_pinnedField]).toSet(),
      active: active is String && locations.contains(active) ? active : null,
    );
  }

  static void save(WorkspaceTabMemory memory) {
    if (memory.isEmpty) {
      DraftPersistence.instance.clear(scope);
      return;
    }
    DraftPersistence.instance.write(scope, {
      _form: {
        _locationsField: memory.locations,
        _pinnedField: memory.pinned.toList(),
        _activeField: memory.active,
      },
    });
  }

  static List<String> _strings(Object? raw) => raw is List
      ? [
          for (final v in raw)
            if (v is String) v,
        ]
      : const [];
}
