import 'dart:ui' show Rect;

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

  test('the floating frame comes back after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await DeviceSettings().load();
    expect(first.draftFrame.value, isNull);
    await first.setDraftFrame(const Rect.fromLTWH(40, 30, 480, 500));

    final second = await DeviceSettings().load();
    expect(second.draftFrame.value, const Rect.fromLTWH(40, 30, 480, 500));

    await second.setDraftFrame(null);
    final third = await DeviceSettings().load();
    expect(third.draftFrame.value, isNull);
  });

  test('where the composer was left comes back after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await DeviceSettings().load();
    expect(first.draftDock.value, isNull);
    await first.setDraftDock(dock: 'hidden', lastShown: 'side');

    final second = await DeviceSettings().load();
    expect(second.draftDock.value, 'hidden');
    expect(second.draftLastShown.value, 'side');
  });

  test('the panel size comes back after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await DeviceSettings().load();
    expect(first.draftSize.value, isNull);
    await first.setDraftSize('maximized');
    final second = await DeviceSettings().load();
    expect(second.draftSize.value, 'maximized');
  });

  test('the Notes tab pane width comes back after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await DeviceSettings().load();
    expect(first.notesDraftPaneWidth.value, isNull);
    await first.setNotesDraftPaneWidth(520);
    final second = await DeviceSettings().load();
    expect(second.notesDraftPaneWidth.value, 520);
  });

  test('the sidebar state comes back after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await DeviceSettings().load();
    expect(first.sidebarCollapsed.value, isNull);
    await first.setSidebarCollapsed(true);
    final second = await DeviceSettings().load();
    expect(second.sidebarCollapsed.value, isTrue);
  });

  test('a corrupt frame reads as none, not a crash', () async {
    SharedPreferences.setMockInitialValues({'draft_panel.frame': '1,2,x'});
    final settings = await DeviceSettings().load();
    expect(settings.draftFrame.value, isNull);
    expect(DeviceSettings.decodeRect('1,2,-3,4'), isNull);
    expect(DeviceSettings.decodeRect('1,2,3,4,5'), isNull);
    expect(DeviceSettings.decodeRect(null), isNull);
  });
}
