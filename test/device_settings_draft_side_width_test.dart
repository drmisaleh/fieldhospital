import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/device_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The note composer's side column keeps its width across launches, on the
/// device: a second [DeviceSettings] loading from the same store must see
/// what the first one saved.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a fresh device opens the column at the default width', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await DeviceSettings().load();
    expect(settings.draftSideWidth.value, DeviceSettings.defaultDraftSideWidth);
  });

  test('a saved width comes back after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await DeviceSettings().load();
    await first.setDraftSideWidth(612);

    // A new instance over the same store stands in for the next launch.
    final second = await DeviceSettings().load();
    expect(second.draftSideWidth.value, 612);
  });

  test('a width stored by an earlier launch is read on load', () async {
    SharedPreferences.setMockInitialValues({'draft_panel.side_width': 505.0});
    final settings = await DeviceSettings().load();
    expect(settings.draftSideWidth.value, 505);
  });
}
