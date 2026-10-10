import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/mci_intake.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../mci/widgets/anatomical_injury_selector.dart';
import 'trauma/injury_save.dart';
import 'trauma/primary_survey_card.dart';

/// The Trauma module's chart tab: the serial `<C>ABCDE` primary surveys
/// (shared with the ER and the casualty's resuscitation tab) and the injury
/// map.
///
/// It held a "trauma checklist" of ticks once (FAST, binder, chest tube,
/// tetanus, TXA, return to theatre) that were never saved. The binder and
/// eFAST are survey findings now; the drugs and the operation are orders.
class TraumaTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const TraumaTab({
    super.key,
    required this.patient,
    required this.encounter,
  });

  @override
  State<TraumaTab> createState() => _TraumaTabState();
}

class _TraumaTabState extends State<TraumaTab> {
  late List<AnatomicalInjury> _injuries;
  bool _saving = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
  }

  @override
  void didUpdateWidget(covariant TraumaTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id ||
        (!_dirty &&
            widget.encounter.anatomicalInjuries != null &&
            widget.encounter.anatomicalInjuries!.length != _injuries.length)) {
      setState(() {
        _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
        _dirty = false;
      });
    }
  }

  Future<void> _saveInjuries() async {
    if (!Get.isRegistered<DatabaseService>()) return;
    setState(() => _saving = true);
    try {
      final saved = await saveEncounterInjuries(
        context,
        encounterId: widget.encounter.id,
        injuries: _injuries,
      );
      if (saved != null && mounted) {
        setState(() {
          _injuries = saved;
          _dirty = false;
        });
      }
    } catch (e) {
      if (mounted) AppToast.error('Could not save the injuries', '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PrimarySurveyCard(encounter: widget.encounter),
          const SizedBox(height: AppSpacing.lg),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSectionHeader(
                  title: 'Injuries (${_injuries.length})',
                  icon: LucideIcons.crosshair,
                  color: colors.dangerStrong,
                  tintTitle: false,
                ),
                if (_dirty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(
                      key: const ValueKey('trauma-save-btn'),
                      icon: const Icon(LucideIcons.save,
                          size: AppDimensions.iconSm),
                      label: Text(_saving ? 'Saving…' : 'Save changes'),
                      // A closed visit is read-only.
                      onPressed: _saving || widget.encounter.isClosed
                          ? null
                          : _saveInjuries,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                AnatomicalInjurySelector(
                  initialInjuries: _injuries,
                  onChanged: (updated) {
                    setState(() {
                      _injuries = updated;
                      _dirty = true;
                    });
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
