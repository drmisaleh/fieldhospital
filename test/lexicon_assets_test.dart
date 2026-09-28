import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/lexicon/lexicon_service.dart';

/// The bundled word lists are data the checker trusts line by line, so their
/// shape is checked here rather than tolerated at runtime.
void main() {
  List<String> entries(String path) => [
        for (final line in File(path).readAsLinesSync())
          if (line.trim().isNotEmpty && !line.startsWith('#')) line,
      ];

  test('en_words.txt is lower case words, sorted, each once', () {
    final words = entries(LexiconService.englishAsset);
    expect(words.length, greaterThan(50000));
    final shape = RegExp(r"^[a-z]+(?:'[a-z]+)*$");
    for (var i = 0; i < words.length; i++) {
      expect(shape.hasMatch(words[i]), isTrue, reason: 'line ${i + 1}: ${words[i]}');
      if (i > 0) {
        expect(words[i - 1].compareTo(words[i]), lessThan(0),
            reason: 'line ${i + 1} out of order or repeated: ${words[i]}');
      }
    }
  });

  test('clinical_terms.txt is one word per line, each once', () {
    final words = entries(LexiconService.clinicalAsset);
    final shape = RegExp(r"^[A-Za-z]+(?:'[A-Za-z]+)*$");
    final seen = <String>{};
    for (final word in words) {
      expect(shape.hasMatch(word), isTrue, reason: 'not one word: "$word"');
      expect(seen.add(word.toLowerCase()), isTrue, reason: 'listed twice: $word');
    }
  });

  test('pubspec bundles the lists and the SCOWL notice', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final asset in [
      LexiconService.englishAsset,
      LexiconService.clinicalAsset,
      'assets/lexicon/SCOWL-LICENSE.txt',
    ]) {
      expect(pubspec, contains('- $asset'));
      expect(File(asset).existsSync(), isTrue, reason: asset);
    }
  });
}
