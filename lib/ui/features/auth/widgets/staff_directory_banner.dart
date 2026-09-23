import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/auth_controller.dart';

/// Says so when the staff list could not be loaded.
///
/// Without it the failure is visible only as its symptom: every author on
/// every chart rendering as a raw id, with nothing on screen to say why or
/// what to do about it. A clinician reading "8f3a1c02-..." where a
/// colleague's name belongs should not have to guess whether the record is
/// wrong or the app is.
///
/// Deliberately not dismissible. The condition degrades what the chart says
/// for as long as it lasts, and hiding it quietly is the behaviour this
/// replaced.
class StaffDirectoryBanner extends StatelessWidget {
  const StaffDirectoryBanner({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<AuthController>()) {
      return const SizedBox.shrink();
    }
    final authCtrl = Get.find<AuthController>();

    return Obx(() {
      final error = authCtrl.usersError.value;
      // Nothing to offer someone who is not signed in: the staff list is not
      // theirs to load yet, and the sign-in screen is not where to say so.
      if (error == null || authCtrl.user.value == null) {
        return const SizedBox.shrink();
      }
      final retrying = authCtrl.isRetryingUsers.value;

      return Material(
        color: const Color(0xFFB45309), // Amber 700 - degraded, not critical
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              const Icon(Icons.badge_outlined, color: Colors.white, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Tooltip(
                  // The cause belongs within reach, but not written across
                  // the top of the hospital's screen.
                  message: error,
                  child: const Text(
                    'Staff names unavailable - records will show IDs instead',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (retrying)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: SizedBox(
                    height: 14,
                    width: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  ),
                )
              else
                ElevatedButton.icon(
                  key: const ValueKey('retry-staff-directory'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFFB45309),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.refresh, size: 15),
                  label: const Text(
                    'Retry',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  onPressed: authCtrl.retryUsersCache,
                ),
            ],
          ),
        ),
      );
    });
  }
}
