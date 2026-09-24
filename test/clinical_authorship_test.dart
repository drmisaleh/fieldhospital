// Every note has to name a real person.
//
// The authoring screens used to invent one when nobody was signed in:
// 'clinician', 'emergency_clinician', 'clinic_doctor', 'staff', and in three
// places the seed identity 'user_doc_1' / "Dr. Provider". A note attributed to
// somebody who does not exist reads as clinical judgement while being
// impossible to question or follow up, which is worse than no note.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_authorship.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';

const _uuid = '11111111-1111-4111-8111-111111111111';

UserProfile profile({
  String uid = _uuid,
  String name = 'Dr. Real',
  String role = 'doctor',
  String? roleDisplayName = 'Doctor',
}) => UserProfile(
  uid: uid,
  name: name,
  email: 'real@example.invalid',
  role: role,
  roleDisplayName: roleDisplayName,
);

void main() {
  group('what counts as an author id', () {
    test('a uuid does', () {
      expect(ClinicalAuthor.isRealAuthorId(_uuid), isTrue);
    });

    test('every invented author this replaced does not', () {
      // Shape is the whole test, so no list of bad names has to be kept in
      // step with the screens.
      for (final invented in [
        'clinician',
        'Clinician',
        'emergency_clinician',
        'clinic_doctor',
        'user_doc_1',
        'staff',
        'Dr. Provider',
        '',
        '   ',
      ]) {
        expect(
          ClinicalAuthor.isRealAuthorId(invented),
          isFalse,
          reason: '"$invented" must not be able to author a note',
        );
      }
    });

    test('null does not', () {
      expect(ClinicalAuthor.isRealAuthorId(null), isFalse);
    });
  });

  group('who may author', () {
    test('a signed-in clinician may', () {
      final author = ClinicalAuthor.of(profile());
      expect(author, isNotNull);
      expect(author!.id, _uuid);
      expect(author.name, 'Dr. Real');
      expect(author.role, 'Doctor');
    });

    test('nobody signed in may not', () {
      expect(ClinicalAuthor.of(null), isNull);
    });

    test('a session whose profile has no usable id may not', () {
      expect(ClinicalAuthor.of(profile(uid: 'clinician')), isNull);
      expect(ClinicalAuthor.of(profile(uid: '')), isNull);
    });

    test('a nameless profile may not', () {
      // An id with no name behind it still leaves the note unattributable to
      // anyone a reader could ask.
      expect(ClinicalAuthor.of(profile(name: '   ')), isNull);
    });

    test('the role falls back to the raw role, then to something readable', () {
      expect(ClinicalAuthor.of(profile(roleDisplayName: null))?.role, 'doctor');
      expect(
        ClinicalAuthor.of(profile(roleDisplayName: null, role: ''))?.role,
        'Clinician',
      );
    });
  });
}
