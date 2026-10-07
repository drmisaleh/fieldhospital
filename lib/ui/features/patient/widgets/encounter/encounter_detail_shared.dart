import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../design_system/design_system.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../surgery/controllers/surgery_controller.dart';

/// Formatting helpers shared by every part of the encounter chart.
///
/// They carry no state and read nothing but their arguments, which is why
/// they are plain functions rather than widgets: a section header or a
/// label/value row is a phrase in a larger card, not a component with a life
/// of its own.

/// An [AppSectionHeader] in the encounter chart's style: the title in the
/// section's hue.
Widget buildEncounterSectionHeader(
  BuildContext context, {
  required String title,
  required IconData icon,
  required Color color,
  Widget? trailing,
}) => AppSectionHeader(
  title: title,
  icon: icon,
  color: color,
  trailing: trailing,
);

void showEncounterPermissionDenied() {
  AppToast.snackbar(
    'Permission Denied',
    'Only physicians and authorized medical providers can create or modify physician documentation.',
    snackPosition: SnackPosition.BOTTOM,
    backgroundColor: Colors.red.withValues(alpha: 0.9),
    colorText: Colors.white,
  );
}

/// A label and its value: an [AppDetailRow].
Widget buildEncounterDetailRow(
  BuildContext context,
  IconData icon,
  String label,
  String value,
) => AppDetailRow(icon: icon, label: label, value: value);

Widget buildEncounterTextSection(
  BuildContext context,
  String header,
  String text,
) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        header,
        style: context.text.label.copyWith(
          fontWeight: FontWeight.bold,
          letterSpacing: 0.3,
        ),
      ),
      const SizedBox(height: AppSpacing.xsPlus),
      Text(text, style: context.text.body.copyWith(height: 1.5)),
    ],
  );
}

Color encounterAccentColor(ClinicalService encounter) {
  if (encounter.type == ServiceType.admission && encounter.isDaycare == true) {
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
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.lg),
    child: child,
  );
}

/// The shell every card on the encounter timeline shares: a bordered card
/// with a strip across the top in the card's hue, holding its icon, its title,
/// its status pills and when it happened, over the card's own body.
///
/// Six cards (notes, plans, orders, labs, imaging, surgery) used to draw this
/// by hand, each a little differently. The strip's content wraps rather than
/// pushing the date off the edge, so it holds at 200% text on a phone: the
/// title and pills flow together, and the date sits at the far end when there
/// is room and drops to its own line when there is not.
class EncounterTimelineCard extends StatelessWidget {
  final IconData icon;

  /// The card's hue: the strip's tint, the icon and the title.
  final Color color;
  final String title;

  /// Draws [title] as a group label (small, heavy, letter-spaced) rather than
  /// as a card title. The caller passes the words in the case it wants.
  final bool caps;

  /// Caps the title's lines (with an ellipsis) where the full title is a tap
  /// away. Null lets it wrap.
  final int? titleMaxLines;

  /// Pills that follow the title: status, priority, version.
  final List<Widget> badges;

  /// When it happened, shown with a clock at the strip's far end.
  final DateTime? date;

  /// Buttons at the strip's end, after the date.
  final List<Widget> actions;
  final Widget child;
  final EdgeInsetsGeometry bodyPadding;
  final VoidCallback? onTap;

  /// A border in place of the card border, for a card that carries its hue
  /// all the way round.
  final Color? borderColor;

  const EncounterTimelineCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.child,
    this.caps = true,
    this.titleMaxLines,
    this.badges = const [],
    this.date,
    this.actions = const [],
    this.bodyPadding = AppInsets.card,
    this.onTap,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleStyle = caps
        ? context.text.label.copyWith(
            color: color,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          )
        : context.text.cardTitle.copyWith(color: color);
    final hasMaxLines = titleMaxLines != null;

    final header = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      decoration: BoxDecoration(
        // A lighter wash on a white card; the full tint on a dark one, where
        // half of it disappears.
        color: AppColors.tint(
          color,
          alpha: isDark ? AppOpacity.tint : AppOpacity.tint / 2,
        ),
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: Row(
        children: [
          AppIconTile(
            icon: icon,
            color: color,
            size: AppIconTileSize.small,
            circle: true,
          ),
          const SizedBox(width: AppSpacing.smPlus),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Text(
                      title,
                      maxLines: titleMaxLines,
                      overflow: hasMaxLines ? TextOverflow.ellipsis : null,
                      style: titleStyle,
                    ),
                    ...badges,
                  ],
                ),
                if (date != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.clock,
                        size: AppDimensions.iconXs,
                        color: colors.textMuted,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          DateFormat('MMM dd, yyyy • HH:mm').format(date!),
                          style: context.text.label.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );

    return AppCard(
      padding: EdgeInsets.zero,
      borderColor: borderColor,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: AppRadius.cardAll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header,
            Padding(padding: bodyPadding, child: child),
          ],
        ),
      ),
    );
  }
}
