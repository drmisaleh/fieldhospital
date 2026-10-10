import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/anatomical_injury_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../trauma/injury_save.dart';
import '../trauma/primary_survey_card.dart';

/// The ER Trauma section: the `<C>ABCDE` primary surveys (recorded, timed,
/// repeatable) and where the patient is injured.
class ErTraumaSection extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  const ErTraumaSection({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = true,
  });

  @override
  State<ErTraumaSection> createState() => _ErTraumaSectionState();
}

class _ErTraumaSectionState extends State<ErTraumaSection> {
  late List<AnatomicalInjury> _injuries;
  bool _isSavingInjuries = false;
  bool _showInjurySelector = true;
  bool _isDirty = false;

  @override
  void initState() {
    super.initState();
    _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
  }

  @override
  void didUpdateWidget(covariant ErTraumaSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id) {
      setState(() {
        _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
        _isDirty = false;
      });
    }
  }

  Future<void> _saveInjuries() async {
    if (!Get.isRegistered<DatabaseService>()) return;
    setState(() => _isSavingInjuries = true);
    try {
      final saved = await saveEncounterInjuries(
        context,
        encounterId: widget.encounter.id,
        injuries: _injuries,
      );
      if (saved != null && mounted) {
        setState(() {
          _injuries = saved;
          _isDirty = false;
        });
        AppToast.success(
          'Injuries saved',
          '${saved.length} injuries on the chart',
        );
      }
    } catch (e) {
      if (mounted) AppToast.error('Could not save the injuries', '$e');
    } finally {
      if (mounted) setState(() => _isSavingInjuries = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PrimarySurveyCard(
          encounter: widget.encounter,
          canEdit: widget.canEdit,
        ),
        const SizedBox(height: AppSpacing.lg),
        AppCard(
          key: const Key('er-trauma-injuries'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSectionHeader(
                title: 'Injuries (${_injuries.length})',
                subtitle: 'Where the patient is injured, and what was found',
                icon: LucideIcons.crosshair,
                color: colors.dangerStrong,
                tintTitle: false,
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_isDirty && widget.canEdit)
                    FilledButton.icon(
                      key: const Key('er-trauma-save-injuries'),
                      onPressed: _isSavingInjuries ? null : _saveInjuries,
                      icon: const Icon(LucideIcons.save,
                          size: AppDimensions.iconSm),
                      label: Text(
                          _isSavingInjuries ? 'Saving…' : 'Save injuries'),
                    ),
                  TextButton.icon(
                    onPressed: () => setState(
                        () => _showInjurySelector = !_showInjurySelector),
                    icon: Icon(
                      _showInjurySelector
                          ? LucideIcons.chevronUp
                          : LucideIcons.chevronDown,
                      size: AppDimensions.iconSm,
                    ),
                    label: Text(_showInjurySelector ? 'Hide map' : 'Show map'),
                  ),
                ],
              ),
              if (_showInjurySelector) ...[
                const SizedBox(height: AppSpacing.sm),
                AnatomicalInjurySelector(
                  initialInjuries: _injuries,
                  onChanged: (updated) {
                    setState(() {
                      _injuries = updated;
                      _isDirty = true;
                    });
                  },
                ),
              ] else if (_injuries.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xsPlus,
                  runSpacing: AppSpacing.xsPlus,
                  children: [
                    for (final inj in _injuries)
                      AppBadge(
                        label: '${inj.bodyRegion}: ${inj.finding}',
                        color: colors.dangerStrong,
                        icon: LucideIcons.triangleAlert,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
