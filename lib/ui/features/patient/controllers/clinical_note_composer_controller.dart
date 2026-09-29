import 'dart:async';

import 'package:get/get.dart';

import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_narrative.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/smart_tools/smart_tools_guard.dart';
import '../../../../data/models/smart_tools/smart_phrase.dart';

/// What the composer is doing, for the subtle status line §38 asks for.
///
/// The point of naming these is that none of them is a dialog. A clinician
/// mid-sentence should never be interrupted to be told their work was saved.
enum ComposerStatus {
  /// Nothing typed since the last checkpoint.
  idle,

  /// Typed since the last checkpoint. The text is safe on the device; the
  /// server has not seen it yet.
  unsaved,

  saving,
  saved,
  signing,
  signed,

  /// A save or a signature failed. [ClinicalNoteComposerController.errorMessage]
  /// says what, and the draft is still on the device.
  error,
}

/// Owns one note while it is being written.
///
/// Three things live here rather than in the widget:
///
///   * **What may still be done to this note.** A signed note is not editable,
///     and the server will say so — but finding out by having a save refused
///     is a poor way to learn it, so the same rule is applied here.
///   * **When the server is told.** Typing goes to the local draft buffer;
///     the server sees checkpoints. §29 suggests a 500 ms debounce straight to
///     Supabase, which is wrong for a satellite link: a keystroke-rate write
///     loop is a queue of failed requests. See [checkpointDelay].
///   * **Whether the note may be signed at all**, which is the Phase 3a
///     narrative guard — an unreviewed AI draft blocks signing (§21).
class ClinicalNoteComposerController extends GetxController {
  ClinicalNoteComposerController({
    required DatabaseService database,
    required ClinicalEntry note,
    this.checkpointDelay = const Duration(seconds: 20),
  }) : _db = database,
       _note = note.obs {
    _initSmartPhrases();
  }

  final DatabaseService _db;
  final Rx<ClinicalEntry> _note;

  /// How long after the last keystroke the server is told.
  ///
  /// Deliberately long. The local draft is mirrored to disk on its own
  /// debounce by `DraftPersistence`, which already survives the realistic ways
  /// typing is lost in a field hospital — a flat battery, a browser refresh, a
  /// crash. What a shorter delay would buy is a round trip per word on a link
  /// that may not have one to spare.
  ///
  /// A section losing focus, a tab change and closing the composer all
  /// checkpoint immediately regardless; see [checkpointNow].
  ///
  /// [Duration.zero] disables the automatic checkpoint entirely, leaving the
  /// host to decide when to save. Widget tests use it so no timer outlives
  /// the test, and a host that drives saving itself can too.
  final Duration checkpointDelay;

  final Rx<ComposerStatus> status = ComposerStatus.idle.obs;
  final RxnString errorMessage = RxnString();

  /// Per-section narrative provenance, keyed by payload field.
  final RxMap<String, SectionNarrative> sections =
      <String, SectionNarrative>{}.obs;

  /// Regenerated text a clinician has not yet accepted or rejected, keyed by
  /// section. Populated by [applyStructuredChange] when it declines to
  /// overwrite somebody's words.
  final RxMap<String, String> pendingNarrative = <String, String>{}.obs;

  /// The phrases this clinician can type, one per code: their own, then the
  /// hospital's, then colleagues' shared ones ([SmartPhraseCatalog.inUseBy]).
  final RxList<SmartPhrase> smartPhrases = <SmartPhrase>[].obs;
  StreamSubscription<List<SmartPhrase>>? _smartPhrasesSub;

  /// Words the clinician told spellcheck to leave alone in this note, lower
  /// case. Kept here rather than in the editor so they survive a tab switch
  /// (the editor's state does not); never saved with the note.
  final RxSet<String> ignoredWords = <String>{}.obs;

  void ignoreWord(String word) => ignoredWords.add(word.toLowerCase());

  /// Adds [word] to the signed-in clinician's own spellcheck dictionary, so
  /// no note of theirs flags it again. Ignored in this note at once, so the
  /// underline goes whether or not the database answers.
  Future<void> addToDictionary(String word) async {
    ignoreWord(word);
    await _db.addDictionaryWord(word);
  }

  Timer? _checkpoint;

  ClinicalEntry get note => _note.value;
  Rx<ClinicalEntry> get noteRx => _note;

  /// A signed or retracted note is not editable. The server enforces this; so
  /// does this, so the UI can disable a field rather than let somebody type
  /// into it and be refused on save.
  bool get isEditable => note.status.isEditable;

  /// Whether there is work the server has not been told about.
  bool get hasUnsavedWork =>
      status.value == ComposerStatus.unsaved ||
      status.value == ComposerStatus.error;

  /// Why signing is blocked, or null if it is not. §21.
  String? get signingBlockedReason {
    if (note.status == ClinicalNoteStatus.signed) {
      return 'This note was already signed.';
    }
    if (note.status == ClinicalNoteStatus.enteredInError) {
      return 'This note was retracted and cannot be signed.';
    }
    if (pendingNarrative.isNotEmpty) {
      return 'Some sections have regenerated text waiting to be accepted or '
          'dismissed.';
    }
    final narrativeBlock = ClinicalNarrativeGuard.blockingReason(sections);
    if (narrativeBlock != null) return narrativeBlock;

    final sectionTexts = {
      for (final entry in sections.entries) entry.key: entry.value.narrative,
    };
    return SmartToolsGuard.blockingReason(sectionTexts);
  }

  bool get canSign => signingBlockedReason == null;

  @override
  void onInit() {
    super.onInit();
    _loadSections();
  }

  @override
  void onClose() {
    _smartPhrasesSub?.cancel();
    _checkpoint?.cancel();
    super.onClose();
  }

  /// Rebuilds the section map from the note's payload text and the
  /// provenance recorded beside it.
  ///
  /// The two are stored apart: the payload holds what the clinician
  /// documented, in the shape the eight typed classes expect, and
  /// `narrative_provenance` holds how each piece of it was produced. A section
  /// with text but no provenance entry is older documentation, and reads as
  /// unknown — which [SectionNarrative.isProtected] treats as untouchable.
  void _loadSections() {
    final provenance = note.narrativeProvenance;
    sections.assignAll({
      for (final entry in note.payload.entries)
        if (entry.value is String)
          entry.key: _sectionFrom(entry.key, entry.value as String, provenance),
    });
  }

  SectionNarrative _sectionFrom(
    String key,
    String text,
    Map<String, dynamic> provenance,
  ) {
    final recorded = provenance[key];
    if (recorded is! Map) {
      // Words with no provenance are somebody's and are left alone. A blank
      // field with no provenance is nobody's: there is nothing to protect,
      // and a generator may fill it as it would on a fresh note.
      if (text.isEmpty) return const SectionNarrative();
      return SectionNarrative(narrative: text, origin: NarrativeOrigin.unknown);
    }
    // The text itself is authoritative: provenance records how it was made,
    // not what it says.
    return SectionNarrative.fromMap(
      Map<String, dynamic>.from(recorded),
    ).copyWith(narrative: text);
  }

  /// The clinician typed into a section's narrative.
  ///
  /// Marks the text as theirs, which is what stops a later regeneration
  /// overwriting it (Phase 3a), and schedules a checkpoint.
  void onNarrativeTyped(String sectionKey, String text) {
    if (!isEditable) return;
    final current = sections[sectionKey] ?? const SectionNarrative();
    sections[sectionKey] = current.withClinicianEdit(text);
    // Their own words supersede anything the generator was offering.
    pendingNarrative.remove(sectionKey);
    _markDirty();
  }

  /// Structured findings for a section changed — a chip toggled, an exam card
  /// answered.
  ///
  /// [generate] must be deterministic (§41). If the clinician has not touched
  /// the narrative it is rewritten; if they have, the new text is held in
  /// [pendingNarrative] for them to take or leave, and their words stand
  /// meanwhile.
  void applyStructuredChange({
    required String sectionKey,
    required Map<String, dynamic> structured,
    required String Function(Map<String, dynamic>) generate,
  }) {
    if (!isEditable) return;
    final current = sections[sectionKey] ?? const SectionNarrative();

    final result = ClinicalNarrativeReconciler.regenerate(
      section: current,
      structured: structured,
      generate: generate,
    );

    sections[sectionKey] = result.section;
    if (result.proposed != null) {
      pendingNarrative[sectionKey] = result.proposed!;
    } else {
      pendingNarrative.remove(sectionKey);
    }
    _markDirty();
  }

  /// The clinician took the regenerated wording.
  void acceptPendingNarrative(String sectionKey) {
    final proposed = pendingNarrative.remove(sectionKey);
    if (proposed == null) return;
    sections[sectionKey] = ClinicalNarrativeReconciler.acceptProposed(
      sections[sectionKey] ?? const SectionNarrative(),
      proposed,
    );
    _markDirty();
  }

  /// The clinician kept their own wording.
  void dismissPendingNarrative(String sectionKey) {
    if (pendingNarrative.remove(sectionKey) != null) _markDirty();
  }

  /// Replace a section wholesale — a dictation landing, an AI draft arriving,
  /// a copy-forward filling one in.
  ///
  /// Public because callers should not be reaching into [sections] to do it:
  /// a direct assignment updates the map without marking the note dirty, and
  /// the text would sit there un-checkpointed until something else happened
  /// to trigger a save.
  void setSection(String sectionKey, SectionNarrative section) {
    if (!isEditable) return;
    sections[sectionKey] = section;
    pendingNarrative.remove(sectionKey);
    _markDirty();
  }

  /// A model drafted this section.
  ///
  /// §21: the text is marked as AI-authored and unreviewed, which blocks
  /// signing until a clinician has read it. Never call this for text a person
  /// wrote — the whole value of the flag is that it is accurate.
  void applyAiDraft(String sectionKey, String text) {
    setSection(
      sectionKey,
      (sections[sectionKey] ?? const SectionNarrative()).copyWith(
        narrative: text,
        origin: NarrativeOrigin.ai,
        edited: false,
        reviewed: false,
      ),
    );
  }

  /// Dictated text, transcribed from something the clinician said.
  void applyDictation(String sectionKey, String text) {
    setSection(
      sectionKey,
      (sections[sectionKey] ?? const SectionNarrative()).copyWith(
        narrative: text,
        origin: NarrativeOrigin.dictated,
        edited: false,
        reviewed: true,
      ),
    );
  }

  /// An AI draft was read and accepted as it stands (§21).
  void markSectionReviewed(String sectionKey) {
    final current = sections[sectionKey];
    if (current == null) return;
    sections[sectionKey] = current.withReview();
    _markDirty();
  }

  void _markDirty() {
    status.value = ComposerStatus.unsaved;
    errorMessage.value = null;
    _checkpoint?.cancel();
    if (checkpointDelay == Duration.zero) return;
    _checkpoint = Timer(checkpointDelay, checkpointNow);
  }

  /// Tell the server now: a section lost focus, the tab changed, the composer
  /// is closing.
  Future<void> checkpointNow() async {
    _checkpoint?.cancel();
    if (!isEditable) return;
    if (status.value == ComposerStatus.saving ||
        status.value == ComposerStatus.signing) {
      return;
    }
    if (status.value != ComposerStatus.unsaved &&
        status.value != ComposerStatus.error) {
      return;
    }

    status.value = ComposerStatus.saving;
    try {
      final updated = _note.value.copyWith(
        updatedAt: DateTime.now(),
        // Sections are written back into the payload under their own keys.
        // ClinicalEntry rebuilds the typed payload from them.
      );
      final toSave = _withSections(updated);

      if (toSave.id.isEmpty) {
        // A note opened as a blank draft has never been stored, so the first
        // checkpoint is an insert. Updating instead asked the server for the
        // row with id '', which is not a uuid and never could be — the save
        // failed before it could decide insert or update, and every note
        // written from scratch stayed on the device.
        final assignedId = await _db.addClinicalEntry(toSave);
        // Adopting the id matters as much as the insert: without it the next
        // checkpoint would insert again, and a note would be duplicated once
        // per save rather than edited.
        _note.value = toSave.copyWith(id: assignedId);
      } else {
        await _db.updateClinicalEntry(toSave);
      }
      status.value = ComposerStatus.saved;
    } catch (e) {
      // The draft is still on the device and still in the local buffer. This
      // reports the failure without throwing typing away.
      status.value = ComposerStatus.error;
      errorMessage.value =
          'Could not save to the server. '
          'Your text is kept on this device. ($e)';
    }
  }

  /// Writes the sections back the way they are stored: the text into the
  /// payload, its provenance into the column beside it.
  ///
  /// Writing a SectionNarrative into the payload directly does not work — the
  /// payload is serialised by the typed class for this note's type, which
  /// expects a string in each field and would either reject the map or drop
  /// it on the next save.
  ClinicalEntry _withSections(ClinicalEntry base) {
    final payload = Map<String, dynamic>.from(base.payload);
    final provenance = Map<String, dynamic>.from(base.narrativeProvenance);

    for (final entry in sections.entries) {
      payload[entry.key] = entry.value.narrative;
      provenance[entry.key] = entry.value.toMap()..remove('narrative');
    }

    return _withPayload(
      base,
      payload,
    ).copyWith(narrativeProvenance: provenance);
  }

  /// [base] with its payload replaced, and everything that is not payload —
  /// status, lineage, provenance — carried across unchanged.
  ///
  /// [ClinicalEntry.fromTypedPayload] rebuilds a note from identity and
  /// payload alone, which is what a version row needs and less than a live
  /// note holds. Without the copy an addendum draft would lose its parent on
  /// the first checkpoint.
  ClinicalEntry _withPayload(ClinicalEntry base, Map<String, dynamic> payload) {
    // The document rides in the payload; a rebuild from the fields alone
    // would drop the note's text as written.
    if (base.document != null) payload['document'] = base.document;
    return ClinicalEntry.fromTypedPayload(
      type: base.type,
      typeCode: base.typeCode,
      payload: payload,
      identity: base,
      version: base.version,
      occurredAt: base.createdAt,
    ).copyWith(
      updatedAt: base.updatedAt,
      status: base.status,
      authorProfileId: base.authorProfileId,
      previousVersionId: base.previousVersionId,
      parentNoteId: base.parentNoteId,
      addendumReason: base.addendumReason,
      createdFromId: base.createdFromId,
      narrativeProvenance: base.narrativeProvenance,
    );
  }

  /// Writes a payload field the composer has no section for — an
  /// examination, a chip-driven HPI, the ids of linked diagnoses.
  ///
  /// Narrative goes through [onNarrativeTyped] and [applyStructuredChange];
  /// this is for the findings a structured editor owns outright. [value] must
  /// be JSON-shaped, because the typed payload class re-reads it on the next
  /// save. Null removes the field.
  void setStructured(String key, Object? value) {
    if (!isEditable) return;
    final payload = Map<String, dynamic>.from(note.payload);
    if (value == null) {
      payload.remove(key);
    } else {
      payload[key] = value;
    }
    _note.value = _withPayload(note, payload);
    _markDirty();
  }

  /// The current value of a payload field, narrative or not. Null when absent.
  Object? structuredValue(String key) => note.payload[key];

  /// The note's text as written, headings and all. The composer writes it
  /// on every edit; the fields are derived from it, not the other way
  /// round, so a heading the clinician invented is kept exactly.
  void setDocument(String document) {
    if (!isEditable) return;
    if (note.document == document) return;
    _note.value = note.copyWith(document: document);
    _markDirty();
  }

  /// Close the note and attest to it.
  ///
  /// Checkpoints first, so nothing typed since the last one is left out of
  /// what is being signed. Refuses locally for the reasons the server would
  /// refuse, so the clinician is told before the dialog rather than after.
  Future<bool> sign() async {
    final blocked = signingBlockedReason;
    if (blocked != null) {
      errorMessage.value = blocked;
      status.value = ComposerStatus.error;
      return false;
    }

    await checkpointNow();
    if (status.value == ComposerStatus.error) return false;

    status.value = ComposerStatus.signing;
    try {
      _note.value = await _db.signClinicalNote(note.id);
      status.value = ComposerStatus.signed;
      errorMessage.value = null;
      return true;
    } catch (e) {
      status.value = ComposerStatus.error;
      errorMessage.value = 'Could not sign this note. $e';
      return false;
    }
  }

  /// The status line §38 asks for: subtle, and never a dialog.
  String get statusLabel {
    switch (status.value) {
      case ComposerStatus.idle:
        return note.status == ClinicalNoteStatus.signed ? 'Signed' : '';
      case ComposerStatus.unsaved:
        return 'Unsaved changes';
      case ComposerStatus.saving:
        return 'Saving…';
      case ComposerStatus.saved:
        return 'Saved just now';
      case ComposerStatus.signing:
        return 'Signing…';
      case ComposerStatus.signed:
        return 'Signed';
      case ComposerStatus.error:
        return 'Not saved';
    }
  }

  void _initSmartPhrases() {
    smartPhrases.assignAll(SmartPhraseCatalog.defaults);
    try {
      _smartPhrasesSub = _db.getSmartPhrasesStream().listen(
        (phrases) {
          smartPhrases.assignAll(
            phrases.isNotEmpty
                ? SmartPhraseCatalog.inUseBy(phrases, currentUserId)
                : SmartPhraseCatalog.defaults,
          );
        },
        onError: (_) {
          smartPhrases.assignAll(SmartPhraseCatalog.defaults);
        },
      );
    } catch (_) {
      smartPhrases.assignAll(SmartPhraseCatalog.defaults);
    }
  }

  /// The clinician writing, whose own phrases come first.
  String? get currentUserId => Get.isRegistered<AuthService>()
      ? Get.find<AuthService>().currentUser?.uid
      : null;

}
