import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/services/device_settings.dart';

/// Settings-screen card for a tablet that is handed between staff: whether
/// it locks when idle, how soon, and when it signs out altogether. Stored on
/// this device only. See `docs/shared-device-auth-design.md` §6.5.
class SharedDeviceSettingsCard extends StatelessWidget {
  const SharedDeviceSettingsCard({super.key});

  static String _minutes(int m) {
    if (m == 0) return 'Never';
    if (m < 60) return '$m min';
    final h = m ~/ 60;
    return h == 1 ? '1 hour' : '$h hours';
  }

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<DeviceSettings>()) return const SizedBox.shrink();
    final settings = Get.find<DeviceSettings>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final shared = settings.sharedDeviceMode.value;
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    LucideIcons.lockKeyhole,
                    color: Color(0xFF14B8A6),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Shared Ward Device', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 4),
                      const Text(
                        'For a tablet handed between staff on rounds. These '
                        'settings apply to this device only.',
                        style: TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 32),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('This is a shared device'),
              subtitle: const Text(
                'Locks when left idle. Anyone with a staff badge and PIN can '
                'unlock it, and whatever was open stays open.',
              ),
              value: shared,
              onChanged: settings.setSharedDeviceMode,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              enabled: shared,
              title: const Text('Lock after'),
              subtitle: const Text('Without a touch or a key press.'),
              trailing: DropdownButton<int>(
                value: settings.softLockMinutes.value,
                underline: const SizedBox(),
                onChanged: shared
                    ? (v) {
                        if (v != null) settings.setSoftLockMinutes(v);
                      }
                    : null,
                items: [
                  for (final m in DeviceSettings.softLockChoices)
                    DropdownMenuItem(value: m, child: Text(_minutes(m))),
                ],
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              enabled: shared,
              title: const Text('Sign out after'),
              subtitle: const Text(
                'Ends the session and returns to the sign-in screen. Counts '
                'from the last activity, locked or not.',
              ),
              trailing: DropdownButton<int>(
                value: settings.hardSignOutMinutes.value,
                underline: const SizedBox(),
                onChanged: shared
                    ? (v) {
                        if (v != null) settings.setHardSignOutMinutes(v);
                      }
                    : null,
                items: [
                  for (final m in DeviceSettings.hardSignOutChoices)
                    DropdownMenuItem(value: m, child: Text(_minutes(m))),
                ],
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Camera for badges'),
              subtitle: const Text(
                'The screen-side camera is easier when the tablet is handed over.',
              ),
              trailing: DropdownButton<bool>(
                value: settings.useFrontCamera.value,
                underline: const SizedBox(),
                onChanged: (v) {
                  if (v != null) settings.setUseFrontCamera(v);
                },
                items: const [
                  DropdownMenuItem(value: false, child: Text('Back')),
                  DropdownMenuItem(value: true, child: Text('Front')),
                ],
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Device name in the audit log'),
              trailing: SelectableText(
                settings.deviceId.value,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
            ),
          ],
        ),
      );
    });
  }
}
