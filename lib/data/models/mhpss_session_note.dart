import '../../app/utils/app_datetime_utils.dart';

// The narrative of an MHPSS contact.
//
// This is the only model in the app whose table is not streamed. It is read
// one record at a time through read_mhpss_note(), which logs the read — and
// a read nobody can see is precisely what an access log exists to prevent.
// So there is no `fromRow` bulk path here and no list stream anywhere:
// fetching many of these at once is not a thing the app should find easy.

class MhpssSessionNote {
  final String id;

  /// The contact this is an account of. The only link the note carries:
  /// there is deliberately no patientId, so a patient merge cannot half-move
  /// it and no listing has a reason to join to it.
  final String sessionId;

  final String narrative;
  final String? formulation;
  final String? plan;

  /// Whether this note records a disclosure of violence, detention or another
  /// protection concern.
  ///
  /// When true the UI refuses to prefill the shareable summary and asks
  /// again. A summary written on autopilot does the most harm in exactly the
  /// case this flag marks.
  final bool containsProtectionDisclosure;

  final String authorId;
  final String authorName;
  final DateTime createdAt;
  final DateTime? updatedAt;

  MhpssSessionNote({
    required this.id,
    required this.sessionId,
    required this.narrative,
    this.formulation,
    this.plan,
    this.containsProtectionDisclosure = false,
    required this.authorId,
    required this.authorName,
    required this.createdAt,
    this.updatedAt,
  });

  bool get wasAmended => updatedAt != null;

  /// Whether [userId] may amend this note.
  ///
  /// Its author alone, matching the update policy. A supervisor who disagrees
  /// with a formulation writes their own note; they do not edit somebody
  /// else's account of a conversation they were not in.
  bool canBeAmendedBy(String? userId) =>
      userId != null && userId.isNotEmpty && userId == authorId;

  /// What a payload for `record_mhpss_contact` looks like.
  ///
  /// Not a row: this never goes to an `insert`. The RPC writes the open
  /// contact and this note in one transaction, because two separate inserts
  /// could leave a narrative with no contact behind it — or an open contact
  /// claiming a risk assessment whose note never landed.
  Map<String, dynamic> toRpcPayload() {
    final map = <String, dynamic>{
      'narrative': narrative,
      'formulation': formulation,
      'plan': plan,
      'contains_protection_disclosure': containsProtectionDisclosure,
      'author_name': authorName,
    };
    map.removeWhere((_, v) => v == null);
    return map;
  }

  /// Parses what `read_mhpss_note()` returns. Camel-cased already, because
  /// the function builds the object rather than returning a row.
  factory MhpssSessionNote.fromRpc(Map<String, dynamic> map) =>
      MhpssSessionNote(
        id: (map['id'] ?? '').toString(),
        sessionId: (map['sessionId'] ?? map['session_id'] ?? '').toString(),
        narrative: (map['narrative'] ?? '').toString(),
        formulation: map['formulation']?.toString(),
        plan: map['plan']?.toString(),
        containsProtectionDisclosure: (map['containsProtectionDisclosure'] ??
            map['contains_protection_disclosure'] ??
            false) as bool,
        authorId: (map['authorId'] ?? map['author_id'] ?? '').toString(),
        authorName: (map['authorName'] ?? map['author_name'] ?? '').toString(),
        createdAt: AppDateTimeUtils.parseToLocalRequired(
            map['createdAt'] ?? map['created_at']),
        updatedAt: AppDateTimeUtils.parseToLocal(
            map['updatedAt'] ?? map['updated_at']),
      );
}
