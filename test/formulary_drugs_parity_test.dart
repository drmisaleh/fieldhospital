// drugs (20261112100000) holds TherapeuticClass.name and a ceiling in one of
// DrugFormulary.doseUnits. A value the enum has and a check does not is a
// drug nobody can save; one the check has and the enum does not reads back
// wrong.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';

void main() {
  final sql = File('supabase/migrations/20261112100000_formulary_drugs.sql').readAsStringSync();

  Set<String> quoted(String text) => RegExp(r"'(\w+)'").allMatches(text).map((m) => m.group(1)!).toSet();

  test('the class check allows exactly the TherapeuticClass names', () {
    final check = RegExp(r'drugs_therapeutic_class_check check \(therapeutic_class in \((.*?)\)\)', dotAll: true)
        .firstMatch(sql);
    expect(check, isNotNull, reason: 'check constraint not found');
    expect(quoted(check!.group(1)!), TherapeuticClass.values.map((c) => c.name).toSet());
  });

  test('a ceiling may be in exactly the dose units a product is prescribed in', () {
    final check = RegExp(r'max_daily_dose_unit in \((.*?)\)', dotAll: true).firstMatch(sql);
    expect(check, isNotNull, reason: 'unit check not found');
    expect(quoted(check!.group(1)!), DrugFormulary.doseUnits.toSet());
  });
}
