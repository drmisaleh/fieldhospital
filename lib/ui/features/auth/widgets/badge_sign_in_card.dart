import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/staff_credentials.dart';
import '../../../../data/repositories/auth_repository.dart';
import 'change_pin_dialog.dart';

/// Profile-screen section showing the person's badge and letting them set
/// or change their PIN. See `docs/shared-device-auth-design.md` §6.6.
class BadgeSignInCard extends StatefulWidget {
  const BadgeSignInCard({super.key});

  @override
  State<BadgeSignInCard> createState() => _BadgeSignInCardState();
}

class _BadgeSignInCardState extends State<BadgeSignInCard> {
  StaffCredentialStatus? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await Get.find<AuthRepository>().getMyCredentialStatus();
      if (mounted) setState(() => _status = status);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceAll('Exception: ', ''));
      }
    }
  }

  Future<void> _editPin(StaffCredentialStatus status) async {
    final saved = await ChangePinDialog.show(
      context,
      requireCurrent: status.hasPin && !status.mustChangePin,
      mustChange: status.mustChangePin,
    );
    if (saved) {
      await _load();
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('PIN saved')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final status = _status;

    Widget body;
    if (_error != null) {
      body = Text(
        'Badge details are unavailable: $_error',
        style: const TextStyle(fontSize: 13, color: Colors.grey),
      );
    } else if (status == null) {
      body = const Center(
        child: Padding(
          padding: EdgeInsets.all(8),
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    } else {
      final date = DateFormat('d MMM yyyy');
      final time = DateFormat('HH:mm');
      final locked = status.lockedUntil;
      final String pinLabel;
      if (!status.hasPin) {
        pinLabel = 'Not set';
      } else if (locked != null) {
        pinLabel = 'Locked until ${time.format(locked)} after too many wrong attempts';
      } else if (status.mustChangePin) {
        pinLabel = 'Temporary PIN: choose your own';
      } else {
        pinLabel = 'Set (${status.pinLength ?? 4} digits)';
      }
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(
            icon: LucideIcons.idCard,
            label: 'Staff badge',
            value: status.hasBadge
                ? '${status.badgeNo}'
                    '${status.badgeIssuedAt == null ? '' : ', issued ${date.format(status.badgeIssuedAt!)}'}'
                : 'None issued yet. Ask an administrator to print one.',
          ),
          const SizedBox(height: 12),
          _row(icon: LucideIcons.keyRound, label: 'PIN', value: pinLabel),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => _editPin(status),
              icon: const Icon(LucideIcons.keyRound, size: 16),
              label: Text(
                status.mustChangePin
                    ? 'Choose a new PIN'
                    : (status.hasPin ? 'Change PIN' : 'Set PIN'),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.idCard, size: 20, color: Color(0xFF0D9488)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Badge Sign-in',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const Text(
                    'Your staff badge and PIN sign you in on shared ward tablets',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: Padding(padding: const EdgeInsets.all(20), child: body),
        ),
      ],
    );
  }

  Widget _row({required IconData icon, required String label, required String value}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Colors.grey),
        const SizedBox(width: 12),
        SizedBox(
          width: 100,
          child: Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ),
        Expanded(
          child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}
