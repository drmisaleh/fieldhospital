/// Whose a dictionary word is: one clinician's, or the whole hospital's.
enum DictionaryScope { personal, shared }

/// A word added to the note composer's spellcheck, a row of
/// `dictionary_words` (supabase/migrations/20261001100000_dictionary_words.sql).
class DictionaryWord {
  final String id;
  final String word;
  final DictionaryScope scope;
  final String? createdBy;
  final DateTime? createdAt;

  const DictionaryWord({
    required this.id,
    required this.word,
    this.scope = DictionaryScope.personal,
    this.createdBy,
    this.createdAt,
  });

  /// One word: letters, with at most internal apostrophes. The database's
  /// check says the same; test/dictionary_words_test.dart holds the
  /// two together.
  static final RegExp shape = RegExp(r"^[A-Za-z]+(?:'[A-Za-z]+)*$");
  static const int maxLength = 64;

  /// [raw] as it would be stored — trimmed, curly apostrophes straightened
  /// — or null when it is not one word the dictionary can hold.
  static String? normalize(String raw) {
    final word = raw.trim().replaceAll('\u2019', "'");
    if (word.isEmpty || word.length > maxLength || !shape.hasMatch(word)) {
      return null;
    }
    return word;
  }

  factory DictionaryWord.fromMap(Map<String, dynamic> map) {
    return DictionaryWord(
      id: map['id'] as String,
      word: map['word'] as String,
      scope: map['scope'] == 'shared'
          ? DictionaryScope.shared
          : DictionaryScope.personal,
      createdBy: map['created_by'] as String?,
      createdAt: DateTime.tryParse(map['created_at'] as String? ?? ''),
    );
  }
}

/// A word several clinicians have each added to their own list: a candidate
/// for the shared one. Who added it is never known here, only how many.
class PopularWord {
  final String word;
  final int users;

  const PopularWord(this.word, this.users);

  factory PopularWord.fromMap(Map<String, dynamic> map) =>
      PopularWord(map['word'] as String, (map['users'] as num).toInt());
}
