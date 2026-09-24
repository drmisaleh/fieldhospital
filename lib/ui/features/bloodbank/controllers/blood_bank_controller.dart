import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../../data/models/blood_donor.dart';
import '../../../../data/models/blood_unit.dart';
import '../../../../data/services/database_service.dart';
import '../../common/widgets/app_toast.dart';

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

  StreamSubscription<List<BloodUnit>>? _unitsSub;
  StreamSubscription<List<BloodDonor>>? _donorsSub;
  bool _streamsBound = false;

  @override
  void onInit() {
    super.onInit();
    bindStreams();
    sweepExpired();
  }

  /// Binds the blood units and walking donor panel streams idempotently.
  void bindStreams() {
    if (_streamsBound) return;
    _streamsBound = true;

    _unitsSub?.cancel();
    _donorsSub?.cancel();

    _unitsSub = _db.getBloodUnitsStream().listen(
      units.assignAll,
      onError: (Object e, StackTrace s) {
        debugPrint('BloodBankController: units stream error: $e');
      },
    );

    _donorsSub = _db.getBloodDonorsStream().listen(
      donors.assignAll,
      onError: (Object e, StackTrace s) {
        debugPrint('BloodBankController: donors stream error: $e');
      },
    );
  }

  @override
  void onClose() {
    _unitsSub?.cancel();
    _donorsSub?.cancel();
    super.onClose();
  }

  /// Discards everything past its use-by. Safe to call repeatedly: a unit
  /// already discarded is skipped, so a second sweep reports nothing.
  /// Why the last sweep failed, or null when it ran.
  final RxnString lastSweepError = RxnString();

  Future<void> sweepExpired() async {
    if (isSweeping.value) return;
    isSweeping.value = true;
    try {
      lastSweepCount.value = await _db.expireBloodUnits();
    } catch (e) {
      // A sweep that cannot run must not stop the portal opening: the units
      // still list, and each one's own use-by is shown against it. But it
      // must not look like a sweep that found nothing expired either.
      lastSweepCount.value = 0;
      lastSweepError.value = e.toString();
      debugPrint('BloodBankController: expiry sweep failed: $e');
      AppToast.warning(
        'Expiry sweep did not run',
        'Expired units were not flagged this time. Check each unit\'s use-by before issue. $e',
      );
    } finally {
      isSweeping.value = false;
    }
  }
}
