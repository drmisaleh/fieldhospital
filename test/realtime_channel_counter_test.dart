import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/realtime_channel_counter.dart';
import 'package:icrc_fieldhospital/data/services/scoped_channels.dart';

void main() {
  group('a channel is counted by what it watches', () {
    test('a table stream, by its table', () {
      expect(RealtimeChannelCounter.describe('realtime:public:vitals:12'), 'vitals');
    });

    test('a live query, by its tables', () {
      expect(RealtimeChannelCounter.describe('realtime:live:actions:9f2c'), 'live:actions');
      expect(
        RealtimeChannelCounter.describe('realtime:live:stock_requisitions+stock_requisition_lines:1'),
        'live:stock_requisitions+stock_requisition_lines',
      );
    });

    test('a shared channel, by its kind', () {
      expect(RealtimeChannelCounter.describe('realtime:scope:patient_id:3'), 'scope:patient_id');
      expect(RealtimeChannelCounter.describe('realtime:scope:encounter_id:4'), 'scope:encounter_id');
      expect(RealtimeChannelCounter.describe('realtime:scope:encounter_id-in:5'), 'scope:encounter_id-in');
      expect(RealtimeChannelCounter.describe('realtime:scope:catalogue:6'), 'scope:catalogue');
    });
  });

  test('a shared channel listens to each of its tables once', () {
    expect(ScopedChannels.tables.keys, unorderedEquals(['patient_id', 'encounter_id']));
    for (final tables in [
      ...ScopedChannels.tables.values,
      ...ScopedChannels.anyTables.values,
      ...ScopedChannels.groups.values,
    ]) {
      expect(tables.toSet(), hasLength(tables.length), reason: 'a table listed twice joins twice');
    }
  });
}
