import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';
import '../../../../../data/models/fluid_integration.dart';
import '../../../../../data/models/fluid_record.dart';
import '../../../../../data/models/patient.dart';

/// A printable fluid balance chart for one charting day
/// (docs/fluid-therapy-design.md §7.3): hour by hour, the day's totals, the
/// stay's balance and the alerts - on a page, or copied as text.
class FluidBalanceReportDialog extends StatefulWidget {
  final Patient patient;
  final List<FluidRecord> records;
  final double? weightKg;
  final DateTime? now;

  const FluidBalanceReportDialog({
    super.key,
    required this.patient,
    required this.records,
    this.weightKg,
    this.now,
  });

  static Future<void> show(
    BuildContext context, {
    required Patient patient,
    required List<FluidRecord> records,
    double? weightKg,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => FluidBalanceReportDialog(patient: patient, records: records, weightKg: weightKg),
    );
  }

  @override
  State<FluidBalanceReportDialog> createState() => _FluidBalanceReportDialogState();
}

class _FluidBalanceReportDialogState extends State<FluidBalanceReportDialog> {
  static const _startHours = [0, 6, 7, 8];

  int _startHour = FluidBalanceReport.defaultStartHour;
  late DateTime _dayStart;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _dayStart = FluidBalanceReport.chartDayStart(_now, startHour: _startHour);
  }

  FluidBalanceReport get _report =>
      FluidBalanceReport.build(widget.records, dayStart: _dayStart, weightKg: widget.weightKg, now: _now);

  bool get _canGoForward =>
      !DateTime(_dayStart.year, _dayStart.month, _dayStart.day + 1, _startHour).isAfter(_now);

  void _shift(int days) =>
      setState(() => _dayStart = DateTime(_dayStart.year, _dayStart.month, _dayStart.day + days, _startHour));

  void _setStartHour(int hour) {
    setState(() {
      _startHour = hour;
      final start = FluidBalanceReport.chartDayStart(_dayStart.add(const Duration(hours: 12)), startHour: hour);
      _dayStart = start.isAfter(_now) ? FluidBalanceReport.chartDayStart(_now, startHour: hour) : start;
    });
  }

  static String _ml(double v) => v.round().toString();
  static String _signed(double v) => '${v >= 0 ? '+' : ''}${v.round()}';
  static String _cell(double? v) => v == null || v == 0 ? '' : _ml(v);

  static final _periodFormat = DateFormat('EEE d MMM HH:mm');

  String _periodText(FluidBalanceReport r) =>
      '${_periodFormat.format(r.dayStart)} – ${_periodFormat.format(r.dayEnd)}';

  String get _patientLine {
    final p = widget.patient;
    return '${p.name} · ${p.ageString}, ${p.gender.displayName}'
        '${p.nationalId.isNotEmpty ? ' · ID ${p.nationalId}' : ''}';
  }

  String get _weightText =>
      widget.weightKg != null ? '${widget.weightKg!.toStringAsFixed(1)} kg' : 'not recorded';

  String _plainText(FluidBalanceReport r) {
    String pad(String s, int w) => s.padLeft(w);
    final b = StringBuffer()
      ..writeln('${FacilityIdentity.currentName.toUpperCase()} - FLUID BALANCE CHART')
      ..writeln(_patientLine)
      ..writeln('Period: ${_periodText(r)}')
      ..writeln('Weight: $_weightText')
      ..writeln()
      ..writeln([
        'Hour ',
        for (final c in HourlyIn.values) pad(c.label, 7),
        pad('In', 6),
        for (final c in HourlyOut.values) pad(c.label, 6),
        pad('Out', 6),
        pad('Net', 6),
        pad('Running', 8),
      ].join(' '));
    for (final h in r.hours.where((h) => !h.isFuture)) {
      b.writeln([
        DateFormat('HH:mm').format(h.start),
        for (final c in HourlyIn.values) pad(_cell(h.input[c]), 7),
        pad(_cell(h.totalIn), 6),
        for (final c in HourlyOut.values) pad(_cell(h.output[c]), 6),
        pad(_cell(h.totalOut), 6),
        pad(h.net == 0 ? '' : _signed(h.net), 6),
        pad(_signed(h.running), 8),
      ].join(' '));
    }
    b
      ..writeln()
      ..writeln('Input:');
    for (final e in r.inputTotals.entries) {
      b.writeln('  ${e.key.label}: ${_ml(e.value)} mL');
    }
    b
      ..writeln('  Total in: ${_ml(r.totalIn)} mL')
      ..writeln('Output:');
    for (final e in r.outputTotals.entries) {
      b.writeln('  ${e.key.displayName}: ${_ml(e.value)} mL');
    }
    b
      ..writeln('  Total out: ${_ml(r.totalOut)} mL')
      ..writeln()
      ..writeln('Balance for the period: ${_signed(r.net)} mL')
      ..writeln('Brought forward: ${_signed(r.broughtForward)} mL')
      ..writeln('Balance this stay: ${_signed(r.carriedForward)} mL');
    if (r.urineMlPerKgPerHr != null) {
      b.writeln('Urine output: ${r.urineMlPerKgPerHr!.toStringAsFixed(2)} mL/kg/h');
    }
    if (r.overloadPercent != null) {
      b.writeln('Fluid overload: ${r.overloadPercent!.toStringAsFixed(1)}% of body weight');
    }
    for (final a in r.alerts) {
      b.writeln('ALERT: ${a.message}');
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final r = _report;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      child: Container(
        width: 1000,
        constraints: const BoxConstraints(maxHeight: 900),
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            _actionBar(context, r),
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFFAFAFA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                ),
                child: SingleChildScrollView(child: _page(r, isDark)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionBar(BuildContext context, FluidBalanceReport r) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF0891B2).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(LucideIcons.printer, size: 20, color: Color(0xFF0891B2)),
            ),
            const SizedBox(width: 12),
            const Text('Fluid Balance Chart', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          runSpacing: 4,
          children: [
            IconButton(
              key: const Key('report-prev-day'),
              tooltip: 'Previous day',
              icon: const Icon(LucideIcons.chevronLeft, size: 18),
              onPressed: () => _shift(-1),
            ),
            Text(_periodText(r), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            IconButton(
              key: const Key('report-next-day'),
              tooltip: 'Next day',
              icon: const Icon(LucideIcons.chevronRight, size: 18),
              onPressed: _canGoForward ? () => _shift(1) : null,
            ),
            const SizedBox(width: 8),
            DropdownButton<int>(
              key: const Key('report-start-hour'),
              value: _startHour,
              underline: const SizedBox.shrink(),
              items: [
                for (final h in _startHours)
                  DropdownMenuItem(
                    value: h,
                    child: Text('Day starts ${h.toString().padLeft(2, '0')}:00', style: const TextStyle(fontSize: 13)),
                  ),
              ],
              onChanged: (h) {
                if (h != null) _setStartHour(h);
              },
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const Key('report-copy'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: _plainText(r)));
                AppToast.success('Copied', 'Fluid balance chart copied to clipboard');
              },
              icon: const Icon(LucideIcons.copy, size: 15),
              label: const Text('Copy Text'),
            ),
            IconButton(
              icon: const Icon(LucideIcons.x, size: 20),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ],
    );
  }

  Widget _page(FluidBalanceReport r, bool isDark) {
    final muted = isDark ? Colors.grey[400] : Colors.grey[700];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Column(
            children: [
              Text(FacilityIdentity.currentName.toUpperCase(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
              const SizedBox(height: 2),
              const Text('FLUID BALANCE CHART', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 1)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(_patientLine, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text('${_periodText(r)} · Weight $_weightText', style: TextStyle(fontSize: 12, color: muted)),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _stat('Input', '${_ml(r.totalIn)} mL', isDark),
            _stat('Output', '${_ml(r.totalOut)} mL', isDark),
            _stat('Balance', '${_signed(r.net)} mL', isDark, emphasise: true),
            _stat('Brought forward', '${_signed(r.broughtForward)} mL', isDark),
            _stat('This stay', '${_signed(r.carriedForward)} mL', isDark),
            _stat('Urine',
                r.urineMlPerKgPerHr != null ? '${r.urineMlPerKgPerHr!.toStringAsFixed(2)} mL/kg/h' : '—', isDark),
            _stat('Fluid overload', r.overloadPercent != null ? '${r.overloadPercent!.toStringAsFixed(1)}%' : '—',
                isDark),
          ],
        ),
        for (final a in r.alerts)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Icon(LucideIcons.triangleAlert,
                    size: 14,
                    color: a.level == FluidAlertLevel.severe ? const Color(0xFFDC2626) : const Color(0xFFD97706)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(a.message,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: a.level == FluidAlertLevel.severe ? const Color(0xFFB91C1C) : const Color(0xFF92400E),
                      )),
                ),
              ],
            ),
          ),
        const SizedBox(height: 20),
        _hourlyTable(r, isDark),
        const SizedBox(height: 20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _totals(
                'Input',
                [for (final e in r.inputTotals.entries) (e.key.label, e.value)],
                r.totalIn,
                isDark,
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: _totals(
                'Output',
                [for (final e in r.outputTotals.entries) (e.key.displayName, e.value)],
                r.totalOut,
                isDark,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          '${r.entries} entr${r.entries == 1 ? 'y' : 'ies'} · printed ${DateFormat('d MMM yyyy HH:mm').format(_now)}',
          style: TextStyle(fontSize: 11, color: muted),
        ),
      ],
    );
  }

  Widget _stat(String label, String value, bool isDark, {bool emphasise = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600])),
          Text(value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: emphasise ? const Color(0xFF0891B2) : null,
              )),
        ],
      ),
    );
  }

  Widget _hourlyTable(FluidBalanceReport r, bool isDark) {
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1);
    const head = TextStyle(fontSize: 11, fontWeight: FontWeight.bold);
    const body = TextStyle(fontSize: 11);
    Widget cell(String text, {TextStyle style = body, bool left = false, Color? colour}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Text(text,
              textAlign: left ? TextAlign.left : TextAlign.right, style: colour != null ? style.copyWith(color: colour) : style),
        );
    final inCols = HourlyIn.values;
    final outCols = HourlyOut.values;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        key: const Key('report-hourly'),
        defaultColumnWidth: const FixedColumnWidth(64),
        columnWidths: const {0: FixedColumnWidth(56)},
        border: TableBorder.all(color: border, width: 0.6),
        children: [
          TableRow(
            decoration: BoxDecoration(color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9)),
            children: [
              cell('Hour', style: head, left: true),
              for (final c in inCols) cell(c.label, style: head),
              cell('In', style: head),
              for (final c in outCols) cell(c.label, style: head),
              cell('Out', style: head),
              cell('Net', style: head),
              cell('Running', style: head),
            ],
          ),
          for (final h in r.hours)
            TableRow(
              decoration: h.isFuture ? BoxDecoration(color: isDark ? Colors.black12 : const Color(0xFFF8FAFC)) : null,
              children: [
                cell(DateFormat('HH:mm').format(h.start), left: true, colour: h.isFuture ? Colors.grey : null),
                for (final c in inCols) cell(h.isFuture ? '' : _cell(h.input[c])),
                cell(h.isFuture ? '' : _cell(h.totalIn), style: head),
                for (final c in outCols) cell(h.isFuture ? '' : _cell(h.output[c])),
                cell(h.isFuture ? '' : _cell(h.totalOut), style: head),
                cell(h.isFuture || h.net == 0 ? '' : _signed(h.net)),
                cell(h.isFuture ? '' : _signed(h.running), style: head),
              ],
            ),
        ],
      ),
    );
  }

  Widget _totals(String title, List<(String, double)> rows, double total, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        if (rows.isEmpty)
          Text('None recorded', style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600])),
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
                Text('${_ml(value)} mL', style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
        const Divider(height: 12),
        Row(
          children: [
            Expanded(child: Text('Total ${title.toLowerCase()}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
            Text('${_ml(total)} mL', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ],
        ),
      ],
    );
  }
}
