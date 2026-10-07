import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/device_settings.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/draft_persistence.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/encounter_draft_memory.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/encounter_draft_workspace.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_controller.dart';

/// The draft workspace: who owns a note while it is written, and where its
/// composer shows.
///
/// The composer controller already knows how to save; what these pin is the
/// workspace around it — that every move of the panel checkpoints first, that
/// a replaced draft is saved before it is dropped, that the geometry stays
/// inside the body, and that the patient's session closes every workspace it
/// owns. See docs/clinical-note-composer-design.md §8.

/// Counts the writes so a test can say "that gesture reached the server".
class _CountingDb extends MockDatabaseService {
  int adds = 0;
  int updates = 0;
  final List<String> deleted = [];

  @override
  Future<String> addClinicalEntry(ClinicalEntry entry) {
    adds++;
    return super.addClinicalEntry(entry);
  }

  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) {
    updates++;
    return super.updateClinicalEntry(entry);
  }

  @override
  Future<void> deleteClinicalEntry(String entryId) {
    deleted.add(entryId);
    return super.deleteClinicalEntry(entryId);
  }

  int get writes => adds + updates;
}

/// A server that cannot be reached: every save fails.
class _OfflineDb extends _CountingDb {
  @override
  Future<String> addClinicalEntry(ClinicalEntry entry) async =>
      throw StateError('offline');

  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) async =>
      throw StateError('offline');
}

ClinicalEntry draft({String id = '', String content = ''}) => ClinicalEntry(
  id: id,
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.genericNote,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  status: ClinicalNoteStatus.draft,
  createdAt: DateTime(2026, 9, 25, 9),
  genericNote: GenericNoteData(title: 'Note', content: content),
);

void main() {
  late _CountingDb db;
  late EncounterDraftWorkspace ws;

  setUp(() {
    Get.reset();
    DraftPersistence.instance = InMemoryDraftPersistence();
    db = _CountingDb();
    ws = EncounterDraftWorkspace(
      encounterId: 'e1',
      db: db,
      checkpointDelay: Duration.zero,
    )..onInit();
  });

  tearDown(() {
    ws.onClose();
    Get.reset();
  });

  /// Typing, as the editor reports it.
  void type(String text) =>
      ws.composer.value!.onNarrativeTyped('content', text);

  group('1. opening', () {
    test('a new draft opens docked, with nothing on the server yet', () async {
      expect(ws.hasDraft, isFalse);
      await ws.open(draft());
      expect(ws.hasDraft, isTrue);
      expect(ws.dock.value, DraftDock.docked);
      expect(ws.size.value, DraftPanelSize.normal);
      expect(db.writes, 0, reason: 'opening is not saving');
    });

    test(
      'opening the same draft again keeps the composer, and its typing',
      () async {
        await ws.open(draft());
        final first = ws.composer.value;
        type('half a sentence');
        await ws.open(draft());
        expect(identical(ws.composer.value, first), isTrue);
        expect(
          ws.composer.value!.sections['content']!.narrative,
          'half a sentence',
        );
      },
    );

    test(
      'opening a different draft saves the old one before dropping it',
      () async {
        await ws.open(draft());
        final first = ws.composer.value!;
        type('the first note');
        expect(first.hasUnsavedWork, isTrue);

        await ws.open(draft(id: 'n2'));

        expect(
          db.adds,
          1,
          reason: 'the blank draft was inserted before it was replaced',
        );
        expect(identical(ws.composer.value, first), isFalse);
        expect(ws.note!.id, 'n2');
      },
    );

    test(
      'a minimized pill reopens as a panel when a new draft starts',
      () async {
        await ws.open(draft(id: 'n1'));
        ws.undock();
        ws.minimize();
        await ws.open(draft(id: 'n2'), at: DraftDock.floating);
        expect(ws.size.value, DraftPanelSize.normal);
      },
    );
  });

  group('2. moving the composer checkpoints first', () {
    test('undock, minimize, maximize, restore, hide, show, dock', () async {
      await ws.open(draft(id: 'n1'));
      await db.addClinicalEntry(draft(id: 'n1'));

      Future<void> expectSaves(void Function() gesture) async {
        type('more ${db.writes}');
        expect(ws.hasUnsavedWork, isTrue);
        final before = db.writes;
        gesture();
        // The mock server takes 100 ms.
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(db.writes, before + 1);
        expect(ws.hasUnsavedWork, isFalse);
      }

      await expectSaves(ws.undock);
      expect(ws.dock.value, DraftDock.floating);
      expect(ws.size.value, DraftPanelSize.normal);

      await expectSaves(ws.minimize);
      expect(ws.size.value, DraftPanelSize.minimized);

      await expectSaves(ws.maximize);
      expect(ws.size.value, DraftPanelSize.maximized);

      await expectSaves(ws.restore);
      expect(ws.size.value, DraftPanelSize.normal);

      await expectSaves(ws.hide);
      expect(ws.dock.value, DraftDock.hidden);

      await expectSaves(ws.show);
      expect(ws.dock.value, DraftDock.floating);

      await expectSaves(ws.dockBack);
      expect(ws.dock.value, DraftDock.docked);
    });

    test('hide keeps the size, and show brings it back', () async {
      await ws.open(draft(id: 'n1'));
      ws.maximize();
      ws.hide();
      expect(ws.size.value, DraftPanelSize.maximized);
      ws.show();
      expect(ws.dock.value, DraftDock.floating);
      expect(ws.size.value, DraftPanelSize.maximized);
    });

    test('a hidden pill comes back as a panel', () async {
      await ws.open(draft(id: 'n1'));
      ws.minimize();
      ws.hide();
      ws.show();
      expect(ws.size.value, DraftPanelSize.normal);
    });

    test('nothing to move: no draft, no change, no save', () async {
      ws.undock();
      expect(ws.dock.value, DraftDock.docked);
      expect(db.writes, 0);
    });

    test('the same state twice does not save twice', () async {
      await ws.open(draft(id: 'n1'));
      await db.addClinicalEntry(draft(id: 'n1'));
      type('x');
      ws.undock();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final after = db.writes;
      ws.undock();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(db.writes, after);
    });
  });

  group('3. closing', () {
    test('close saves and lets go', () async {
      await ws.open(draft());
      type('keep this');
      await ws.close();
      expect(ws.hasDraft, isFalse);
      expect(db.adds, 1);
      expect(db.deleted, isEmpty);
    });

    test('discarding a saved draft deletes its row', () async {
      await ws.open(draft(id: 'n1'));
      await db.addClinicalEntry(draft(id: 'n1'));
      await ws.close(discard: true);
      expect(ws.hasDraft, isFalse);
      expect(db.deleted, ['n1']);
    });

    test('discarding a never-saved draft deletes nothing', () async {
      await ws.open(draft());
      type('never mind');
      await ws.close(discard: true);
      expect(db.writes, 0);
      expect(db.deleted, isEmpty);
    });

    test('signing leaves nothing open', () async {
      await ws.open(draft(id: 'n1'));
      ws.undock();
      ws.onSigned();
      expect(ws.hasDraft, isFalse);
      expect(ws.isFloating, isFalse);
    });

    test('the session closing saves what was typed', () async {
      await ws.open(draft());
      type('typed as the tab closed');
      ws.onClose();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(
        db.adds,
        1,
        reason: 'onClose used to cancel the timer and lose this',
      );
      expect(ws.hasDraft, isFalse);
    });
  });

  group('4. geometry stays inside the body', () {
    const wide = Size(1200, 800);
    const narrow = Size(400, 700);

    test('the default frame is a right column on a wide body', () {
      final f = EncounterDraftWorkspace.defaultFrame(wide);
      expect(f.right, lessThanOrEqualTo(wide.width));
      expect(f.left, greaterThan(wide.width / 2));
      expect(f.width, inInclusiveRange(420, 520));
      expect(f.height, lessThan(wide.height));
    });

    test('and a full-width sheet on a narrow one', () {
      final f = EncounterDraftWorkspace.defaultFrame(narrow);
      expect(f.left, 0);
      expect(f.width, narrow.width);
      expect(f.bottom, narrow.height);
      expect(f.height, closeTo(narrow.height * 0.7, 0.01));
    });

    test('moving is clamped to the body', () async {
      await ws.open(draft(id: 'n1'));
      final start = ws.frameIn(wide);
      // The default column is nearly full height, so only a small downward
      // move fits before the bottom edge clamps it.
      ws.moveBy(const Offset(-100, 5), wide);
      final moved = ws.frame.value!;
      expect(moved.left, start.left - 100);
      expect(moved.top, start.top + 5);
      expect(moved.size, start.size);

      ws.moveBy(const Offset(-5000, -5000), wide);
      expect(ws.frame.value!.topLeft, Offset.zero);

      ws.moveBy(const Offset(5000, 5000), wide);
      expect(ws.frame.value!.right, wide.width);
      expect(ws.frame.value!.bottom, wide.height);
    });

    test('resizing pulls one edge and respects the minimum', () async {
      await ws.open(draft(id: 'n1'));
      final start = ws.frameIn(wide);

      ws.resize(DraftPanelEdge.left, const Offset(-100, 0), wide);
      expect(ws.frame.value!.left, start.left - 100);
      expect(ws.frame.value!.right, start.right);

      ws.resize(DraftPanelEdge.bottomRight, const Offset(5000, 5000), wide);
      expect(ws.frame.value!.right, wide.width);
      expect(ws.frame.value!.bottom, wide.height);

      ws.resize(DraftPanelEdge.left, const Offset(5000, 0), wide);
      expect(ws.frame.value!.width, EncounterDraftWorkspace.minPanelWidth);
      ws.resize(DraftPanelEdge.top, const Offset(0, 5000), wide);
      expect(ws.frame.value!.height, EncounterDraftWorkspace.minPanelHeight);
    });

    test('a smaller body fits the frame without forgetting it', () async {
      await ws.open(draft(id: 'n1'));
      ws.moveBy(const Offset(-300, 0), wide);
      final remembered = ws.frame.value!;
      final fitted = ws.frameIn(const Size(500, 400));
      expect(fitted.right, lessThanOrEqualTo(500));
      expect(fitted.bottom, lessThanOrEqualTo(400));
      expect(ws.frame.value, remembered, reason: 'reading must not write');
    });

    test('maximize and restore return to the same place', () async {
      await ws.open(draft(id: 'n1'));
      ws.undock();
      ws.moveBy(const Offset(-200, 40), wide);
      final before = ws.frame.value;
      ws.maximize();
      ws.minimize();
      ws.hide();
      ws.show();
      ws.restore();
      expect(ws.frame.value, before);
    });
  });

  group('5. the patient session owns the workspaces', () {
    late PatientSessionController session;

    setUp(() {
      Get.put<DatabaseService>(db);
      Get.put<PatientRepository>(PatientRepository(db));
      session = PatientSessionController(
        patientId: 'p1',
        repo: Get.find<PatientRepository>(),
      )..onInit();
    });

    test('one workspace per encounter, made once', () {
      final a = session.draftWorkspace('e1');
      final b = session.draftWorkspace('e2');
      expect(identical(session.draftWorkspace('e1'), a), isTrue);
      expect(identical(a, b), isFalse);
      expect(a.hasDraft, isFalse, reason: 'creating opens nothing');
      session.onClose();
    });

    test('closing the session closes every workspace, saving first', () async {
      final a = session.draftWorkspace('e1');
      await a.open(draft());
      a.composer.value!.onNarrativeTyped('content', 'about to close the tab');
      expect(session.hasUnsavedNoteWork, isTrue);

      session.onClose();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(session.draftWorkspaces, isEmpty);
      expect(a.hasDraft, isFalse);
      expect(db.adds, 1);
    });
  });

  group('6. the side column width is a device setting', () {
    test('a new workspace starts at the remembered width', () {
      Get.put(DeviceSettings()).draftSideWidth.value = 520;
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      expect(fresh.sideWidth.value, 520);
    });

    test('letting go of the divider saves the width', () async {
      final settings = Get.put(DeviceSettings());
      await ws.open(draft(id: 'n1'));
      ws.resizeSide(80, 1000);
      expect(
        settings.draftSideWidth.value,
        DeviceSettings.defaultDraftSideWidth,
        reason: 'mid-drag values are not written',
      );
      ws.commitSideWidth();
      expect(settings.draftSideWidth.value, ws.sideWidth.value);
    });

    test('without device settings, the default applies', () {
      expect(ws.sideWidth.value, DeviceSettings.defaultDraftSideWidth);
      ws.commitSideWidth(); // nothing to save to; must not throw
      ws.commitFrame();
    });
  });

  group('8. where it was left is a device setting', () {
    test('a draft opens where the last one was put', () async {
      final settings = Get.put(DeviceSettings());
      await settings.setDraftDock(dock: 'side', lastShown: 'side');
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      expect(fresh.defaultDock, DraftDock.side);
      await fresh.open(draft(id: 'n9'));
      expect(fresh.dock.value, DraftDock.side);
    });

    test('nothing remembered and no width means the Notes tab', () async {
      Get.put(DeviceSettings());
      await ws.open(draft(id: 'n1'));
      expect(ws.dock.value, DraftDock.docked);
    });

    test('nothing remembered: a tablet or desktop opens beside the chart', () {
      Get.put(DeviceSettings());
      expect(ws.defaultDockFor(1200), DraftDock.side);
      expect(
        ws.defaultDockFor(EncounterDraftWorkspace.sideDockMinScreenWidth),
        DraftDock.side,
      );
    });

    test('nothing remembered: a phone opens in the Notes tab', () {
      Get.put(DeviceSettings());
      expect(ws.defaultDockFor(400), DraftDock.docked);
      expect(
        ws.defaultDockFor(EncounterDraftWorkspace.sideDockMinScreenWidth - 1),
        DraftDock.docked,
      );
    });

    test('a remembered choice wins over the width', () async {
      await Get.put(
        DeviceSettings(),
      ).setDraftDock(dock: 'docked', lastShown: 'floating');
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      expect(fresh.defaultDockFor(1200), DraftDock.docked);
      await fresh.open(draft(id: 'n9'), screenWidth: 1200);
      expect(fresh.dock.value, DraftDock.docked);
    });

    test('opening with a width uses it', () async {
      Get.put(DeviceSettings());
      await ws.open(draft(id: 'n1'), screenWidth: 1200);
      expect(ws.dock.value, DraftDock.side);
    });

    test('a remembered hidden opens where it was last visible', () async {
      await Get.put(
        DeviceSettings(),
      ).setDraftDock(dock: 'hidden', lastShown: 'floating');
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      await fresh.open(draft(id: 'n9'));
      expect(fresh.dock.value, DraftDock.floating);
    });

    test('every move is remembered, with where it was last visible', () async {
      final settings = Get.put(DeviceSettings());
      await ws.open(draft(id: 'n1'));
      expect(settings.draftDock.value, 'docked');
      ws.pinSide();
      expect(settings.draftDock.value, 'side');
      ws.hide();
      expect(settings.draftDock.value, 'hidden');
      expect(settings.draftLastShown.value, 'side');
      ws.undock();
      expect(settings.draftDock.value, 'floating');
      expect(settings.draftLastShown.value, 'floating');
    });

    test('an unknown remembered name falls back to the Notes tab', () async {
      await Get.put(
        DeviceSettings(),
      ).setDraftDock(dock: 'sideways', lastShown: 'nowhere');
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      expect(fresh.defaultDock, DraftDock.docked);
    });
  });

  group('9. maximized or minimized is a device setting', () {
    test('a maximized panel comes back maximized', () async {
      await Get.put(DeviceSettings()).setDraftSize('maximized');
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      expect(fresh.size.value, DraftPanelSize.maximized);
      await fresh.open(draft(id: 'n9'), at: DraftDock.floating);
      expect(fresh.size.value, DraftPanelSize.maximized);
    });

    test('a remembered pill is not how a new draft opens', () async {
      await Get.put(DeviceSettings()).setDraftSize('minimized');
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      expect(fresh.size.value, DraftPanelSize.minimized);
      await fresh.open(draft(id: 'n9'), at: DraftDock.floating);
      expect(fresh.size.value, DraftPanelSize.normal);
    });

    test('every size change is remembered', () async {
      final settings = Get.put(DeviceSettings());
      await ws.open(draft(id: 'n1'), at: DraftDock.floating);
      expect(settings.draftSize.value, 'normal');
      ws.maximize();
      expect(settings.draftSize.value, 'maximized');
      ws.minimize();
      expect(settings.draftSize.value, 'minimized');
      ws.restore();
      expect(settings.draftSize.value, 'normal');
    });

    test('an unknown remembered size is normal', () async {
      await Get.put(DeviceSettings()).setDraftSize('enormous');
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      expect(fresh.size.value, DraftPanelSize.normal);
    });
  });

  group('10. the open note comes back', () {
    late InMemoryDraftPersistence store;

    setUp(() {
      store = InMemoryDraftPersistence();
      DraftPersistence.instance = store;
    });

    test(
      'a saved note is remembered; a blank is not until it is saved',
      () async {
        await ws.open(draft());
        expect(EncounterDraftMemory.load('e1'), isNull, reason: 'no id yet');
        type('first words');
        await ws.composer.value!.checkpointNow();
        expect(EncounterDraftMemory.load('e1'), ws.note!.id);
      },
    );

    test('closing, signing or discarding forgets it', () async {
      await ws.open(draft(id: 'n1'));
      expect(EncounterDraftMemory.load('e1'), 'n1');
      await ws.close();
      expect(EncounterDraftMemory.load('e1'), isNull);

      await ws.open(draft(id: 'n2'));
      ws.onSigned();
      expect(EncounterDraftMemory.load('e1'), isNull);
    });

    test('the chart closing keeps it', () async {
      await ws.open(draft(id: 'n1'));
      ws.onClose();
      expect(EncounterDraftMemory.load('e1'), 'n1');
    });

    test('a new workspace reopens it once the entries bring it', () async {
      EncounterDraftMemory.save('e1', 'n1');
      final fresh = EncounterDraftWorkspace(
        encounterId: 'e1',
        db: db,
        checkpointDelay: Duration.zero,
      )..onInit();
      addTearDown(fresh.onClose);

      await fresh.restoreFrom([draft(id: 'n7')]);
      expect(fresh.hasDraft, isFalse, reason: 'not there yet; keep waiting');

      await fresh.restoreFrom([
        draft(id: 'n7'),
        draft(id: 'n1'),
      ], screenWidth: 1200);
      expect(fresh.hasDraft, isTrue);
      expect(fresh.note!.id, 'n1');
      expect(fresh.dock.value, DraftDock.side, reason: 'the usual default');
    });

    test('a note signed meanwhile is forgotten, not reopened', () async {
      EncounterDraftMemory.save('e1', 'n1');
      final fresh = EncounterDraftWorkspace(encounterId: 'e1', db: db)
        ..onInit();
      addTearDown(fresh.onClose);
      final signed = ClinicalEntry(
        id: 'n1',
        encounterId: 'e1',
        patientId: 'p1',
        type: ClinicalEntryType.genericNote,
        authorId: 'u1',
        authorName: 'Dr A',
        authorRole: 'Resident',
        status: ClinicalNoteStatus.signed,
        signedBy: 'Dr A',
        signedAt: DateTime(2026, 9, 26),
        createdAt: DateTime(2026, 9, 25, 9),
        genericNote: GenericNoteData(title: 'Note', content: 'x'),
      );
      await fresh.restoreFrom([signed]);
      expect(fresh.hasDraft, isFalse);
      expect(EncounterDraftMemory.load('e1'), isNull);
    });

    test('an open draft is never replaced by the memory', () async {
      EncounterDraftMemory.save('e1', 'n1');
      final fresh = EncounterDraftWorkspace(encounterId: 'e1', db: db)
        ..onInit();
      addTearDown(fresh.onClose);
      await fresh.open(draft(id: 'n2'));
      await fresh.restoreFrom([draft(id: 'n1')]);
      expect(fresh.note!.id, 'n2');
    });
  });

  group('7. the floating frame is a device setting', () {
    test('a new workspace starts where the panel was last left', () {
      const remembered = Rect.fromLTWH(40, 30, 480, 500);
      Get.put(DeviceSettings()).draftFrame.value = remembered;
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      expect(fresh.frame.value, remembered);
      expect(fresh.frameIn(const Size(1200, 800)), remembered);
    });

    test('a remembered frame is fitted to a smaller screen, not lost', () {
      Get.put(DeviceSettings()).draftFrame.value = const Rect.fromLTWH(
        900,
        600,
        480,
        500,
      );
      final fresh = EncounterDraftWorkspace(encounterId: 'e2', db: db);
      addTearDown(fresh.onClose);
      final fitted = fresh.frameIn(const Size(1000, 700));
      expect(fitted.right, lessThanOrEqualTo(1000));
      expect(fitted.bottom, lessThanOrEqualTo(700));
      expect(fitted.size, const Size(480, 500));
    });

    test('letting go after a move or resize saves the frame', () async {
      final settings = Get.put(DeviceSettings());
      await ws.open(draft(id: 'n1'));
      ws.moveBy(const Offset(-100, 0), const Size(1200, 800));
      expect(
        settings.draftFrame.value,
        isNull,
        reason: 'mid-drag values are not written',
      );
      ws.commitFrame();
      expect(settings.draftFrame.value, ws.frame.value);
    });
  });

  test('the title is the note type when no catalogue is loaded', () {
    expect(draftNoteTitle(draft()), ClinicalEntryType.genericNote.displayName);
  });

  test('status reads through', () async {
    await ws.open(draft());
    expect(ws.composer.value!.status.value, ComposerStatus.idle);
    type('x');
    expect(ws.hasUnsavedWork, isTrue);
  });

  group('a draft that cannot be saved is not dropped', () {
    // "Save & Close" said "Draft saved" and tore the composer down whether
    // or not the save had worked; opening another note did the same.
    late EncounterDraftWorkspace offline;

    setUp(() {
      offline = EncounterDraftWorkspace(
        encounterId: 'e1',
        db: _OfflineDb(),
        checkpointDelay: Duration.zero,
      )..onInit();
    });

    tearDown(() => offline.onClose());

    test('close reports the failure and keeps the draft open', () async {
      await offline.open(draft());
      offline.composer.value!.onNarrativeTyped('content', 'do not lose this');
      expect(await offline.close(), isFalse);
      expect(offline.hasDraft, isTrue);
    });

    test('opening another note leaves the unsaved one in place', () async {
      await offline.open(draft());
      offline.composer.value!.onNarrativeTyped('content', 'still mine');
      expect(await offline.open(draft(id: 'n2')), isFalse);
      expect(offline.composer.value!.note.id, isNot('n2'));
    });

    test('a saved close and a clean discard report success', () async {
      await ws.open(draft());
      type('fine');
      expect(await ws.close(), isTrue);
      await ws.open(draft());
      expect(await ws.close(discard: true), isTrue);
    });
  });
}
