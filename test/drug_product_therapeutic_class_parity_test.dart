// drug_products.therapeutic_class holds TherapeuticClass.name. A value the
// enum has and the check does not is a product nobody can save; one the
// check has and the enum does not reads back as 'other'.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';

void main() {
  final sql = File(
    'supabase/migrations/20260927100000_drug_products_have_a_therapeutic_class.sql',
  ).readAsStringSync();

  test('the check allows exactly the TherapeuticClass names', () {
    final check = RegExp(
      r'drug_products_therapeutic_class_check check \(therapeutic_class in \((.*?)\)\)',
      dotAll: true,
    ).firstMatch(sql);
    expect(check, isNotNull, reason: 'check constraint not found');

    final allowed = RegExp(r"'(\w+)'")
        .allMatches(check!.group(1)!)
        .map((m) => m.group(1)!)
        .toSet();
    expect(allowed, TherapeuticClass.values.map((c) => c.name).toSet());
  });

  test('every class the backfill assigns is one the check allows', () {
    final backfill = RegExp(r"\('[^']+', '(\w+)'\)")
        .allMatches(sql)
        .map((m) => m.group(1)!)
        .toSet();
    final names = TherapeuticClass.values.map((c) => c.name).toSet();
    expect(backfill, isNotEmpty);
    expect(names.containsAll(backfill), isTrue,
        reason: 'unknown: ${backfill.difference(names)}');
  });

  test('the default is the enum fallback', () {
    expect(sql, contains("therapeutic_class text not null default 'other'"));
    expect(TherapeuticClass.fromString(null), TherapeuticClass.other);
  });
}
