import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/casualty_board.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';

// The ER list was never sorted (er_portal_view.dart:148 built .toList() straight
// off the stream), so rows reshuffled on every CDC event and RED could render below GREEN.
//
// This test asserts that when an incoming stream of encounters arrives in random order
// (e.g. GREEN, then RED, then YELLOW, then UNTRIAGED), CasualtyBoard.order produces
// an unambiguous, clinically sound order where untriaged and immediate casualties
// strictly precede delayed and minor ones.

void main() {
  test('regression: encounters arriving in arbitrary stream order are sorted by acuity', () {
    final now = DateTime(2026, 9, 19, 12, 0, 0);

    final green = ClinicalService(
      id: 'enc-green',
      patientId: 'p-green',
      type: ServiceType.er,
      timestamp: now.subtract(const Duration(minutes: 40)),
      triageLevel: ErTriageLevel.nonUrgent,
    );
    final yellow = ClinicalService(
      id: 'enc-yellow',
      patientId: 'p-yellow',
      type: ServiceType.er,
      timestamp: now.subtract(const Duration(minutes: 30)),
      triageLevel: ErTriageLevel.urgent,
    );
    final red = ClinicalService(
      id: 'enc-red',
      patientId: 'p-red',
      type: ServiceType.er,
      timestamp: now.subtract(const Duration(minutes: 10)),
      triageLevel: ErTriageLevel.immediate,
    );
    final untriaged = ClinicalService(
      id: 'enc-untriaged',
      patientId: 'p-untriaged',
      type: ServiceType.er,
      timestamp: now.subtract(const Duration(minutes: 5)),
      triageLevel: null,
    );

    // Encounters provided in arbitrary arrival / stream order:
    final streamList = [green, yellow, red, untriaged];

    final ordered = CasualtyBoard.order(
      streamList,
      patientsById: const {},
      now: now,
    );

    final ids = ordered.map((r) => r.encounter.id).toList();

    // Untriaged must be first (unassessed risk), followed by RED, then YELLOW, then GREEN
    expect(ids, equals(['enc-untriaged', 'enc-red', 'enc-yellow', 'enc-green']));
  });
}
