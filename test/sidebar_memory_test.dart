import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/device_settings.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';

/// The workspace sidebar starts the way this device last left it.
///
/// The settings load from disk after the dashboard controller is registered,
/// so the saved state has to be adopted when they arrive, not read at
/// construction — and every toggle afterwards has to reach the setting.
void main() {
  late DeviceSettings settings;

  setUp(() {
    Get.reset();
    Get.put<DatabaseService>(MockDatabaseService());
    Get.put<AuthService>(MockAuthService());
    settings = Get.put(DeviceSettings());
  });

  tearDown(Get.reset);

  test('a saved state is adopted once the settings have loaded', () {
    settings.sidebarCollapsed.value = true;
    final dash = DashboardController()..onInit();
    addTearDown(dash.onClose);
    expect(dash.isSidebarCollapsed.value, isFalse, reason: 'not loaded yet');

    settings.loaded.value = true;
    expect(dash.isSidebarCollapsed.value, isTrue);
  });

  test('settings already loaded are adopted at once', () {
    settings.sidebarCollapsed.value = true;
    settings.loaded.value = true;
    final dash = DashboardController()..onInit();
    addTearDown(dash.onClose);
    expect(dash.isSidebarCollapsed.value, isTrue);
  });

  test('nothing saved keeps the default', () {
    settings.loaded.value = true;
    final dash = DashboardController()..onInit();
    addTearDown(dash.onClose);
    expect(dash.isSidebarCollapsed.value, isFalse);
  });

  test('the button is remembered', () {
    settings.loaded.value = true;
    final dash = DashboardController()..onInit();
    addTearDown(dash.onClose);

    dash.toggleSidebar();
    expect(settings.sidebarCollapsed.value, isTrue);
    dash.toggleSidebar();
    expect(settings.sidebarCollapsed.value, isFalse);
  });

  test('the collapse that opening a chart does is not', () {
    settings.loaded.value = true;
    final dash = DashboardController()..onInit();
    addTearDown(dash.onClose);

    dash.collapseSidebar();
    expect(dash.isSidebarCollapsed.value, isTrue);
    expect(settings.sidebarCollapsed.value, isNull);
    dash.expandSidebar();
    expect(settings.sidebarCollapsed.value, isNull);
  });

  test('without device settings the sidebar simply starts open', () {
    Get.delete<DeviceSettings>();
    final dash = DashboardController()..onInit();
    addTearDown(dash.onClose);
    expect(dash.isSidebarCollapsed.value, isFalse);
    dash.toggleSidebar(); // nothing to write to; must not throw
  });
}
