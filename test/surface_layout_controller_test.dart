// The controller decides what a clinician sees before, during and after the
// fetch of their saved arrangement. The property that matters most is not about
// layout at all: while a read has failed, editing must be refused, because an
// edit applied on top of a failed read would upsert over the arrangement the
// user actually has and destroy it.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_store.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_widget.dart';

class _Registry extends SurfaceRegistry<void> {
  @override
  String get surfaceKey => 'test_surface';

  @override
  String get displayName => 'Test surface';

  @override
  late final List<SurfaceWidget<void>> widgets = [
    _w('pinned', removable: false, pinnedFirst: true),
    _w('b'),
    _w('c'),
  ];

  @override
  SurfaceWidget<void>? byId(String id) =>
      widgets.where((w) => w.id == id).firstOrNull;

  @override
  Map<String, List<SurfacePlacement>> get roleDefaults => const {
        'nurse': [
          SurfacePlacement(widgetId: 'pinned', colSpan: 12, rowSpan: 1),
          SurfacePlacement(widgetId: 'c', colSpan: 6, rowSpan: 1),
          SurfacePlacement(widgetId: 'b', colSpan: 6, rowSpan: 1),
        ],
      };

  @override
  List<SurfacePlacement> get universalDefault => const [
        SurfacePlacement(widgetId: 'pinned', colSpan: 12, rowSpan: 1),
        SurfacePlacement(widgetId: 'b', colSpan: 6, rowSpan: 1),
        SurfacePlacement(widgetId: 'c', colSpan: 6, rowSpan: 1),
      ];
}

SurfaceWidget<void> _w(String id,
        {bool removable = true, bool pinnedFirst = false}) =>
    SurfaceWidget<void>(
      id: id,
      title: id,
      subtitle: id,
      icon: const IconData(0),
      removable: removable,
      pinnedFirst: pinnedFirst,
      build: (_, __) => const SizedBox(),
    );

/// A store whose contents and failures the test sets directly.
class FakeSurfaceLayoutStore implements SurfaceLayoutStore {
  final Map<String, SurfaceLayout> saved = {};
  final Set<String> primed = {};
  final Map<String, Object> errors = {};
  final List<SurfaceLayout> writes = [];
  final List<String> resets = [];
  int primeCalls = 0;
  int flushes = 0;

  @override
  Future<void> prime(String surfaceKey) async {
    primeCalls++;
    primed.add(surfaceKey);
  }

  @override
  bool isPrimed(String surfaceKey) => primed.contains(surfaceKey);

  @override
  SurfaceLayout? read(String surfaceKey) => saved[surfaceKey];

  @override
  Object? errorFor(String surfaceKey) => errors[surfaceKey];

  @override
  void write(SurfaceLayout layout) {
    writes.add(layout);
    saved[layout.surfaceKey] = layout;
  }

  @override
  Future<void> reset(String surfaceKey) async {
    resets.add(surfaceKey);
    saved.remove(surfaceKey);
  }

  @override
  bool get hasPendingWrites => false;

  @override
  Future<void> flush() async => flushes++;

  @override
  void clearAll() {
    saved.clear();
    primed.clear();
    errors.clear();
  }
}

void main() {
  late FakeSurfaceLayoutStore store;
  late _Registry registry;
  late AuthController auth;
  final realStore = SurfaceLayoutStore.instance;

  setUp(() {
    Get.reset();
    store = FakeSurfaceLayoutStore();
    SurfaceLayoutStore.instance = store;
    registry = _Registry();
    Get.put<AuthService>(MockAuthService());
    auth = Get.put(AuthController(AuthRepository(MockAuthService())));
  });

  tearDown(() {
    SurfaceLayoutStore.instance = realStore;
    Get.reset();
  });

  void signIn(String role) {
    auth.user.value = UserProfile(
      uid: 'u-$role',
      name: role,
      email: '$role@example.test',
      role: role,
      createdAt: DateTime(2026, 9, 23),
    );
  }

  SurfaceLayoutController create() =>
      Get.put(SurfaceLayoutController(registry), tag: registry.surfaceKey);

  List<String> ids(SurfaceLayoutController c) =>
      c.layout.value.placements.map((p) => p.widgetId).toList();

  test('it renders a complete arrangement before anything is fetched', () {
    final c = create();

    expect(ids(c), ['pinned', 'b', 'c'],
        reason: 'a surface must never be blank or spinning while it waits');
    expect(c.usingRoleDefault.value, isTrue);
  });

  test('a role with its own default gets it', () {
    signIn('nurse');

    final c = create();

    expect(ids(c), ['pinned', 'c', 'b']);
  });

  test('a role created at runtime falls through to the universal default', () {
    signIn('physio_lead');

    final c = create();

    expect(ids(c), ['pinned', 'b', 'c']);
  });

  test('a saved arrangement replaces the default once primed', () async {
    store.primed.add(registry.surfaceKey);
    store.saved[registry.surfaceKey] = const SurfaceLayout(
      surfaceKey: 'test_surface',
      placements: [
        SurfacePlacement(widgetId: 'pinned', colSpan: 12, rowSpan: 1),
        SurfacePlacement(widgetId: 'c', colSpan: 12, rowSpan: 2),
      ],
      seenIds: {'pinned', 'b', 'c'},
      removedIds: {'b'},
    );

    final c = create();

    expect(ids(c), ['pinned', 'c']);
    expect(c.usingRoleDefault.value, isFalse);
  });

  test('a first load off the default writes nothing', () {
    store.primed.add(registry.surfaceKey);

    create();

    expect(store.writes, isEmpty,
        reason: 'nothing has been arranged, and writing now would freeze '
            "today's default for this user forever");
  });

  group('when the saved arrangement cannot be read', () {
    setUp(() {
      store.primed.add(registry.surfaceKey);
      store.errors[registry.surfaceKey] = StateError('network down');
    });

    test('the default is rendered and the failure is recorded', () {
      final c = create();

      expect(ids(c), ['pinned', 'b', 'c']);
      expect(c.loadError.value, isNotNull);
      expect(c.usingRoleDefault.value, isTrue);
    });

    test('editing is refused', () {
      final c = create();

      expect(c.canEdit, isFalse,
          reason: 'an edit on top of a failed read would upsert over the real '
              'saved arrangement and destroy it');
    });

    test('nothing is written', () {
      create();

      expect(store.writes, isEmpty);
    });

    test('a retry that succeeds clears the failure and adopts the layout',
        () async {
      final c = create();
      store.errors.clear();
      store.saved[registry.surfaceKey] = const SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: [SurfacePlacement(widgetId: 'pinned', colSpan: 12, rowSpan: 1)],
        seenIds: {'pinned', 'b', 'c'},
        removedIds: {'b', 'c'},
      );

      await c.retry();

      expect(c.loadError.value, isNull);
      expect(c.canEdit, isTrue);
      expect(ids(c), ['pinned']);
    });
  });

  group('when the saved arrangement came from a newer build', () {
    setUp(() {
      store.primed.add(registry.surfaceKey);
      store.saved[registry.surfaceKey] = SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: const [SurfacePlacement(widgetId: 'c', colSpan: 12, rowSpan: 1)],
        schemaVersion: SurfaceLayout.currentSchemaVersion + 1,
      );
    });

    test('the default is rendered instead', () {
      final c = create();

      expect(ids(c), ['pinned', 'b', 'c']);
      expect(c.sawNewerSchema.value, isTrue);
    });

    test('editing is refused and nothing is written', () {
      final c = create();

      expect(c.canEdit, isFalse);
      expect(store.writes, isEmpty,
          reason: 'an older build on a shared tablet must not overwrite a '
              "newer build's arrangement");
    });
  });

  test('a widget added since the layout was saved is appended and announced',
      () {
    store.primed.add(registry.surfaceKey);
    store.saved[registry.surfaceKey] = const SurfaceLayout(
      surfaceKey: 'test_surface',
      placements: [
        SurfacePlacement(widgetId: 'pinned', colSpan: 12, rowSpan: 1),
        SurfacePlacement(widgetId: 'b', colSpan: 12, rowSpan: 1),
      ],
      seenIds: {'pinned', 'b'},
    );

    final c = create();

    expect(ids(c), ['pinned', 'b', 'c']);
    expect(c.newWidgetIds, ['c']);
    expect(store.writes, hasLength(1),
        reason: 'the ledger must persist or it would be announced again');

    c.dismissNewWidgetNotice();
    expect(c.newWidgetIds, isEmpty);
  });

  test('a non-removable widget missing from a saved layout is put back', () {
    store.primed.add(registry.surfaceKey);
    store.saved[registry.surfaceKey] = const SurfaceLayout(
      surfaceKey: 'test_surface',
      placements: [SurfacePlacement(widgetId: 'b', colSpan: 12, rowSpan: 1)],
      removedIds: {'pinned', 'c'},
      seenIds: {'pinned', 'b', 'c'},
    );

    final c = create();

    expect(ids(c).first, 'pinned');
    expect(c.layout.value.placements.first.colSpan, kSurfaceColumns);
  });

  testWidgets('switching clinician on a shared tablet re-resolves the surface',
      (tester) async {
    signIn('nurse');
    final c = create();
    expect(ids(c), ['pinned', 'c', 'b'], reason: 'the nurse default');

    // A badge switch replaces the session outright: A to B, never through null.
    // Nothing here passes through sign-out, which is why the controller watches
    // the user itself.
    signIn('physio_lead');
    await tester.pump();

    expect(ids(c), ['pinned', 'b', 'c'],
        reason: 'the incoming clinician must not inherit the outgoing one\'s '
            'arrangement');
  });

  test('it primes the surface when the cache is cold', () {
    create();

    expect(store.primeCalls, greaterThanOrEqualTo(1));
  });

  test('it does not re-prime a cache that is already warm', () {
    store.primed.add(registry.surfaceKey);

    create();

    expect(store.primeCalls, 0);
  });
}
