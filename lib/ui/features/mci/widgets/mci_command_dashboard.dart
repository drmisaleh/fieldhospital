import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../../data/models/blood_unit.dart';
import '../../bloodbank/controllers/blood_bank_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../../../data/models/er_board.dart';
import '../../../../data/models/er_room.dart';
import '../controllers/mci_controller.dart';
import 'mci_theme.dart';
import 'declare_mci_dialog.dart';

class MciCommandDashboard extends StatefulWidget {
  final VoidCallback? onSwitchToIntake;

  const MciCommandDashboard({super.key, this.onSwitchToIntake});

  @override
  State<MciCommandDashboard> createState() => _MciCommandDashboardState();
}

class _MciCommandDashboardState extends State<MciCommandDashboard> {
  bool _isWallboardMode = false;

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<MciController>()) {
      return const Center(child: Text('MCI Controller not initialized'));
    }

    final mciCtrl = Get.find<MciController>();
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : null;
    final bloodCtrl = Get.isRegistered<BloodBankController>()
        ? Get.find<BloodBankController>()
        : null;

    return Obx(() {
      final incident = mciCtrl.liveIncident.value;
      final total = mciCtrl.totalCasualties;
      final red = mciCtrl.redCount;
      final yellow = mciCtrl.yellowCount;
      final green = mciCtrl.greenCount;
      final blue = mciCtrl.blueCount;
      final black = mciCtrl.blackCount;

      // Blood Bank O-Neg uncrossmatched reserve. Not known when the blood
      // bank is not open on this device: it used to read 3, a made-up
      // figure that sounded the alarm.
      final int? oNegCount = bloodCtrl?.units
          .where((u) =>
              u.abo == AboGroup.o &&
              u.rh == RhD.negative &&
              u.status == BloodUnitStatus.available)
          .length;

      final isBloodAlarm = oNegCount != null && oNegCount < 4;

      // Everyone in the ER now, as the ER board counts them, against the
      // places its rooms are set up with. The capacity was a fixed 12; with
      // no room places set it is not known, and nothing is saturated.
      final activeErEncounters = dashCtrl == null
          ? total
          : ErBoard.inView(dashCtrl.allEncounters, view: ErBoardView.now, now: DateTime.now()).length;
      final places = (Get.isRegistered<PatientController>()
              ? Get.find<PatientController>().erRooms
              : const <ErRoom>[])
          .where((r) => r.isActive)
          .fold<int>(0, (sum, r) => sum + r.capacity);
      final int? erCapacity = places > 0 ? places : null;
      final double? erSaturation =
          erCapacity == null ? null : (activeErEncounters / erCapacity).clamp(0.0, 1.5);
      final isTentSaturated = erSaturation != null && erSaturation >= 0.8;

      // Surgical Backlog: Red patients needing OT
      final surgicalBacklog = red;

      final elapsed = incident?.durationSinceDeclared(now: mciCtrl.boardNow.value) ??
          Duration.zero;
      final elapsedText = elapsed.inHours > 0
          ? '${elapsed.inHours}h ${elapsed.inMinutes % 60}m'
          : '${elapsed.inMinutes}m';

      final bg = _isWallboardMode ? const Color(0xFF0F172A) : Colors.grey.shade50;
      final textColor = _isWallboardMode ? Colors.white : Colors.black87;

      return Container(
        color: bg,
        child: SingleChildScrollView(
          padding: EdgeInsets.all(_isWallboardMode ? 24 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header & Wallboard Mode Switcher
              Row(
                children: [
                  Icon(
                    Icons.shield_rounded,
                    color: const Color(0xFFD32F2F),
                    size: _isWallboardMode ? 36 : 28,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          incident != null
                              ? 'TACTICAL COMMAND: ${incident.name.toUpperCase()}'
                              : 'MCI TACTICAL COMMAND DASHBOARD',
                          style: TextStyle(
                            color: textColor,
                            fontSize: _isWallboardMode ? 24 : 18,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                        if (incident != null)
                          Text(
                            'Active for $elapsedText • Declared by ${incident.declaredBy} (${incident.incidentType.displayName})',
                            style: TextStyle(
                              color: _isWallboardMode
                                  ? Colors.grey.shade400
                                  : Colors.grey.shade700,
                              fontSize: _isWallboardMode ? 14 : 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isWallboardMode
                          ? Colors.amber.shade700
                          : Colors.grey.shade800,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                    ),
                    icon: Icon(
                      _isWallboardMode
                          ? Icons.fullscreen_exit_rounded
                          : Icons.tv_rounded,
                      size: 20,
                    ),
                    label: Text(
                      _isWallboardMode ? 'Exit Wallboard' : 'Wallboard TV Mode',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    onPressed: () =>
                        setState(() => _isWallboardMode = !_isWallboardMode),
                  ),
                  if (incident != null && mciCtrl.canDeclareMci) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFEF4444),
                        side: const BorderSide(color: Color(0xFFEF4444)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: const Text(
                        'Stand Down Incident',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: () =>
                          confirmStandDownMci(context, mciCtrl, incident),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 18),

              // ── CRITICAL BOTTLENECK ALARMS ─────────────────────────────────
              if (isBloodAlarm || isTentSaturated || surgicalBacklog > 2) ...[
                _buildBottleneckAlerts(
                  isBloodAlarm: isBloodAlarm,
                  oNegCount: oNegCount,
                  isTentSaturated: isTentSaturated,
                  erSaturation: erSaturation,
                  activeEr: activeErEncounters,
                  erCapacity: erCapacity,
                  surgicalBacklog: surgicalBacklog,
                ),
                const SizedBox(height: 18),
              ],

              // ── LIVE ACUITY DISTRIBUTION GAUGE ─────────────────────────────
              Text(
                'LIVE CASUALTY ACUITY DISTRIBUTION (TOTAL: $total)',
                style: TextStyle(
                  color: textColor,
                  fontSize: _isWallboardMode ? 16 : 14,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 12),
              _buildAcuityCardsGrid(
                total: total,
                red: red,
                yellow: yellow,
                green: green,
                blue: blue,
                black: black,
              ),
              const SizedBox(height: 20),

              // ── OPERATIONAL RESOURCE METRICS ROW ───────────────────────────
              _buildResourceCardsRow(
                oNegCount: oNegCount,
                isBloodAlarm: isBloodAlarm,
                activeEr: activeErEncounters,
                erCapacity: erCapacity,
                erSaturation: erSaturation,
                surgicalBacklog: surgicalBacklog,
              ),
              const SizedBox(height: 24),

              // Quick Action Bar
              if (widget.onSwitchToIntake != null)
                SizedBox(
                  height: MciTheme.minTouchTarget,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E88E5),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      textStyle: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 24),
                    label: const Text('OPEN RAPID MCI INTAKE (<10s)'),
                    onPressed: widget.onSwitchToIntake,
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildBottleneckAlerts({
    required bool isBloodAlarm,
    required int? oNegCount,
    required bool isTentSaturated,
    required double? erSaturation,
    required int activeEr,
    required int? erCapacity,
    required int surgicalBacklog,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFB71C1C).withAlpha(30),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFD32F2F), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  color: Color(0xFFD32F2F), size: 22),
              SizedBox(width: 8),
              Text(
                'BOTTLENECK WARNINGS ACTIVE',
                style: TextStyle(
                  color: Color(0xFFD32F2F),
                  fontWeight: FontWeight.w900,
                  fontSize: 14,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              if (isBloodAlarm)
                _buildAlarmPill(
                  icon: Icons.bloodtype,
                  title: 'BLOOD BANK CRITICAL',
                  message: 'O-Neg Reserve: $oNegCount units left (< 4)',
                  color: const Color(0xFFD32F2F),
                ),
              if (isTentSaturated)
                _buildAlarmPill(
                  icon: Icons.local_hospital,
                  title: 'ER HOLDING SATURATION',
                  message:
                      '$activeEr / $erCapacity bays full (${((erSaturation ?? 0) * 100).toInt()}%)',
                  color: const Color(0xFFF57C00),
                ),
              if (surgicalBacklog > 2)
                _buildAlarmPill(
                  icon: Icons.medical_services_outlined,
                  title: 'SURGICAL BACKLOG',
                  message: '$surgicalBacklog RED casualties awaiting OR slot',
                  color: const Color(0xFFC2185B),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAlarmPill({
    required IconData icon,
    required String title,
    required String message,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w900,
                  fontSize: 11,
                ),
              ),
              Text(
                message,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAcuityCardsGrid({
    required int total,
    required int red,
    required int yellow,
    required int green,
    required int blue,
    required int black,
  }) {
    final cards = [
      (
        'RED',
        'Immediate',
        red,
        MciTheme.triageRed,
        MciTheme.onTriageRed,
      ),
      (
        'YELLOW',
        'Delayed',
        yellow,
        MciTheme.triageYellow,
        MciTheme.onTriageYellow,
      ),
      (
        'GREEN',
        'Minor',
        green,
        MciTheme.triageGreen,
        MciTheme.onTriageGreen,
      ),
      (
        'BLUE',
        'Expectant',
        blue,
        MciTheme.triageBlue,
        MciTheme.onTriageBlue,
      ),
      (
        'BLACK',
        'Deceased',
        black,
        MciTheme.triageBlack,
        MciTheme.onTriageBlack,
      ),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final isNarrow = constraints.maxWidth < 700;
      final cardWidth = isNarrow
          ? (constraints.maxWidth - 8) / 2 - 4
          : (constraints.maxWidth - 32) / 5;

      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: cards.map((c) {
          final pct = total > 0 ? ((c.$3 / total) * 100).toStringAsFixed(0) : '0';
          return Container(
            width: cardWidth.clamp(110.0, 260.0),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            decoration: BoxDecoration(
              color: c.$4,
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: c.$4.withAlpha(80),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      c.$1,
                      style: TextStyle(
                        color: c.$5,
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      '$pct%',
                      style: TextStyle(
                        color: c.$5.withAlpha(200),
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${c.$3}',
                  style: TextStyle(
                    color: c.$5,
                    fontSize: _isWallboardMode ? 44 : 32,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  c.$2,
                  style: TextStyle(
                    color: c.$5.withAlpha(220),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      );
    });
  }

  Widget _buildResourceCardsRow({
    required int? oNegCount,
    required bool isBloodAlarm,
    required int activeEr,
    required int? erCapacity,
    required double? erSaturation,
    required int surgicalBacklog,
  }) {
    final cardBg = _isWallboardMode ? const Color(0xFF1E293B) : Colors.white;
    final textCol = _isWallboardMode ? Colors.white : Colors.black87;

    return LayoutBuilder(builder: (context, constraints) {
      final isNarrow = constraints.maxWidth < 800;

      final card1 = _buildStatCard(
        title: 'O-NEG BLOOD UNITS',
        value: oNegCount == null ? 'Not known' : '$oNegCount Units',
        subtitle: oNegCount == null
            ? 'Blood bank not open on this device'
            : (isBloodAlarm ? 'CRITICAL RESERVE' : 'Stock Safe (>= 4)'),
        icon: Icons.bloodtype,
        color: oNegCount == null
            ? textCol.withValues(alpha: 0.6)
            : (isBloodAlarm ? const Color(0xFFD32F2F) : const Color(0xFF2E7D32)),
        bg: cardBg,
        textColor: textCol,
      );

      final card2 = _buildStatCard(
        title: 'ER STRETCHER OCCUPANCY',
        value: erCapacity == null ? '$activeEr in the ER' : '$activeEr / $erCapacity',
        subtitle: erSaturation == null
            ? 'Room places not set up'
            : '${(erSaturation * 100).toInt()}% Capacity',
        icon: Icons.hotel_rounded,
        color: (erSaturation ?? 0) >= 0.8
            ? const Color(0xFFF57C00)
            : const Color(0xFF1976D2),
        bg: cardBg,
        textColor: textCol,
      );

      final card3 = _buildStatCard(
        title: 'SURGICAL BACKLOG',
        value: '$surgicalBacklog Cases',
        subtitle: 'RED Acuity Requiring OR',
        icon: Icons.local_hospital_rounded,
        color: surgicalBacklog > 2
            ? const Color(0xFFD32F2F)
            : const Color(0xFF5E35B1),
        bg: cardBg,
        textColor: textCol,
      );

      if (isNarrow) {
        return Column(
          children: [
            card1,
            const SizedBox(height: 10),
            card2,
            const SizedBox(height: 10),
            card3,
          ],
        );
      }

      return Row(
        children: [
          Expanded(child: card1),
          const SizedBox(width: 12),
          Expanded(child: card2),
          const SizedBox(width: 12),
          Expanded(child: card3),
        ],
      );
    });
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bg,
    required Color textColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withAlpha(80), width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withAlpha(30),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: textColor,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
