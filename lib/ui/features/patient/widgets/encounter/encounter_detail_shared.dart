import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../common/widgets/app_toast.dart';
import '../../../surgery/controllers/surgery_controller.dart';

/// Formatting helpers shared by every part of the encounter chart.
///
/// They carry no state and read nothing but their arguments, which is why
/// they are plain functions rather than widgets: a section header or a
/// label/value row is a phrase in a larger card, not a component with a life
/// of its own.


// --- HELPER: SECTION HEADER WITH BADGE ICON ---
Widget buildEncounterSectionHeader(
  BuildContext context, {
  required String title,
  required IconData icon,
  required Color color,
  Widget? trailing,
}) {
  return Row(
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 18, color: color),
      ),
      const SizedBox(width: 10),
      Text(
        title,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
      if (trailing != null) ...[const Spacer(), trailing],
    ],
  );
}



void showEncounterPermissionDenied() {
  AppToast.snackbar(
    'Permission Denied',
    'Only physicians and authorized medical providers can create or modify physician documentation.',
    snackPosition: SnackPosition.BOTTOM,
    backgroundColor: Colors.red.withValues(alpha: 0.9),
    colorText: Colors.white,
  );
}

Widget buildEncounterDetailRow(
  BuildContext context,
  IconData icon,
  String label,
  String value,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        icon,
        size: 16,
        color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
      ),
      const SizedBox(width: 10),
      Expanded(
        flex: 2,
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w500,
            fontSize: 13,
            color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        flex: 3,
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
      ),
    ],
  );
}

Widget buildEncounterTextSection(BuildContext context, String header, String text) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        header,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 12,
          color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
          letterSpacing: 0.3,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        text,
        style: TextStyle(
          fontSize: 13,
          height: 1.5,
          color: isDark ? Colors.grey[200] : const Color(0xFF1E293B),
        ),
      ),
    ],
  );
}

Color encounterAccentColor(ClinicalService encounter) {
  if (encounter.type == ServiceType.admission &&
      encounter.isDaycare == true) {
    return const Color(0xFF0891B2); // Daycare Cyan
  }
  switch (encounter.type) {
    case ServiceType.admission:
      return const Color(0xFF4F46E5); // Inpatient Indigo
    case ServiceType.er:
      return const Color(0xFFE11D48); // ER Rose
    case ServiceType.opd:
      return const Color(0xFF10B981); // OPD Emerald
  }
}

String encounterRoomDisplayName(String? room) {
  if (room == null || room.isEmpty) return 'N/A';
  final surgeryCtrl = Get.find<SurgeryController>();
  final ot = surgeryCtrl.operationTheaters.firstWhereOrNull(
    (o) => o.id == room,
  );
  return ot != null ? '${ot.name} (${ot.code})' : room;
}


/// The spacing every timeline entry sits in.
///
/// It once drew the rail and the dot as well; the cards carry their own icon
/// now, so all that is left is the gap between them. The unused arguments are
/// kept because every call site still describes the node it is drawing, and
/// the rail may come back.
Widget buildEncounterTimelineWrapperNode({
  required BuildContext context,
  required IconData icon,
  required Color color,
  required bool isLast,
  required Widget child,
}) {
  return Padding(padding: const EdgeInsets.only(bottom: 16), child: child);
}
