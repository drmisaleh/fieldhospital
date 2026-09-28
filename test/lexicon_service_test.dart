import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/lexicon/clinical_lexicon.dart';
import 'package:icrc_fieldhospital/data/services/lexicon/lexicon_service.dart';

/// Serves the given text for each asset key, or throws for a missing one,
/// the way an offline web build does for an asset it never cached.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.assets);

  final Map<String, String> assets;

  @override
  Future<ByteData> load(String key) async {
    final text = assets[key];
    if (text == null) throw StateError('Unable to load asset: $key');
    return ByteData.sublistView(Uint8List.fromList(text.codeUnits));
  }
}

void main() {
  LexiconService service({Map<String, String>? assets}) => LexiconService(
        bundle: _Bundle(assets ??
            {
              LexiconService.englishAsset: 'the\npatient\nleft\nfemur\n',
              LexiconService.clinicalAsset: 'fasciotomy\n',
            }),
      );

  test('the lexicon is empty until loaded, then knows the lists', () async {
    final lexicon = service();
    expect(lexicon.isLoaded, isFalse);
    expect(lexicon.lexicon.value.isEmpty, isTrue);
    await lexicon.load();
    expect(lexicon.isLoaded, isTrue);
    expect(lexicon.lexicon.value.contains('femur'), isTrue);
    expect(lexicon.lexicon.value.contains('fasciotomy'), isTrue);
  });

  test('the built-in catalogs are known without the database', () async {
    final lexicon = service();
    await lexicon.load();
    // An allergen seed synonym, a lab test and a body region.
    expect(lexicon.lexicon.value.contains('crystapen'), isTrue);
    expect(lexicon.lexicon.value.contains('Buttock'), isTrue);
  });

  test('live terms are added and replaced by key, bumping the version', () async {
    final lexicon = service();
    await lexicon.load();
    final before = lexicon.lexicon.value.version;
    lexicon.setLiveTerms('drugs', ['Zorbitol 10 mg']);
    expect(lexicon.lexicon.value.contains('zorbitol'), isTrue);
    expect(lexicon.lexicon.value.version, greaterThan(before));

    lexicon.setLiveTerms('drugs', ['Quoxin']);
    expect(lexicon.lexicon.value.contains('zorbitol'), isFalse);
    expect(lexicon.lexicon.value.contains('quoxin'), isTrue);
  });

  test('the same words again change nothing', () async {
    final lexicon = service();
    await lexicon.load();
    lexicon.setLiveTerms('drugs', ['Quoxin', 'Zorbitol']);
    final published = lexicon.lexicon.value;
    lexicon.setLiveTerms('drugs', ['Zorbitol', 'Quoxin']);
    expect(identical(lexicon.lexicon.value, published), isTrue);
  });

  test('personal words are offered first', () async {
    final lexicon = service();
    await lexicon.load();
    lexicon.setLiveTerms('mine', ['fascioplasty'], source: LexiconSource.personal);
    expect(lexicon.lexicon.value.complete('fascio').first, 'fascioplasty');
  });

  test('the checker follows the lexicon', () async {
    final lexicon = service();
    await lexicon.load();
    final checker = lexicon.checker;
    expect(identical(lexicon.checker, checker), isTrue);
    expect(checker.isMisspelled('quoxin'), isTrue);

    lexicon.setLiveTerms('drugs', ['Quoxin']);
    expect(identical(lexicon.checker, checker), isFalse);
    expect(lexicon.checker.isMisspelled('quoxin'), isFalse);
  });

  test('lists that cannot be read leave spellcheck off, not flagging everything', () async {
    final lexicon = service(assets: const {});
    await lexicon.load();
    expect(lexicon.isLoaded, isFalse);
    expect(lexicon.checker.check('zzzq qqxz'), isEmpty);
  });

  test('the real bundled lists load', () async {
    final lexicon = service(assets: {
      LexiconService.englishAsset: File('assets/lexicon/en_words.txt').readAsStringSync(),
      LexiconService.clinicalAsset: File('assets/lexicon/clinical_terms.txt').readAsStringSync(),
    });
    await lexicon.load();
    expect(lexicon.checker.check('Haemothorax after gunshot wound, fasciotomy done'), isEmpty);
    expect(lexicon.checker.check('pnuemothorax').single.word, 'pnuemothorax');
  });
}
