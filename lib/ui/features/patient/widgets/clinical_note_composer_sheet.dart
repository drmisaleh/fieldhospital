import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/vital_entry.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/service_provider.dart';
import '../../../../data/services/smart_tools/smart_link_resolver.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_toast.dart';
import '../controllers/clinical_note_composer_controller.dart';
import '../controllers/patient_controller.dart';
import 'clinical_note_composer.dart';

/// Opens a note in the composer, and owns everything around it: the
/// controller's lifetime, the service calls, and what happens after each one.
///
/// This is the seam the rest of the chart goes through. Before it, the whole
/// note lifecycle — signing, addenda, retraction, the version trail, the
/// cosign queue — existed in the database and was reachable from nothing a
/// clinician could press.
///
/// It deliberately does not author structured content. The eight per-type
/// forms in `clinical_entry_form_dialog.dart` still do that, and reimplementing
/// them in order to move a signature button would be a large rewrite of
/// working clinical forms for no clinical gain. What every note type gets
/// today is the lifecycle; the authoring migrates per type, behind this same
/// sheet.
class ClinicalNoteComposerSheet extends StatefulWidget {
  final ClinicalEntry note;

  /// Shown under the free-text sections — a per-type structured editor, when
  /// the caller has one.
  final Widget? structuredBody;

  const ClinicalNoteComposerSheet({
    super.key,
    required this.note,
    this.structuredBody,
  });

  /// Opens the composer for [note].
  ///
  /// Returns true when the note changed — signed, retracted, or appended to —
  /// so a caller can refresh a list that does not stream.
  static Future<bool> show({
    required BuildContext context,
    required ClinicalEntry note,
    Widget? structuredBody,
  }) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          // Wide enough for the section list on a desktop, and bounded so it
          // does not become a wall on a large monitor (§7).
          constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 820),
          child: ClinicalNoteComposerSheet(
            note: note,
            structuredBody: structuredBody,
          ),
        ),
      ),
    );
    return changed ?? false;
  }

  @override
  State<ClinicalNoteComposerSheet> createState() =>
      _ClinicalNoteComposerSheetState();
}

class _ClinicalNoteComposerSheetState extends State<ClinicalNoteComposerSheet> {
  late final ClinicalNoteComposerController _controller;
  DatabaseService get _db => Get.find<ServiceProvider>().db;
  bool _changed = false;

  /// Results behind @LABS_TABLE@. Vitals are already in memory on the patient
  /// controller; results are not, so they are subscribed to here rather than
  /// fetched when the menu is opened — a clinician picking the token should
  /// not wait on a round trip, and on a field link might not get one.
  StreamSubscription<List<LabResult>>? _labs;
  List<LabResult> _recentLabs = const [];

  @override
  void initState() {
    super.initState();
    _controller = ClinicalNoteComposerController(
      database: _db,
      note: widget.note,
    );
    _controller.onInit();

    _labs = _db
        .getLabResultsForPatientStream(widget.note.patientId)
        .listen(
          (results) {
            if (!mounted) return;
            setState(() => _recentLabs = results);
          },
          onError: (_) {
            // A note is still writable without its results. The token says there
            // are none rather than the sheet failing to open.
          },
        );
  }

  @override
  void dispose() {
    _labs?.cancel();
    _controller.onClose();
    super.dispose();
  }

  bool _can(String permission) {
    if (!Get.isRegistered<AuthController>()) return false;
    return Get.find<AuthController>().can(permission);
  }

  /// Whether this user may withdraw this note.
  bool get _canRetract =>
      _can(AppPermissions.amendClinicalNote) && !widget.note.status.isRetracted;

  /// An addendum hangs off a signed original. Appending to a draft is editing
  /// it, and appending to an addendum would build a chain somebody has to walk
  /// to know what the note says — the server refuses both.
  bool get _canAddAddendum =>
      _can(AppPermissions.enterProgressNote) &&
      widget.note.status == ClinicalNoteStatus.signed &&
      !widget.note.isAddendum;

  Future<void> _addAddendum(String reason) async {
    try {
      final child = await _db.addNoteAddendum(
        parentNoteId: widget.note.id,
        reason: reason,
      );
      _changed = true;
      if (!mounted) return;
      Navigator.of(context).pop(true);
      // The addendum is a draft of its own and wants writing, so it opens
      // straight away rather than leaving the clinician to go and find it.
      await ClinicalNoteComposerSheet.show(context: context, note: child);
    } catch (e) {
      if (!mounted) return;
      AppToast.error('Addendum not added', '$e');
    }
  }

  Future<void> _retract(String reason) async {
    try {
      await _db.markNoteEnteredInError(widget.note.id, reason);
      _changed = true;
      if (!mounted) return;
      Navigator.of(context).pop(true);
      AppToast.success(
        'Note withdrawn',
        'It stays on the chart, struck through, with your reason.',
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.error('Note not withdrawn', '$e');
    }
  }

  void _onSigned() {
    _changed = true;
    if (!mounted) return;
    Navigator.of(context).pop(true);
    AppToast.success('Note signed', 'It can no longer be edited.');
  }

  SmartLinkContext _buildSmartLinkContext() {
    Patient? patient;
    VitalEntry? vitals;
    String? clinicianName;

    var recentVitals = const <VitalEntry>[];

    if (Get.isRegistered<PatientController>()) {
      final patientCtrl = Get.find<PatientController>();
      patient = patientCtrl.patientsById[widget.note.patientId];
      try {
        recentVitals = patientCtrl.allVitals
            .where((v) => v.patientId == widget.note.patientId)
            .toList();
        vitals = recentVitals.firstOrNull;
      } catch (_) {}
    }

    if (Get.isRegistered<AuthController>()) {
      final auth = Get.find<AuthController>();
      clinicianName = auth.user.value?.name;
    }

    return SmartLinkContext(
      patient: patient,
      latestVitals: vitals,
      recentVitals: recentVitals,
      recentLabs: _recentLabs,
      clinicianName: clinicianName,
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        // Leaving is a checkpoint (§29): whatever was typed reaches the server
        // rather than waiting for a timer that will not fire once this is gone.
        if (didPop) {
          _controller.checkpointNow().catchError((Object e) {
            // The local draft still has the text; the clinician should
            // know the server does not, rather than find out later.
            AppToast.warning('Note not yet saved to the server', 'Kept on this device. $e');
          });
        }
      },
      child: Column(
        children: [
          Expanded(
            child: ClinicalNoteComposer(
              controller: _controller,
              sections: composerSectionsFor(widget.note),
              structuredBody: widget.structuredBody,
              smartLinkContext: _buildSmartLinkContext(),
              onSigned: _onSigned,
              onAddAddendum: _canAddAddendum ? _addAddendum : null,
              onRetract: _canRetract ? _retract : null,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: TextButton(
                key: const Key('composer-close'),
                onPressed: () => Navigator.of(context).pop(_changed),
                child: const Text('Close'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
