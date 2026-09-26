import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/notes/encounter_notes_tab.dart';

/// The Notes tab's split between the list and the draft pane: what it is
/// before anyone drags it, and how a dragged width is kept in bounds.
void main() {
  const divider = NotesSplit.dividerWidth;

  test('undragged, the list takes about a third, clamped as before', () {
    final s = NotesSplit.fit(1000, null);
    expect(s.list, 320);
    expect(s.draft, 1000 - divider - 320);

    expect(NotesSplit.fit(768, null).list, 260, reason: 'never narrower');
    expect(NotesSplit.fit(2000, null).list, 340, reason: 'never wider');
  });

  test('a dragged width is honoured, and the two add up', () {
    final s = NotesSplit.fit(1200, 700);
    expect(s.draft, 700);
    expect(s.list + s.draft + divider, 1200);
  });

  test('the draft pane cannot go below the composer minimum', () {
    expect(NotesSplit.fit(1200, 100).draft, NotesSplit.minDraftWidth);
  });

  test('the list keeps its minimum when the pane is dragged too wide', () {
    final s = NotesSplit.fit(1200, 5000);
    expect(s.list, NotesSplit.minListWidth);
    expect(s.draft, 1200 - divider - NotesSplit.minListWidth);
  });

  test('a body too narrow for both minimums gives the list its own', () {
    final s = NotesSplit.fit(600, 500);
    expect(s.list, NotesSplit.minListWidth);
    expect(s.draft, 600 - divider - NotesSplit.minListWidth);
  });
}
