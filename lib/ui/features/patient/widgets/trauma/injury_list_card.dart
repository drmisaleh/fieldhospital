import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/mci_intake.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import 'injury_save.dart';

/// A visit's injuries: one line each, and an Edit button that opens the
/// injury map and saves the list as records (injuries, 20261231600000).
///
/// The one injury list on the ER trauma card and the admission's Trauma
/// tab, where it also shows, read-only, what was found in the ER visit the
/// patient was admitted from.
class InjuryListCard extends StatefulWidget {
  final ClinicalService encounter;

  /// Whether the viewer may write on this chart at all. A closed visit, or
  /// a viewer without record_vitals or enter_progress_note, reads it only.
  final bool canEdit;

  /// The heading before the count, e.g. "Injuries found in the ER".
  final String title;

  /// Shown under the list, inside the card (the ER's trauma orders).
  final Widget? footer;

  const InjuryListCard({
    super.key,
    required this.encounter,
    this.canEdit = true,
    this.title = 'Injuries',
    this.footer,
  });

  @override
  State<InjuryListCard> createState() => _InjuryListCardState();
}

class _InjuryListCardState extends State<InjuryListCard> {
  late List<AnatomicalInjury> _injuries;

  bool get _mayEdit {
    if (!widget.canEdit || widget.encounter.isClosed) return false;
    if (!Get.isRegistered<AuthController>()) return false;
    final auth = Get.find<AuthController>();
    return auth.can(AppPermissions.recordVitals) ||
        auth.can(AppPermissions.enterProgressNote);
  }

  @override
  void initState() {
    super.initState();
    _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
  }

  @override
  void didUpdateWidget(covariant InjuryListCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The encounter row carries the list kept from the injury rows; a
    // change made elsewhere arrives with it.
    if (oldWidget.encounter.id != widget.encounter.id ||
        oldWidget.encounter.anatomicalInjuries !=
            widget.encounter.anatomicalInjuries) {
      _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
    }
  }

  Future<void> _edit() async {
    final saved = await editEncounterInjuries(
      context,
      encounterId: widget.encounter.id,
      injuries: _injuries,
    );
    if (saved != null && mounted) {
      setState(() => _injuries = saved);
      AppToast.success('Injuries saved', '${saved.length} on the chart');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final footer = widget.footer;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            title: '${widget.title} (${_injuries.length})',
            subtitle: _injuries.isEmpty
                ? 'None recorded on this visit.'
                : 'Where the patient is injured, and what was found',
            icon: LucideIcons.crosshair,
            color: colors.dangerStrong,
            tintTitle: false,
          ),
          if (_injuries.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xsPlus,
              runSpacing: AppSpacing.xsPlus,
              children: [
                for (final inj in _injuries)
                  AppBadge(
                    label: inj.label,
                    color: colors.dangerStrong,
                    icon: LucideIcons.triangleAlert,
                  ),
              ],
            ),
          ],
          if (_mayEdit) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: ValueKey('injury-list-edit-${widget.encounter.id}'),
                onPressed: _edit,
                icon: const Icon(
                  LucideIcons.crosshair,
                  size: AppDimensions.iconSm,
                ),
                label: const Text('Edit injuries'),
              ),
            ),
          ],
          if (footer != null) ...[
            const SizedBox(height: AppSpacing.md),
            footer,
          ],
        ],
      ),
    );
  }
}
