import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/burn_tbsa.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/mci_intake.dart';
import '../../common/widgets/app_toast.dart';
import 'trauma/injury_save.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../mci/widgets/detailed_injury_map.dart';

/// The burns module's chart tab: the body map, the burn's extent, and what
/// that means for fluid.
///
/// The same map the MCI flow uses. Burns are not a mass-casualty-only
/// problem — a scald on a ward patient needs the same chart — so this is
/// its home outside the incident.
class BurnsTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const BurnsTab({
    super.key,
    required this.patient,
    required this.encounter,
  });

  @override
  State<BurnsTab> createState() => _BurnsTabState();
}

class _BurnsTabState extends State<BurnsTab> {
  late List<AnatomicalInjury> _injuries;
  bool _saving = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
  }

  @override
  void didUpdateWidget(covariant BurnsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different chart, or the record changed under us while nothing here
    // was edited.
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

  Future<void> _save() async {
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
      if (mounted) AppToast.error('Could not save the burns', '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final band = MciAgeBand.forAge(widget.patient.age);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.flame, color: Color(0xFFEA580C)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Burns & Injury Map',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              if (_dirty)
                ElevatedButton.icon(
                  key: const ValueKey('burns-save'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEA580C),
                    foregroundColor: Colors.white,
                  ),
                  icon: _saving
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(LucideIcons.save, size: 16),
                  label: const Text('Save'),
                  // A closed visit is read-only.
                  onPressed: _saving || widget.encounter.isClosed ? null : _save,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            BurnTbsa.appliesTo(band)
                ? 'Shade burns to record their extent; the %TBSA carries into '
                    'a fluid order.'
                : 'Shade burns to record their extent. A TBSA is not '
                    'estimated for ${band.displayName.toLowerCase()} — the '
                    'Rule of Nines assumes adult proportions.',
            style: TextStyle(fontSize: 12, color: Colors.blueGrey.shade600),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: DetailedInjuryMap(
              initialInjuries: _injuries,
              ageBand: band,
              onChanged: (list) => setState(() {
                _injuries = list;
                _dirty = true;
              }),
            ),
          ),
        ],
      ),
    );
  }
}
