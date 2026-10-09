import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/services/live_feeds.dart';
import '../controllers/auth_controller.dart';

/// Says so when the session is running on less than it should have.
///
/// Two things are loaded once and then relied on everywhere: the permission
/// matrix, and the staff list. Either can fail, and both used to fail
/// silently - visible only as a symptom that looks like something else. A
/// missing staff list looks like a corrupted record, because authors render
/// as raw ids. A missing permission matrix looks like a demotion, because
/// `can()` denies while it is absent and the buttons simply are not there.
///
/// One bar rather than two: a clinician does not care which cache is empty,
/// only that something is missing and that pressing here mends it. Live
/// feeds that are down (LiveFeeds) are named here too while this bar is up,
/// rather than on a second bar beneath it. The
/// wording carries the severity, not a colour they would have to learn.
///
/// Deliberately not dismissible. Both conditions change what the screen says
/// for as long as they last, and hiding that quietly is what this replaces.
class DegradedAccessBanner extends StatelessWidget {
  const DegradedAccessBanner({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<AuthController>()) {
      return const SizedBox.shrink();
    }
    final authCtrl = Get.find<AuthController>();

    return Obx(() {
      final rolesDown = authCtrl.rolesError.value != null;
      final usersDown = authCtrl.usersError.value != null;

      // Nothing to offer someone not signed in: neither cache is theirs to
      // load yet, and the sign-in screen is not where to report it.
      if ((!rolesDown && !usersDown) || authCtrl.user.value == null) {
        return const SizedBox.shrink();
      }

      String message;
      if (rolesDown && usersDown) {
        message = 'Permissions and staff names unavailable - actions you hold '
            'may be hidden, and records will show IDs';
      } else if (rolesDown) {
        message = 'Permissions unavailable - actions you are entitled to may '
            'be hidden';
      } else {
        message = 'Staff names unavailable - records will show IDs instead';
      }
      // One bar, not two: live feeds that are down are said here too while
      // this bar is up, and LiveDataBanner stands aside (LiveFeeds).
      final notLive = LiveFeeds.instance.failingFeeds;
      if (notLive.isNotEmpty) {
        message = '$message. Not live: ${notLive.join(', ')}';
      }

      final retrying =
          authCtrl.isRetryingRoles.value || authCtrl.isRetryingUsers.value;

      // Losing permissions is the worse of the two and reads differently from
      // losing names. Neither borrows the red the MCI banner owns.
      final accent = rolesDown
          ? const Color(0xFF9A3412) // Orange 800
          : const Color(0xFFB45309); // Amber 700

      return Material(
        color: accent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Icon(
                rolesDown ? Icons.lock_outline : Icons.badge_outlined,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Tooltip(
                  // The causes belong within reach, but not written across
                  // the top of the hospital's screen.
                  message: [
                    if (rolesDown) 'Permissions: ${authCtrl.rolesError.value}',
                    if (usersDown) 'Staff list: ${authCtrl.usersError.value}',
                  ].join('\n'),
                  child: Text(
                    message,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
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
                  key: const ValueKey('retry-degraded-access'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: accent,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.refresh, size: 15),
                  label: const Text(
                    'Retry',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  onPressed: () {
                    // Whichever failed, and only those: a cache that is
                    // working is not re-read because the other one broke.
                    if (rolesDown) {
                      authCtrl.retryRolesCache();
                    }
                    if (usersDown) {
                      authCtrl.retryUsersCache();
                    }
                    LiveFeeds.instance.retryAll();
                  },
                ),
            ],
          ),
        ),
      );
    });
  }
}
