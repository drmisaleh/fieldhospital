import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/clinical_module.dart';
import '../../../design_system/design_system.dart';
import '../../patient/controllers/patient_controller.dart';

/// Picks the clinical module a catalogue item belongs to - a checkpoint
/// form, a note type, an order set - or none. Tagging one is how a module an
/// administrator adds gets content: its page lists what is tagged with it.
///
/// Offers the modules switched on, plus [value] if it has since been
/// switched off, so editing the item does not quietly untag it.
class ClinicalModuleField extends StatelessWidget {
  final ClinicalModule? value;
  final ValueChanged<ClinicalModule?> onChanged;
  final String helperText;

  const ClinicalModuleField({
    super.key,
    required this.value,
    required this.onChanged,
    this.helperText = "Listed on that module's page",
  });

  static const _none = '';

  @override
  Widget build(BuildContext context) {
    Widget field() {
      final options = [
        for (final m in ClinicalModule.values)
          if (m.definition.isOffered || m == value) m,
      ];
      return DropdownButtonFormField<String>(
        initialValue: value?.wire ?? _none,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'Clinical module',
          helperText: helperText,
          helperMaxLines: 2,
        ),
        items: [
          const DropdownMenuItem(value: _none, child: Text('None')),
          for (final m in options)
            DropdownMenuItem(
              value: m.wire,
              child: Row(
                children: [
                  Icon(m.definition.icon,
                      size: AppDimensions.iconSm, color: m.definition.accent),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(child: Text(m.definition.displayName)),
                ],
              ),
            ),
        ],
        onChanged: (wire) => onChanged(
          wire == null || wire == _none ? null : ClinicalModule.fromWire(wire),
        ),
      );
    }

    if (!Get.isRegistered<PatientController>()) return field();
    final ctrl = Get.find<PatientController>();
    return Obx(() {
      // Read so a module renamed or added while the editor is open shows.
      ctrl.clinicalModules.length;
      return field();
    });
  }
}
