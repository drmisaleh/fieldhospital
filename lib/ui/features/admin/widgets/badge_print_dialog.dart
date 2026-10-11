import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../data/models/staff_credentials.dart';

/// One badge to print: the freshly issued secrets plus what goes on the card.
class PrintableBadge {
  final IssuedBadge badge;
  final String name;
  final String role;

  const PrintableBadge({required this.badge, required this.name, required this.role});
}

/// A4 sheet of credit-card-sized badges (85.6 x 54 mm), two across and four
/// down, with room between them to cut.
class BadgeSheetLayout {
  static const double mm = 72 / 25.4; // PDF points per millimetre
  static const double cardWidthMm = 85.6;
  static const double cardHeightMm = 54;
  static const int columns = 2;
  static const int rows = 4;
  static const int perPage = columns * rows;

  static int pageCount(int badges) => badges == 0 ? 0 : (badges / perPage).ceil();
}

/// Assembles the print sheet from rendered card images.
///
/// Cards are rendered by Flutter and embedded as pictures rather than laid
/// out as PDF text: the PDF standard fonts cannot draw Arabic, Amharic or
/// most other scripts a staff name may be written in, and the screen can.
Future<Uint8List> buildBadgeSheetPdf(List<Uint8List> cardPngs) async {
  const mm = BadgeSheetLayout.mm;
  final doc = pw.Document(title: 'Staff badges', creator: FacilityIdentity.currentName);
  for (var start = 0; start < cardPngs.length; start += BadgeSheetLayout.perPage) {
    final cards = cardPngs.skip(start).take(BadgeSheetLayout.perPage).toList();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 14 * mm, vertical: 16 * mm),
        build: (_) => pw.Wrap(
          spacing: 8 * mm,
          runSpacing: 8 * mm,
          children: [
            for (final png in cards)
              pw.Container(
                width: BadgeSheetLayout.cardWidthMm * mm,
                height: BadgeSheetLayout.cardHeightMm * mm,
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
                ),
                child: pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.cover),
              ),
          ],
        ),
      ),
    );
  }
  return doc.save();
}

/// The card as printed. Fixed colours: it is printed on white card whatever
/// the app's theme.
class StaffBadgeCard extends StatelessWidget {
  final PrintableBadge data;

  /// 85.6 x 54 mm at 4 logical pixels per millimetre.
  static const Size logicalSize = Size(342.4, 216);

  const StaffBadgeCard({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    // The card is printed from this widget (captured to an image), so it
    // renders at its printed size whatever the user's text size.
    return MediaQuery.withNoTextScaling(child: _card());
  }

  Widget _card() {
    const ink = Color(0xFF0F172A);
    return SizedBox.fromSize(
      size: logicalSize,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 34,
                color: ink,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const Icon(LucideIcons.heartPulse, color: Color(0xFF14B8A6), size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        FacilityIdentity.currentName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    Text(
                      'STAFF',
                      style: TextStyle(color: Colors.white70, fontSize: 11, letterSpacing: 2),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: ink,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              data.role,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFF475569), fontSize: 12),
                            ),
                            const Spacer(),
                            Text(
                              data.badge.badgeNo,
                              style: const TextStyle(
                                color: ink,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Backup code ${data.badge.formattedManualCode}',
                              style: const TextStyle(
                                color: Color(0xFF334155),
                                fontSize: 11,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      QrImageView(
                        data: data.badge.qrData,
                        size: 132,
                        padding: EdgeInsets.zero,
                        backgroundColor: Colors.white,
                        errorCorrectionLevel: QrErrorCorrectLevel.M,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows newly issued badges and prints them. The codes on them exist only
/// here: the server keeps hashes, so closing without printing means issuing
/// again.
class BadgePrintDialog extends StatefulWidget {
  final List<PrintableBadge> badges;

  const BadgePrintDialog({super.key, required this.badges});

  static Future<void> show(BuildContext context, List<PrintableBadge> badges) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BadgePrintDialog(badges: badges),
    );
  }

  @override
  State<BadgePrintDialog> createState() => _BadgePrintDialogState();
}

class _BadgePrintDialogState extends State<BadgePrintDialog> {
  late final List<GlobalKey> _cardKeys =
      List.generate(widget.badges.length, (_) => GlobalKey());
  bool _printing = false;
  bool _printed = false;
  String? _error;

  /// Renders each card at about 300 dpi.
  Future<List<Uint8List>> _captureCards() async {
    final images = <Uint8List>[];
    // Resolve every card before the first await, so no BuildContext is used
    // across an async gap.
    final boundaries = [
      for (final key in _cardKeys)
        (key.currentContext?.findRenderObject() as RenderRepaintBoundary?) ??
            (throw StateError('A badge was not rendered.')),
    ];
    for (final boundary in boundaries) {
      // Bring it on screen first, so it has certainly been painted.
      boundary.showOnScreen(duration: Duration.zero);
      await WidgetsBinding.instance.endOfFrame;
      if (!boundary.attached) throw StateError('The dialog closed while printing.');
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('A badge could not be rendered.');
      images.add(data.buffer.asUint8List());
    }
    return images;
  }

  Future<void> _print() async {
    setState(() {
      _printing = true;
      _error = null;
    });
    try {
      final pdf = await buildBadgeSheetPdf(await _captureCards());
      await Printing.layoutPdf(name: 'Staff badges', onLayout: (_) async => pdf);
      _printed = true;
    } catch (e) {
      _error = 'Printing failed: $e';
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _close() async {
    if (!_printed) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Close without printing?'),
          content: const Text(
            'These badges cannot be shown again. If they were not printed, '
            'issue them again to get new cards.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep open'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.badges.length;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      child: SizedBox(
        width: math.min(780, size.width - 48),
        height: math.min(720, size.height - 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 12, 8),
              child: Row(
                children: [
                  const Icon(LucideIcons.printer, color: Color(0xFF0D9488)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          count == 1 ? 'Print badge' : 'Print $count badges',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'The codes on these cards are shown once. Print them now.',
                          style: TextStyle(fontSize: 13, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _printing ? null : _close,
                    icon: const Icon(LucideIcons.x),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ColoredBox(
                color: const Color(0xFFF1F5F9),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: Wrap(
                      spacing: 20,
                      runSpacing: 20,
                      children: [
                        for (var i = 0; i < count; i++)
                          RepaintBoundary(
                            key: _cardKeys[i],
                            child: StaffBadgeCard(data: widget.badges[i]),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _error ??
                          (_printed
                              ? 'Sent to the printer. Hand each card over in person.'
                              : '${BadgeSheetLayout.pageCount(count)} A4 '
                                  '${BadgeSheetLayout.pageCount(count) == 1 ? 'page' : 'pages'}, '
                                  '${BadgeSheetLayout.perPage} cards per page.'),
                      style: TextStyle(
                        fontSize: 12,
                        color: _error != null ? Theme.of(context).colorScheme.error : Colors.grey,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _printing ? null : _close,
                    child: const Text('Close'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _printing ? null : _print,
                    icon: _printing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(LucideIcons.printer, size: 16),
                    label: Text(_printed ? 'Print again' : 'Print / Save PDF'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
