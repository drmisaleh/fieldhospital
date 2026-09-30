/// Builds Markdown tables of vitals and labs from the source systems.
///
/// Clinicians want recent labs and observations inside the narrative. Typing
/// them is the one thing the record must not do: those values already exist,
/// hand-copying them cannot be queried, and a value transcribed today reads as
/// a statement about today for as long as the note exists.
/// `ClinicalNoteCopyForward.neverCopied` refuses to carry `vitals`, `labs`,
/// `labResults` and `investigations` forward for exactly that reason, and
/// names the remedy: §15, the composer inserts today's values from the source
/// systems, which is both current and attributable. Typing a table by hand
/// would walk straight back into what that rule exists to prevent.
///
/// So the table is generated, at insert time, like every other SmartLink — and
/// it carries the window it covers in its own heading, because a table of
/// observations without a time on it is read as "now" forever.
library;

import 'package:intl/intl.dart';

import '../../models/lab_models.dart';
import '../../models/smart_tools/fishbone.dart';
import '../../models/vital_entry.dart';
import 'smart_link_resolver.dart';

/// One column of a generated table: its heading, and how to read a row.
typedef _Column<T> = (String label, String? Function(T) read);

final DateFormat _stamp = DateFormat('d MMM HH:mm');
final DateFormat _day = DateFormat('d MMM');

extension SmartLinkTables on SmartLinkContext {
  /// The recent observations as a Markdown table, most recent first.
  ///
  /// Columns nothing was recorded in are left out rather than printed empty:
  /// a column of dashes reads as "measured and normal", which is not what an
  /// absent observation means.
  String formatVitalsTable({int maxRows = 6}) {
    final rows = [...recentVitals]
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final recent = rows.take(maxRows).toList();
    if (recent.isEmpty) return 'No vitals recorded';

    final columns = <_Column<VitalEntry>>[
      ('Time', (v) => _stamp.format(v.timestamp)),
      ('BP', (v) => _blank(v.bloodPressure)),
      ('HR', (v) => v.heartRate?.toString()),
      ('RR', (v) => v.respiratoryRate?.toString()),
      ('SpO2', (v) => v.spo2 == null ? null : '${v.spo2}%'),
      ('Temp', (v) => v.temperature?.toStringAsFixed(1)),
      ('Pain', (v) => v.painLevel == null ? null : '${v.painLevel}/10'),
      ('Glucose', (v) => v.bloodGlucoseLevel?.toStringAsFixed(1)),
      ('AVPU', (v) => _blank(v.consciousLevel)),
    ];

    return '${_heading('Vitals', recent.map((v) => v.timestamp), now)}\n\n'
        '${_table(columns, recent)}';
  }

  /// Recent results as a Markdown table, most recent first.
  ///
  /// The flag column is what makes this worth generating rather than typing:
  /// it comes from the laboratory's own interpretation, not from whoever is
  /// writing the note.
  String formatLabsTable({int maxRows = 20}) {
    final rows = [...recentLabs]
      ..sort((a, b) => b.reportedAt.compareTo(a.reportedAt));
    final recent = rows.take(maxRows).toList();
    if (recent.isEmpty) return 'No results reported';

    final columns = <_Column<LabResult>>[
      ('Test', (r) => _blank(r.componentName) ?? r.componentCode),
      ('Result', _labValue),
      ('Reference', _labReference),
      ('Flag', (r) => r.flag.isAbnormal ? r.flag.label : null),
      ('Reported', (r) => _stamp.format(r.reportedAt)),
    ];

    return '${_heading('Labs', recent.map((r) => r.reportedAt), now)}\n\n'
        '${_table(columns, recent)}';
  }

  /// The metabolic panel as a fishbone fence (see `Fishbone`).
  String formatFishboneBmp() => _fishbone(FishboneKind.bmp, const {
    'Na': ['na', 'cmp_na', 'sodium'],
    'K': ['k', 'cmp_k', 'potassium'],
    'Cl': ['cl', 'cmp_cl', 'chloride'],
    'HCO3': ['hco3', 'cmp_hco3', 'co2', 'bicarbonate'],
    'BUN': ['bun', 'cmp_bun', 'urea'],
    'Cr': ['creatinine', 'creat', 'cmp_creat'],
    'Glu': ['glucose', 'glu', 'cmp_glu', 'bg'],
  });

  /// The blood count as a fishbone fence (see `Fishbone`).
  String formatFishboneCbc() => _fishbone(FishboneKind.cbc, const {
    'WBC': ['wbc', 'cmp_wbc', 'white blood cells'],
    'Hb': ['hb', 'hgb', 'cmp_hb', 'hemoglobin', 'haemoglobin'],
    'Hct': ['hct', 'cmp_hct', 'hematocrit', 'haematocrit'],
    'Plt': ['plt', 'cmp_plt', 'platelets'],
  });

  /// Fills each slot from the most recent result its aliases match, and
  /// stamps the window like every other generated block. A fishbone with
  /// nothing on it says so in words instead.
  String _fishbone(FishboneKind kind, Map<String, List<String>> aliases) {
    final found = <String, LabResult>{};
    for (final entry in aliases.entries) {
      final r = _findRecentLab(entry.value);
      if (r != null) found[entry.key] = r;
    }
    if (found.isEmpty) return 'No results reported';

    final fishbone = Fishbone(kind, {
      for (final e in found.entries) e.key: _fishboneValue(e.value),
    });
    final title = '${kind.title} Fishbone';
    return '${_heading(title, found.values.map((r) => r.reportedAt), now)}\n\n'
        '${fishbone.toFence()}';
  }

  LabResult? _findRecentLab(Iterable<String> aliases) {
    final lowerAliases = aliases.map((a) => a.toLowerCase()).toSet();
    final matches = recentLabs.where((r) {
      final code = r.componentCode.toLowerCase();
      final name = r.componentName.toLowerCase();
      return lowerAliases.contains(code) ||
          lowerAliases.any((a) => name.contains(a));
    }).toList();
    if (matches.isEmpty) return null;
    matches.sort((a, b) => b.reportedAt.compareTo(a.reportedAt));
    return matches.first;
  }

  FishboneValue? _fishboneValue(LabResult r) {
    final text = r.numericValue != null
        ? _trimZeros(r.numericValue!)
        : _blank(r.textValue);
    if (text == null) return null;
    final flag = r.flag.isCritical
        ? FishboneFlag.critical
        : (r.flag.isAbnormal ? FishboneFlag.abnormal : FishboneFlag.normal);
    return FishboneValue(text, flag);
  }
}

String? _labValue(LabResult r) {
  final value = r.numericValue != null
      ? _trimZeros(r.numericValue!)
      : _blank(r.textValue);
  if (value == null) return null;
  final unit = _blank(r.unit);
  return unit == null ? value : '$value $unit';
}

String? _labReference(LabResult r) {
  final text = _blank(r.refRangeText);
  if (text != null) return text;
  final low = r.refRangeLow;
  final high = r.refRangeHigh;
  if (low == null && high == null) return null;
  if (low == null) return '< ${_trimZeros(high!)}';
  if (high == null) return '> ${_trimZeros(low)}';
  return '${_trimZeros(low)}-${_trimZeros(high)}';
}

String _trimZeros(double value) {
  final fixed = value.toStringAsFixed(2);
  return fixed.endsWith('.00')
      ? value.toStringAsFixed(0)
      : fixed.replaceFirst(RegExp(r'0$'), '');
}

String? _blank(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

/// Says what the table covers and when it was taken.
///
/// Without this a reader next week sees a table of numbers with nothing on it
/// to say they are a week old, which is §19's harm restated in a grid.
String _heading(String title, Iterable<DateTime> stamps, DateTime? now) {
  final sorted = stamps.toList()..sort();
  final first = sorted.first;
  final last = sorted.last;
  final window = _day.format(first) == _day.format(last)
      ? _day.format(last)
      : '${_day.format(first)}-${_day.format(last)}';
  return '**$title** ($window, inserted ${_stamp.format(now ?? DateTime.now())})';
}

/// Renders [rows] as a Markdown table, dropping columns nothing filled in.
String _table<T>(List<_Column<T>> columns, List<T> rows) {
  final used = <_Column<T>>[];
  for (final column in columns) {
    if (rows.any((row) => _blank(column.$2(row)) != null)) used.add(column);
  }
  if (used.isEmpty) return 'No values recorded';

  final buffer = StringBuffer()
    ..writeln('| ${used.map((c) => _cell(c.$1)).join(' | ')} |')
    ..writeln('|${used.map((_) => '---').join('|')}|');

  for (final row in rows) {
    final cells = used.map((c) => _cell(_blank(c.$2(row)) ?? '-'));
    buffer.writeln('| ${cells.join(' | ')} |');
  }
  return buffer.toString().trimRight();
}

/// Makes one value safe to sit in a table cell.
///
/// A pipe in a result would split the row into an extra column, and a newline
/// would end the table early — so a value that contains either is repaired
/// rather than allowed to corrupt the grid around it.
String _cell(String value) =>
    value.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' ').replaceAll('|', '/');
