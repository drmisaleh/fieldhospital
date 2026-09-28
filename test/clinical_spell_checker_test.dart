import 'dart:ui' show TextRange;

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/lexicon/clinical_lexicon.dart';
import 'package:icrc_fieldhospital/data/services/lexicon/clinical_spell_checker.dart';

void main() {
  final lexicon = ClinicalLexicon.parse(
    english: [
      'a', 'patient', 'has', 'fracture', 'of', 'the', 'left', 'femur', 'see',
      'and', 'no', "don't", 'known', 'allergies', 'sign',
    ].join('\n'),
    clinical: 'fasciotomy\n',
  );
  late ClinicalSpellChecker checker;

  setUp(() => checker = ClinicalSpellChecker(lexicon));

  List<String> words(String text, {List<TextRange> skip = const [], Set<String> ignored = const {}}) =>
      [for (final m in checker.check(text, skip: skip, ignored: ignored)) m.word];

  test('a misspelling is found with its offsets', () {
    expect(checker.check('patient has a fractur'), [const Misspelling(14, 21, 'fractur')]);
  });

  test('known words, in any common casing, pass', () {
    expect(words('The patient has a Fracture of the left femur'), isEmpty);
    expect(words('FASCIOTOMY'), isEmpty);
  });

  test('offsets run across lines', () {
    final found = checker.check('the femur\nthe femurr');
    expect(found.single.start, 14);
    expect(found.single.end, 20);
  });

  group('not words, so never flagged', () {
    test('anything touching a digit', () {
      expect(words('5mg T2 x3 SpO2 2cm'), isEmpty);
    });

    test('short capitals are abbreviations', () {
      expect(words('GCS BP NKDA ORIF'), isEmpty);
    });

    test('long capitals are still checked', () {
      expect(words('PATIENTT'), ['PATIENTT']);
    });

    test('inner capitals are abbreviations', () {
      expect(words('eGFR pH McBurney'), isEmpty);
    });

    test('single letters', () {
      expect(words('x y z'), isEmpty);
    });

    test('Arabic and accented words', () {
      expect(words('patient مريض'), isEmpty);
      expect(words('café naïve'), isEmpty);
    });

    test('URLs, emails, tokens and phrase triggers, whole', () {
      expect(words('see https://who.int/guidlines nurse@example.org @ALLERGIES@ .hpiz'), isEmpty);
    });
  });

  test('a possessive is looked up without its s, and underlined without it', () {
    expect(words("patient's"), isEmpty);
    expect(checker.check("patientt's"), [const Misspelling(0, 8, 'patientt')]);
  });

  test('contractions are words', () {
    expect(words("don't"), isEmpty);
  });

  test('a hyphenated compound is checked part by part', () {
    expect(words('left-femurr'), ['femurr']);
  });

  test('a misspelling inside a skip range is dropped', () {
    const text = 'see `fractur` here';
    expect(words(text, skip: [const TextRange(start: 4, end: 13)]), ['here']);
  });

  test('ignored words are dropped, whatever their case', () {
    expect(words('Fractur of the femur', ignored: {'fractur'}), isEmpty);
  });

  test('an empty lexicon flags nothing, so a failed load is silent', () {
    expect(ClinicalSpellChecker(ClinicalLexicon.empty).check('zzzq qqxz'), isEmpty);
  });

  test('isMisspelled answers for one word', () {
    expect(checker.isMisspelled('femurr'), isTrue);
    expect(checker.isMisspelled('femur'), isFalse);
    expect(checker.isMisspelled('GCS'), isFalse);
  });

  test('a keystroke re-checks only the line it changed', () {
    const note = 'the patient has a fracture\nof the left femur\nno known allergies';
    checker.check(note);
    expect(checker.linesChecked, 3);
    checker.check(note);
    expect(checker.linesChecked, 3);
    checker.check(note.replaceFirst('femur', 'femurr'));
    expect(checker.linesChecked, 4);
  });
}
