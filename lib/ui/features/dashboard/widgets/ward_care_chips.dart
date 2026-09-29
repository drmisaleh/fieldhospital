import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/care_order_kind.dart';
import '../../patient/widgets/encounter/care_status_strip.dart';
import '../controllers/ward_order_signals_controller.dart';

/// On a ward card, the patient's code status and isolation - what whoever
/// walks up to the bed must know first. Read from the ward's orders, which
/// [WardOrderSignalsController] already follows; nothing when the ward list
/// has not registered it.
class WardCareChips extends StatelessWidget {
  final String encounterId;

  const WardCareChips({super.key, required this.encounterId});

  static const kinds = {CareOrderKind.codeStatus, CareOrderKind.isolation};

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<WardOrderSignalsController>()) return const SizedBox.shrink();
    final ctrl = Get.find<WardOrderSignalsController>();
    return Obx(() => CareStatusStrip(
          key: Key('ward-care-$encounterId'),
          actions: ctrl.actionsFor(encounterId),
          compact: true,
          kinds: kinds,
        ));
  }
}
