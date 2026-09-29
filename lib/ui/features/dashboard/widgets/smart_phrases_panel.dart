import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/services/database_service.dart';
import '../../patient/widgets/smart_tools/smart_phrase_library.dart';

/// The hospital's SmartPhrases: the `.phrases` every clinician's notes
/// offer. Whoever configures the facility writes and edits them here, and
/// can add a phrase a colleague has shared to them.
///
/// A clinician's own phrases are on their profile page and in the
/// composer's "Manage Phrases..." dialog; this is the same library, opened
/// at the hospital's.
class SmartPhrasesPanel extends StatelessWidget {
  const SmartPhrasesPanel({super.key, this.database});

  /// The database to use; the registered one when null.
  final DatabaseService? database;

  static const Color _accent = Color(0xFF7C3AED);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      key: const Key('smart-phrases-panel'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.sparkles, size: 22, color: _accent),
              const SizedBox(width: 8),
              Text(
                'SmartPhrases',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Dot-phrases every clinician can type in a note (.soap, .trauma). '
            'Hospital phrases are edited here; changing one does not change '
            'notes already written. Clinicians keep their own on their '
            'profile and may share them — add a shared one to the hospital '
            'library from its menu.',
            style: TextStyle(fontSize: 13, color: Colors.grey),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 600,
            child: SmartPhraseLibrary(
              database: database,
              initialFilter: SmartPhraseFilter.hospital,
              newIsHospital: true,
            ),
          ),
        ],
      ),
    );
  }
}
