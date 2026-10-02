import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/routes/app_links.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/mhpss_catalog.dart';
import '../../../../../data/models/mhpss_episode.dart';
import '../../../../../data/models/mhpss_session.dart';
import '../../../../../data/models/patient.dart';
import '../../controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// Psychological first aid, in the ER.
///
/// Deliberately not an episode manager. The resus bay is where somebody is
/// told their child has died, where a survivor of sexual violence arrives at
/// two in the morning, and where a mass casualty leaves forty people sitting
/// in a corridor. What is needed there is Look, Listen, Link — comfort, basic
/// needs, who is with them, and whether they are safe — recorded in under a
/// minute by whoever is standing there.
///
/// There is no narrative field on this surface, and there never will be. A
/// free-text box in a corridor, on a shared tablet, with a relative reading
/// over a shoulder, is the worst possible place to write down what somebody
/// just disclosed. The counsellor writes that later, behind the seal.
class ErMhpssSection extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  const ErMhpssSection({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = true,
  });

  @override
  State<ErMhpssSection> createState() => _ErMhpssSectionState();
}

class _ErMhpssSectionState extends State<ErMhpssSection> {
  MhpssDistressLevel _distress = MhpssDistressLevel.distressed;
  MhpssRiskLevel _risk = MhpssRiskLevel.notAssessed;
  final Set<String> _riskDomains = {};
  final Set<String> _pfaActions = {};
  bool _saving = false;

  Color get _accent => ClinicalModule.mhpss.definition.accent;

  /// The contact needs an episode to hang off. In the ER there usually is
  /// not one yet, so this opens it — a first-aid contact that could not be
  /// recorded until somebody opened a case file would not be recorded.
  Future<void> _record() async {
    if (_risk == MhpssRiskLevel.notAssessed) {
      AppToast.snackbar('Answer the risk question',
          'Whether this person is safe is the one thing that has to be '
          'recorded, even here.');
      return;
    }
    setState(() => _saving = true);
    try {
      final ctrl = Get.find<PatientController>();
      final now = DateTime.now();
      final open = ctrl.openMhpssEpisodesFor(widget.patient.id);
      final episodeId = open.isNotEmpty
          ? open.first.id
          : await ctrl.patientRepo.addMhpssEpisode(MhpssEpisode(
              id: '',
              patientId: widget.patient.id,
              status: MhpssStatus.engaged,
              entryRoute: MhpssEntryRoute.outreachAfterIncident,
              openedEncounterId: widget.encounter.id,
              riskLevel: _risk,
              riskDomains: _riskDomains.toList(),
              createdAt: now,
            ));

      // recordMhpssContact rather than addMhpssSession: one write path for
      // contacts, so the atomic open-plus-sealed route is the only route and
      // cannot drift from this one. No note is passed here, and none ever
      // will be from this surface.
      await ctrl.patientRepo.recordMhpssContact(
        contact: MhpssSession(
          id: '',
          episodeId: episodeId,
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          contactAt: now,
          contactType: MhpssContactType.psychologicalFirstAid,
          distressLevel: _distress,
          riskLevel: _risk,
          riskDomains: _riskDomains.toList(),
          pfaActions: _pfaActions.toList(),
          createdAt: now,
        ),
      );

      // An existing episode may have been opened at a calmer moment. If this
      // contact found a higher risk, the episode has to carry it — the
      // treating team reads the episode, not the contact log.
      if (open.isNotEmpty && _risk.severity > open.first.riskLevel.severity) {
        await ctrl.patientRepo.updateMhpssEpisode(
          open.first.copyWith(riskLevel: _risk, riskDomains: _riskDomains.toList()),
        );
      }

      if (!mounted) return;
      AppToast.snackbar('Psychological first aid recorded',
          _risk.isActionable
              ? 'The risk is on the chart. Ask the counsellor to come.'
              : 'Recorded on this visit.');
      setState(() {
        _pfaActions.clear();
        _saving = false;
      });
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _openFullTab() {
    context.go(AppLinks.encounter(widget.encounter.id, tab: EncounterTab.mhpss));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(ClinicalModule.mhpss.definition.icon, size: 18, color: _accent),
              const SizedBox(width: 8),
              Text('Psychological first aid',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: _accent)),
              const Spacer(),
              TextButton.icon(
                onPressed: _openFullTab,
                icon: const Icon(LucideIcons.arrowUpRight, size: 15),
                label: const Text('Full record'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Look, listen, link. Nothing typed here is confidential — the '
            'counsellor records what was said separately.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 14),

          const _Label('How does this person seem?'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final d in MhpssDistressLevel.values)
                ChoiceChip(
                  label: Text(d.displayName,
                      style: const TextStyle(fontSize: 12)),
                  selected: _distress == d,
                  color: AppChip.fill(context, selected: _accent.withValues(alpha: 0.18)),
                  onSelected: widget.canEdit
                      ? (_) => setState(() => _distress = d)
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 14),

          // The one question this section exists to force. Everything above
          // it is context; this is the part that reaches the night nurse.
          const _Label('Are they safe?'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final r in MhpssRiskLevel.values)
                if (r != MhpssRiskLevel.notAssessed)
                  ChoiceChip(
                    label:
                        Text(r.displayName, style: const TextStyle(fontSize: 12)),
                    selected: _risk == r,
                    color: AppChip.fill(context, selected: (r.isActionable
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF10B981))
                        .withValues(alpha: 0.18)),
                    onSelected: widget.canEdit
                        ? (_) => setState(() => _risk = r)
                        : null,
                  ),
            ],
          ),
          if (_risk.isActionable) ...[
            const SizedBox(height: 10),
            const _Label('What is the concern?'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in MhpssCatalog.riskDomains.entries)
                  FilterChip(
                    label: Text(e.value, style: const TextStyle(fontSize: 12)),
                    selected: _riskDomains.contains(e.key),
                    color: AppChip.fill(context, selected: const Color(0xFFDC2626).withValues(alpha: 0.18)),
                    onSelected: widget.canEdit
                        ? (on) => setState(() => on
                            ? _riskDomains.add(e.key)
                            : _riskDomains.remove(e.key))
                        : null,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),

          const _Label('What was done?'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in MhpssCatalog.pfaActions.entries)
                FilterChip(
                  label: Text(e.value, style: const TextStyle(fontSize: 12)),
                  selected: _pfaActions.contains(e.key),
                  color: AppChip.fill(context, selected: _accent.withValues(alpha: 0.18)),
                  onSelected: widget.canEdit
                      ? (on) => setState(() =>
                          on ? _pfaActions.add(e.key) : _pfaActions.remove(e.key))
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: widget.canEdit && !_saving ? _record : null,
              icon: const Icon(LucideIcons.check, size: 16),
              label: Text(_saving ? 'Recording…' : 'Record'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text.toUpperCase(),
            style: const TextStyle(
                fontSize: 9,
                color: Colors.grey,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w600)),
      );
}
