import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../models/allergen_catalog.dart';
import '../../models/body_region.dart';
import '../../models/lab_models.dart';
import '../diagnosis_dictionary_service.dart';
import 'clinical_lexicon.dart';
import 'clinical_spell_checker.dart';

/// The app's one lexicon, for the note composer's spellcheck and word
/// completion.
///
/// Starts empty and fills when [load] has read the bundled lists, so until
/// then — or for good, if they cannot be read offline — nothing is flagged.
/// The app's own vocabulary (drugs, allergens, lab tests) is pushed in
/// through [setLiveTerms] by whoever already holds it, rather than this
/// service opening its own database streams.
class LexiconService extends GetxService {
  LexiconService({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  static const englishAsset = 'assets/lexicon/en_words.txt';
  static const clinicalAsset = 'assets/lexicon/clinical_terms.txt';

  final AssetBundle _bundle;

  /// The current lexicon. Replaced, never changed, so `ever` sees every
  /// update and a cache keyed on its version is never stale.
  final Rx<ClinicalLexicon> lexicon = ClinicalLexicon.empty.obs;

  ClinicalLexicon _base = ClinicalLexicon.empty;
  final Map<String, (LexiconSource, List<String>)> _terms = {};
  int _version = 0;
  ClinicalSpellChecker? _checker;

  bool get isLoaded => !_base.isEmpty;

  /// A checker for the current lexicon, made again when the lexicon changes
  /// so its line memo is never stale.
  ClinicalSpellChecker get checker {
    final current = lexicon.value;
    final cached = _checker;
    if (cached != null && identical(cached.lexicon, current)) return cached;
    return _checker = ClinicalSpellChecker(current);
  }

  /// Reads the bundled word lists and seeds the built-in catalogs. Safe to
  /// call more than once; a later call does nothing.
  Future<void> load() async {
    if (isLoaded) return;
    _seedBuiltIns();
    try {
      final english = await _bundle.loadString(englishAsset, cache: false);
      final clinical = await _bundle.loadString(clinicalAsset, cache: false);
      _base = ClinicalLexicon.parse(english: english, clinical: clinical);
    } catch (e) {
      // Offline before the lists were ever cached: spellcheck stays off.
      debugPrint('LexiconService: word lists not loaded: $e');
      return;
    }
    _publish();
  }

  /// Replaces the words known from [key] — 'drugs', 'allergens', 'labs' —
  /// with the words in [terms]. Each term may be a phrase. Nothing is
  /// republished when the words have not changed, so a stream that
  /// re-emits the same rows costs nothing downstream.
  void setLiveTerms(
    String key,
    Iterable<String> terms, {
    LexiconSource source = LexiconSource.live,
  }) {
    final words = terms.expand(ClinicalLexicon.wordsOf).toSet().toList()..sort();
    final previous = _terms[key];
    if (previous != null &&
        previous.$1 == source &&
        const ListEquality<String>().equals(previous.$2, words)) {
      return;
    }
    _terms[key] = (source, words);
    if (isLoaded) _publish();
  }

  void _publish() {
    final bySource = <LexiconSource, List<String>>{};
    for (final (source, words) in _terms.values) {
      (bySource[source] ??= []).addAll(words);
    }
    lexicon.value = _base.withTerms(bySource, version: ++_version);
  }

  /// What the app knows without the database: the seeds that the live
  /// catalogs replace once they load, and catalogs that only exist in code.
  void _seedBuiltIns() {
    setLiveTerms('allergens', [
      for (final a in kAllergenSeed) ...[a.name, ...a.synonyms],
    ]);
    setLiveTerms('labs', [
      for (final t in BuiltInLabCatalog.standard) ...[
        t.name,
        for (final c in t.components) c.name,
      ],
    ]);
    setLiveTerms('body_regions', [
      for (final r in BodyRegions.all) r.displayName,
    ]);
    setLiveTerms('diagnoses', [
      for (final d in DiagnosisDictionaryService.library) ...[
        d.diagnosisName,
        d.icd10Title,
        d.snomedTitle,
        ...d.commonSymptoms,
        ...d.commonDifferentials,
      ],
    ]);
  }
}
