import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../models/allergen_catalog.dart';
import '../../models/body_region.dart';
import '../../models/dictionary_word.dart';
import '../../models/lab_models.dart';
import '../../models/user_profile.dart';
import '../auth_service.dart';
import '../database_service.dart';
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

  static const _personalKey = 'dictionary.personal';
  static const _sharedKey = 'dictionary.shared';
  static const _learnedKey = 'dictionary.learned';

  StreamSubscription<UserProfile?>? _authSub;
  StreamSubscription<List<DictionaryWord>>? _dictionarySub;
  String? _dictionaryUser;
  final Set<String> _learned = {};

  @override
  void onInit() {
    super.onInit();
    if (Get.isRegistered<AuthService>() && Get.isRegistered<DatabaseService>()) {
      final auth = Get.find<AuthService>();
      final db = Get.find<DatabaseService>();
      followDictionary(db, auth.currentUser?.uid);
      _authSub = auth.onAuthStateChanged.listen(
        (user) => followDictionary(db, user?.uid),
      );
    }
  }

  @override
  void onClose() {
    _authSub?.cancel();
    _dictionarySub?.cancel();
    super.onClose();
  }

  /// Knows [userId]'s personal words and the hospital's shared ones, as the
  /// database streams them. A different user — a badge switch on a shared
  /// tablet — first drops the last one's words: one clinician's list is
  /// nobody else's. Signed out, only the bundled lists and catalogs remain.
  void followDictionary(DatabaseService db, String? userId) {
    if (userId == _dictionaryUser && (userId == null || _dictionarySub != null)) {
      return;
    }
    _dictionaryUser = userId;
    _dictionarySub?.cancel();
    _dictionarySub = null;
    _learned.clear();
    setLiveTerms(_learnedKey, const [], source: LexiconSource.personal);
    setLiveTerms(_personalKey, const [], source: LexiconSource.personal);
    setLiveTerms(_sharedKey, const [], source: LexiconSource.shared);
    if (userId == null) return;
    _dictionarySub = db.getDictionaryWordsStream().listen(
      (words) {
        setLiveTerms(_personalKey, [
          for (final w in words)
            if (w.scope == DictionaryScope.personal) w.word,
        ], source: LexiconSource.personal);
        setLiveTerms(_sharedKey, [
          for (final w in words)
            if (w.scope == DictionaryScope.shared) w.word,
        ], source: LexiconSource.shared);
      },
      onError: (Object e) =>
          debugPrint('LexiconService: dictionary not loaded: $e'),
    );
  }

  /// A word just added to the user's dictionary, known now rather than when
  /// the database echoes it back — or at all, if the device is offline.
  void learnWord(String word) {
    if (!_learned.add(word)) return;
    setLiveTerms(_learnedKey, _learned, source: LexiconSource.personal);
  }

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
