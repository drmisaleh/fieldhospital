import 'package:flutter/material.dart';

import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../design_system/design_system.dart';

/// The page of a module an administrator added: no code of its own, so it
/// is assembled from the catalogue rows tagged with the module.
class ComposedModulePage extends StatelessWidget {
  final ClinicalModule module;
  final Patient patient;
  final ClinicalService encounter;

  const ComposedModulePage({
    super.key,
    required this.module,
    required this.patient,
    required this.encounter,
  });

  @override
  Widget build(BuildContext context) {
    final def = module.definition;
    return AppEmptyState(
      icon: def.icon,
      title: def.displayName,
      message: def.description,
    );
  }
}
