import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../config/command_palette_config.dart';
import 'command_palette_dialog.dart';

/// A button that looks like a search bar and triggers the Command Palette modal.
/// Automatically hides itself if `CommandPaletteConfig.isEnabled` or `showHeaderButton` is false.
class CommandPaletteTriggerButton extends StatelessWidget {
  final double? width;
  final String? placeholder;

  const CommandPaletteTriggerButton({
    super.key,
    this.width,
    this.placeholder,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!CommandPaletteConfig.isEnabled.value ||
          !CommandPaletteConfig.showHeaderButton.value) {
        return const SizedBox.shrink();
      }

      final theme = Theme.of(context);
      final isDark = theme.brightness == Brightness.dark;

      final isApple = !kIsWeb && (Platform.isMacOS || Platform.isIOS);
      final shortcutLabel = isApple ? '⌘K' : 'Ctrl+K';

      return InkWell(
        onTap: () => showCommandPalette(context),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: width ?? 240,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF1E293B)
                : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark
                  ? const Color(0xFF334155)
                  : const Color(0xFFCBD5E1),
              width: 0.8,
            ),
          ),
          child: Row(
            children: [
              Icon(
                LucideIcons.search,
                size: 15,
                color: isDark ? Colors.white54 : const Color(0xFF64748B),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  placeholder ?? 'Search or command...',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark ? Colors.white54 : const Color(0xFF64748B),
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFCBD5E1),
                    width: 0.8,
                  ),
                ),
                child: Text(
                  shortcutLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white70 : const Color(0xFF475569),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
