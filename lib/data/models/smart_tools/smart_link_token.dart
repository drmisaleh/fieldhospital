/// A `@TOKEN@` the resolver knows, with the words a menu shows for it.
///
/// The resolver's switch is the list of tokens that do something; this is
/// the same list with a title and a category, so that typing `@` can offer
/// them the way `.` offers phrases, and the toolbar menu names the same ones.
class SmartLinkToken {
  /// The name between the `@` signs, e.g. `NAME`.
  final String code;
  final String title;
  final String category;
  final String description;

  const SmartLinkToken({
    required this.code,
    required this.title,
    required this.category,
    required this.description,
  });

  /// The text the resolver replaces, e.g. `@NAME@`.
  String get token => '@$code@';
}

/// Every token [SmartLinkResolver] resolves, in the order a menu lists them.
abstract final class SmartLinkCatalog {
  static const List<SmartLinkToken> all = [
    SmartLinkToken(
      code: 'NAME',
      title: 'Patient Name',
      category: 'Patient',
      description: 'The name on the record, or the unidentified label',
    ),
    SmartLinkToken(
      code: 'MRN',
      title: 'Medical Record Number',
      category: 'Patient',
      description: 'The hospital record number, e.g. 10000011',
    ),
    SmartLinkToken(
      code: 'AGE',
      title: 'Patient Age',
      category: 'Patient',
      description: 'Age from the date of birth, estimated if it is',
    ),
    SmartLinkToken(
      code: 'GENDER',
      title: 'Gender',
      category: 'Patient',
      description: 'Gender as recorded',
    ),
    SmartLinkToken(
      code: 'DOB',
      title: 'Date of Birth',
      category: 'Patient',
      description: 'Date of birth, marked when estimated',
    ),
    SmartLinkToken(
      code: 'BLOOD_GROUP',
      title: 'Blood Group',
      category: 'Patient',
      description: 'Blood group if known',
    ),
    SmartLinkToken(
      code: 'ALLERGIES',
      title: 'Allergies',
      category: 'Patient',
      description: 'Recorded allergies, NKDA, or that none are recorded',
    ),
    SmartLinkToken(
      code: 'MEDS',
      title: 'Active Medications',
      category: 'Patient',
      description: 'Medications currently active on this encounter',
    ),
    SmartLinkToken(
      code: 'TRIAGE',
      title: 'Triage Category',
      category: 'Encounter',
      description: 'The triage category of this encounter',
    ),
    SmartLinkToken(
      code: 'CHIEF_COMPLAINT',
      title: 'Chief Complaint',
      category: 'Encounter',
      description: 'The presenting complaint as recorded',
    ),
    SmartLinkToken(
      code: 'VITALS',
      title: 'Latest Vitals',
      category: 'Vitals',
      description: 'The most recent set of vital signs in one line',
    ),
    SmartLinkToken(
      code: 'VITALS_TABLE',
      title: 'Recent Vitals table',
      category: 'Vitals',
      description: 'Recent observations as a table, newest first',
    ),
    SmartLinkToken(
      code: 'BP',
      title: 'Blood Pressure',
      category: 'Vitals',
      description: 'Latest blood pressure',
    ),
    SmartLinkToken(
      code: 'HR',
      title: 'Heart Rate',
      category: 'Vitals',
      description: 'Latest heart rate',
    ),
    SmartLinkToken(
      code: 'RR',
      title: 'Respiratory Rate',
      category: 'Vitals',
      description: 'Latest respiratory rate',
    ),
    SmartLinkToken(
      code: 'SPO2',
      title: 'Oxygen Saturation',
      category: 'Vitals',
      description: 'Latest SpO2',
    ),
    SmartLinkToken(
      code: 'TEMP',
      title: 'Temperature',
      category: 'Vitals',
      description: 'Latest temperature',
    ),
    SmartLinkToken(
      code: 'LABS_TABLE',
      title: 'Recent Labs table',
      category: 'Results',
      description: 'Reported lab results as a table',
    ),
    SmartLinkToken(
      code: 'BMP_FISHBONE',
      title: 'BMP Fishbone',
      category: 'Results',
      description: 'Clinical shorthand diagram for Basic Metabolic Panel (Chem-7)',
    ),
    SmartLinkToken(
      code: 'CBC_FISHBONE',
      title: 'CBC Fishbone',
      category: 'Results',
      description: 'Clinical shorthand diagram for Complete Blood Count',
    ),
    SmartLinkToken(
      code: 'DATE',
      title: "Today's Date",
      category: 'Now',
      description: 'The date this is inserted',
    ),
    SmartLinkToken(
      code: 'TIME',
      title: 'Current Time',
      category: 'Now',
      description: 'The time this is inserted',
    ),
    SmartLinkToken(
      code: 'CLINICIAN',
      title: 'Clinician',
      category: 'Now',
      description: 'The name of the clinician writing',
    ),
  ];

  /// The tokens whose code, title or category contains [query], in catalog
  /// order. An empty query is every token.
  static List<SmartLinkToken> search(String query) {
    final q = query.toLowerCase();
    if (q.isEmpty) return all;
    return [
      for (final t in all)
        if (t.code.toLowerCase().contains(q) ||
            t.title.toLowerCase().contains(q) ||
            t.category.toLowerCase().contains(q))
          t,
    ];
  }
}
