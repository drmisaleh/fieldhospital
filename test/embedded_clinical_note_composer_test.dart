import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_authorship.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/embedded_clinical_note_composer.dart';

ClinicalEntry entry({
  required String id,
  required ClinicalEntryType type,
  String encounterId = 'e1',
  ClinicalNoteStatus status = ClinicalNoteStatus.draft,
  int hour = 9,
}) => ClinicalEntry(
  id: id,
  encounterId: encounterId,
  patientId: 'p1',
  type: type,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  status: status,
  signedBy: status == ClinicalNoteStatus.signed ? 'Dr A' : null,
  signedAt: status == ClinicalNoteStatus.signed ? DateTime(2026, 9, 23) : null,
  createdAt: DateTime(2026, 9, 23, hour),
  clinicalProgress: type == ClinicalEntryType.clinicalProgress
      ? ClinicalProgressNoteData(
          subjective: '',
          objective: '',
          assessment: '',
          plan: '',
        )
      : null,
  genericNote: type == ClinicalEntryType.genericNote
      ? GenericNoteData(title: 'x', content: '')
      : null,
);

final author = ClinicalAuthor.of(
  UserProfile(
    uid: '11111111-1111-1111-1111-111111111111',
    name: 'Dr A',
    email: 'a@example.org',
    role: 'doctor',
  ),
)!;

void main() {
  group('1. an inline host picks up the encounter\'s open draft', () {
    test('the most recent unsigned note of the type', () {
      final found = openDraftOf(
        [
          entry(id: 'old', type: ClinicalEntryType.clinicalProgress, hour: 8),
          entry(id: 'new', type: ClinicalEntryType.clinicalProgress, hour: 10),
          entry(id: 'other', type: ClinicalEntryType.genericNote, hour: 11),
        ],
        ClinicalEntryType.clinicalProgress,
        'e1',
      );

      expect(found?.id, 'new');
    });

    test('never a signed one, and never another encounter\'s', () {
      final found = openDraftOf(
        [
          entry(
            id: 'signed',
            type: ClinicalEntryType.clinicalProgress,
            status: ClinicalNoteStatus.signed,
            hour: 12,
          ),
          entry(
            id: 'elsewhere',
            type: ClinicalEntryType.clinicalProgress,
            encounterId: 'e2',
            hour: 13,
          ),
        ],
        ClinicalEntryType.clinicalProgress,
        'e1',
      );

      expect(found, isNull);
    });
  });

  group('2. a blank draft is blank', () {
    test('every narrative field is present and empty', () {
      for (final type in ClinicalEntryType.values) {
        final draft = blankNoteDraft(
          type: type,
          encounterId: 'e1',
          patientId: 'p1',
          author: author,
        );
        if (!composerAuthorsType(type)) {
          expect(draft, isNull, reason: '$type is not a note');
          continue;
        }
        expect(draft, isNotNull, reason: '$type');
        expect(draft!.id, isEmpty);
        expect(draft.status, ClinicalNoteStatus.draft);
        expect(draft.authorId, author.id);
        for (final section in composerSectionsFor(draft)) {
          expect(
            draft.payload[section.key],
            anyOf(isNull, isEmpty),
            reason: '${type.name}.${section.key} must not be pre-filled',
          );
        }
      }
    });
  });
}
