/// Who a clinical note says wrote it.
///
/// Every authoring screen used to invent an author when nobody was signed in
/// — `clinician`, `emergency_clinician`, `clinic_doctor`, `staff`, and in
/// three places the seed identity `user_doc_1` / "Dr. Provider". A note in a
/// patient's record attributed to a person who does not exist is worse than no
/// note: it reads as somebody's clinical judgement, it cannot be questioned,
/// and it cannot be followed up. Attribution is the part of a record a court,
/// a coroner or the next clinician relies on.
///
/// So authorship is now something a screen has to *have* rather than something
/// it can fill in. [ClinicalAuthor.of] returns null when there is nobody, and
/// the caller's job is to refuse rather than to substitute.
library;

import 'user_profile.dart';

/// A real, identified clinician.
class ClinicalAuthor {
  /// The profile id. Always uuid-shaped, because `profiles.id` references
  /// `auth.users(id)`.
  final String id;
  final String name;
  final String role;

  const ClinicalAuthor._({
    required this.id,
    required this.name,
    required this.role,
  });

  /// The author [user] can be, or null if they cannot be one.
  ///
  /// Null covers nobody signed in and, just as importantly, a session holding
  /// a profile with no usable id — which is what a placeholder looks like.
  static ClinicalAuthor? of(UserProfile? user) {
    if (user == null) return null;
    if (!isRealAuthorId(user.uid)) return null;

    final name = user.name.trim();
    if (name.isEmpty) return null;

    final role = (user.roleDisplayName ?? '').trim().isNotEmpty
        ? user.roleDisplayName!.trim()
        : user.role.trim();

    return ClinicalAuthor._(
      id: user.uid.trim(),
      name: name,
      role: role.isEmpty ? 'Clinician' : role,
    );
  }

  /// Whether [id] could identify a real profile.
  ///
  /// Shape is the whole test: profile ids are uuids, so every invented author
  /// this replaced — `clinician`, `user_doc_1`, `staff`, `''` — fails it
  /// without needing a list of names to remember.
  static bool isRealAuthorId(String? id) {
    final clean = id?.trim() ?? '';
    return _uuidShape.hasMatch(clean);
  }

  static final RegExp _uuidShape = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// What to tell a clinician who tried to write without being signed in.
  static const String refusalMessage =
      'Sign in before writing a note. A note has to carry the name of the '
      'person who wrote it.';
}
