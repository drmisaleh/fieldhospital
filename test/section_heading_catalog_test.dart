// One list and one rule behind every way of adding a section.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/section_heading_catalog.dart';

const template = [
  NoteSectionSpec('subjective', 'Subjective', hint: 'What the patient says'),
  NoteSectionSpec('plan', 'Plan'),
];

void main() {
  test("the template's missing sections come first, then the common ones", () {
    final offers = SectionHeadingCatalog.offer(
      '## Subjective\nFine.',
      template,
    );
    expect(offers.first.title, 'Plan');
    expect(offers.first.fromTemplate, isTrue);
    expect(offers.skip(1).every((o) => !o.fromTemplate), isTrue);
    expect(offers.map((o) => o.title), contains('Assessment'));
  });

  test('a heading the note already has is not offered again', () {
    final titles = SectionHeadingCatalog.offer(
      '## Subjective\nFine.\n\n## Plan\nHome.\n\n## Assessment\nWell.',
      template,
    ).map((o) => o.title);
    expect(titles, isNot(contains('Subjective')));
    expect(titles, isNot(contains('Plan')));
    expect(titles, isNot(contains('Assessment')));
  });

  test('a template title is never doubled from the common list', () {
    const t = [NoteSectionSpec('assessment', 'Assessment')];
    final titles = SectionHeadingCatalog.offer('', t).map((o) => o.title);
    expect(titles.where((x) => x == 'Assessment'), hasLength(1));
  });

  test('the query narrows by title, case-insensitively', () {
    final titles = SectionHeadingCatalog.offer(
      '',
      template,
      query: 'PLAN',
    ).map((o) => o.title).toList();
    expect(titles, ['Plan']);
  });

  test('a heading the note already has in different casing is not offered again', () {
    final titles = SectionHeadingCatalog.offer(
      '## subjective\nFine.\n\n## PLAN\nHome.\n\n## assessment\nWell.',
      template,
    ).map((o) => o.title);
    expect(titles, isNot(contains('Subjective')));
    expect(titles, isNot(contains('Plan')));
    expect(titles, isNot(contains('Assessment')));
  });
}
