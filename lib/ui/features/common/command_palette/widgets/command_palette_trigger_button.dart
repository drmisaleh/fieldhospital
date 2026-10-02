import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../../../app/theme/app_theme.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../config/command_palette_config.dart';
import 'command_palette_dialog.dart';

/// A button that looks like a search bar and triggers the Command Palette modal.
/// Automatically hides itself if `CommandPaletteConfig.isEnabled` or `showHeaderButton` is false.
class CommandPaletteTriggerButton extends StatelessWidget {
  final double? width;
  final String? placeholder;
  final bool minimal;
  final bool iconOnly;

  const CommandPaletteTriggerButton({
    super.key,
    this.width,
    this.placeholder,
    this.minimal = false,
    this.iconOnly = false,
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
      final tooltip = 'Search or command ($shortcutLabel)';

      if (minimal) {
        final isNarrow = MediaQuery.sizeOf(context).width < 500;
        final showIconOnly = iconOnly || isNarrow;

        return Tooltip(
          message: tooltip,
          waitDuration: const Duration(milliseconds: 300),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => showCommandPalette(context),
              borderRadius: BorderRadius.circular(6),
              hoverColor: isDark
                  ? Colors.white.withAlpha(18)
                  : Colors.black.withAlpha(10),
              child: Container(
                // A minimum: the shortcut label grows with the text size.
                constraints: const BoxConstraints(minHeight: 28),
                padding: EdgeInsets.symmetric(
                  horizontal: showIconOnly ? 7 : 8,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E293B).withAlpha(180)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFCBD5E1),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.search,
                      size: 13.5,
                      color: isDark ? Colors.white70 : const Color(0xFF475569),
                    ),
                    if (!showIconOnly) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4.5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1),
                            width: 0.6,
                          ),
                        ),
                        child: Text(
                          shortcutLabel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                            color: isDark
                                ? Colors.white70
                                : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 500),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => showCommandPalette(context),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: width ?? AppDimensions.scaled(context, 240),
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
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
                    size: 14,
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
          ),
        ),
      );
    });
  }
}
