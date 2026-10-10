import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../../app/utils/uuid_v4.dart';
import '../../../../../data/models/mci_intake.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../design_system/design_system.dart';
import '../order_reason_dialog.dart';

/// Saves [injuries] as visit [encounterId]'s injury list
/// (set_encounter_injuries, 20261231600000), the one way every screen that
/// edits the list saves it.
///
/// An injury still without an id (one read from a list written before rows
/// existed) is given one first. When the save takes off an injury somebody
/// else recorded, or any once the assessment is signed, the database asks
/// why: the clinician is asked, and the list is saved again with the reason.
///
/// Returns the list as saved, every injury with its id - the screen keeps
/// that, so its next save names the same rows - or null when the clinician
/// backed out of giving a reason and nothing was saved. Other failures are
/// thrown.
Future<List<AnatomicalInjury>?> saveEncounterInjuries(
  BuildContext context, {
  required String encounterId,
  required List<AnatomicalInjury> injuries,
}) async {
  final db = Get.find<DatabaseService>();
  final saved = [for (final i in injuries) i.withId(newUuidV4())];
  try {
    await db.setEncounterAnatomicalInjuries(encounterId, saved);
  } on InjuryRemovalNeedsReason {
    if (!context.mounted) return null;
    final reason = await showAppDialog<String>(
      context: context,
      builder: (_) => const OrderReasonDialog(
        title: 'Why are these injuries taken off?',
        message:
            'One was recorded by someone else, or the assessment is '
            'already signed. The injury stays on the record, marked removed, '
            'with your reason.',
        confirmLabel: 'Take off',
        keepLabel: 'Keep them',
        fieldKey: Key('injury-removal-reason'),
        confirmKey: Key('injury-removal-confirm'),
      ),
    );
    if (reason == null || reason.isEmpty) return null;
    await db.setEncounterAnatomicalInjuries(
      encounterId,
      saved,
      removalReason: reason,
    );
  }
  return saved;
}
