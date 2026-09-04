import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../config/command_palette_config.dart';
import '../controllers/command_palette_controller.dart';

/// Opens the Command Palette dialog. Safe no-op if the feature is disabled.
void showCommandPalette(BuildContext context) {
  if (!CommandPaletteConfig.isEnabled.value) return;

  final controller = Get.isRegistered<CommandPaletteController>()
      ? Get.find<CommandPaletteController>()
      : Get.put(CommandPaletteController());

  controller.openPalette();

  showDialog(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (ctx) => const CommandPaletteDialog(),
  );
}

class CommandPaletteDialog extends StatefulWidget {
  const CommandPaletteDialog({super.key});

  @override
  State<CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<CommandPaletteDialog> {
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  late final CommandPaletteController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = Get.isRegistered<CommandPaletteController>()
        ? Get.find<CommandPaletteController>()
        : Get.put(CommandPaletteController());
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;

    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _ctrl.moveSelectionDown();
      _ensureVisible();
    } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _ctrl.moveSelectionUp();
      _ensureVisible();
    } else if (event.logicalKey == LogicalKeyboardKey.enter) {
      _ctrl.executeSelected(context);
    } else if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
    }
  }

  void _ensureVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final targetOffset = _ctrl.selectedIndex.value * 54.0;
      if (targetOffset < _scrollController.offset) {
        _scrollController.jumpTo(targetOffset);
      } else if (targetOffset > _scrollController.offset + 320) {
        _scrollController.jumpTo(targetOffset - 280);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final bgColor = isDark ? const Color(0xFF0F172A) : Colors.white;
    final borderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final searchBgColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Dialog(
        alignment: Alignment.topCenter,
        insetPadding: const EdgeInsets.only(top: 70, left: 20, right: 20),
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: Container(
          width: 680,
          constraints: const BoxConstraints(maxHeight: 560),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.6 : 0.22),
                blurRadius: 36,
                offset: const Offset(0, 14),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Search Bar Header
                _buildSearchHeader(isDark, searchBgColor, borderColor),

                // 2. Active Context Banner
                _buildContextBanner(isDark),

                const Divider(height: 1, thickness: 1),

                // 3. Results List
                Flexible(
                  child: _buildResultsList(isDark, theme),
                ),

                // 4. Footer
                _buildFooter(isDark, borderColor),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchHeader(bool isDark, Color searchBgColor, Color borderColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      color: searchBgColor,
      child: Row(
        children: [
          Icon(
            LucideIcons.search,
            size: 20,
            color: isDark ? const Color(0xFF14B8A6) : const Color(0xFF0D9488),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: _ctrl.textEditingController,
              autofocus: true,
              onChanged: (val) => _ctrl.searchQuery.value = val,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
              decoration: InputDecoration(
                hintText: 'Type a command, patient name, or prefix (> for actions, @ for patients)...',
                hintStyle: TextStyle(
                  fontSize: 14,
                  color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          Obx(() {
            if (_ctrl.searchQuery.value.isNotEmpty) {
              return IconButton(
                icon: const Icon(LucideIcons.x, size: 16),
                splashRadius: 16,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () {
                  _ctrl.textEditingController.clear();
                  _ctrl.searchQuery.value = '';
                },
              );
            }
            return const SizedBox.shrink();
          }),
          const SizedBox(width: 8),
          _buildShortcutBadge('ESC', isDark: isDark),
        ],
      ),
    );
  }

  Widget _buildContextBanner(bool isDark) {
    return Obx(() {
      final summary = _ctrl.currentContextSummary.value;
      if (summary.isEmpty) return const SizedBox.shrink();

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.6) : const Color(0xFFF1F5F9),
          border: Border(
            top: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              width: 0.5,
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(
              LucideIcons.mapPin,
              size: 13,
              color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
            ),
            const SizedBox(width: 6),
            Text(
              'Current Context: ',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white60 : const Color(0xFF64748B),
              ),
            ),
            Text(
              summary,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildResultsList(bool isDark, ThemeData theme) {
    return Obx(() {
      final list = _ctrl.displayedCommands;
      if (list.isEmpty) {
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.searchX,
                size: 38,
                color: isDark ? Colors.white24 : const Color(0xFFCBD5E1),
              ),
              const SizedBox(height: 12),
              Text(
                'No matching actions or records found',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white70 : const Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Try typing ">" for all actions or "@" to search patient records',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
        );
      }

      return ListView.builder(
        controller: _scrollController,
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: list.length,
        itemBuilder: (context, index) {
          final item = list[index];
          final isSelected = _ctrl.selectedIndex.value == index;

          final showCategoryHeader = index == 0 || list[index - 1].category != item.category;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showCategoryHeader)
                Padding(
                  padding: const EdgeInsets.only(left: 18, right: 18, top: 10, bottom: 4),
                  child: Text(
                    item.category.label.toUpperCase(),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                ),
              InkWell(
                onTap: () {
                  _ctrl.selectedIndex.value = index;
                  _ctrl.executeSelected(context);
                },
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? (isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFE0F2FE))
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: isSelected
                        ? Border.all(
                            color: isDark
                                ? const Color(0xFF38BDF8).withValues(alpha: 0.4)
                                : const Color(0xFF38BDF8).withValues(alpha: 0.8),
                            width: 1,
                          )
                        : null,
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? (isDark
                                  ? const Color(0xFF0F172A)
                                  : Colors.white)
                              : (isDark
                                  ? const Color(0xFF1E293B).withValues(alpha: 0.5)
                                  : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          item.icon,
                          size: 16,
                          color: isSelected
                              ? (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7))
                              : (isDark ? Colors.white70 : const Color(0xFF475569)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              item.title,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (item.subtitle != null) ...[
                              const SizedBox(height: 1),
                              Text(
                                item.subtitle!,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: isDark ? Colors.white54 : const Color(0xFF64748B),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (item.trailingBadge != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: (item.badgeColor ?? const Color(0xFF64748B))
                                .withValues(alpha: isDark ? 0.2 : 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: (item.badgeColor ?? const Color(0xFF64748B))
                                  .withValues(alpha: 0.4),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            item.trailingBadge!,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: item.badgeColor ?? (isDark ? Colors.white70 : const Color(0xFF475569)),
                            ),
                          ),
                        ),
                      ],
                      if (item.shortcut != null) ...[
                        const SizedBox(width: 8),
                        _buildShortcutBadge(item.shortcut!, isDark: isDark),
                      ],
                      if (isSelected) ...[
                        const SizedBox(width: 8),
                        Icon(
                          LucideIcons.cornerDownLeft,
                          size: 14,
                          color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
    });
  }

  Widget _buildFooter(bool isDark, Color borderColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF090D16) : const Color(0xFFF8FAFC),
        border: Border(
          top: BorderSide(color: borderColor, width: 0.8),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              _buildShortcutBadge('↑↓', isDark: isDark),
              const SizedBox(width: 6),
              Text(
                'Navigate',
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? Colors.white54 : const Color(0xFF64748B),
                ),
              ),
              const SizedBox(width: 14),
              _buildShortcutBadge('↵', isDark: isDark),
              const SizedBox(width: 6),
              Text(
                'Execute',
                style: TextStyle(
                  fontSize: 11,
                  color: isDark ? Colors.white54 : const Color(0xFF64748B),
                ),
              ),
            ],
          ),
          Text(
            'ICRC Command Palette',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white30 : const Color(0xFF94A3B8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShortcutBadge(String text, {required bool isDark}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
          width: 0.8,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: isDark ? Colors.white70 : const Color(0xFF475569),
        ),
      ),
    );
  }
}
