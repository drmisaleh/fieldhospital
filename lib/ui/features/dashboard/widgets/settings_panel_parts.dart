import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/service_line.dart' show parseHexColor;
import '../../auth/controllers/auth_controller.dart';

// The pieces the Settings page's master-data panels share: a panel's frame,
// a unit's row, the question before archiving one, a form's subheading and
// the colours a unit may take. Wards, theatres, clinics, ER rooms and service
// lines are all a list of rows an administrator adds, edits and archives.

/// Who may change a panel's rows, read inside the frame's `Obx` so the panel
/// follows the user's permissions as they load.
typedef SettingsEditGate = bool Function(AuthController auth);

/// The database lets only an administrator write these (`is_admin()`).
bool settingsAdminsOnly(AuthController auth) => auth.user.value?.isAdmin == true;

/// The database lets whoever may configure the facility write these
/// (`has_permission('configure_facility')`).
bool settingsFacilityConfigurers(AuthController auth) =>
    auth.can(AppPermissions.configureFacility);

/// A master-data panel: its header with an Add button for those who may
/// edit, then its rows, or a note that it is locked.
class SettingsPanelFrame extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final String addLabel;
  final String lockedMessage;
  final VoidCallback onAdd;
  final SettingsEditGate mayEdit;
  final Widget Function() body;

  const SettingsPanelFrame({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.addLabel,
    required this.lockedMessage,
    required this.onAdd,
    required this.body,
    this.mayEdit = settingsAdminsOnly,
  });

  @override
  Widget build(BuildContext context) {
    final authCtrl = Get.find<AuthController>();
    return Obx(() {
      final canEdit = mayEdit(authCtrl);
      final add = FilledButton.icon(
        icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
        label: Text(addLabel),
        onPressed: onAdd,
      );
      return AppCard(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // On a phone, or at a large text size, the Add button goes under
            // the header rather than squeezing the title beside it.
            final compact =
                constraints.maxWidth / AppDimensions.textFactor(context) < AppBreakpoints.compact;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSectionHeader(
                  title: title,
                  icon: icon,
                  subtitle: subtitle,
                  trailing: canEdit && !compact ? add : null,
                ),
                if (canEdit && compact) ...[
                  const SizedBox(height: AppSpacing.md),
                  Align(alignment: AlignmentDirectional.centerStart, child: add),
                ],
                const SizedBox(height: AppSpacing.lg),
                if (canEdit) body() else _LockedNote(lockedMessage),
              ],
            );
          },
        ),
      );
    });
  }
}

class _LockedNote extends StatelessWidget {
  final String message;
  const _LockedNote(this.message);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(LucideIcons.lock, size: AppDimensions.iconSm, color: colors.textMuted),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(message, style: context.text.bodySmall.copyWith(color: colors.textMuted))),
      ],
    );
  }
}

/// What a panel says when it has no rows yet.
class SettingsEmptyNote extends StatelessWidget {
  final String message;
  const SettingsEmptyNote(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Text(message, style: context.text.body.copyWith(color: context.colors.textMuted)),
    );
  }
}

/// A panel's rows, a divider between each.
class SettingsRowList extends StatelessWidget {
  final List<Widget> rows;
  const SettingsRowList({super.key, required this.rows});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: AppSpacing.xl),
          rows[i],
        ],
      ],
    );
  }
}

/// One unit in a panel: its colour, name, whether it is active, what it is,
/// anything more it carries, and its history, edit and archive actions.
class SettingsUnitRow extends StatelessWidget {
  /// The unit's own colour; the accent when it has none.
  final Color? color;
  final String name;
  final bool isActive;

  /// Badges after the name and status: a service line, say.
  final List<Widget> badges;
  final String subtitle;

  /// Under the subtitle: a ward's care-unit facts, a clinic's hours.
  final Widget? details;

  /// The unit's kind, for the actions' tooltips ("Edit ward").
  final String kind;
  final VoidCallback onHistory;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;

  const SettingsUnitRow({
    super.key,
    required this.name,
    required this.isActive,
    required this.subtitle,
    required this.kind,
    required this.onHistory,
    required this.onEdit,
    required this.onToggleActive,
    this.color,
    this.badges = const [],
    this.details,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lower = kind.toLowerCase();
    final dot = Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: SizedBox.square(
        dimension: AppSpacing.md,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: isActive ? (color ?? colors.accent) : colors.textDisabled,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              name,
              style: context.text.cardTitle.copyWith(
                color: isActive ? colors.textPrimary : colors.textMuted,
                decoration: isActive ? null : TextDecoration.lineThrough,
              ),
            ),
            AppBadge(
              label: isActive ? 'Active' : 'Archived',
              color: isActive ? colors.success : colors.textMuted,
            ),
            ...badges,
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(subtitle, style: context.text.bodySmall.copyWith(color: colors.textMuted)),
        ?details,
      ],
    );
    final actions = Wrap(
      children: [
        IconButton(
          tooltip: 'History of this $lower',
          icon: Icon(LucideIcons.history, size: AppDimensions.iconSm, color: colors.textSecondary),
          onPressed: onHistory,
        ),
        IconButton(
          tooltip: 'Edit $lower',
          icon: Icon(LucideIcons.pencil, size: AppDimensions.iconSm, color: colors.textSecondary),
          onPressed: onEdit,
        ),
        IconButton(
          tooltip: isActive ? 'Archive $lower' : 'Reactivate $lower',
          icon: Icon(
            isActive ? LucideIcons.archive : LucideIcons.archiveRestore,
            size: AppDimensions.iconSm,
            color: isActive ? colors.warning : colors.accent,
          ),
          onPressed: onToggleActive,
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // On a phone, or at a large text size, the actions go under the
        // unit rather than narrowing what it says to a sliver.
        final compact = constraints.maxWidth / AppDimensions.textFactor(context) < AppBreakpoints.compact;
        final top = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            dot,
            const SizedBox(width: AppSpacing.md),
            Expanded(child: content),
            if (!compact) ...[const SizedBox(width: AppSpacing.sm), actions],
          ],
        );
        if (!compact) return top;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [top, actions],
        );
      },
    );
  }
}

/// Asks before archiving a unit, with an optional reason for its history.
Future<void> confirmSettingsArchive(
  BuildContext context, {
  required String kind,
  required String name,
  required String consequence,
  required Future<void> Function(String reason) onConfirm,
}) {
  final reasonCtrl = TextEditingController();
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Archive ${kind.toLowerCase()}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Archive "$name"? $consequence'),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: reasonCtrl,
            decoration: const InputDecoration(labelText: 'Reason (optional)'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: AppButtonStyles.filledIn(context.colors.warningStrong),
          onPressed: () async {
            final reason = reasonCtrl.text.trim();
            await onConfirm(reason.isEmpty ? 'Archived via administrative action' : reason);
            if (context.mounted) Navigator.pop(context);
          },
          child: Text('Archive ${kind.toLowerCase()}'),
        ),
      ],
    ),
  );
}

/// A heading inside a settings form, with what it means under it.
class SettingsFormHeading extends StatelessWidget {
  final String title;
  final String? hint;
  const SettingsFormHeading(this.title, {super.key, this.hint});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: context.text.cardTitle.copyWith(color: context.colors.textPrimary)),
        if (hint != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(hint!, style: context.text.helper.copyWith(color: context.colors.textMuted)),
        ],
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }
}

/// The Save button of a settings form, showing that it is saving.
class SettingsSaveButton extends StatelessWidget {
  final bool saving;
  final bool creating;
  final VoidCallback onPressed;

  const SettingsSaveButton({super.key, required this.saving, required this.creating, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: saving ? null : onPressed,
      child: saving
          ? const SizedBox.square(
              dimension: AppDimensions.iconSm,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(creating ? 'Create' : 'Save'),
    );
  }
}

/// Colours offered for a service line or room, as '#RRGGBB'.
const List<String> careUnitPalette = [
  '#DB2777', // pink
  '#EF4444', // red
  '#F59E0B', // amber
  '#10B981', // green
  '#0D9488', // teal
  '#2563EB', // blue
  '#8B5CF6', // violet
  '#64748B', // slate
];

/// Picks one of [careUnitPalette], or none ([noneLabel]).
class SettingsPaletteField extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  final String noneLabel;

  const SettingsPaletteField({super.key, required this.value, required this.onChanged, required this.noneLabel});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ChoiceChip(
          label: Text(noneLabel),
          selected: value == null,
          onSelected: (_) => onChanged(null),
        ),
        for (final hex in careUnitPalette)
          Semantics(
            label: hex,
            selected: value?.toUpperCase() == hex,
            button: true,
            child: Tooltip(
              message: hex,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => onChanged(hex),
                child: Container(
                  width: AppDimensions.minControlHeight,
                  height: AppDimensions.minControlHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: parseHexColor(hex),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: value?.toUpperCase() == hex ? colors.textPrimary : colors.card,
                      width: AppSpacing.xxs,
                    ),
                  ),
                  child: value?.toUpperCase() == hex
                      ? Icon(LucideIcons.check, size: AppDimensions.iconSm, color: colors.onAccent)
                      : null,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
