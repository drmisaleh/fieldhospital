import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Floating HUD capsule showing real-time SmartList progress, navigation controls
/// (Prev / Next F2), and 1-tap "Accept Normals" default auto-completion.
class SmartListProgressHud extends StatelessWidget {
  final int totalCount;
  final int currentIndex;
  final int defaultCount;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback? onAcceptNormals;

  const SmartListProgressHud({
    super.key,
    required this.totalCount,
    required this.currentIndex,
    required this.defaultCount,
    required this.onPrev,
    required this.onNext,
    this.onAcceptNormals,
  });

  @override
  Widget build(BuildContext context) {
    if (totalCount == 0) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      borderRadius: BorderRadius.circular(24),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: const Color(0xFF0D9488).withValues(alpha: 0.35),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Status Icon + Count
            Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488).withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                LucideIcons.listFilter,
                size: 13,
                color: Color(0xFF0D9488),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              totalCount == 1 ? '1 template left' : '$totalCount templates left',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.textTheme.bodyMedium?.color,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              height: 16,
              width: 1,
              color: theme.dividerColor.withValues(alpha: 0.5),
            ),
            const SizedBox(width: 4),

            // Prev Button
            IconButton(
              icon: const Icon(LucideIcons.chevronLeft, size: 16),
              tooltip: 'Previous template',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: onPrev,
            ),

            // Next Button
            IconButton(
              icon: const Icon(LucideIcons.chevronRight, size: 16),
              tooltip: 'Next template (F2)',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: onNext,
            ),

            // Accept Normals Button (Option 5)
            if (defaultCount > 0 && onAcceptNormals != null) ...[
              const SizedBox(width: 4),
              Container(
                height: 16,
                width: 1,
                color: theme.dividerColor.withValues(alpha: 0.5),
              ),
              const SizedBox(width: 6),
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: onAcceptNormals,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.sparkles,
                        size: 12,
                        color: Color(0xFF0D9488),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Accept $defaultCount Normals',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0D9488),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
