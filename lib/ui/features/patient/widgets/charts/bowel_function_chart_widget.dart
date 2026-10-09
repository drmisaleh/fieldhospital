import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../../../../../data/models/patient.dart';
import '../../../../../data/models/stoma_observation.dart';
import '../../../../../data/models/stoma_pathway.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../controllers/patient_controller.dart';
import 'pathway_chart_scaffold.dart';

/// Return of bowel function after a stoma: when flatus and stool first came,
/// and the daily output since.
///
/// The two firsts are the question a takedown decision actually turns on, and
/// they are easy to lose in a table of shift-by-shift rows.
class BowelFunctionChartWidget extends StatefulWidget {
  final Patient patient;
  final PatientController patientCtrl;

  const BowelFunctionChartWidget({
    super.key,
    required this.patient,
    required this.patientCtrl,
  });

  @override
  State<BowelFunctionChartWidget> createState() =>
      _BowelFunctionChartWidgetState();
}

class _BowelFunctionChartWidgetState extends State<BowelFunctionChartWidget> {
  final DatabaseService _db = Get.find<DatabaseService>();

  String? _boundPathwayId;
  StreamSubscription<List<StomaObservation>>? _sub;
  List<StomaObservation> _observations = const [];
  Worker? _pathwayWorker;

  static final _dateTime = DateFormat('d MMM, HH:mm');

  @override
  void initState() {
    super.initState();
    _rebind();
    _pathwayWorker =
        ever(widget.patientCtrl.openStomaPathways, (_) => _rebind());
  }

  @override
  void dispose() {
    _pathwayWorker?.dispose();
    _sub?.cancel();
    super.dispose();
  }

  StomaPathway? _pathway() {
    final open = widget.patientCtrl.openStomaPathwaysFor(widget.patient.id);
    return open.isEmpty ? null : open.first;
  }

  void _rebind() {
    final pathwayId = _pathway()?.id;
    if (_boundPathwayId == pathwayId) return;
    _boundPathwayId = pathwayId;
    _sub?.cancel();
    _sub = null;
    if (pathwayId == null) {
      setState(() => _observations = const []);
      return;
    }
    _sub = LiveSubscription('Stoma observations', () => _db.getStomaObservationsStream(pathwayId), (rows) {
      if (mounted) setState(() => _observations = rows);
    });
  }

  @override
  Widget build(BuildContext context) {
    final pathway = _pathway();
    if (pathway == null || _observations.isEmpty) {
      return const PathwayChartFrame(
        title: 'Bowel function',
        child: PathwayChartEmpty(
          'No stoma observations recorded yet. They are entered on the Stoma '
          'Closure tab.',
        ),
      );
    }

    final sorted = [..._observations]
      ..sort((a, b) => a.observedAt.compareTo(b.observedAt));
    final firstFlatus = _firstWhere(sorted, (o) => o.flatusPassed == true);
    final firstStool = _firstWhere(sorted, (o) => o.stoolPassed == true);
    final outputs = sorted.where((o) => o.outputMl != null).toList();

    final maxOutput = outputs.isEmpty
        ? 500.0
        : outputs
            .map((o) => o.outputMl!.toDouble())
            .reduce((a, b) => a > b ? a : b);

    return PathwayChartFrame(
      title: 'Bowel function',
      subtitle: 'Since the stoma was formed on '
          '${DateFormat('d MMM yyyy').format(pathway.creationDate)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 24,
            runSpacing: 8,
            children: [
              _milestone('First flatus', firstFlatus?.observedAt,
                  pathway.creationDate),
              _milestone('First stool', firstStool?.observedAt,
                  pathway.creationDate),
            ],
          ),
          const SizedBox(height: 20),
          if (outputs.isEmpty)
            const PathwayChartEmpty('No output volumes recorded yet.')
          else
            PathwaySeriesChart(
              yLabel: 'OUTPUT (ML)',
              minY: 0,
              maxY: (maxOutput * 1.2).clamp(100, 4000),
              points: [
                for (final o in outputs)
                  PathwayPoint(o.observedAt, o.outputMl!.toDouble(),
                      const Color(0xFF0891B2)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _milestone(String label, DateTime? at, DateTime from) {
    final days = at == null
        ? null
        : DateTime(at.year, at.month, at.day)
            .difference(DateTime(from.year, from.month, from.day))
            .inDays;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.toUpperCase(),
            style: const TextStyle(
                fontSize: 10,
                color: Colors.grey,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(
          at == null ? 'Not yet' : 'Day $days · ${_dateTime.format(at)}',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: at == null ? Colors.grey : const Color(0xFF10B981),
          ),
        ),
      ],
    );
  }

  static StomaObservation? _firstWhere(
      List<StomaObservation> list, bool Function(StomaObservation) test) {
    for (final o in list) {
      if (test(o)) return o;
    }
    return null;
  }
}
