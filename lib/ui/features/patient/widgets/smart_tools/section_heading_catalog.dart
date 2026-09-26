import '../../../../../data/models/clinical_note_type.dart';
import 'note_document.dart';

/// A heading the note could gain: where it comes from, and what for.
class SectionHeadingOffer {
  final String title;

  /// From the note type's template, rather than the common list.
  final bool fromTemplate;
  final String? hint;

  const SectionHeadingOffer(
    this.title, {
    required this.fromTemplate,
    this.hint,
  });
}

/// The one list of section headings, and the one rule for offering them.
///
/// Every way of adding a section — typing `##`, the toolbar's menu, the
/// strip's `+` — asks [offer] the same question and gets the same answer:
/// the template's sections the note does not have yet, then the common
/// ones it does not have either. Nothing here is enforced: a heading typed
/// by hand is as good as one chosen, and a note may have sections this
/// list has never heard of.
abstract final class SectionHeadingCatalog {
  static const List<String> common = [
    'Chief Complaint',
    'History of Present Illness',
    'Past Medical History',
    'Subjective',
    'Objective',
    'Medications',
    'Allergies',
    'Review of Systems',
    'Physical Examination',
    'Vital Signs',
    'Investigations',
    'Assessment',
    'Differential Diagnosis',
    'Plan',
    'Procedure',
    'Recommendations',
    'Nursing Handover',
    'Follow-up',
    'Disposition',
  ];

  /// What [doc] could gain right now, narrowed to [query] when given. A
  /// heading already in the note is never offered twice.
  static List<SectionHeadingOffer> offer(
    String doc,
    List<NoteSectionSpec> template, {
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    bool wanted(String title) => q.isEmpty || title.toLowerCase().contains(q);

    final hs = NoteDocument.headings(doc, template);
    final presentHeadings = {
      for (final h in hs) NoteDocument.normalizeTitle(h.title),
    };
    final presentKeys = NoteDocument.regionsByHeading(
      doc,
      template,
    ).keys.map((k) => k.trim().toLowerCase()).toSet();
    final templateTitles = {
      for (final s in template) NoteDocument.normalizeTitle(s.title),
    };

    return [
      for (final spec in template)
        if (!presentKeys.contains(spec.key.trim().toLowerCase()) &&
            !presentHeadings.contains(NoteDocument.normalizeTitle(spec.title)) &&
            !hs.any((h) => NoteDocument.headingMatchesSpec(h.title, spec)) &&
            wanted(spec.title))
          SectionHeadingOffer(spec.title, fromTemplate: true, hint: spec.hint),
      for (final title in common)
        if (!presentHeadings.contains(NoteDocument.normalizeTitle(title)) &&
            !templateTitles.contains(NoteDocument.normalizeTitle(title)) &&
            !hs.any((h) => NoteDocument.titlesMatch(h.title, title)) &&
            wanted(title))
          SectionHeadingOffer(title, fromTemplate: false),
    ];
  }
}
