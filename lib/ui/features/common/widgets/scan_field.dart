import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Scan a code, or type it. The camera is the fast path and never the only
/// one: a torn label, a dead camera or a device without one must not stop a
/// transfusion, so every scan here has a keyboard beside it.
///
/// This only delivers what was read. What it means - whether that donation
/// number is a unit issued to this patient - is the caller's question, and
/// ultimately the server's.
class ScanField extends StatefulWidget {
  final String label;
  final String? helperText;

  /// Called with what was scanned or typed, trimmed. Return a message to show
  /// as an error, or null when it was accepted. Async because deciding what a
  /// code means can mean asking the server - a badge, for one, is only a
  /// number and a token until badge-auth turns it into a person.
  final Future<String?> Function(String value) onSubmitted;

  /// Shown under the field once something has been accepted.
  final String? confirmation;

  const ScanField({
    super.key,
    required this.label,
    required this.onSubmitted,
    this.helperText,
    this.confirmation,
  });

  @override
  State<ScanField> createState() => _ScanFieldState();
}

class _ScanFieldState extends State<ScanField> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _busy = false;

  Future<void> _submit(String raw) async {
    final value = raw.trim();
    if (value.isEmpty) {
      setState(() => _error = 'Scan or type ${widget.label.toLowerCase()}.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onSubmitted(value);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  Future<void> _scan() async {
    final scanned = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ScanSheet(title: widget.label),
    );
    if (scanned == null || !mounted) return;
    _controller.text = scanned;
    await _submit(scanned);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: Key('scan-input-${widget.label}'),
                controller: _controller,
                textInputAction: TextInputAction.done,
                onSubmitted: _submit,
                decoration: InputDecoration(
                  labelText: widget.label,
                  helperText: widget.helperText,
                  helperMaxLines: 2,
                  errorText: _error,
                  errorMaxLines: 3,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: IconButton.filledTonal(
                key: Key('scan-button-${widget.label}'),
                tooltip: 'Scan',
                onPressed: _busy ? null : _scan,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(LucideIcons.scanLine, size: 18),
              ),
            ),
          ],
        ),
        if (widget.confirmation != null) ...[
          const SizedBox(height: 6),
          Row(children: [
            const Icon(LucideIcons.circleCheck,
                size: 14, color: Color(0xFF059669)),
            const SizedBox(width: 6),
            Expanded(
              child: Text(widget.confirmation!,
                  style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF059669),
                      fontWeight: FontWeight.w600)),
            ),
          ]),
        ],
      ],
    );
  }
}

/// The camera sheet. Pops the first code it reads.
class ScanSheet extends StatefulWidget {
  final String title;

  const ScanSheet({super.key, required this.title});

  @override
  State<ScanSheet> createState() => _ScanSheetState();
}

class _ScanSheetState extends State<ScanSheet> {
  late final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  void _found(String value) {
    if (_done) return;
    _done = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: 420,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: Text('Scan ${widget.title.toLowerCase()}',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x, size: 18),
                ),
              ]),
            ),
            Expanded(
              child: MobileScanner(
                controller: _controller,
                onDetect: (capture) {
                  for (final barcode in capture.barcodes) {
                    final value = barcode.rawValue;
                    if (value != null && value.trim().isNotEmpty) {
                      _found(value.trim());
                      return;
                    }
                  }
                },
                errorBuilder: (context, error) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.cameraOff,
                            size: 36, color: Colors.grey),
                        const SizedBox(height: 12),
                        Text(
                          error.errorCode ==
                                  MobileScannerErrorCode.permissionDenied
                              ? 'Camera access is off. Allow it in the device '
                                  'settings, or close this and type it instead.'
                              : 'The camera is unavailable. Close this and type '
                                  'it instead.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 13, color: Colors.grey, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
