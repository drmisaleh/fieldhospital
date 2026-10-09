import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../../../../../data/models/patient.dart';
import '../../../../../data/models/stump_observation.dart';
import '../../../../../data/models/stump_pathway.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../controllers/patient_controller.dart';
import 'pathway_chart_scaffold.dart';

/// The stump shrinkage curve, with the phantom pain score beneath it.
///
/// A socket is cast when the limb stops shrinking, so the shape of this line
/// is the thing that decides when a patient is ready for one. Measurements
/// taken at different distances from the scar are not comparable, so the
/// chart says which distance it is plotting.
class StumpMeasurementChartWidget extends StatefulWidget {
  final Patient patient;
  final PatientController patientCtrl;

  const StumpMeasurementChartWidget({
    super.key,
    required this.patient,
    required this.patientCtrl,
  });

  @override
  State<StumpMeasurementChartWidget> createState() =>
      _StumpMeasurementChartWidgetState();
}

class _StumpMeasurementChartWidgetState
    extends State<StumpMeasurementChartWidget> {
  final DatabaseService _db = Get.find<DatabaseService>();

  String? _boundPathwayId;
  StreamSubscription<List<StumpObservation>>? _sub;
  List<StumpObservation> _observations = const [];
  Worker? _pathwayWorker;

  @override
  void initState() {
    super.initState();
    _rebind();
    _pathwayWorker =
        ever(widget.patientCtrl.openStumpPathways, (_) => _rebind());
  }

  @override
  void dispose() {
    _pathwayWorker?.dispose();
    _sub?.cancel();
    super.dispose();
  }

  StumpPathway? _pathway() {
    final open = widget.patientCtrl.openStumpPathwaysFor(widget.patient.id);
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
    _sub = LiveSubscription('Stump observations', () => _db.getStumpObservationsStream(pathwayId), (rows) {
      if (mounted) setState(() => _observations = rows);
    });
  }

  @override
  Widget build(BuildContext context) {
    final pathway = _pathway();
    final measured = _observations
        .where((o) => o.circumferenceCm != null)
        .toList()
      ..sort((a, b) => a.observedAt.compareTo(b.observedAt));

    if (pathway == null || measured.isEmpty) {
      return const PathwayChartFrame(
        title: 'Stump measurements',
        child: PathwayChartEmpty(
          'No stump measurements recorded yet. They are entered on the Stump '
          'Revision tab.',
        ),
      );
    }

    final values = measured.map((o) => o.circumferenceCm!).toList();
    final lo = values.reduce((a, b) => a < b ? a : b);
    final hi = values.reduce((a, b) => a > b ? a : b);
    final distances = measured
        .map((o) => o.measuredAtCmFromScar)
        .whereType<double>()
        .toSet();

    final pain = _observations
        .where((o) => o.phantomPainScore != null)
        .toList()
      ..sort((a, b) => a.observedAt.compareTo(b.observedAt));

    return PathwayChartFrame(
      title: 'Stump measurements',
      subtitle: pathway.label +
          (distances.length == 1
              ? ' · measured ${distances.first.toStringAsFixed(0)} cm from the scar'
              : distances.length > 1
                  ? ' · measured at more than one distance, so the trend is '
                      'not comparable'
                  : ''),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PathwaySeriesChart(
            yLabel: 'CIRCUMFERENCE (CM)',
            minY: (lo - 2).clamp(0, 200),
            maxY: hi + 2,
            points: [
              for (final o in measured)
                PathwayPoint(o.observedAt, o.circumferenceCm!,
                    const Color(0xFF7C3AED)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Shrunk ${(hi - values.last).toStringAsFixed(1)} cm since the '
            'widest reading on ${DateFormat('d MMM').format(measured.first.observedAt)}.',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          if (pain.isNotEmpty) ...[
            const SizedBox(height: 22),
            PathwaySeriesChart(
              yLabel: 'PHANTOM PAIN (0-10)',
              minY: 0,
              maxY: 10,
              points: [
                for (final o in pain)
                  PathwayPoint(o.observedAt, o.phantomPainScore!.toDouble(),
                      o.phantomPainScore! >= 7
                          ? const Color(0xFFEF4444)
                          : const Color(0xFFF59E0B)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
