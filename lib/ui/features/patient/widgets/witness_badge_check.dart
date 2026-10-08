import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/staff_credentials.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/device_settings.dart';
import '../../../design_system/design_system.dart';
import '../../common/widgets/scan_field.dart';

/// The second person's check: they scan their badge - or type its number
/// and backup code - and enter their PIN on this device. The nurse giving
/// the drug stays signed in; nobody is switched. The database checks the
/// badge and PIN as a badge sign-in does, with the same lockout, refuses the
/// giver's own badge and anyone who may not witness it, and answers with a
/// one-time attestation for [orderId] (attest_witness). For a pharmacy step
/// [orderId] is what it is about: the order dispensed, the product
/// received, the batch counted or moved, or the requisition delivered.
///
/// It used to be a name picked from every member of staff, or for blood a
/// badge read without its PIN: one person could record a two-person check.
class WitnessBadgeCheck extends StatefulWidget {
  final String orderId;

  /// 'medication', 'transfusion' or 'pharmacy'.
  final String purpose;

  /// Whether the dose cannot go ahead without it.
  final bool required;

  /// The check once it is made, or null when it is cleared.
  final ValueChanged<WitnessAttestation?> onChanged;

  final String label;

  const WitnessBadgeCheck({
    super.key,
    required this.orderId,
    required this.onChanged,
    this.purpose = 'medication',
    this.required = false,
    this.label = 'Witness',
  });

  @override
  State<WitnessBadgeCheck> createState() => _WitnessBadgeCheckState();
}

class _WitnessBadgeCheckState extends State<WitnessBadgeCheck> {
  BadgeCredential? _credential;
  WitnessAttestation? _attestation;
  bool _manual = false;
  bool _busy = false;
  String? _error;

  final _pin = TextEditingController();
  final _badgeNo = TextEditingController();
  final _code = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    _badgeNo.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<String?> _scanned(String value) async {
    final credential = BadgeCredential.tryParseScan(value);
    if (credential == null) return 'That is not a staff badge.';
    setState(() {
      _credential = credential;
      _error = null;
    });
    return null;
  }

  void _useTyped() {
    final credential = ManualBadgeCredential.tryParse(_badgeNo.text, _code.text);
    setState(() {
      _credential = credential;
      _error = credential == null ? 'Type the badge number and the 8-character code printed on it.' : null;
    });
  }

  Future<void> _confirm() async {
    final credential = _credential;
    final pin = _pin.text.trim();
    if (credential == null) return;
    if (pin.isEmpty) {
      setState(() => _error = 'The witness enters their PIN.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    WitnessCheckResult result;
    try {
      result = await Get.find<DatabaseService>().attestWitness(
        orderId: widget.orderId,
        purpose: widget.purpose,
        credential: credential,
        pin: pin,
        deviceId: Get.isRegistered<DeviceSettings>() ? Get.find<DeviceSettings>().deviceId.value : '',
      );
    } catch (e) {
      result = const WitnessCheckResult('error');
    }
    if (!mounted) return;
    // The PIN is never kept, right or wrong.
    _pin.clear();
    setState(() {
      _busy = false;
      if (result.ok) {
        _attestation = result.attestation;
      } else {
        _error = result.message;
        // A different badge is the way past these.
        if (result.status == 'same_person' || result.status == 'badge_unknown') _credential = null;
      }
    });
    widget.onChanged(_attestation);
  }

  void _clear() {
    setState(() {
      _attestation = null;
      _credential = null;
      _error = null;
    });
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final attestation = _attestation;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.required ? '${widget.label} *' : widget.label, style: text.label),
        const SizedBox(height: AppSpacing.xs),
        if (attestation != null)
          Row(
            key: const Key('witness-confirmed'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.badgeCheck, size: AppDimensions.iconSm, color: colors.success),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Checked by ${attestation.display}',
                  style: text.body.copyWith(color: colors.successStrong, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                key: const Key('witness-clear'),
                onPressed: _clear,
                child: const Text('Change'),
              ),
            ],
          )
        else ...[
          Text(
            'They scan their badge and enter their PIN here. You stay signed in.',
            style: text.helper,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_credential == null && !_manual)
            ScanField(
              key: const Key('witness-badge'),
              label: 'Witness badge',
              onSubmitted: _scanned,
            ),
          if (_credential == null && _manual) ...[
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                SizedBox(
                  width: 160,
                  child: TextField(
                    key: const Key('witness-manual-no'),
                    controller: _badgeNo,
                    decoration: const InputDecoration(labelText: 'Badge number', isDense: true),
                  ),
                ),
                SizedBox(
                  width: 200,
                  child: TextField(
                    key: const Key('witness-manual-code'),
                    controller: _code,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Backup code', isDense: true),
                    onSubmitted: (_) => _useTyped(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: const Key('witness-manual-use'),
                onPressed: _useTyped,
                child: const Text('Use this badge'),
              ),
            ),
          ],
          if (_credential == null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('witness-manual-toggle'),
                onPressed: () => setState(() {
                  _manual = !_manual;
                  _error = null;
                }),
                child: Text(_manual ? 'Scan the badge instead' : 'Type the badge number instead'),
              ),
            ),
          if (_credential != null) ...[
            Row(
              children: [
                Icon(LucideIcons.idCard, size: AppDimensions.iconSm, color: colors.textMuted),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text('Badge ${_credential!.badgeNo}', style: text.body)),
                TextButton(
                  key: const Key('witness-other-badge'),
                  onPressed: _busy ? null : () => setState(() => _credential = null),
                  child: const Text('Other badge'),
                ),
              ],
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 180,
                  child: TextField(
                    key: const Key('witness-pin'),
                    controller: _pin,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(PinPolicy.maxLength),
                    ],
                    decoration: const InputDecoration(labelText: "Witness's PIN", isDense: true),
                    onSubmitted: (_) => _confirm(),
                  ),
                ),
                FilledButton.icon(
                  key: const Key('witness-confirm'),
                  onPressed: _busy ? null : _confirm,
                  icon: const Icon(LucideIcons.shieldCheck, size: AppDimensions.iconSm),
                  label: Text(_busy ? 'Checking…' : 'Confirm witness'),
                ),
              ],
            ),
          ],
        ],
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            _error!,
            key: const Key('witness-error'),
            style: text.bodySmall.copyWith(color: colors.danger),
          ),
        ],
      ],
    );
  }
}
