import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/services/facility_identity.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';

/// The facility's name - what the title bar, the login screen and every
/// printout call this place (hospital_settings.facility_name). For whoever
/// configures the facility; set once for the whole hospital.
class FacilityNamePanel extends StatefulWidget {
  const FacilityNamePanel({super.key});

  @override
  State<FacilityNamePanel> createState() => _FacilityNamePanelState();
}

class _FacilityNamePanelState extends State<FacilityNamePanel> {
  bool _saving = false;

  FacilityIdentity get _facility => FacilityIdentity.instance;

  @override
  void initState() {
    super.initState();
    _facility.load();
  }

  Future<void> _change() async {
    final next = await showAppDialog<String>(
      context: context,
      builder: (_) => _NameDialog(current: _facility.name.value),
    );
    if (next == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await _facility.rename(next);
      AppToast.success('Facility named', 'Printouts and the title bar now say $next.');
    } catch (e) {
      AppToast.error('Name not saved', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mayChange = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.configureFacility);
    return AppCard(
      key: const Key('facility-name-panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'Facility name',
            icon: LucideIcons.hospital,
            subtitle: 'What the title bar, the login screen and every printout call this place',
          ),
          const SizedBox(height: AppSpacing.md),
          AppDetailRow.custom(
            label: 'Name',
            valueWidget: Wrap(
              spacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Obx(() => Text(
                      _facility.name.value,
                      key: const Key('facility-name'),
                      style: context.text.clinicalValue,
                    )),
                if (mayChange)
                  TextButton(
                    key: const Key('facility-name-change'),
                    style: AppButtonStyles.dense(),
                    onPressed: _saving ? null : _change,
                    child: const Text('Change'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  final String current;
  const _NameDialog({required this.current});

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.current);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final clean = _name.text.trim();
    if (clean.isEmpty) {
      setState(() => _error = 'The facility needs a name.');
      return;
    }
    if (clean.length > 80) {
      setState(() => _error = 'A facility name is 80 characters at most.');
      return;
    }
    Navigator.of(context).pop(clean);
  }

  @override
  Widget build(BuildContext context) => AppDialog(
        title: 'Facility name',
        subtitle: 'As it should read on a wristband, a prescription or a referral letter.',
        icon: LucideIcons.hospital,
        maxWidth: AppDimensions.dialogSmall,
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(key: const Key('facility-name-save'), onPressed: _save, child: const Text('Save')),
        ],
        child: TextField(
          key: const Key('facility-name-field'),
          controller: _name,
          autofocus: true,
          maxLength: 80,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: 'Name', errorText: _error),
          onSubmitted: (_) => _save(),
        ),
      );
}
