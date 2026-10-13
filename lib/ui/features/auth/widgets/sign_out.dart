import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../design_system/design_system.dart';
import '../../patient/controllers/patient_session_registry.dart';
import '../controllers/auth_controller.dart';
import '../controllers/switch_user_controller.dart';

/// Signs the user out, asking first when an open chart holds unsaved input.
///
/// Sign-out clears every form draft, so a stray tap on the sidebar's small
/// Logout icon used to throw away a half-written note without a word.
/// Switch user already warned about this; now Logout does too. It also goes
/// through [SwitchUserController.signOut], which clears drafts and flushes
/// pending layout writes before the session ends, rather than the bare auth
/// logout.
Future<void> signOutWithCheck(BuildContext context) async {
  final unsaved = Get.isRegistered<PatientSessionRegistry>() &&
      Get.find<PatientSessionRegistry>().anyUnsavedDrafts;
  if (unsaved) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out and discard unsaved work?'),
        content: const Text(
          'An open chart has input that has not been saved. Signing out '
          'discards it. Save it first if it should be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep working'),
          ),
          FilledButton(
            style: AppButtonStyles.destructive(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard and sign out'),
          ),
        ],
      ),
    );
    if (ok != true) return;
  }
  if (Get.isRegistered<SwitchUserController>()) {
    await SwitchUserController.to.signOut();
  } else {
    await Get.find<AuthController>().logout();
  }
}
