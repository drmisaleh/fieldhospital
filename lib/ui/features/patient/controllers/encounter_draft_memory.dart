import 'draft_persistence.dart';

/// Which note was being written on an encounter, kept per encounter on this
/// device so the chart reopens it.
///
/// Only a note the server has — one with an id — can be remembered; a blank
/// that was never checkpointed has nothing to come back to. The note itself
/// is not stored here, only its id: the encounter's entries stream brings the
/// note, and the workspace opens it when it arrives.
///
/// Held in [DraftPersistence], beside the notes list's and the tab's memory
/// and apart from the form drafts: a note id is a trace of whose chart was
/// open, so it goes with the rest on sign-out or a user switch.
class EncounterDraftMemory {
  static const _form = 'open';
  static const _field = 'noteId';

  static String scopeFor(String encounterId) => 'encounter_draft.$encounterId';

  /// The id of the note that was open, or null.
  static String? load(String encounterId) {
    final raw = DraftPersistence.instance.read(
      scopeFor(encounterId),
    )[_form]?[_field];
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  static void save(String encounterId, String noteId) {
    DraftPersistence.instance.write(scopeFor(encounterId), {
      _form: {_field: noteId},
    });
  }

  static void clear(String encounterId) {
    DraftPersistence.instance.clear(scopeFor(encounterId));
  }
}
