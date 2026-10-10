import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/clinical_authorship.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/services/service_provider.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_toast.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/clinical_note_composer_controller.dart';
import '../controllers/patient_controller.dart';
import 'clinical_note_composer.dart';
import 'composer_smart_link_source.dart';
import 'structured_note_body.dart';

/// The encounter's open draft of [type], if it has one.
///
/// The most recent unsigned note of that type on [encounterId]. A signed
/// note is not returned: an inline host that finds one starts a new draft
/// rather than reopening what was attested. With [typeCode], the draft of
/// that catalogue type (the trauma assessment), which [type] alone cannot
/// tell from any other generic-shaped note.
ClinicalEntry? openDraftOf(
  Iterable<ClinicalEntry> entries,
  ClinicalEntryType type,
  String encounterId, {
  String? typeCode,
}) {
  ClinicalEntry? latest;
  for (final e in entries) {
    final matches = typeCode != null ? e.typeCode == typeCode : e.type == type;
    if (!matches || e.encounterId != encounterId) continue;
    if (!e.status.isEditable) continue;
    if (latest == null || e.createdAt.isAfter(latest.createdAt)) latest = e;
  }
  return latest;
}

/// A composer living inside another screen — the ER canvas, the OPD visit,
/// the resuscitation tab — rather than in the notes tab's sheet.
///
/// It edits the encounter's open draft of [type], starting one if there is
/// none, and after a signature starts the next. The host gives it a bounded
/// height, since the composer scrolls its own sections. Everything else —
/// checkpoints, tokens, dot-phrases, provenance, signing — is the same
/// engine the sheet uses, which is the point: one editor, not one per screen.
class EmbeddedClinicalNoteComposer extends StatefulWidget {
  final String patientId;
  final String encounterId;
  final ClinicalEntryType type;

  /// A catalogue type's code when the note is one (the trauma assessment):
  /// its draft is found and started by the code, with its template's
  /// sections. Null for a built-in shape, named by [type].
  final String? typeCode;
  final bool canEdit;
  final double height;

  /// The visit is closed (ClinicalService.isClosed): it takes no new note,
  /// which is said rather than blamed on the viewer's permissions.
  final bool visitClosed;

  const EmbeddedClinicalNoteComposer({
    super.key,
    required this.patientId,
    required this.encounterId,
    required this.type,
    this.typeCode,
    this.canEdit = true,
    this.visitClosed = false,
    this.height = 560,
  });

  @override
  State<EmbeddedClinicalNoteComposer> createState() =>
      _EmbeddedClinicalNoteComposerState();
}

class _EmbeddedClinicalNoteComposerState
    extends State<EmbeddedClinicalNoteComposer> {
  ClinicalNoteComposerController? _controller;
  ComposerSmartLinkSource? _links;
  String? _refusal;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(covariant EmbeddedClinicalNoteComposer old) {
    super.didUpdateWidget(old);
    if (old.encounterId != widget.encounterId ||
        old.patientId != widget.patientId ||
        old.type != widget.type ||
        old.typeCode != widget.typeCode) {
      _close();
      _open();
    }
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  void _open() {
    if (!Get.isRegistered<ServiceProvider>()) {
      _refusal = 'No database is available on this device.';
      return;
    }
    final db = Get.find<ServiceProvider>().db;

    ClinicalEntry? draft;
    if (Get.isRegistered<PatientController>()) {
      draft = openDraftOf(
        PatientScope.sessionFor(
          widget.patientId,
        ).selectedEncounterClinicalEntries,
        widget.type,
        widget.encounterId,
        typeCode: widget.typeCode,
      );
    }
    if (draft == null) {
      // Refused rather than attributed to an invented clinician: a note
      // signed by nobody reads as somebody's judgement.
      final author = Get.isRegistered<AuthController>()
          ? ClinicalAuthor.of(Get.find<AuthController>().user.value)
          : null;
      if (author == null) {
        _refusal = ClinicalAuthor.refusalMessage;
        return;
      }
      final code = widget.typeCode;
      draft = blankNoteDraft(
        type: widget.type,
        typeCode: code,
        sections: code == null
            ? const []
            : noteSectionTemplateFor(code) ?? const [],
        encounterId: widget.encounterId,
        patientId: widget.patientId,
        author: author,
      );
      if (draft == null) {
        _refusal = '${widget.type.displayName} is not written in the composer.';
        return;
      }
    }

    _refusal = null;
    _controller = ClinicalNoteComposerController(database: db, note: draft)
      ..onInit();
    _links = ComposerSmartLinkSource(
      db: db,
      patientId: widget.patientId,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  void _close() {
    final c = _controller;
    _controller = null;
    _links?.dispose();
    _links = null;
    if (c == null) return;
    // Leaving is a checkpoint (§29): whatever was typed reaches the server
    // rather than waiting for a timer that will not fire once this is gone.
    c
        .checkpointNow()
        .catchError((Object e) {
          AppToast.warning(
            'Note not yet saved to the server',
            'Kept on this device. $e',
          );
        })
        .whenComplete(c.onClose);
  }

  void _onSigned() {
    AppToast.success('Note signed', 'It can no longer be edited.');
    if (!mounted) return;
    // The signed note is on the chart; the screen goes on to the next.
    setState(() {
      _close();
      _open();
    });
  }

  @override
  Widget build(BuildContext context) {
    final refusal = _refusal;
    final controller = _controller;
    if (refusal != null || controller == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          refusal ?? 'The note could not be opened.',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
        ),
      );
    }
    if (!widget.canEdit) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          widget.visitClosed
              ? 'This visit is closed and takes no new notes. Its signed notes are on the chart.'
              : 'You do not have permission to write notes on this encounter.',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
        ),
      );
    }
    return SizedBox(
      height: widget.height,
      child: ClinicalNoteComposer(
        controller: controller,
        sections: composerSectionsFor(
          controller.note,
          template: noteSectionTemplateOf(controller.note),
        ),
        structuredBody: structuredNoteBodyFor(controller),
        smartLinkContext: _links?.build(),
        onSigned: _onSigned,
      ),
    );
  }
}
