import 'dart:async';
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';

import '../../../../data/models/clinical_authorship.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_note_type.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/device_settings.dart';
import '../widgets/clinical_note_composer.dart' show blankNoteDraft;
import '../widgets/composer_smart_link_source.dart';
import 'clinical_note_composer_controller.dart';
import 'encounter_draft_memory.dart';
import 'patient_controller.dart';

/// Where the draft composer is showing.
enum DraftDock {
  /// In the Notes tab's right pane, where a note has always been written.
  docked,

  /// Over the encounter view, above whichever tab is open.
  floating,

  /// A column down the right of the screen, beside the encounter view,
  /// which gives up that width. Resizable at the divider.
  side,

  /// Nowhere on screen. The draft is still open; a chip in the tab strip
  /// brings it back.
  hidden,
}

/// How much of the body a floating panel takes.
enum DraftPanelSize {
  /// The panel's own frame — the default anchor, or wherever it was dragged.
  normal,

  /// Edge to edge under the tab strip.
  maximized,

  /// A pill in the corner: title and save state, nothing else.
  minimized,
}

/// Which edge or corner a resize gesture is pulling.
enum DraftPanelEdge {
  left,
  top,
  right,
  bottom,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
}

/// The draft being written on one encounter, and where its composer sits.
///
/// Owned by the patient's `PatientSessionController`, keyed by encounter id,
/// rather than by any widget. The encounter view's State is recreated on an
/// ordinary tab switch (the chart dispatcher builds it through an `Obx` for
/// Overview and directly for every other tab, so the parent type flips), and
/// the notes tab's State dies with the tab. A draft owned by either would
/// vanish on exactly the "read the chart while writing" gesture this exists
/// for. The session lives until the patient's tab closes.
///
/// The composer controller is the single source of truth for *what* is being
/// written; this holds *where* it is shown. Every dock and size change
/// checkpoints first, so the server is never more than one gesture behind.
class EncounterDraftWorkspace extends GetxController {
  EncounterDraftWorkspace({
    required this.encounterId,
    required this.db,
    this.checkpointDelay = const Duration(seconds: 20),
    bool Function()? isEncounterClosed,
  }) : isEncounterClosed = isEncounterClosed ?? _never;

  final String encounterId;
  final DatabaseService db;

  /// Whether the encounter is closed (ClinicalService.isClosed). A closed
  /// visit takes no new note and no more writing on a draft left on it;
  /// an addendum to one of its signed notes is still written.
  final bool Function() isEncounterClosed;

  static bool _never() => false;

  /// Passed through to each composer controller. Tests use [Duration.zero].
  final Duration checkpointDelay;

  /// The open draft's composer, or null when nothing is being written.
  final Rxn<ClinicalNoteComposerController> composer =
      Rxn<ClinicalNoteComposerController>();

  ComposerSmartLinkSource? _links;

  /// Follows the open note's id, which a blank draft gains on its first
  /// checkpoint, so the memory is written as soon as there is something to
  /// come back to.
  Worker? _noteIdWorker;

  /// The note this encounter was writing when the chart was last open,
  /// waiting for the entries stream to deliver it. See [restoreFrom].
  late String? _pendingRestoreNoteId = EncounterDraftMemory.load(encounterId);

  /// Bumped whenever the smart-link context has new data, so the widget that
  /// calls [smartLinks] rebuilds. `update()` only reaches `GetBuilder`.
  final RxInt linksTick = 0.obs;

  final Rx<DraftDock> dock = DraftDock.docked.obs;

  /// Seeded from how this device last left the panel. A remembered pill is
  /// kept as the state, but [open] never starts a draft minimized.
  late final Rx<DraftPanelSize> size = _rememberedSize().obs;

  static DraftPanelSize _rememberedSize() {
    if (!Get.isRegistered<DeviceSettings>()) return DraftPanelSize.normal;
    final name = Get.find<DeviceSettings>().draftSize.value;
    return DraftPanelSize.values.firstWhereOrNull((s) => s.name == name) ??
        DraftPanelSize.normal;
  }

  void _commitSize() {
    if (!Get.isRegistered<DeviceSettings>()) return;
    unawaited(Get.find<DeviceSettings>().setDraftSize(size.value.name));
  }

  /// Where a `normal` floating panel sits, in body coordinates. Null means
  /// the default anchor for the current breakpoint; set once it is dragged
  /// or resized. Kept across maximize, minimize, hide and dock so `restore`
  /// puts the panel back where it was, and seeded from where this device
  /// last left it. [commitFrame] saves it back.
  late final Rxn<Rect> frame = Rxn<Rect>(_rememberedFrame());

  static Rect? _rememberedFrame() => Get.isRegistered<DeviceSettings>()
      ? Get.find<DeviceSettings>().draftFrame.value
      : null;

  /// Whether the floating panel holds keyboard focus. Written by the panel.
  final RxBool focused = false.obs;

  /// Bumped by [focusComposer]; the composer's editor listens and takes the
  /// cursor. Deliberately never disposed: the editor removes its listener in
  /// its own dispose, which can run after this controller's, and a notifier
  /// disposed first would refuse it. A dormant notifier costs nothing.
  final ValueNotifier<int> focusRequests = ValueNotifier<int>(0);

  /// Put the cursor in the note, wherever its composer is showing.
  void focusComposer() {
    if (!hasDraft) return;
    focusRequests.value++;
  }

  /// Width of the side column when docked beside the chart. Kept here so it
  /// survives the view being rebuilt, like [frame], and starts from the
  /// width this device last left it at. [commitSideWidth] saves it back.
  late final RxDouble sideWidth = _rememberedSideWidth().obs;

  static double _rememberedSideWidth() => Get.isRegistered<DeviceSettings>()
      ? Get.find<DeviceSettings>().draftSideWidth.value
      : DeviceSettings.defaultDraftSideWidth;

  /// Where the draft was last on screen — floating or beside the chart — so
  /// hiding and showing it goes back to the same place. Seeded from this
  /// device's last choice, like the dock itself.
  late DraftDock _lastShown = _rememberedLastShown();

  static DraftDock? _rememberedDock() {
    if (!Get.isRegistered<DeviceSettings>()) return null;
    final name = Get.find<DeviceSettings>().draftDock.value;
    return DraftDock.values.firstWhereOrNull((d) => d.name == name);
  }

  static DraftDock _rememberedLastShown() {
    if (!Get.isRegistered<DeviceSettings>()) return DraftDock.floating;
    final name = Get.find<DeviceSettings>().draftLastShown.value;
    final found = DraftDock.values.firstWhereOrNull((d) => d.name == name);
    return found == DraftDock.side ? DraftDock.side : DraftDock.floating;
  }

  /// Where a draft opens when the caller does not say: wherever the
  /// clinician last put one on this device. A remembered "hidden" is not
  /// used here — a note just started must be somewhere on screen — so it
  /// opens where it was last visible instead.
  DraftDock get defaultDock => defaultDockFor(null);

  /// The narrowest screen on which the side column and the chart both fit:
  /// the column's minimum, the chart's minimum, and the divider between.
  /// Below it the side dock shows as a floating panel, so it is not offered
  /// as a default either.
  static const double sideDockMinScreenWidth = 808;

  /// As [defaultDock], for a screen [screenWidth] wide.
  ///
  /// With nothing remembered on this device, a tablet or desktop opens the
  /// note beside the chart, where it can be written while the chart is read;
  /// a phone opens it in the Notes tab, the only place it fits. A remembered
  /// choice wins over both. Null means the width is not known, which keeps
  /// the Notes tab.
  DraftDock defaultDockFor(double? screenWidth) {
    final remembered = _rememberedDock();
    if (remembered == DraftDock.hidden) return _lastShown;
    if (remembered != null) return remembered;
    if (screenWidth != null && screenWidth >= sideDockMinScreenWidth) {
      return DraftDock.side;
    }
    return DraftDock.docked;
  }

  void _commitDock() {
    if (!Get.isRegistered<DeviceSettings>()) return;
    unawaited(
      Get.find<DeviceSettings>().setDraftDock(
        dock: dock.value.name,
        lastShown: _lastShown.name,
      ),
    );
  }

  /// The smallest panel the composer fits in whole: its action row needs
  /// about 380 px, its header, one line of text and the actions about 300.
  /// Below that a resize would squeeze it into overflow rather than shrink it.
  static const double minPanelWidth = 400;
  static const double minPanelHeight = 360;
  static const double _margin = 12;

  ClinicalEntry? get note => composer.value?.note;
  bool get hasDraft => composer.value != null;
  bool get hasUnsavedWork => composer.value?.hasUnsavedWork ?? false;
  bool get isFloating => hasDraft && dock.value == DraftDock.floating;
  bool get isSide => hasDraft && dock.value == DraftDock.side;

  /// The live patient context for `@VITALS@` and friends. Read [linksTick]
  /// in the same `Obx` so the result is rebuilt when results arrive.
  ComposerSmartLinkSource? get smartLinks => _links;

  // --- lifecycle --------------------------------------------------------

  /// Start writing [draft], or bring it back if it is already open.
  ///
  /// The same draft is recognised by id, and two never-checkpointed blanks
  /// both have an empty id — deliberately the same match the notes tab made,
  /// so starting a second blank shows the first rather than losing it. A
  /// different draft replaces the current one, but only after its checkpoint
  /// has landed: fired un-awaited, a blank draft's first insert raced its
  /// replacement and could be lost.
  ///
  /// Returns false, leaving the current draft open, when the current draft
  /// could not be saved first: replacing it would lose what was written.
  Future<bool> open(
    ClinicalEntry draft, {
    DraftDock? at,
    double? screenWidth,
  }) async {
    if (isEncounterClosed() && !draft.isAddendum) {
      AppToast.warning(
        'This visit is closed',
        'It takes no new notes. Revert the discharge to reopen it, or write on the patient\'s current visit.',
      );
      return false;
    }
    at ??= defaultDockFor(screenWidth);
    final current = composer.value;
    if (current != null && current.note.id == draft.id) {
      if (dock.value != at) {
        await _checkpoint();
        dock.value = at;
        if (at == DraftDock.floating || at == DraftDock.side) _lastShown = at;
        _commitDock();
      }
      return true;
    }

    if (current != null) {
      await current.checkpointNow();
      if (current.status.value == ComposerStatus.error) {
        AppToast.error(
          'Current draft not saved',
          'It stays open so nothing is lost. Try again when the connection is back.',
        );
        return false;
      }
      _teardown();
    }

    final ctrl = ClinicalNoteComposerController(
      database: db,
      note: draft,
      checkpointDelay: checkpointDelay,
    );
    ctrl.onInit();
    _links = ComposerSmartLinkSource(
      db: db,
      patientId: draft.patientId,
      onChanged: () => linksTick.value++,
    );
    dock.value = at;
    if (at == DraftDock.floating || at == DraftDock.side) _lastShown = at;
    if (size.value == DraftPanelSize.minimized) {
      size.value = DraftPanelSize.normal;
    }
    composer.value = ctrl;
    _pendingRestoreNoteId = null;
    _noteIdWorker = ever(ctrl.noteRx, (ClinicalEntry n) => _rememberDraft());
    _rememberDraft();
    _commitDock();
    _commitSize();
    return true;
  }

  /// Change the note type of the currently active draft note to [newType].
  ///
  /// Preserves any written text and sections while adopting the new type's
  /// shape and section template. If the draft has already reached the server,
  /// its row is updated with the new type code.
  ///
  /// Returns false, leaving the draft as it was, when the work so far or the
  /// type change could not be saved.
  Future<bool> switchNoteType(
    ClinicalNoteTypeDefinition newType, {
    required ClinicalAuthor author,
  }) async {
    final current = composer.value;
    if (current == null) return false;
    final currentNote = current.note;
    if (currentNote.typeCode == newType.code) return true;

    // Checkpoint existing work if dirty
    if (current.hasUnsavedWork) {
      await current.checkpointNow();
      if (current.status.value == ComposerStatus.error) {
        AppToast.error(
          'Template not changed',
          'The draft could not be saved first; it is unchanged.',
        );
        return false;
      }
    }

    final newEntryType = ClinicalEntryType.fromString(newType.code);
    final blank = blankNoteDraft(
      type: newEntryType,
      typeCode: newType.code,
      sections: newType.sections,
      encounterId: currentNote.encounterId,
      patientId: currentNote.patientId,
      author: author,
    );
    if (blank == null) return false;

    // Preserve identity and existing written content
    var updated = blank.copyWith(
      id: currentNote.id,
      status: currentNote.status,
      createdAt: currentNote.createdAt,
      document: currentNote.document,
      authorId: currentNote.authorId,
      authorName: currentNote.authorName,
      authorRole: currentNote.authorRole,
      authorProfileId: currentNote.authorProfileId,
    );

    // Carry over any matching payload text values
    final mergedPayload = Map<String, dynamic>.from(updated.payload);
    for (final entry in currentNote.payload.entries) {
      if (entry.value is String && (entry.value as String).trim().isNotEmpty) {
        mergedPayload[entry.key] = entry.value;
      }
    }
    if (updated.hasCatalogueOnlyType || updated.type == ClinicalEntryType.genericNote) {
      updated = updated.copyWith(freePayload: mergedPayload);
    }

    if (updated.id.isNotEmpty) {
      try {
        await db.updateClinicalEntry(updated);
      } catch (e) {
        // Swapping the composer over anyway left the screen on the new
        // template while the saved note kept the old one.
        AppToast.error(
          'Template not changed',
          '$e'.replaceFirst('Bad state: ', ''),
        );
        return false;
      }
    }

    final currentDock = dock.value;
    final currentSize = size.value;

    _teardown();
    final ctrl = ClinicalNoteComposerController(
      database: db,
      note: updated,
      checkpointDelay: checkpointDelay,
    );
    ctrl.onInit();
    _links = ComposerSmartLinkSource(
      db: db,
      patientId: updated.patientId,
      onChanged: () => linksTick.value++,
    );
    dock.value = currentDock;
    size.value = currentSize;
    composer.value = ctrl;
    _noteIdWorker = ever(ctrl.noteRx, (ClinicalEntry n) => _rememberDraft());
    _rememberDraft();
    _commitDock();
    return true;
  }

  /// Stop writing. Checkpoints first unless [discard], which also deletes a
  /// draft that has already reached the server.
  ///
  /// Returns false when that did not happen: a draft that could not be
  /// saved stays open (closing it would lose the text, while the panel said
  /// "Draft saved"); a discarded draft whose delete failed is off screen but
  /// still on the notes list, and the caller says so.
  Future<bool> close({bool discard = false}) async {
    final current = composer.value;
    if (current == null) return true;
    final id = current.note.id;
    if (!discard) {
      await current.checkpointNow();
      if (current.status.value == ComposerStatus.error) return false;
    }
    _teardown();
    if (discard && id.isNotEmpty) {
      try {
        await db.deleteClinicalEntry(id);
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  /// The note was signed from the composer: nothing left to write.
  void onSigned() => _teardown();

  /// Reopen the note this encounter was writing, once [entries] holds it.
  ///
  /// Called with the encounter's entries as they arrive; a call that finds
  /// nothing leaves the memory pending for the next, since the first
  /// emission may be partial. A note that is no longer editable — signed in
  /// the meantime, on another device — is forgotten rather than reopened.
  /// Does nothing while a draft is already open.
  Future<void> restoreFrom(
    Iterable<ClinicalEntry> entries, {
    double? screenWidth,
  }) async {
    final id = _pendingRestoreNoteId;
    if (id == null || hasDraft) return;
    ClinicalEntry? note;
    for (final e in entries) {
      if (e.id == id) {
        note = e;
        break;
      }
    }
    if (note == null) return;
    _pendingRestoreNoteId = null;
    // A draft left on a visit that has since closed stays on the chart as
    // it is; it is not reopened for writing.
    if (!note.status.isEditable || (isEncounterClosed() && !note.isAddendum)) {
      EncounterDraftMemory.clear(encounterId);
      return;
    }
    await open(note, screenWidth: screenWidth);
  }

  void _rememberDraft() {
    final id = composer.value?.note.id;
    if (id == null || id.isEmpty) return;
    EncounterDraftMemory.save(encounterId, id);
  }

  void _teardown() {
    _noteIdWorker?.dispose();
    _noteIdWorker = null;
    // Closed, signed or discarded on purpose: nothing to come back to.
    EncounterDraftMemory.clear(encounterId);
    _links?.dispose();
    _links = null;
    composer.value?.onClose();
    composer.value = null;
    focused.value = false;
  }

  @override
  void onClose() {
    // The chart is closing, not the note: the memory stays, so the next
    // time this encounter is opened the note comes back.
    _noteIdWorker?.dispose();
    _noteIdWorker = null;
    // The patient's tab is closing. The tab used to call onClose() alone,
    // which cancels the checkpoint timer and drops up to twenty seconds of
    // typing; the server row is the only copy, so tell it first.
    final current = composer.value;
    if (current != null) {
      unawaited(current.checkpointNow().whenComplete(current.onClose));
      composer.value = null;
    }
    _links?.dispose();
    _links = null;
    super.onClose();
  }

  // --- where it shows ---------------------------------------------------

  void undock() => _moveTo(DraftDock.floating, DraftPanelSize.normal);

  /// Beside the chart, in a column of [sideWidth].
  void pinSide() => _moveTo(DraftDock.side, DraftPanelSize.normal);

  void dockBack() => _moveTo(DraftDock.docked);

  void hide() => _moveTo(DraftDock.hidden);

  /// Back on screen where it was — floating or beside the chart — at the
  /// size it had. A hidden pill comes back as a panel: hiding was already
  /// the smaller gesture.
  void show() => _moveTo(
    _lastShown,
    size.value == DraftPanelSize.minimized ? DraftPanelSize.normal : null,
  );

  void minimize() => _moveTo(DraftDock.floating, DraftPanelSize.minimized);

  void maximize() => _moveTo(DraftDock.floating, DraftPanelSize.maximized);

  void restore() => _moveTo(DraftDock.floating, DraftPanelSize.normal);

  void toggleMaximized() =>
      size.value == DraftPanelSize.maximized ? restore() : maximize();

  void _moveTo(DraftDock to, [DraftPanelSize? at]) {
    if (!hasDraft) return;
    final changed = dock.value != to || (at != null && size.value != at);
    if (!changed) return;
    unawaited(_checkpoint());
    dock.value = to;
    if (at != null) size.value = at;
    if (to == DraftDock.floating || to == DraftDock.side) _lastShown = to;
    _commitDock();
    if (at != null) _commitSize();
  }

  /// Pull the side column's divider by [delta] (positive widens it), keeping
  /// the column between the composer's minimum and [maxWidth].
  void resizeSide(double delta, double maxWidth) {
    if (!hasDraft) return;
    final upper = maxWidth < minPanelWidth ? minPanelWidth : maxWidth;
    sideWidth.value = (sideWidth.value + delta).clamp(minPanelWidth, upper);
  }

  /// The divider was let go: remember the width on this device, so the next
  /// encounter, and the next launch, open the column the same size.
  void commitSideWidth() {
    if (!Get.isRegistered<DeviceSettings>()) return;
    unawaited(Get.find<DeviceSettings>().setDraftSideWidth(sideWidth.value));
  }

  Future<void> _checkpoint() async {
    final current = composer.value;
    if (current == null) return;
    await current.checkpointNow();
  }

  // --- geometry ---------------------------------------------------------

  /// The frame the panel takes in a body of [bounds] when none has been set.
  ///
  /// Wide: a column down the right, so the chart stays readable beside it.
  /// Narrow: the bottom of the body, full width, as a sheet would.
  static Rect defaultFrame(Size bounds, {double wideBreakpoint = 768}) {
    if (bounds.width >= wideBreakpoint) {
      final width = (bounds.width * 0.38)
          .clamp(420.0, 520.0)
          .clamp(0.0, bounds.width - 2 * _margin);
      return Rect.fromLTWH(
        bounds.width - width - _margin,
        _margin,
        width,
        bounds.height - 2 * _margin,
      );
    }
    final height = bounds.height * 0.7;
    return Rect.fromLTWH(0, bounds.height - height, bounds.width, height);
  }

  /// [frame] fitted into [bounds], or the default when none is set.
  ///
  /// Pure: called from build, which must not write an Rx while laying out.
  /// The next gesture writes the fitted value back.
  Rect frameIn(Size bounds, {double wideBreakpoint = 768}) {
    final f = frame.value;
    if (f == null) return defaultFrame(bounds, wideBreakpoint: wideBreakpoint);
    return _fit(f, bounds);
  }

  /// Drag the panel by [delta], staying inside [bounds].
  void moveBy(Offset delta, Size bounds) {
    if (!hasDraft) return;
    final current = frameIn(bounds);
    frame.value = _fit(current.shift(delta), bounds);
  }

  /// Pull [edge] by [delta], staying inside [bounds] and above the minimum.
  void resize(DraftPanelEdge edge, Offset delta, Size bounds) {
    if (!hasDraft) return;
    final c = frameIn(bounds);
    var left = c.left, top = c.top, right = c.right, bottom = c.bottom;

    final pullsLeft =
        edge == DraftPanelEdge.left ||
        edge == DraftPanelEdge.topLeft ||
        edge == DraftPanelEdge.bottomLeft;
    final pullsRight =
        edge == DraftPanelEdge.right ||
        edge == DraftPanelEdge.topRight ||
        edge == DraftPanelEdge.bottomRight;
    final pullsTop =
        edge == DraftPanelEdge.top ||
        edge == DraftPanelEdge.topLeft ||
        edge == DraftPanelEdge.topRight;
    final pullsBottom =
        edge == DraftPanelEdge.bottom ||
        edge == DraftPanelEdge.bottomLeft ||
        edge == DraftPanelEdge.bottomRight;

    final minW = minPanelWidth.clamp(0.0, bounds.width);
    final minH = minPanelHeight.clamp(0.0, bounds.height);

    if (pullsLeft) left = (left + delta.dx).clamp(0.0, right - minW);
    if (pullsRight) right = (right + delta.dx).clamp(left + minW, bounds.width);
    if (pullsTop) top = (top + delta.dy).clamp(0.0, bottom - minH);
    if (pullsBottom) {
      bottom = (bottom + delta.dy).clamp(top + minH, bounds.height);
    }

    frame.value = _fit(Rect.fromLTRB(left, top, right, bottom), bounds);
  }

  /// Forget where it was dragged; the next show uses the default anchor.
  void resetFrame() => frame.value = null;

  /// A drag or resize ended: remember the frame on this device.
  void commitFrame() {
    if (!Get.isRegistered<DeviceSettings>()) return;
    unawaited(Get.find<DeviceSettings>().setDraftFrame(frame.value));
  }

  static Rect _fit(Rect r, Size bounds) {
    final width = r.width.clamp(0.0, bounds.width);
    final height = r.height.clamp(0.0, bounds.height);
    final left = r.left.clamp(0.0, bounds.width - width);
    final top = r.top.clamp(0.0, bounds.height - height);
    return Rect.fromLTWH(left, top, width, height);
  }
}

/// What to call a draft in a tab or a pill: the custom note type's name when
/// it has one, else the built-in type's.
String draftNoteTitle(ClinicalEntry note) {
  if (note.typeCode.isNotEmpty && Get.isRegistered<PatientController>()) {
    final custom = Get.find<PatientController>().noteTypes.firstWhereOrNull(
      (t) => t.code == note.typeCode,
    );
    if (custom != null) return custom.name;
  }
  return note.type.displayName;
}
