import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/staff_credentials.dart';
import '../../../../data/repositories/auth_repository.dart';

/// Sets or changes the signed-in person's badge PIN.
class ChangePinDialog extends StatefulWidget {
  /// Ask for the current PIN. Not needed for a first PIN, nor to replace an
  /// administrator's temporary one.
  final bool requireCurrent;

  /// The person signed in with a temporary PIN and should replace it now.
  final bool mustChange;

  const ChangePinDialog({
    super.key,
    this.requireCurrent = false,
    this.mustChange = false,
  });

  /// Resolves to true when a new PIN was saved.
  static Future<bool> show(
    BuildContext context, {
    bool requireCurrent = false,
    bool mustChange = false,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: !mustChange,
      builder: (_) => ChangePinDialog(
        requireCurrent: requireCurrent && !mustChange,
        mustChange: mustChange,
      ),
    );
    return saved ?? false;
  }

  @override
  State<ChangePinDialog> createState() => _ChangePinDialogState();
}

class _ChangePinDialogState extends State<ChangePinDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final newPin = _next.text.trim();
    String? problem;
    if (widget.requireCurrent && _current.text.isEmpty) {
      problem = 'Enter your current PIN.';
    } else {
      problem = PinPolicy.validate(newPin);
      if (problem == null && newPin != _confirm.text.trim()) {
        problem = 'The two new PINs do not match.';
      }
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Get.find<AuthRepository>().setMyPin(
        currentPin: widget.requireCurrent ? _current.text : null,
        newPin: newPin,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString().replaceAll('Exception: ', '');
        });
      }
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool autofocus = false,
    bool last = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        obscureText: true,
        keyboardType: TextInputType.number,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(PinPolicy.maxLength),
        ],
        onSubmitted: last ? (_) => _save() : null,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(LucideIcons.keyRound, size: 18),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.mustChange
        ? 'Choose a new PIN'
        : (widget.requireCurrent ? 'Change your PIN' : 'Set your PIN');
    final explanation = widget.mustChange
        ? 'You signed in with a temporary PIN from an administrator. Choose '
            'your own now.'
        : 'Your staff badge and this PIN sign you in on shared ward devices. '
            'Use ${PinPolicy.minLength} to ${PinPolicy.maxLength} digits that '
            'you do not use anywhere else.';
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(explanation, style: const TextStyle(fontSize: 13, height: 1.4)),
            const SizedBox(height: 16),
            if (widget.requireCurrent)
              _field(_current, 'Current PIN', autofocus: true),
            _field(_next, 'New PIN', autofocus: !widget.requireCurrent),
            _field(_confirm, 'Repeat new PIN', last: true),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 13,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(widget.mustChange ? 'Later' : 'Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save PIN'),
        ),
      ],
    );
  }
}
