import '../../app/utils/app_datetime_utils.dart';
import 'clinical_entry.dart';

/// One committed version of a clinical note, as `clinical_note_versions`
/// recorded it.
///
/// These rows are written by `snapshot_clinical_entry_version()` from the row
/// the database actually committed, and the table carries no insert, update or
/// delete policy. Nothing reachable from the client can add a version, alter
/// one, or remove one — which is the whole reason this replaced
/// `ClinicalEntry.editHistory`, an array the client built and sent.
///
/// [snapshot] rebuilds the note as it stood at this version, so the history
/// dialog can render a past version with the same widgets it renders the live
/// one with.
class ClinicalNoteVersion {
  final String id;
  final String noteId;
  final int versionNumber;

  /// What produced this version. `imported` marks a row recovered from the
  /// legacy `edit_history` column, where whether a snapshot was a creation or
  /// an edit was never recorded.
  final ClinicalNoteChangeType changeType;

  /// Who the server observed making the change. Empty for an imported row
  /// whose author could not be resolved.
  final String createdBy;
  final String? createdById;
  final DateTime createdAt;

  /// The note as at this version.
  final ClinicalEntry snapshot;

  const ClinicalNoteVersion({
    required this.id,
    required this.noteId,
    required this.versionNumber,
    required this.changeType,
    required this.createdBy,
    this.createdById,
    required this.createdAt,
    required this.snapshot,
  });

  /// Builds a version from a `clinical_note_versions` row.
  ///
  /// [parent] supplies the identity a version row does not carry — the
  /// encounter, the patient, and the author as recorded on the note. Only the
  /// payload, the type and the timing are this version's own.
  factory ClinicalNoteVersion.fromRow(
    Map<String, dynamic> row, {
    required ClinicalEntry parent,
  }) {
    final createdAt = AppDateTimeUtils.parseToLocalRequired(row['created_at']);
    final noteType = ClinicalEntryType.fromString(
      (row['note_type'] as String?) ?? parent.type.name,
    );

    return ClinicalNoteVersion(
      id: (row['id'] as String?) ?? '',
      noteId: (row['note_id'] as String?) ?? parent.id,
      versionNumber: (row['version_number'] as num?)?.toInt() ?? 1,
      changeType: ClinicalNoteChangeType.fromString(row['change_type']),
      createdBy: (row['created_by'] as String?) ?? '',
      createdById: row['created_by_id'] as String?,
      createdAt: createdAt,
      snapshot: ClinicalEntry.fromTypedPayload(
        type: noteType,
        // A catalogue-only type's version carries its own code; without it
        // the snapshot would rebuild as a generic note with no payload.
        typeCode: (row['note_type'] as String?) ?? parent.typeCode,
        payload: row['payload'],
        identity: parent,
        version: (row['version_number'] as num?)?.toInt() ?? 1,
        occurredAt: createdAt,
        authorName: ((row['created_by'] as String?) ?? '').isEmpty
            ? parent.authorName
            : row['created_by'] as String,
      ),
    );
  }
}

/// What produced a version. Mirrors the `change_type` check constraint on
/// `clinical_note_versions`.
enum ClinicalNoteChangeType {
  created,
  edited,
  signed,
  cosigned,
  enteredInError,
  imported;

  static ClinicalNoteChangeType fromString(Object? value) {
    switch (value?.toString()) {
      case 'created':
        return ClinicalNoteChangeType.created;
      case 'edited':
        return ClinicalNoteChangeType.edited;
      case 'signed':
        return ClinicalNoteChangeType.signed;
      case 'cosigned':
        return ClinicalNoteChangeType.cosigned;
      case 'entered_in_error':
        return ClinicalNoteChangeType.enteredInError;
      default:
        return ClinicalNoteChangeType.imported;
    }
  }

  String get displayName {
    switch (this) {
      case ClinicalNoteChangeType.created:
        return 'Created';
      case ClinicalNoteChangeType.edited:
        return 'Edited';
      case ClinicalNoteChangeType.signed:
        return 'Signed';
      case ClinicalNoteChangeType.cosigned:
        return 'Cosigned';
      case ClinicalNoteChangeType.enteredInError:
        return 'Entered in error';
      case ClinicalNoteChangeType.imported:
        return 'Earlier version';
    }
  }
}
