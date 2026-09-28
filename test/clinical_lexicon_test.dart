import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/lexicon/clinical_lexicon.dart';

void main() {
  late ClinicalLexicon lexicon;

  setUpAll(() {
    lexicon = ClinicalLexicon.parse(
      english: File('assets/lexicon/en_words.txt').readAsStringSync(),
      clinical: File('assets/lexicon/clinical_terms.txt').readAsStringSync(),
    );
  });

  group('contains', () {
    test('US and British spellings both pass', () {
      for (final word in [
        'hemorrhage', 'haemorrhage', 'edema', 'oedema', 'anesthesia',
        'anaesthesia', 'organization', 'organisation', 'colour', 'color',
      ]) {
        expect(lexicon.contains(word), isTrue, reason: word);
      }
    });

    test('the curated list adds what general English lacks', () {
      for (final word in ['ceftriaxone', 'fasciotomy', 'haemothorax', 'eFAST', 'debridement']) {
        expect(lexicon.contains(word), isTrue, reason: word);
      }
    });

    test('case does not matter', () {
      expect(lexicon.contains('Fasciotomy'), isTrue);
      expect(lexicon.contains('FASCIOTOMY'), isTrue);
    });

    test('a misspelling is not known', () {
      expect(lexicon.contains('haemorhage'), isFalse);
      expect(lexicon.contains('amoxicilin'), isFalse);
    });

    test('the empty lexicon knows nothing', () {
      expect(ClinicalLexicon.empty.isEmpty, isTrue);
      expect(ClinicalLexicon.empty.contains('the'), isFalse);
    });
  });

  group('suggest', () {
    test('clinical misspellings get the clinical word first', () {
      expect(lexicon.suggest('haemorhage').first, 'haemorrhage');
      expect(lexicon.suggest('amoxicilin').first, 'amoxicillin');
      expect(lexicon.suggest('fasciotomey').first, 'fasciotomy');
    });

    test('a swapped pair of letters is one edit', () {
      expect(lexicon.suggest('teh'), contains('the'));
    });

    test('suggestions are cased like the word typed', () {
      expect(lexicon.suggest('Amoxicilin').first, 'Amoxicillin');
      expect(lexicon.suggest('AMOXICILIN').first, 'AMOXICILLIN');
    });

    test('nothing more than two edits away is offered', () {
      expect(lexicon.suggest('xqzvwpt'), isEmpty);
    });

    test('at most max suggestions', () {
      expect(lexicon.suggest('bat', max: 3), hasLength(3));
    });
  });

  group('complete', () {
    test('a clinical prefix completes to the clinical word', () {
      expect(lexicon.complete('amox'), contains('amoxicillin'));
      expect(lexicon.complete('fascio'), contains('fasciotomy'));
    });

    test('general English is never offered', () {
      expect(lexicon.complete('ther'), isNot(contains('therefore')));
      expect(lexicon.complete('with'), isEmpty);
    });

    test('a word must be at least two letters longer than the prefix', () {
      expect(lexicon.complete('ileu'), isNot(contains('ileum')));
      expect(lexicon.complete('ile'), contains('ileum'));
    });

    test('completions are cased like the prefix, inner capitals kept', () {
      expect(lexicon.complete('Amox'), contains('Amoxicillin'));
      expect(lexicon.complete('AMOX'), contains('AMOXICILLIN'));
      expect(lexicon.complete('efa'), contains('eFAST'));
    });

    test('personal words rank before shared, live and curated ones', () {
      final withMine = lexicon.withTerms({
        LexiconSource.clinical: const [],
        LexiconSource.live: ['Amoxiclav'],
        LexiconSource.personal: ['amoxilline'],
      }, version: 2);
      expect(withMine.complete('amox').take(2), ['amoxilline', 'amoxiclav']);
    });
  });

  group('withTerms', () {
    test('live phrases are split into words and known', () {
      final live = lexicon.withTerms({
        LexiconSource.live: ['Ceftazidime-avibactam 2.5 g'],
      }, version: 7);
      expect(live.version, 7);
      expect(live.contains('avibactam'), isTrue);
      expect(live.complete('avib'), ['avibactam']);
    });

    test('a live word that is plain English is known but never offered', () {
      final live = lexicon.withTerms({
        LexiconSource.live: ['Appendicitis without perforation, unspecified'],
      }, version: 2);
      expect(live.contains('unspecified'), isTrue);
      expect(live.complete('unspec'), isEmpty);
      expect(live.complete('with'), isEmpty);
      // In the curated list as well, so still offered.
      expect(live.complete('perfor'), contains('perforation'));
    });

    test('replacing the terms drops the old ones', () {
      final first = lexicon.withTerms({LexiconSource.personal: ['zorbitol']}, version: 2);
      final second = first.withTerms({LexiconSource.personal: const []}, version: 3);
      expect(first.contains('zorbitol'), isTrue);
      expect(second.contains('zorbitol'), isFalse);
    });
  });

  test('wordsOf keeps words of two letters or more', () {
    expect(ClinicalLexicon.wordsOf('Co-trimoxazole 480 mg, i.v.').toList(),
        ['Co', 'trimoxazole', 'mg']);
    expect(ClinicalLexicon.wordsOf("Murphy's sign").toList(), ["Murphy's", 'sign']);
  });

  test('suggesting for a word is quick enough to do when a menu opens', () {
    final watch = Stopwatch()..start();
    for (final typo in ['haemorhage', 'amoxicilin', 'fractur', 'pnuemonia', 'tachycadia']) {
      lexicon.suggest(typo);
    }
    // Generous: this is the VM, and the web is slower. The point is that it
    // is milliseconds per word, not seconds.
    expect(watch.elapsedMilliseconds, lessThan(2000));
  });
}
