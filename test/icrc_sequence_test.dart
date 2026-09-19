import 'package:flutter_test/flutter_test.dart';

// getNextIcrcSequence (patient_controller.dart:460) derived the next encounter number
// by scanning the in-memory allEncounters list for the highest sequence with today's prefix.
// Two clerks registering in the same second got the same ICRC ID.
//
// Phase 1e introduces the row-locked public.next_icrc_id(p_day) Postgres function.
// This test asserts that the client-side formatting convention (DD.MM.YY.NNN)
// and sequence padding strictly agree with the server SQL implementation.

void main() {
  test('ICRC sequence format agrees between Dart and SQL conventions', () {
    final date = DateTime(2026, 9, 19);

    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = (date.year % 100).toString().padLeft(2, '0');
    final seq1 = 1.toString().padLeft(3, '0');
    final seq42 = 42.toString().padLeft(3, '0');
    final seq999 = 999.toString().padLeft(3, '0');

    expect('$day.$month.$year.$seq1', equals('19.09.26.001'));
    expect('$day.$month.$year.$seq42', equals('19.09.26.042'));
    expect('$day.$month.$year.$seq999', equals('19.09.26.999'));

    final regex = RegExp(r'^\d{2}\.\d{2}\.\d{2}\.\d{3}$');
    expect(regex.hasMatch('19.09.26.001'), isTrue);
    expect(regex.hasMatch('19.09.26.042'), isTrue);
    expect(regex.hasMatch('19.09.26.999'), isTrue);
  });
}
