import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// No file opens a realtime channel of its own (.agents/AGENTS.md §6).
///
/// The server allows a client 100 channels and refuses the rest, after
/// which feeds stop being live. A new live feed rides a shared channel
/// (ScopedChannels: `_scopedRows`, `_scopedAnyRows`, `_groupRows`,
/// `_scoped.watchGroup`). A table stream, a raw channel or a `_liveQuery`
/// call each opens its own.
///
/// The feeds written before the rule are frozen here, per file. A file can
/// only lose them: after moving an old feed onto a shared channel, lower
/// its count below; a file not listed may have none.
const _allowed = <String, Map<String, int>>{
  'lib/data/services/supabase_database_service.dart': {
    '.stream(primaryKey:': 75,
    '_liveQuery([': 6,
    // The one inside _liveQuery itself.
    '.channel(': 1,
  },
  'lib/data/services/supabase_auth_service.dart': {'.stream(primaryKey:': 1},
  'lib/data/services/supabase_notification_service.dart': {'.stream(primaryKey:': 1},
  // The shared channels themselves.
  'lib/data/services/scoped_channels.dart': {'.channel(': 1},
};

const _patterns = ['.stream(primaryKey:', '_liveQuery([', '.channel('];

void main() {
  test('no file opens a realtime channel of its own', () {
    final found = <String, Map<String, int>>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final code = f
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      for (final p in _patterns) {
        final n = p.allMatches(code).length;
        if (n > 0) (found[f.path] ??= {})[p] = n;
      }
    }

    final problems = <String>[];
    for (final path in {...found.keys, ..._allowed.keys}) {
      for (final p in _patterns) {
        final have = found[path]?[p] ?? 0;
        final may = _allowed[path]?[p] ?? 0;
        if (have > may) {
          problems.add('$path: $have × $p, allowed $may. Ride a shared channel '
              '(ScopedChannels; .agents/AGENTS.md §6) instead.');
        } else if (have < may) {
          problems.add('$path: $have × $p, below its allowance of $may. '
              'Lower the count in test/live_channels_guard_test.dart.');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
