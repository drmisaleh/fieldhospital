import 'dart:async';

import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';

/// Feeds the pharmacy portal (docs/pharmacy-portal-design.md §4): every live
/// prescription in the hospital. Patients, encounters and the formulary come
/// from PatientController, which already streams them.
class PharmacyController extends GetxController {
  final DatabaseService _db;

  PharmacyController({DatabaseService? db}) : _db = db ?? Get.find<DatabaseService>();

  /// Active and on-hold orders, newest first.
  final RxList<MedicationOrder> activeOrders = <MedicationOrder>[].obs;

  /// Whether the first batch of orders has arrived.
  final RxBool loaded = false.obs;

  /// Why the orders could not be loaded, if they could not.
  final RxnString error = RxnString();

  StreamSubscription<List<MedicationOrder>>? _sub;

  @override
  void onInit() {
    super.onInit();
    _sub = _db.getActiveMedicationOrdersStream().listen(
      (orders) {
        activeOrders.assignAll(orders);
        error.value = null;
        loaded.value = true;
      },
      onError: (Object e) {
        error.value = '$e';
        loaded.value = true;
      },
    );
  }

  /// Records the pharmacist's check of [order]: [VerificationStatus.verified],
  /// or [VerificationStatus.queried] with a [note] for the prescriber.
  /// Returns null when it was saved, else why it wasn't.
  Future<String?> verify(MedicationOrder order, VerificationStatus status, {String? note}) async {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    try {
      await _db.verifyMedicationOrder(
        orderId: order.id,
        status: status,
        note: note,
        performedBy: user?.name,
        performedById: user?.uid,
      );
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    }
  }

  @override
  void onClose() {
    _sub?.cancel();
    super.onClose();
  }
}
