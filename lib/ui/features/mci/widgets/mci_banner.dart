import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../controllers/mci_controller.dart';
import 'mci_theme.dart';
import '../../../../data/models/mci_incident.dart';

class MciBanner extends StatelessWidget {
  const MciBanner({super.key});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<MciController>()) {
      return const SizedBox.shrink();
    }
    final mciCtrl = Get.find<MciController>();

    return Obx(() {
      final incident = mciCtrl.liveIncident.value;
      if (incident == null) return const SizedBox.shrink();

      final now = mciCtrl.boardNow.value;
      final elapsed = incident.durationSinceDeclared(now: now);
      final elapsedText = elapsed.inHours > 0
          ? '${elapsed.inHours}h ${elapsed.inMinutes % 60}m'
          : '${elapsed.inMinutes}m';

      return Container(
        color: const Color(0xFFB71C1C), // Deep High-Contrast Emergency Red
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 900;

            final badges = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildAcuityBadge('RED', mciCtrl.redCount, MciTheme.triageRed, MciTheme.onTriageRed),
                const SizedBox(width: 6),
                _buildAcuityBadge('YELLOW', mciCtrl.yellowCount, MciTheme.triageYellow, MciTheme.onTriageYellow),
                const SizedBox(width: 6),
                _buildAcuityBadge('GREEN', mciCtrl.greenCount, MciTheme.triageGreen, MciTheme.onTriageGreen),
                const SizedBox(width: 6),
                _buildAcuityBadge('BLACK', mciCtrl.blackCount, MciTheme.triageBlack, MciTheme.onTriageBlack),
              ],
            );

            final actions = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFFB71C1C),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.dashboard_outlined, size: 16),
                  label: const Text('MCI Board', style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () {
                    if (Get.isRegistered<DashboardController>()) {
                      Get.find<DashboardController>().changeTab(15, context);
                    }
                  },
                ),
                if (mciCtrl.canDeclareMci) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.stop_circle_outlined, size: 16),
                    label: const Text('Stand Down'),
                    onPressed: () => _confirmStandDown(context, mciCtrl, incident),
                  ),
                ],
              ],
            );

            if (isCompact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.warning_rounded, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'MCI: ${incident.name}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      actions,
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        'Declared $elapsedText ago • ',
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                      Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: badges)),
                    ],
                  ),
                ],
              );
            }

            return Row(
              children: [
                const Icon(
                  Icons.warning_rounded,
                  color: Colors.white,
                  size: 24,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'MCI ACTIVE',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                              letterSpacing: 1.1,
                            ),
                          ),
                          const Text(
                            ' • ',
                            style: TextStyle(color: Colors.white70),
                          ),
                          Flexible(
                            child: Text(
                              incident.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'Declared $elapsedText ago by ${incident.declaredBy} (${incident.incidentType.displayName})',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                badges,
                const SizedBox(width: 16),
                actions,
              ],
            );
          },
        ),
      );
    });
  }

  Widget _buildAcuityBadge(String label, int count, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.white30, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            '$count',
            style: TextStyle(
              color: fg,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  void _confirmStandDown(BuildContext context, MciController ctrl, MciIncident incident) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stand Down MCI Incident?'),
        content: Text(
          'This will conclude "${incident.name}" and return the hospital to normal operating procedures.\n\n'
          'All recorded casualty tags and triage histories will be preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB71C1C),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await ctrl.standDownMci();
            },
            child: const Text('Stand Down Incident'),
          ),
        ],
      ),
    );
  }
}
