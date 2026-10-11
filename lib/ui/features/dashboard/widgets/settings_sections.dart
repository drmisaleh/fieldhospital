import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:fieldhospital/ui/design_system/design_system.dart';

import '../../../../app/routes/app_routes.dart';

/// What the Settings page's sections are grouped by, in the list's order.
enum SettingsGroup {
  places('Places'),
  services('Services'),
  documentation('Documentation'),
  clinicalRules('Clinical rules'),
  facility('Facility'),
  device('This device');

  final String label;
  const SettingsGroup(this.label);
}

/// One section of the Settings page. It opens on its own, at
/// `/settings?section=<slug>`, so a section can be linked to.
enum SettingsSection {
  clinics('clinics', 'Outpatient clinics', LucideIcons.stethoscope, SettingsGroup.places),
  erRooms('er-rooms', 'ER rooms', LucideIcons.siren, SettingsGroup.places),
  wards('wards', 'Wards', LucideIcons.bedDouble, SettingsGroup.places),
  theatres('theatres', 'Theatres', LucideIcons.scissors, SettingsGroup.places),
  serviceLines('service-lines', 'Service lines', LucideIcons.layers, SettingsGroup.services),
  modules('modules', 'Clinical modules', LucideIcons.blocks, SettingsGroup.services),
  complaints('complaints', 'Presenting complaints', LucideIcons.messageSquareText, SettingsGroup.services),
  noteTypes('note-types', 'Note types', LucideIcons.fileText, SettingsGroup.documentation),
  carePrompts('care-prompts', 'Care prompts', LucideIcons.clipboardList, SettingsGroup.documentation),
  planTemplates('order-sets', 'Order sets', LucideIcons.listChecks, SettingsGroup.documentation),
  smartPhrases('smartphrases', 'SmartPhrases', LucideIcons.sparkles, SettingsGroup.documentation),
  dictionary('dictionary', 'Shared dictionary', LucideIcons.spellCheck, SettingsGroup.documentation),
  roundTimes('round-times', 'Ward round times', LucideIcons.clock, SettingsGroup.clinicalRules),
  reviewIntervals('review-intervals', 'History review intervals', LucideIcons.history, SettingsGroup.clinicalRules),
  facility('facility', 'Facility name', LucideIcons.hospital, SettingsGroup.facility),
  device('device', 'Shared device lock', LucideIcons.lockKeyhole, SettingsGroup.device);

  final String slug;
  final String label;
  final IconData icon;
  final SettingsGroup group;

  const SettingsSection(this.slug, this.label, this.icon, this.group);

  /// The section [slug] names, or null for none or one that no longer exists.
  static SettingsSection? fromSlug(String? slug) {
    for (final s in values) {
      if (s.slug == slug) return s;
    }
    return null;
  }

  /// The section's address.
  String get location => Uri(path: Routes.SETTINGS, queryParameters: {'section': slug}).toString();
}

/// A catalogue kept in its department's portal, listed under Settings so an
/// administrator finds it from here.
class SettingsLink {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const SettingsLink({required this.label, required this.icon, required this.onTap});
}

/// The Settings page's list of sections, grouped, with [selected] marked.
///
/// Beside the open section on a wide screen; the whole page on a narrow one,
/// where [chevrons] says each row opens a page of its own.
class SettingsSectionNav extends StatelessWidget {
  final SettingsSection? selected;
  final ValueChanged<SettingsSection> onSelected;
  final List<SettingsLink> links;
  final bool chevrons;

  const SettingsSectionNav({
    super.key,
    required this.selected,
    required this.onSelected,
    this.links = const [],
    this.chevrons = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in SettingsGroup.values) ...[
          _GroupLabel(group.label),
          for (final section in SettingsSection.values.where((s) => s.group == group))
            _NavRow(
              key: Key('settings-nav-${section.slug}'),
              icon: section.icon,
              label: section.label,
              selected: section == selected,
              trailing: chevrons ? LucideIcons.chevronRight : null,
              onTap: () => onSelected(section),
            ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (links.isNotEmpty) ...[
          const _GroupLabel('Catalogues'),
          for (final link in links)
            _NavRow(
              icon: link.icon,
              label: link.label,
              selected: false,
              trailing: LucideIcons.externalLink,
              onTap: link.onTap,
            ),
        ],
      ],
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  const _GroupLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xs),
      child: Semantics(header: true, child: Text(text, style: context.text.overline)),
    );
  }
}

class _NavRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final IconData? trailing;
  final VoidCallback onTap;

  const _NavRow({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hue = selected ? colors.accent : colors.textSecondary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.selected : Colors.transparent,
        borderRadius: AppRadius.buttonAll,
        child: InkWell(
          borderRadius: AppRadius.buttonAll,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppDimensions.minControlHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Row(
                children: [
                  Icon(icon, size: AppDimensions.iconSm, color: hue),
                  const SizedBox(width: AppSpacing.smPlus),
                  Expanded(
                    child: Text(
                      label,
                      style: context.text.body.copyWith(
                        color: selected ? colors.textPrimary : colors.textBody,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Icon(trailing, size: AppDimensions.iconXs, color: colors.textMuted),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
