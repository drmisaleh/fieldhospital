import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

import '../../../../../data/models/labour_record.dart';
import '../../../../../data/models/partograph.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../controllers/patient_controller.dart';
import 'pathway_chart_scaffold.dart';

/// Fetal heart rate against time, banded against the partograph's own limits.
///
/// The partograph in the Maternity tab already tabulates these readings. What
/// this adds is the shape of the trend and, more usefully on a busy ward, how
/// long it has been since the last one - readings are due every 30 minutes
/// and a gap is the thing nobody notices in a table.
class FetalHeartRateChartWidget extends StatefulWidget {
  final Patient patient;
  final PatientController patientCtrl;

  const FetalHeartRateChartWidget({
    super.key,
    required this.patient,
    required this.patientCtrl,
  });

  @override
  State<FetalHeartRateChartWidget> createState() =>
      _FetalHeartRateChartWidgetState();
}

class _FetalHeartRateChartWidgetState extends State<FetalHeartRateChartWidget> {
  final DatabaseService _db = Get.find<DatabaseService>();

  // Memoised behind an id guard and bound from a worker: a stream built in
  // build() is cancelled and reopened on every repaint.
  String? _boundLabourId;
  StreamSubscription<List<PartographObservation>>? _sub;
  List<PartographObservation> _observations = const [];
  Worker? _labourWorker;

  static final _dateTime = DateFormat('d MMM, HH:mm');

  @override
  void initState() {
    super.initState();
    _rebind();
    _labourWorker = ever(widget.patientCtrl.openLabours, (_) => _rebind());
  }

  @override
  void dispose() {
    _labourWorker?.dispose();
    _sub?.cancel();
    super.dispose();
  }

  LabourRecord? _labour() {
    for (final l in widget.patientCtrl.openLabours) {
      if (l.patientId == widget.patient.id) return l;
    }
    return null;
  }

  void _rebind() {
    final labourId = _labour()?.id;
    if (_boundLabourId == labourId) return;
    _boundLabourId = labourId;
    _sub?.cancel();
    _sub = null;
    if (labourId == null) {
      setState(() => _observations = const []);
      return;
    }
    _sub = LiveSubscription('Partograph', () => _db.getPartographObservationsStream(labourId), (rows) {
      if (mounted) setState(() => _observations = rows);
    });
  }

  @override
  Widget build(BuildContext context) {
    final readings = _observations
        .where((o) => o.fetalHeartRate != null)
        .toList()
      ..sort((a, b) => a.observedAt.compareTo(b.observedAt));

    if (readings.isEmpty) {
      return const PathwayChartFrame(
        title: 'Fetal heart rate',
        child: PathwayChartEmpty(
          'No fetal heart readings for an open labour. They are recorded on '
          'the partograph in the Maternity tab.',
        ),
      );
    }

    final last = readings.last;
    final since = DateTime.now().difference(last.observedAt);
    final overdue = since > Partograph.fetalHeartInterval;

    return PathwayChartFrame(
      title: 'Fetal heart rate',
      subtitle: 'Normal ${Partograph.fhrNormalLow}-${Partograph.fhrNormalHigh}'
          '/min, due every ${Partograph.fetalHeartInterval.inMinutes} minutes',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PathwaySeriesChart(
            yLabel: 'BEATS PER MINUTE',
            minY: 80,
            maxY: 200,
            bandLow: Partograph.fhrNormalLow.toDouble(),
            bandHigh: Partograph.fhrNormalHigh.toDouble(),
            points: [
              for (final o in readings)
                PathwayPoint(
                  o.observedAt,
                  o.fetalHeartRate!.toDouble(),
                  _colourFor(o.fetalHeartRate!),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            overdue
                ? 'Last reading ${_dateTime.format(last.observedAt)} - '
                    '${since.inMinutes} minutes ago, which is overdue.'
                : 'Last reading ${_dateTime.format(last.observedAt)}, '
                    '${since.inMinutes} minutes ago.',
            style: TextStyle(
              fontSize: 12,
              fontWeight: overdue ? FontWeight.bold : FontWeight.normal,
              color: overdue ? const Color(0xFFF59E0B) : Colors.grey,
            ),
          ),
        ],
      ),
    );
  }

  static Color _colourFor(int rate) {
    if (rate <= Partograph.fhrCriticalLow ||
        rate >= Partograph.fhrCriticalHigh) {
      return const Color(0xFFEF4444);
    }
    if (rate < Partograph.fhrNormalLow || rate > Partograph.fhrNormalHigh) {
      return const Color(0xFFF59E0B);
    }
    return const Color(0xFF10B981);
  }
}
