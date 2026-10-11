import 'dart:async';

import 'package:get/get.dart';

import 'auth_service.dart';
import 'database_service.dart';
import 'device_settings.dart';

/// The facility's name, as hospital_settings.facility_name keeps it
/// (20270101200000): what the title bar, the login screen and every printout
/// call the place.
///
/// Read once a user signs in and kept here, so a wristband or a letter takes
/// it without asking the database. This device remembers the last name it
/// saw, so the login screen shows it before anyone signs in; a device that
/// has never signed in shows [defaultName].
class FacilityIdentity extends GetxService {
  static const String defaultName = 'Field Hospital';

  final RxString name = defaultName.obs;

  /// Whether [name] has come from the database this run; until it has, the
  /// device's remembered name stands in.
  bool _fromDatabase = false;

  StreamSubscription<dynamic>? _auth;
  Worker? _remembered;

  /// The name for code without a widget tree - a PDF, a letter's signature.
  /// [defaultName] when the service is not registered, as in a test.
  static String get currentName =>
      Get.isRegistered<FacilityIdentity>() ? Get.find<FacilityIdentity>().name.value : defaultName;

  /// The registered service, made on first use when the binding has not.
  static FacilityIdentity get instance =>
      Get.isRegistered<FacilityIdentity>() ? Get.find<FacilityIdentity>() : Get.put(FacilityIdentity(), permanent: true);

  @override
  void onInit() {
    super.onInit();
    if (Get.isRegistered<DeviceSettings>()) {
      final device = Get.find<DeviceSettings>();
      // The preferences load after this service is made; take the remembered
      // name when they arrive.
      void remember(String? value) {
        final clean = value?.trim() ?? '';
        if (!_fromDatabase && clean.isNotEmpty) name.value = clean;
      }
      remember(device.facilityName.value);
      _remembered = ever<String?>(device.facilityName, remember);
    }
    if (Get.isRegistered<AuthService>()) {
      _auth = Get.find<AuthService>().onAuthStateChanged.listen((user) {
        if (user != null) unawaited(load());
      });
    }
  }

  @override
  void onClose() {
    _auth?.cancel();
    _remembered?.dispose();
    super.onClose();
  }

  /// Reads the name from the database and remembers it on this device.
  Future<void> load() async {
    if (!Get.isRegistered<DatabaseService>()) return;
    try {
      _keep(await Get.find<DatabaseService>().getFacilityName());
    } catch (_) {
      // Offline or not yet signed in: the remembered name stands.
    }
  }

  /// Names the facility (set_facility_name), for whoever configures it.
  Future<void> rename(String newName) async {
    final clean = newName.trim();
    await Get.find<DatabaseService>().setFacilityName(clean);
    _keep(clean);
  }

  void _keep(String value) {
    final clean = value.trim().isEmpty ? defaultName : value.trim();
    _fromDatabase = true;
    name.value = clean;
    if (Get.isRegistered<DeviceSettings>()) {
      unawaited(Get.find<DeviceSettings>().setFacilityName(clean));
    }
  }
}
