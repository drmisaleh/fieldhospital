/// Centralized utility for consistent DateTime serialization, deserialization,
/// and timezone handling across Supabase (PostgreSQL `timestamptz` / `date`)
/// and the Flutter application layer.
class AppDateTimeUtils {
  /// Safely parses an incoming ISO-8601 string, integer timestamp, or DateTime
  /// from Supabase / JSON into a local [DateTime].
  ///
  /// Returns `null` if [val] is null or empty.
  static DateTime? parseToLocal(dynamic val) {
    if (val == null) return null;
    if (val is DateTime) return val.toLocal();
    if (val is String) {
      final trimmed = val.trim();
      if (trimmed.isEmpty) return null;
      final parsed = DateTime.tryParse(trimmed);
      return parsed?.toLocal();
    }
    if (val is int) {
      return DateTime.fromMillisecondsSinceEpoch(val).toLocal();
    }
    return null;
  }

  /// Parses an incoming value into a local [DateTime], returning [fallback] or
  /// [DateTime.now()] if parsing returns null.
  static DateTime parseToLocalRequired(dynamic val, {DateTime? fallback}) {
    return parseToLocal(val) ?? fallback ?? DateTime.now();
  }

  /// Formats a [DateTime] to a UTC ISO-8601 string (`...Z`) for writing to
  /// Supabase PostgreSQL `timestamptz` columns and RPC parameters.
  ///
  /// This ensures that PostgreSQL stores the exact point in time in UTC without
  /// relying on database server timezone configuration.
  static String? toUtcIso(DateTime? dt) {
    if (dt == null) return null;
    return dt.toUtc().toIso8601String();
  }

  /// Required non-null version of [toUtcIso].
  static String toUtcIsoRequired(DateTime dt) {
    return dt.toUtc().toIso8601String();
  }

  /// Formats a [DateTime] as a date-only string (`YYYY-MM-DD`) for writing to
  /// Supabase PostgreSQL `date` columns (e.g., date of birth).
  static String? toDateOnlyIso(DateTime? dt) {
    if (dt == null) return null;
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Required non-null version of [toDateOnlyIso].
  static String toDateOnlyIsoRequired(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Parses a date-only value (e.g. `YYYY-MM-DD`) into a local [DateTime] representing
  /// local midnight of that calendar day, avoiding UTC offset shifts.
  static DateTime? parseDateOnly(dynamic val) {
    if (val == null) return null;
    if (val is DateTime) {
      return DateTime(val.year, val.month, val.day);
    }
    if (val is String) {
      final trimmed = val.trim();
      if (trimmed.isEmpty) return null;
      // Handle YYYY-MM-DD
      if (trimmed.length == 10 && trimmed[4] == '-' && trimmed[7] == '-') {
        final parts = trimmed.split('-');
        final y = int.tryParse(parts[0]);
        final m = int.tryParse(parts[1]);
        final d = int.tryParse(parts[2]);
        if (y != null && m != null && d != null) {
          return DateTime(y, m, d);
        }
      }
      final parsed = DateTime.tryParse(trimmed);
      if (parsed != null) {
        final local = parsed.toLocal();
        return DateTime(local.year, local.month, local.day);
      }
    }
    return null;
  }

  /// Required version of [parseDateOnly].
  static DateTime parseDateOnlyRequired(dynamic val, {DateTime? fallback}) {
    return parseDateOnly(val) ?? fallback ?? DateTime.now();
  }
}
