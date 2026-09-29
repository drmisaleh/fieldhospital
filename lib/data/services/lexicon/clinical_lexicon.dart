import 'dart:math' as math;

/// Where a word came from. Completion ranks candidates in this order, and
/// offers only the clinical sources: general English is for spelling, never
/// for completion, or typing "the" would open a menu.
enum LexiconSource {
  /// Added by the signed-in clinician ("Add to my dictionary").
  personal,

  /// Promoted to the whole hospital by someone who configures the facility.
  shared,

  /// What the app already knows: the formulary, the allergen catalog, lab
  /// tests, body regions, diagnoses. Follows the database as it changes.
  live,

  /// The curated list shipped in assets/lexicon/clinical_terms.txt.
  clinical,

  /// SCOWL, assets/lexicon/en_words.txt. Spelling only.
  english,
}

/// The words the spellchecker accepts and the word completion offers.
///
/// Immutable: a change of any source makes a new lexicon with a new
/// [version], so anything cached against a lexicon (the checker's line memo,
/// the composer's spans) can tell it is stale by comparing one int. The
/// bundled lists are parsed once into a base that every later lexicon
/// shares, so adding a word never re-reads 90,000 of them.
class ClinicalLexicon {
  ClinicalLexicon._(this._base, this._overlay, this.version);

  /// No words at all. The checker flags nothing against it, so a list that
  /// failed to load (offline, first visit) turns spellcheck off rather than
  /// underlining every word in the note.
  static final ClinicalLexicon empty =
      ClinicalLexicon._(_WordSet.build(const {}), _WordSet.build(const {}), 0);

  /// A lexicon from the bundled lists' text, one word per line. Blank lines
  /// and lines starting with `#` are skipped.
  factory ClinicalLexicon.parse({
    required String english,
    required String clinical,
    int version = 1,
  }) {
    return ClinicalLexicon._(
      _WordSet.build({
        LexiconSource.english: _lines(english),
        LexiconSource.clinical: _lines(clinical),
      }),
      _WordSet.build(const {}),
      version,
    );
  }

  final _WordSet _base;
  final _WordSet _overlay;

  /// Bumped on every change, so a cache keyed on it is never stale.
  final int version;

  bool get isEmpty => _base.known.isEmpty && _overlay.known.isEmpty;

  /// This lexicon with the non-bundled sources replaced by [terms]. Each
  /// term may be a phrase ("Amoxicillin + Clavulanic acid"); it is split
  /// into words.
  ///
  /// A live word that is plain English and not in the curated list is known
  /// but never offered: diagnosis titles bring "without" and "other" with
  /// them, and typing "wit" should not open a menu.
  ClinicalLexicon withTerms(
    Map<LexiconSource, Iterable<String>> terms, {
    required int version,
  }) {
    return ClinicalLexicon._(
      _base,
      _WordSet.build(
        {
          for (final entry in terms.entries)
            entry.key: entry.value.expand(wordsOf),
        },
        offer: (lower, source) =>
            source != LexiconSource.live ||
            _base.byLower[lower]?.source != LexiconSource.english,
      ),
      version,
    );
  }

  /// Whether [word] is known, ignoring case.
  bool contains(String word) {
    final lower = word.toLowerCase();
    return _base.known.contains(lower) || _overlay.known.contains(lower);
  }

  /// Up to [max] known words within two edits of [word] (a letter added,
  /// dropped, changed, or two neighbours swapped), closest first, cased like
  /// [word]. Scans tens of thousands of words, so it is for a menu being
  /// opened, never for every keystroke.
  List<String> suggest(String word, {int max = 5}) {
    final lower = word.toLowerCase();
    if (lower.isEmpty) return const [];
    final scored = <String, _Scored>{};
    void scan(_WordSet set) {
      for (var length = lower.length - 2; length <= lower.length + 2; length++) {
        for (final candidate in set.byLength[length] ?? const <_Entry>[]) {
          if (candidate.lower == lower) continue;
          final distance = _editDistance(lower, candidate.lower, 2);
          if (distance > 2) continue;
          final score = _Scored(candidate, distance, lower);
          final previous = scored[candidate.lower];
          if (previous == null || score.compareTo(previous) < 0) {
            scored[candidate.lower] = score;
          }
        }
      }
    }

    scan(_base);
    scan(_overlay);
    final ranked = scored.values.toList()..sort();
    return [
      for (final s in ranked.take(max)) matchCase(s.entry.form, word),
    ];
  }

  /// Up to [max] clinical words that [prefix] starts, each at least two
  /// letters longer than it, cased like [prefix]. Ranked by source —
  /// personal, shared, live, curated — then shortest first.
  List<String> complete(String prefix, {int max = 5}) {
    final lower = prefix.toLowerCase();
    if (lower.isEmpty) return const [];
    final best = <String, _Entry>{};
    void scan(_WordSet set) {
      final sorted = set.completable;
      for (var i = _lowerBound(sorted, lower); i < sorted.length; i++) {
        final entry = sorted[i];
        if (!entry.lower.startsWith(lower)) break;
        if (entry.lower.length < lower.length + 2) continue;
        final previous = best[entry.lower];
        if (previous == null || entry.source.index < previous.source.index) {
          best[entry.lower] = entry;
        }
      }
    }

    scan(_base);
    scan(_overlay);
    final ranked = best.values.toList()
      ..sort((a, b) {
        final bySource = a.source.index.compareTo(b.source.index);
        if (bySource != 0) return bySource;
        final byLength = a.lower.length.compareTo(b.lower.length);
        if (byLength != 0) return byLength;
        return a.lower.compareTo(b.lower);
      });
    return [for (final e in ranked.take(max)) matchCase(e.form, prefix)];
  }

  /// The words in [term]: runs of Latin letters, with internal apostrophes,
  /// two letters or more. "Co-trimoxazole 480 mg" gives co, trimoxazole.
  static Iterable<String> wordsOf(String term) sync* {
    for (final match in _termWord.allMatches(term)) {
      final word = match.group(0)!.replaceAll('\u2019', "'");
      if (word.length >= 2) yield word;
    }
  }

  /// [form] cased the way [typed] was: "Amox" asks for Amoxicillin, "AMOX"
  /// for AMOXICILLIN. A word with its own inner capitals (eFAST) keeps them
  /// unless everything was typed in capitals.
  static String matchCase(String form, String typed) {
    if (typed.isEmpty || form.isEmpty) return form;
    final hasLetters = typed.toLowerCase() != typed.toUpperCase();
    if (hasLetters && typed.length > 1 && typed == typed.toUpperCase()) {
      return form.toUpperCase();
    }
    final first = typed[0];
    if (first != first.toLowerCase() && form[0] == form[0].toLowerCase()) {
      return form[0].toUpperCase() + form.substring(1);
    }
    return form;
  }

  static final RegExp _termWord = RegExp(r"[A-Za-z]+(?:['\u2019][A-Za-z]+)*");

  static Iterable<String> _lines(String text) sync* {
    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      yield line;
    }
  }

  static int _lowerBound(List<_Entry> sorted, String key) {
    var lo = 0;
    var hi = sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (sorted[mid].lower.compareTo(key) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// Optimal string alignment distance between [a] and [b], or [limit] + 1
  /// as soon as it is certain to exceed [limit].
  static int _editDistance(String a, String b, int limit) {
    if ((a.length - b.length).abs() > limit) return limit + 1;
    var twoBack = List<int>.filled(b.length + 1, 0);
    var previous = List<int>.generate(b.length + 1, (i) => i);
    var current = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      current[0] = i;
      var rowMin = current[0];
      final ca = a.codeUnitAt(i - 1);
      for (var j = 1; j <= b.length; j++) {
        final cb = b.codeUnitAt(j - 1);
        final cost = ca == cb ? 0 : 1;
        var value = math.min(
          math.min(previous[j] + 1, current[j - 1] + 1),
          previous[j - 1] + cost,
        );
        if (i > 1 &&
            j > 1 &&
            ca == b.codeUnitAt(j - 2) &&
            a.codeUnitAt(i - 2) == cb) {
          value = math.min(value, twoBack[j - 2] + 1);
        }
        current[j] = value;
        if (value < rowMin) rowMin = value;
      }
      if (rowMin > limit) return limit + 1;
      final spare = twoBack;
      twoBack = previous;
      previous = current;
      current = spare;
    }
    return previous[b.length];
  }
}

/// One word as a source gave it.
class _Entry {
  _Entry(this.form, this.source) : lower = form.toLowerCase();

  /// As written, when its capitals mean something (eFAST); otherwise lower
  /// case, so a capitalised heading word is not offered capitalised.
  final String form;
  final String lower;
  final LexiconSource source;
}

/// A suggestion's rank: fewest edits, then the same letters rearranged (a
/// slipped finger swaps two, "teh"), then the same first letter as what was
/// typed, then clinical before general English, then nearest in length.
class _Scored implements Comparable<_Scored> {
  _Scored(this.entry, this.distance, String typed)
      : sameLetters = _sorted(entry.lower) == _sorted(typed),
        sameFirst = entry.lower.codeUnitAt(0) == typed.codeUnitAt(0),
        lengthGap = (entry.lower.length - typed.length).abs();

  final _Entry entry;
  final int distance;
  final bool sameLetters;
  final bool sameFirst;
  final int lengthGap;

  static String _sorted(String word) =>
      String.fromCharCodes(word.codeUnits.toList()..sort());

  @override
  int compareTo(_Scored other) {
    if (distance != other.distance) return distance.compareTo(other.distance);
    if (sameLetters != other.sameLetters) return sameLetters ? -1 : 1;
    if (sameFirst != other.sameFirst) return sameFirst ? -1 : 1;
    final bySource = entry.source.index.compareTo(other.entry.source.index);
    if (bySource != 0) return bySource;
    if (lengthGap != other.lengthGap) return lengthGap.compareTo(other.lengthGap);
    return entry.lower.compareTo(other.entry.lower);
  }
}

/// Words indexed three ways: a set to look up, buckets by length to
/// suggest from, and a sorted list of the completable ones.
class _WordSet {
  _WordSet(this.known, this.byLower, this.byLength, this.completable);

  /// [offer] narrows which non-English words completion may offer.
  factory _WordSet.build(
    Map<LexiconSource, Iterable<String>> sources, {
    bool Function(String lower, LexiconSource source)? offer,
  }) {
    final known = <String>{};
    final byLower = <String, _Entry>{};
    for (final entry in sources.entries) {
      for (final word in entry.value) {
        final lower = word.toLowerCase();
        known.add(lower);
        final hasInnerCapitals = word.length > 1 &&
            word.substring(1) != word.substring(1).toLowerCase() &&
            word != word.toUpperCase();
        final candidate = _Entry(hasInnerCapitals ? word : lower, entry.key);
        final previous = byLower[lower];
        if (previous == null || candidate.source.index < previous.source.index) {
          byLower[lower] = candidate;
        }
      }
    }
    final byLength = <int, List<_Entry>>{};
    final completable = <_Entry>[];
    for (final entry in byLower.values) {
      (byLength[entry.lower.length] ??= []).add(entry);
      if (entry.source != LexiconSource.english &&
          (offer == null || offer(entry.lower, entry.source))) {
        completable.add(entry);
      }
    }
    completable.sort((a, b) => a.lower.compareTo(b.lower));
    return _WordSet(known, byLower, byLength, completable);
  }

  final Set<String> known;
  final Map<String, _Entry> byLower;
  final Map<int, List<_Entry>> byLength;
  final List<_Entry> completable;
}
