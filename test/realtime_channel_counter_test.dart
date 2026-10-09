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

    test('a shared chart channel, by its kind, not its patient', () {
      expect(
        RealtimeChannelCounter.describe('realtime:scope:patient_id=4b0c1f3e-0000-4000-8000-000000000001:3'),
        'scope:patient_id',
      );
      expect(
        RealtimeChannelCounter.describe('realtime:scope:encounter_id=4b0c1f3e-0000-4000-8000-000000000002:4'),
        'scope:encounter_id',
      );
    });
  });

  test('a shared channel listens on one column per kind of scope', () {
    expect(ScopedChannels.tables.keys, unorderedEquals(['patient_id', 'encounter_id']));
    for (final tables in ScopedChannels.tables.values) {
      expect(tables.toSet(), hasLength(tables.length), reason: 'a table listed twice joins twice');
    }
  });
}
