// The store is what stands between a clinician dragging a card and a round trip
// to Supabase. Two properties matter more than the rest:
//
//  - reads are synchronous, so a surface renders on its first frame;
//  - a burst of edits is one write, not one per drag.
//
// And one that is about a shared tablet rather than performance: clearing on a
// user switch, so the next clinician does not inherit an arrangement.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/data/repositories/surface_layout_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_store.dart';

/// Counts what reached the database, and can be told to fail.
class CountingDatabaseService extends MockDatabaseService {
  int reads = 0;
  int writes = 0;
  int deletes = 0;
  Object? failReadWith;

  @override
  Future<SurfaceLayout?> getSurfaceLayout(String surfaceKey) {
    reads++;
    if (failReadWith != null) return Future.error(failReadWith!);
    return super.getSurfaceLayout(surfaceKey);
  }

  @override
  Future<void> upsertSurfaceLayout(SurfaceLayout layout) {
    writes++;
    return super.upsertSurfaceLayout(layout);
  }

  @override
  Future<void> deleteSurfaceLayout(String surfaceKey) {
    deletes++;
    return super.deleteSurfaceLayout(surfaceKey);
  }
}

SurfaceLayout _layout(String key, {int vitalsSpan = 6}) => SurfaceLayout(
      surfaceKey: key,
      placements: [
        const SurfacePlacement(
            widgetId: 'clinical_status', colSpan: 12, rowSpan: 5),
        SurfacePlacement(widgetId: 'vitals', colSpan: vitalsSpan, rowSpan: 5),
      ],
    );

void main() {
  late CountingDatabaseService db;
  late RemoteSurfaceLayoutStore store;

  setUp(() {
    Get.reset();
    db = CountingDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<SurfaceLayoutRepository>(SurfaceLayoutRepository(db));
    store = RemoteSurfaceLayoutStore();
  });

  tearDown(Get.reset);

  test('before priming, nothing is known and nothing is claimed', () {
    expect(store.isPrimed('s'), isFalse);
    expect(store.read('s'), isNull);
    expect(store.errorFor('s'), isNull);
  });

  test('a user with no saved row primes to null, not to an error', () async {
    await store.prime('s');

    expect(store.isPrimed('s'), isTrue,
        reason: 'primed-with-nothing is how the caller knows to use the default');
    expect(store.read('s'), isNull);
    expect(store.errorFor('s'), isNull);
  });

  test('a saved row is readable synchronously once primed', () async {
    await db.upsertSurfaceLayout(_layout('s', vitalsSpan: 8));

    await store.prime('s');

    expect(store.read('s')!.placements.last.colSpan, 8);
  });

  test('two primes in flight share one fetch', () async {
    await Future.wait([store.prime('s'), store.prime('s')]);

    expect(db.reads, 1);
  });

  test('a write is visible to a synchronous read straight away', () async {
    await store.prime('s');

    store.write(_layout('s', vitalsSpan: 4));

    // Deliberately not awaited: this is what a rebuild immediately after a drag
    // does, and it must see the new arrangement rather than the old one.
    expect(store.read('s')!.placements.last.colSpan, 4);
    expect(db.writes, 0, reason: 'nothing should have reached the server yet');

    await store.flush();
    expect(db.writes, 1);
  });

  test('a burst of edits collapses into one write', () async {
    await store.prime('s');

    for (var span = 3; span <= 8; span++) {
      store.write(_layout('s', vitalsSpan: span));
    }
    await store.flush();

    expect(db.writes, 1, reason: 'six drags of one card is one save');
    final saved = await db.getSurfaceLayout('s');
    expect(saved!.placements.last.colSpan, 8, reason: 'and it is the last state');
  });

  test('edits to two surfaces both land', () async {
    store.write(_layout('a'));
    store.write(_layout('b'));
    await store.flush();

    expect(db.writes, 2);
    expect(await db.getSurfaceLayout('a'), isNotNull);
    expect(await db.getSurfaceLayout('b'), isNotNull);
  });

  test('flush with nothing pending writes nothing', () async {
    await store.flush();

    expect(db.writes, 0);
  });

  test('a failed fetch is reported, and is not mistaken for an empty layout',
      () async {
    db.failReadWith = StateError('network down');

    await store.prime('s');

    expect(store.isPrimed('s'), isTrue);
    expect(store.read('s'), isNull);
    expect(store.errorFor('s'), isNotNull,
        reason: 'the caller must be able to tell "failed" from "never saved", '
            'or it will happily overwrite a layout it could not read');
  });

  test('a later successful fetch clears the error', () async {
    db.failReadWith = StateError('network down');
    await store.prime('s');
    expect(store.errorFor('s'), isNotNull);

    db.failReadWith = null;
    await store.prime('s');

    expect(store.errorFor('s'), isNull);
  });

  test('reset deletes the row and drops the cache entry', () async {
    await db.upsertSurfaceLayout(_layout('s'));
    await store.prime('s');
    expect(store.read('s'), isNotNull);

    await store.reset('s');

    expect(db.deletes, 1);
    expect(store.read('s'), isNull);
    expect(await db.getSurfaceLayout('s'), isNull);
  });

  test('reset cancels a queued write rather than racing it', () async {
    // Otherwise the pending save would recreate the row just deleted, and
    // "reset to default" would appear to do nothing.
    store.write(_layout('s'));
    await store.reset('s');
    await store.flush();

    expect(db.writes, 0);
    expect(await db.getSurfaceLayout('s'), isNull);
  });

  test('clearAll forgets everything, so the next user refetches', () async {
    await db.upsertSurfaceLayout(_layout('s'));
    await store.prime('s');
    expect(db.reads, 1);

    store.clearAll();

    expect(store.read('s'), isNull);
    expect(store.isPrimed('s'), isFalse);
    await store.prime('s');
    expect(db.reads, 2);
  });

  test('clearAll drops a pending write instead of sending it later', () async {
    // On a shared tablet the write must either go under its own author's
    // credentials or not at all. Sign-out flushes first, then clears; anything
    // still queued at clear time belongs to a session that is already gone.
    store.write(_layout('s'));
    store.clearAll();
    await store.flush();

    expect(db.writes, 0);
  });

  test('hasPendingWrites tracks exactly what flush would send', () async {
    // Sign-out and badge-switch skip the flush when this is false, so if it ever
    // under-reports, a clinician's last edit is silently lost.
    expect(store.hasPendingWrites, isFalse);

    store.write(_layout('s'));
    expect(store.hasPendingWrites, isTrue);

    await store.flush();
    expect(store.hasPendingWrites, isFalse);
    expect(db.writes, 1);
  });

  test('a write still in its debounce window counts as pending', () {
    // The window is where a write spends most of its life, and it is exactly
    // when a clinician is most likely to walk away from the tablet.
    store.write(_layout('s'));

    expect(store.hasPendingWrites, isTrue);
  });

  test('the default instance is the remote store', () {
    expect(SurfaceLayoutStore.instance, isA<RemoteSurfaceLayoutStore>());
  });
}
