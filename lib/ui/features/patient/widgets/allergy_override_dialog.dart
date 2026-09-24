import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/services/allergy_check_service.dart';

/// Tells the clinician that the drug matches the patient's allergy record
/// and takes the reason to go ahead. Cancelling answers null and nothing is
/// prescribed or given.
///
/// One prompt for both the prescriber and the nurse at the bedside, so the
/// two decisions read the same way on the trail.
abstract final class AllergyOverrideDialog {
  static Future<String?> show(
    BuildContext context, {
    required String medicationName,
    required List<AllergyMatch> matches,
    required bool administering,
  }) {
    final controller = TextEditingController();
    final anaphylaxis = matches.any((m) => m.documentedAnaphylaxis);
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        key: const Key('allergy-override-dialog'),
        title: const Row(
          children: [
            Icon(LucideIcons.shieldAlert, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Expanded(child: Text('Documented Allergy')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$medicationName matches the allergy record:',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            for (final m in matches)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '• ${m.allergy}',
                  style: TextStyle(
                    color: m.documentedAnaphylaxis ? const Color(0xFFDC2626) : null,
                    fontWeight: m.documentedAnaphylaxis ? FontWeight.bold : null,
                  ),
                ),
              ),
            if (anaphylaxis) ...[
              const SizedBox(height: 8),
              const Text(
                'Anaphylaxis is documented. If the record is wrong, correct it '
                'on the patient before going on.',
                style: TextStyle(fontSize: 12, color: Color(0xFFDC2626)),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              administering
                  ? 'Giving this dose requires a reason. It is recorded on the '
                      'MAR and the order\'s audit trail.'
                  : 'Prescribing it anyway requires a reason. It is recorded '
                      'on the order\'s audit trail.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('allergy-override-reason'),
              controller: controller,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Reason *',
                hintText: 'e.g. Tolerated previously; recorded reaction was a rash, '
                    'no alternative available',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('allergy-override-cancel'),
            onPressed: () => Navigator.of(ctx).pop(null),
            child: Text(administering ? 'Cancel — Do Not Give' : 'Cancel — Do Not Prescribe'),
          ),
          ElevatedButton(
            key: const Key('allergy-override-confirm'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (controller.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(controller.text.trim());
            },
            child: Text(administering ? 'Give Anyway & Record' : 'Prescribe Anyway & Record'),
          ),
        ],
      ),
    );
  }
}
