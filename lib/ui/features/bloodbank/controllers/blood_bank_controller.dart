import 'package:get/get.dart';

import '../../../../data/models/blood_donor.dart';
import '../../../../data/models/blood_unit.dart';
import '../../../../data/services/database_service.dart';

/// The blood bank's stream of units, and the expiry sweep.
///
/// The server sweeps hourly where pg_cron is available
/// (20260916400000_blood_unit_registry.sql §7). Where it is not, this is the
/// fallback the design names: sweep once when the blood bank is opened, so a
/// unit that timed out overnight is not still showing as available when
/// someone reaches for it.
class BloodBankController extends GetxController {
  BloodBankController({DatabaseService? db})
      : _db = db ?? Get.find<DatabaseService>();

  final DatabaseService _db;

  final RxList<BloodUnit> units = <BloodUnit>[].obs;

  /// The walking panel. Served only to manage_blood_bank, so this stays empty
  /// for a clinician - which is the intended outcome, not a failure to load.
  final RxList<BloodDonor> donors = <BloodDonor>[].obs;
  final RxBool isSweeping = false.obs;

  /// How many units the last sweep discarded. Shown once, so the blood bank
  /// knows stock moved without being asked to acknowledge anything.
  final RxInt lastSweepCount = 0.obs;

  @override
  void onInit() {
    super.onInit();
    units.bindStream(_db.getBloodUnitsStream());
    donors.bindStream(_db.getBloodDonorsStream());
    sweepExpired();
  }

  /// Discards everything past its use-by. Safe to call repeatedly: a unit
  /// already discarded is skipped, so a second sweep reports nothing.
  Future<void> sweepExpired() async {
    if (isSweeping.value) return;
    isSweeping.value = true;
    try {
      lastSweepCount.value = await _db.expireBloodUnits();
    } catch (_) {
      // A sweep that cannot run must not stop the portal opening: the units
      // still list, and each one's own use-by is shown against it.
      lastSweepCount.value = 0;
    } finally {
      isSweeping.value = false;
    }
  }
}
