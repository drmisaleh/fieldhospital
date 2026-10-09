// Role defaults are the arrangement most clinicians will ever see, because most
// will never open the editor. They are authored by hand in Dart, so these tests
// check the things a careful reviewer would otherwise have to check by eye:
// that no widget was left out of a default, that no default asks for a span the
// widget cannot survive, and that the safety-critical widgets are where §3.10 of
// docs/customisable-widget-surfaces-design.md says they must be.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/overview/encounter_overview_widgets.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_widget.dart';

void main() {
  final registry = EncounterOverviewWidgets.instance;

  Map<String, List<SurfacePlacement>> allDefaults() => {
        'universal': registry.universalDefault,
        ...registry.roleDefaults,
      };

  test('every widget id is unique', () {
    final ids = registry.widgets.map((w) => w.id).toList();

    expect(ids.toSet().length, ids.length);
  });

  test('the universal default is the order the tab had before it was a surface',
      () {
    // Open follow-ups joined it after (20261109100000): a follow-up from an
    // earlier visit, under what is still open on this one. Checkpoint forms
    // after that (20261114100000): what this encounter still has to record.
    // Consents under them (20261116100000): who agreed to what. An
    // admission's home medicines under the follow-ups (20261229200000). The
    // discharge summary moved up under clinical status: it shows only once
    // the encounter is discharged, and then it is what the chart is opened
    // for.
    expect(registry.universalDefault.map((p) => p.widgetId), [
      'clinical_status',
      'discharge_summary',
      'specialty_lenses',
      'visit_metadata',
      'vitals',
      'recent_activity',
      'pending_actions',
      'open_follow_ups',
      'home_medicines',
      'checkpoint_forms',
      'consents',
    ]);
    // Activity and actions shared a row before, and still do.
    expect(
      registry.universalDefault
          .where((p) => p.widgetId == 'recent_activity' || p.widgetId == 'pending_actions')
          .map((p) => p.colSpan),
      [6, 6],
    );
  });

  test('the universal default places every non-repeatable widget exactly once',
      () {
    // Guards against shipping a widget that no default includes, which would
    // make it reachable only by someone who thought to look in the gallery.
    final placed = registry.universalDefault.map((p) => p.widgetId).toList();

    for (final w in registry.widgets.where((w) => !w.repeatable)) {
      expect(placed.where((id) => id == w.id).length, 1,
          reason: '${w.id} must appear exactly once in the universal default');
    }
  });

  test('every default names only registered widgets', () {
    allDefaults().forEach((name, placements) {
      for (final p in placements) {
        expect(registry.byId(p.widgetId), isNotNull,
            reason: '$name names ${p.widgetId}, which is not registered');
      }
    });
  });

  test('every default respects each widget\'s own span limits', () {
    allDefaults().forEach((name, placements) {
      for (final p in placements) {
        final w = registry.byId(p.widgetId)!;
        expect(p.colSpan, inInclusiveRange(w.minColSpan, w.maxColSpan),
            reason: '$name gives ${p.widgetId} ${p.colSpan} columns, outside '
                '${w.minColSpan}..${w.maxColSpan}');
        expect(p.rowSpan, inInclusiveRange(w.minRowSpan, w.maxRowSpan),
            reason: '$name gives ${p.widgetId} ${p.rowSpan} rows, outside '
                '${w.minRowSpan}..${w.maxRowSpan}');
      }
    });
  });

  test('every default includes every non-removable widget', () {
    final required = registry.nonRemovableMetas.map((m) => m.id).toSet();

    expect(required, {
      'clinical_status',
      'pending_actions',
      'open_follow_ups',
      'checkpoint_forms',
    });
    allDefaults().forEach((name, placements) {
      final placed = placements.map((p) => p.widgetId).toSet();
      expect(placed, containsAll(required),
          reason: '$name must not omit a safety-critical widget');
    });
  });

  test('every default starts with the pinned widget, at full width', () {
    final pinned = registry.pinnedMeta;

    expect(pinned?.id, 'clinical_status');
    allDefaults().forEach((name, placements) {
      expect(placements.first.widgetId, pinned!.id,
          reason: '$name must open with the pinned widget');
      expect(placements.first.colSpan, kSurfaceColumns,
          reason: 'an allergy list narrower than the screen is half-hidden');
    });
  });

  test('the pinned widget is ungated, so a surface is never blank at startup',
      () {
    // AuthController.can denies until the permission matrix loads. If every
    // widget were gated, the chart would render empty for that moment.
    expect(registry.pinnedMeta, isA<SurfaceWidgetMeta>());
    expect((registry.pinnedMeta as SurfaceWidgetMeta).isGated, isFalse);
  });

  test('a role with a default gets it', () {
    expect(registry.defaultFor('nurse'), same(registry.roleDefaults['nurse']));
    expect(registry.defaultFor('doctor'), same(registry.roleDefaults['doctor']));
  });

  test('a nurse sees vitals higher up than a surgeon does', () {
    int rank(String role, String id) =>
        registry.defaultFor(role).indexWhere((p) => p.widgetId == id);

    expect(rank('nurse', 'vitals'), lessThan(rank('surgeon', 'vitals')));
    expect(rank('surgeon', 'pending_actions'),
        lessThan(rank('nurse', 'pending_actions')));
  });

  test('a role created at runtime falls through to the universal default', () {
    // Roles are rows in public.roles, so an admin can make one this code has
    // never heard of. It must not fail, and it must not get an empty screen.
    expect(registry.defaultFor('physio_lead'), same(registry.universalDefault));
    expect(registry.defaultFor(null), same(registry.universalDefault));
  });
}
