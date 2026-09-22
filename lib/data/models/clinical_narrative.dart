/// Provenance for the narrative text of one clinical note section.
///
/// §13 of the design: structured findings are authoritative and the narrative
/// is a rendering of them. That holds right up until a clinician edits the
/// rendering, and then two questions arise that the original specification
/// never answers:
///
///   * If the structured findings change afterwards, may the generated text
///     be rewritten over the clinician's words?
///   * Once a note has been saved and reloaded, how does anyone tell which
///     sentences a person wrote from the ones a machine did?
///
/// Both are answered by recording, per section, where the text came from and
/// whether a human has touched it since. This lives inside the note's existing
/// `payload` jsonb — it needs no column of its own.
library;

/// Where a section's narrative text came from.
enum NarrativeOrigin {
  /// Typed by a clinician.
  human,

  /// Produced by a deterministic generator from structured findings —
  /// `ExamNarrativeGenerator` and its siblings.
  generated,

  /// Transcribed from speech.
  dictated,

  /// Drafted by a model. Never signed without review; see
  /// [ClinicalNarrativeGuard].
  ai,

  /// Text from before provenance was recorded. Treated as untouchable, because
  /// overwriting words of unknown authorship is the one outcome worth
  /// preventing outright.
  unknown;

  static NarrativeOrigin fromString(Object? value) {
    switch (value?.toString()) {
      case 'human':
        return NarrativeOrigin.human;
      case 'generated':
        return NarrativeOrigin.generated;
      case 'dictated':
        return NarrativeOrigin.dictated;
      case 'ai':
        return NarrativeOrigin.ai;
      default:
        return NarrativeOrigin.unknown;
    }
  }

  String get code => name;

  /// Whether a clinician must review this before the note can be signed.
  ///
  /// §21: AI-generated documentation is never signed automatically. Dictation
  /// is a transcript of something the clinician said, so it does not carry the
  /// same risk of unreviewed invention.
  bool get requiresReview => this == NarrativeOrigin.ai;

  String get displayName {
    switch (this) {
      case NarrativeOrigin.human:
        return 'Written by clinician';
      case NarrativeOrigin.generated:
        return 'Generated from findings';
      case NarrativeOrigin.dictated:
        return 'Dictated';
      case NarrativeOrigin.ai:
        return 'AI draft — needs review';
      case NarrativeOrigin.unknown:
        return 'Earlier documentation';
    }
  }
}

/// One section's structured findings, its narrative, and where that narrative
/// came from.
///
/// [structured] stays authoritative for structured clinical information. The
/// narrative is never parsed back into it (§13).
class SectionNarrative {
  final Map<String, dynamic> structured;
  final String narrative;
  final NarrativeOrigin origin;

  /// Whether a clinician has hand-edited [narrative] since it was produced.
  ///
  /// This is the flag that stops regeneration deleting somebody's words.
  final bool edited;

  /// Set when an AI draft has been read and accepted by a clinician.
  final bool reviewed;

  const SectionNarrative({
    this.structured = const {},
    this.narrative = '',
    this.origin = NarrativeOrigin.human,
    this.edited = false,
    this.reviewed = false,
  });

  /// Text whose provenance is unknown is treated as though a clinician wrote
  /// it and edited it: nothing may overwrite it automatically.
  bool get isProtected => edited || origin == NarrativeOrigin.unknown;

  /// An AI draft that nobody has confirmed yet.
  bool get isUnreviewedAiDraft => origin.requiresReview && !reviewed;

  SectionNarrative copyWith({
    Map<String, dynamic>? structured,
    String? narrative,
    NarrativeOrigin? origin,
    bool? edited,
    bool? reviewed,
  }) {
    return SectionNarrative(
      structured: structured ?? this.structured,
      narrative: narrative ?? this.narrative,
      origin: origin ?? this.origin,
      edited: edited ?? this.edited,
      reviewed: reviewed ?? this.reviewed,
    );
  }

  /// The clinician has typed into the narrative.
  ///
  /// The text becomes theirs — origin `human` — and protected from
  /// regeneration. An AI draft they have edited counts as reviewed: they have
  /// evidently read it.
  SectionNarrative withClinicianEdit(String text) {
    return copyWith(
      narrative: text,
      origin: NarrativeOrigin.human,
      edited: true,
      reviewed: true,
    );
  }

  /// A clinician has read an AI draft and accepted it as it stands.
  SectionNarrative withReview() => copyWith(reviewed: true);

  Map<String, dynamic> toMap() => {
        'structured': structured,
        'narrative': narrative,
        'origin': origin.code,
        'edited': edited,
        'reviewed': reviewed,
      };

  /// Reads a section from a note payload.
  ///
  /// Accepts the shape written before provenance existed — a bare string —
  /// and marks it [NarrativeOrigin.unknown], which [isProtected] treats as
  /// untouchable. A note written last month must not have its wording
  /// rewritten by a generator the first time somebody opens it.
  factory SectionNarrative.fromMap(Object? value) {
    if (value is String) {
      return SectionNarrative(
        narrative: value,
        origin: NarrativeOrigin.unknown,
      );
    }
    if (value is! Map) return const SectionNarrative();

    final map = Map<String, dynamic>.from(value);

    // A legacy structured payload that has no narrative key at all is not a
    // section in this shape; keep its content as the structured half rather
    // than discarding it.
    if (!map.containsKey('narrative') && !map.containsKey('origin')) {
      return SectionNarrative(
        structured: map,
        origin: NarrativeOrigin.unknown,
      );
    }

    return SectionNarrative(
      structured: map['structured'] is Map
          ? Map<String, dynamic>.from(map['structured'] as Map)
          : const {},
      narrative: (map['narrative'] as String?) ?? '',
      origin: NarrativeOrigin.fromString(map['origin']),
      edited: map['edited'] == true,
      reviewed: map['reviewed'] == true,
    );
  }
}

/// What regenerating a section would do, without having done it.
class NarrativeReconciliation {
  /// The section as it should now stand.
  final SectionNarrative section;

  /// Text the generator produced but which was not applied, because the
  /// clinician's own words are in the way. Null when nothing was withheld.
  final String? proposed;

  const NarrativeReconciliation({required this.section, this.proposed});

  /// Whether the clinician has a decision to make: the findings moved under
  /// prose they wrote.
  bool get needsReview => proposed != null;
}

/// Decides what happens to a section's narrative when its structured findings
/// change.
///
/// The rule, and the reason for it: if nobody has touched the generated text,
/// regenerate it — that is what generation is for. If a clinician has written
/// or amended it, do not touch it. Offer the new text and let them choose.
///
/// Silently rewriting is the failure mode worth designing against. A clinician
/// who adds a finding and finds their carefully worded impression replaced by
/// a template sentence has lost work they may not notice is gone, on a
/// document they are about to attest to.
abstract final class ClinicalNarrativeReconciler {
  /// Applies [generate] to [section]'s new [structured] findings.
  ///
  /// [generate] must be deterministic (§41): the same findings produce the
  /// same sentence, so a reconciliation can be recomputed and compared rather
  /// than being a one-shot event.
  static NarrativeReconciliation regenerate({
    required SectionNarrative section,
    required Map<String, dynamic> structured,
    required String Function(Map<String, dynamic> structured) generate,
  }) {
    final text = generate(structured);

    if (!section.isProtected) {
      return NarrativeReconciliation(
        section: section.copyWith(
          structured: structured,
          narrative: text,
          origin: NarrativeOrigin.generated,
          edited: false,
        ),
      );
    }

    // The findings are authoritative and must move regardless; only the prose
    // is held back.
    final updated = section.copyWith(structured: structured);
    return NarrativeReconciliation(
      section: updated,
      proposed: text == updated.narrative ? null : text,
    );
  }

  /// The clinician accepted the proposed regeneration.
  static SectionNarrative acceptProposed(
    SectionNarrative section,
    String proposed,
  ) {
    return section.copyWith(
      narrative: proposed,
      origin: NarrativeOrigin.generated,
      edited: false,
      reviewed: true,
    );
  }
}

/// Why a note cannot be signed yet.
///
/// §21: AI-drafted content is never signed without a clinician having read it.
/// This is the check that makes that true rather than aspirational.
abstract final class ClinicalNarrativeGuard {
  /// Section titles holding an unreviewed AI draft, in the order given.
  static List<String> unreviewedAiSections(
    Map<String, SectionNarrative> sections,
  ) {
    return [
      for (final entry in sections.entries)
        if (entry.value.isUnreviewedAiDraft) entry.key,
    ];
  }

  /// Whether [sections] may be signed as they stand.
  static bool canSign(Map<String, SectionNarrative> sections) =>
      unreviewedAiSections(sections).isEmpty;

  /// A sentence naming what is blocking, for the signing dialog.
  static String? blockingReason(Map<String, SectionNarrative> sections) {
    final pending = unreviewedAiSections(sections);
    if (pending.isEmpty) return null;
    if (pending.length == 1) {
      return 'The ${pending.single} section holds an AI draft that has not '
          'been reviewed.';
    }
    return 'These sections hold AI drafts that have not been reviewed: '
        '${pending.join(', ')}.';
  }
}
