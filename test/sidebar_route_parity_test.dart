import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The sidebar (workspace_shell.dart) tells each item which index it is;
// DashboardController.changeTab turns an index into a route. The two lists
// are maintained by hand in two different files, and nothing connected them:
// Blood Bank was given index 14 in the sidebar's map and no `case 14` was
// ever added to the switch, so tapping it silently fell through to the
// switch's default and navigated to the dashboard instead - "not showing
// anything" from the sidebar's point of view.
//
// This reads both files as text and asserts every index the sidebar assigns
// has a matching case routing to the same place, so a future addition that
// updates one and not the other fails here instead of at the click.

final File shellFile =
    File('lib/ui/features/workspace/views/workspace_shell.dart');
final File controllerFile =
    File('lib/ui/features/dashboard/controllers/dashboard_controller.dart');

/// route constant -> sidebar index, from `_sectionIndexByLocation`.
Map<String, int> sidebarIndices() {
  final text = shellFile.readAsStringSync();
  final block = RegExp(
    r'_sectionIndexByLocation = \{(.*?)\};',
    dotAll: true,
  ).firstMatch(text);
  expect(block, isNotNull,
      reason: '_sectionIndexByLocation is no longer in workspace_shell.dart '
          'in the shape this test expects');
  final entry = RegExp(r'Routes\.([A-Z_]+):\s*(\d+),');
  return {
    for (final m in entry.allMatches(block!.group(1)!))
      m.group(1)!: int.parse(m.group(2)!),
  };
}

/// switch case index -> route constant, from `changeTab`.
Map<int, String> changeTabCases() {
  final text = controllerFile.readAsStringSync();
  final block = RegExp(
    r'void changeTab\(.*?\{(.*?)\n  \}',
    dotAll: true,
  ).firstMatch(text);
  expect(block, isNotNull,
      reason: 'changeTab is no longer in dashboard_controller.dart in the '
          'shape this test expects');
  final entry =
      RegExp(r'case (\d+):\s*route = Routes\.([A-Z_]+);', dotAll: true);
  return {
    for (final m in entry.allMatches(block!.group(1)!))
      int.parse(m.group(1)!): m.group(2)!,
  };
}

void main() {
  test('the files are where this test thinks they are', () {
    expect(shellFile.existsSync(), isTrue);
    expect(controllerFile.existsSync(), isTrue);
    expect(sidebarIndices(), isNotEmpty,
        reason: 'if this is empty the regex stopped matching, not the map '
            'became empty');
    expect(changeTabCases(), isNotEmpty,
        reason: 'if this is empty the regex stopped matching, not the '
            'switch became empty');
  });

  test('every sidebar index has a matching route in changeTab', () {
    final sidebar = sidebarIndices();
    final cases = changeTabCases();
    final missing = <String>[];

    sidebar.forEach((route, index) {
      final routed = cases[index];
      if (routed == null) {
        missing.add('$route (index $index) has no `case $index` in changeTab '
            '- tapping it falls through to the default and goes to the '
            'dashboard instead');
      } else if (routed != route) {
        missing.add(
            '$route (index $index) is routed to Routes.$routed in changeTab '
            'instead - the sidebar and the switch disagree');
      }
    });

    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('Blood Bank specifically: index 14 routes to BLOOD_BANK', () {
    // The exact bug this test was written for, pinned directly rather than
    // only through the general sweep above.
    expect(sidebarIndices()['BLOOD_BANK'], 14);
    expect(changeTabCases()[14], 'BLOOD_BANK');
  });

  test('no two sidebar entries share an index', () {
    // Two sections sharing an index would highlight each other; this is the
    // same invariant workspace_shell.dart's own doc comment claims.
    final indices = sidebarIndices().values.toList();
    expect(indices.toSet(), hasLength(indices.length));
  });
}
