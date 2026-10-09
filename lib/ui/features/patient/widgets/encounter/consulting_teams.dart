import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../app/routes/app_links.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_action_step.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/service_line.dart';
import '../../../../design_system/design_system.dart';
import '../../controllers/patient_controller.dart';

/// Whether [consult] still has a team working on it: not done, not
/// withdrawn.
bool isOpenConsult(ConsultationActionOrder consult) =>
    !actionStanding(consult).isClosed;

String _status(String status) {
  final words = status.replaceAll('_', ' ').trim();
  return words.isEmpty
      ? ''
      : '${words[0].toUpperCase()}${words.substring(1).toLowerCase()}';
}

/// The teams consulting on a chart, beside the team that owns it.
///
/// One owning service line per encounter: the team the patient is under,
/// on the census and routed to its wards. Any number consulting: every
/// consultation ordered on this visit and not yet done or withdrawn - a
/// hospital team ("Orthopaedics") or a specialty ("Cardiology"). The
/// consults are the record of who was asked and how far they have got, so
/// the chip reads them rather than keeping a list of its own.
class ConsultingTeams extends StatefulWidget {
  final ClinicalService encounter;

  const ConsultingTeams({super.key, required this.encounter});

  @override
  State<ConsultingTeams> createState() => _ConsultingTeamsState();
}

class _ConsultingTeamsState extends State<ConsultingTeams> {
  StreamSubscription<List<ClinicalAction>>? _sub;
  List<ConsultationActionOrder> _open = const [];

  // Subscribed once per encounter, never from build (.agents/AGENTS.md).
  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant ConsultingTeams oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id) _subscribe();
  }

  void _subscribe() {
    _sub?.cancel();
    _open = const [];
    if (!Get.isRegistered<PatientController>()) return;
    _sub = LiveSubscription('Orders', () => Get.find<PatientController>()
        .getActionsForEncounterStream(widget.encounter.id), (actions) {
      if (!mounted) return;
      setState(() => _open = [
            for (final a in actions)
              if (a is ConsultationActionOrder && isOpenConsult(a)) a,
          ]..sort((a, b) => a.createdAt.compareTo(b.createdAt)));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_open.isEmpty) return const SizedBox.shrink();
    final ctrl = Get.find<PatientController>();
    return Wrap(
      spacing: AppSpacing.xsPlus,
      runSpacing: AppSpacing.xs,
      children: [
        for (final c in _open)
          Tooltip(
            key: ValueKey('consulting-${c.id}'),
            message: c.reason.isEmpty
                ? 'Consult requested by ${c.requestedBy}'
                : '${c.reason} - requested by ${c.requestedBy}',
            child: AppBadge(
              label: 'Consult: ${ConsultSpecialty.labelFor(c.specialty)} · '
                  '${_status(c.status)}',
              color: _lineFor(ctrl, c)?.displayColor ??
                  context.colors.textMuted,
              icon: LucideIcons.messagesSquare,
              outlined: true,
            ),
          ),
      ],
    );
  }

  static ServiceLine? _lineFor(
      PatientController ctrl, ConsultationActionOrder c) {
    final code = ConsultSpecialty.lineCodeOf(c.specialty);
    if (code == null) return null;
    return ctrl.serviceLines
        .firstWhereOrNull((l) => l.code.trim().toLowerCase() == code);
  }
}

/// The consults a service line has been asked for: patients on other teams
/// it is to see. Shown with the line's census, so a team filtering to its
/// own patients does not lose sight of the ones it was called to.
class LineConsults extends StatefulWidget {
  final ServiceLine line;

  const LineConsults({super.key, required this.line});

  @override
  State<LineConsults> createState() => _LineConsultsState();
}

class _LineConsultsState extends State<LineConsults> {
  StreamSubscription<List<ConsultationActionOrder>>? _sub;
  List<ConsultationActionOrder> _open = const [];

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(covariant LineConsults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line.code != widget.line.code) _subscribe();
  }

  void _subscribe() {
    _sub?.cancel();
    _open = const [];
    if (!Get.isRegistered<PatientController>()) return;
    final wire =
        ConsultSpecialty.forLine(widget.line.code, widget.line.name).wire;
    _sub = LiveSubscription('Referrals', () => Get.find<PatientController>()
        .patientRepo
        .getDisciplineReferralsStream(wire), (consults) {
      if (!mounted) return;
      setState(() => _open = consults.where(isOpenConsult).toList());
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_open.isEmpty) return const SizedBox.shrink();
    final ctrl = Get.find<PatientController>();
    final accent = widget.line.displayColor ?? context.colors.accent;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: AppCard(
        key: ValueKey('line-consults-${widget.line.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSectionHeader(
              title: 'Consults asked of ${widget.line.name}',
              icon: LucideIcons.messagesSquare,
              color: accent,
              trailing: Text('${_open.length}', style: context.text.caption),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final c in _open)
              InkWell(
                key: ValueKey('line-consult-${c.id}'),
                borderRadius: AppRadius.cardAll,
                onTap: c.encounterId.isEmpty
                    ? null
                    : () => context.go(AppLinks.encounter(c.encounterId)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ctrl.patients
                                      .firstWhereOrNull(
                                          (p) => p.id == c.patientId)
                                      ?.name ??
                                  'Unknown patient',
                              style: context.text.cardTitle,
                            ),
                            Text(
                              [
                                if (c.reason.isNotEmpty) c.reason,
                                'requested by ${c.requestedBy}',
                              ].join(' · '),
                              style: context.text.caption,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      AppBadge(label: _status(c.status), color: accent),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
