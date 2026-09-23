// The layout blob is the only durable record of how a clinician arranged their
// screen, and it is read by whatever build happens to be installed. So these
// tests are about tolerance as much as correctness: a blob that has drifted
// must cost a card, never the screen.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';

void main() {
  const layout = SurfaceLayout(
    surfaceKey: 'encounter_overview',
    placements: [
      SurfacePlacement(widgetId: 'clinical_status', colSpan: 12, rowSpan: 5),
      SurfacePlacement(widgetId: 'vitals', colSpan: 8, rowSpan: 6),
    ],
    removedIds: {'visit_metadata'},
    seenIds: {'clinical_status', 'vitals', 'visit_metadata'},
  );

  test('a layout survives a round trip through its blob', () {
    final restored =
        SurfaceLayout.fromMap('encounter_overview', layout.toMap());

    expect(restored.placements.map((p) => p.widgetId), ['clinical_status', 'vitals']);
    expect(restored.placements.last.colSpan, 8);
    expect(restored.placements.last.rowSpan, 6);
    expect(restored.removedIds, {'visit_metadata'});
    expect(restored.seenIds, layout.seenIds);
    expect(restored.schemaVersion, SurfaceLayout.currentSchemaVersion);
  });

  test('the blob uses full snake_case keys', () {
    final blob = layout.toMap();

    expect(blob.keys, containsAll(['schema_version', 'placements', 'removed', 'seen']));
    expect((blob['placements'] as List).first,
        containsPair('widget_id', 'clinical_status'));
    expect((blob['placements'] as List).first, containsPair('col_span', 12));
  });

  test('an instance id is only written when there is one', () {
    const plain = SurfacePlacement(widgetId: 'a', colSpan: 6, rowSpan: 1);
    const repeated = SurfacePlacement(
        widgetId: 'a', instanceId: 'two', colSpan: 6, rowSpan: 1);

    expect(plain.toMap().containsKey('instance_id'), isFalse);
    expect(repeated.toMap()['instance_id'], 'two');
    expect(plain.placementKey, 'a');
    expect(repeated.placementKey, 'a#two');
  });

  test('an unreadable placement is dropped, not fatal', () {
    final restored = SurfaceLayout.fromMap('s', {
      'schema_version': 1,
      'placements': [
        {'widget_id': 'good', 'col_span': 6, 'row_span': 2},
        {'col_span': 6},
        'not even a map',
        {'widget_id': '', 'col_span': 6},
      ],
    });

    expect(restored.placements.map((p) => p.widgetId), ['good']);
  });

  test('missing spans fall back rather than crashing', () {
    final restored = SurfaceLayout.fromMap('s', {
      'placements': [
        {'widget_id': 'a'},
      ],
    });

    expect(restored.placements.single.colSpan, kSurfaceColumns);
    expect(restored.placements.single.rowSpan, 1);
  });

  test('a blob with no placements reads as an empty arrangement', () {
    final restored = SurfaceLayout.fromMap('s', const {});

    expect(restored.placements, isEmpty);
    expect(restored.removedIds, isEmpty);
    expect(restored.seenIds, isEmpty);
  });

  test('a row from a newer build is recognised as such', () {
    final restored = SurfaceLayout.fromMap('s', const {
      'schema_version': 99,
      'placements': [
        {'widget_id': 'a', 'col_span': 6, 'row_span': 1},
      ],
    });

    expect(restored.isFromNewerSchema, isTrue,
        reason: 'an older build must leave a newer layout alone rather than '
            'rewrite it on a shared tablet mid-rollout');
  });

  test('the column wins over the blob when the two disagree', () {
    // A SQL migration rewrites the column; the blob may be the stale half.
    final restored = SurfaceLayout.fromMap(
      's',
      const {'schema_version': 1, 'placements': []},
      schemaVersionColumn: 4,
    );

    expect(restored.schemaVersion, 4);
  });
}
