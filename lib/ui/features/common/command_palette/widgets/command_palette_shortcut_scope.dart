import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../config/command_palette_config.dart';
import 'command_palette_dialog.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../auth/controllers/switch_user_controller.dart';
import '../../../auth/widgets/switch_user_panel.dart';

class _OpenCommandPaletteIntent extends Intent {
  const _OpenCommandPaletteIntent();
}

class _SwitchUserIntent extends Intent {
  const _SwitchUserIntent();
}

/// A zero-overhead wrapper widget that listens for global keyboard shortcuts (`⌘K` / `Ctrl+K`)
/// to open the Command Palette.
/// If `CommandPaletteConfig.isEnabled` is false, it behaves as a simple pass-through.
class CommandPaletteShortcutScope extends StatelessWidget {
  final Widget child;

  const CommandPaletteShortcutScope({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final isEnabled = CommandPaletteConfig.isEnabled.value;
      if (!isEnabled) {
        return child;
      }

      return Shortcuts(
        shortcuts: <ShortcutActivator, Intent>{
          // macOS: Cmd + K
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
              const _OpenCommandPaletteIntent(),
          // Windows / Linux / Web: Ctrl + K
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              const _OpenCommandPaletteIntent(),
          // Switch user: Cmd/Ctrl + Shift + U
          const SingleActivator(LogicalKeyboardKey.keyU, meta: true, shift: true):
              const _SwitchUserIntent(),
          const SingleActivator(LogicalKeyboardKey.keyU, control: true, shift: true):
              const _SwitchUserIntent(),
        },
        child: Actions(
          actions: <Type, Action<Intent>>{
            _OpenCommandPaletteIntent: CallbackAction<_OpenCommandPaletteIntent>(
              onInvoke: (_) {
                showCommandPalette(context);
                return null;
              },
            ),
            _SwitchUserIntent: CallbackAction<_SwitchUserIntent>(
              onInvoke: (_) {
                final signedIn = Get.isRegistered<AuthController>() &&
                    Get.find<AuthController>().user.value != null;
                if (signedIn && Get.isRegistered<SwitchUserController>()) {
                  showSwitchUserSheet(context);
                }
                return null;
              },
            ),
          },
          child: Focus(
            autofocus: false,
            child: child,
          ),
        ),
      );
    });
  }
}
