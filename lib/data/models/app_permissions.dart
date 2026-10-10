/// Role ids the system itself depends on.
///
/// Roles are dynamic rows in `public.roles`, `admin` included. It used to be
/// the exception: it bypassed every permission check, in `can()`, in
/// `RoleDefinition.hasPermission` and in the database's `has_permission()`.
/// That was a bootstrap from the days when roles had just become rows, and it
/// grew into the widest implicit grant in the system — a rule with nothing on
/// the roles screen to show it, no way to narrow it for one permission, and
/// nothing to audit. 20260922900000 removed it from all three.
///
/// `admin` now holds its permissions explicitly and is subject to the same
/// checks as everybody else. What it still is, and what this constant is for,
/// is the identity that manages roles, profiles and users — `is_admin()` in
/// Postgres and the `isAdmin` checks in the dashboard ask that question, and
/// they are a different question from "may they do X".
class AppRoles {
  static const admin = 'admin';
}

/// Granular system capabilities for Role-Based Access Control (RBAC).
class AppPermissionItem {
  final String code;
  final String label;
  final String category;
  final String description;

  const AppPermissionItem({
    required this.code,
    required this.label,
    required this.category,
    required this.description,
  });
}

class AppPermissions {
  // --- Intake & Encounters ---
  static const createEncounter = 'create_encounter';
  static const editEncounter = 'edit_encounter';
  static const closeEncounter = 'close_encounter';
  static const triagePatient = 'triage_patient';
  static const declareMci = 'declare_mci';
  static const mergePatient = 'merge_patient';

  /// Open the Patient Directory: the hospital-wide register of every patient,
  /// searchable by name and ID, and the same search in the command palette.
  ///
  /// Deliberately separate from [viewPatientChart]. Browsing everyone the
  /// hospital has ever seen is a wider power than opening the chart of a
  /// patient a portal has put in front of you, and a ward that works from its
  /// own census has no need of the register.
  static const accessPatientDirectory = 'access_patient_directory';

  /// Open a patient's record: the patient chart, the timeline, and every
  /// encounter view, whichever portal or link leads there.
  ///
  /// Checked once, at the workspace shell, for every location that names a
  /// patient or an encounter, so a link from a lab request or a hand-typed
  /// URL cannot step around it. Bench roles — the laboratory, radiology —
  /// work from the request in front of them and do not hold it by default.
  static const viewPatientChart = 'view_patient_chart';

  // --- Measurements & Nursing Care ---
  static const recordVitals = 'record_vitals';
  static const recordAnthropometrics = 'record_anthropometrics';
  static const recordFluids = 'record_fluids';
  static const nursingCarePlans = 'nursing_care_plans';

  /// Entering an order a doctor gave by voice or telephone, for that doctor
  /// to cosign (enter_verbal_order). It rode on nursingCarePlans, so no role
  /// could keep the ward's care plans without also taking telephone orders.
  static const enterVerbalOrder = 'enter_verbal_order';

  /// Giving an order by voice or telephone - being named as the doctor who
  /// gave it - and cosigning it (cosign_order). It was whoever may place
  /// orders, which left out the specialists who prescribe without writing
  /// plans: an anaesthetist's order from theatre could not be taken.
  static const cosignVerbalOrder = 'cosign_verbal_order';

  // --- Clinical Decisions ---
  static const addDiagnosis = 'add_diagnosis';
  static const createClinicalPlan = 'create_clinical_plan';
  static const enterProgressNote = 'enter_progress_note';
  static const signClinicalNote = 'sign_clinical_note';
  static const cosignClinicalNote = 'cosign_clinical_note';
  static const amendClinicalNote = 'amend_clinical_note';
  static const readSensitiveNote = 'read_sensitive_note';

  /// Take a patient's consent, record a refusal or a withdrawal, or record
  /// an emergency override (record_consent). Every role that places orders
  /// and the anaesthetist hold it; a senior nurse who takes consent for a
  /// bedside procedure is given it on the roles screen.
  static const recordConsent = 'record_consent';

  /// Confirm, after the fact, another doctor's emergency override
  /// (cosign_emergency_consent). Never one's own.
  static const cosignEmergencyConsent = 'cosign_emergency_consent';

  /// Record an allergy or intolerance, say a patient has none (NKDA), and
  /// mark the list reviewed.
  static const recordAllergy = 'record_allergy';

  /// Confirm or refute an allergy, or strike one out as entered in error.
  static const verifyAllergy = 'verify_allergy';

  /// Record what a patient reports of their history (operations elsewhere,
  /// transfusions, home medicines, family and social history, past
  /// conditions) and mark its sections reviewed.
  static const updatePatientHistory = 'update_patient_history';

  // --- Medication & Pharmacy ---
  static const prescribeMedication = 'prescribe_medication';
  static const modifyMedicationOrder = 'modify_medication_order';
  static const administerMedication = 'administer_medication';
  static const dispenseMedication = 'dispense_medication';
  static const verifyMedicationOrder = 'verify_medication_order';
  static const manageStock = 'manage_stock';
  static const requestWardStock = 'request_ward_stock';

  // --- Surgery & Perioperative ---
  static const accessOtPortal = 'access_ot_portal';
  static const scheduleSurgery = 'schedule_surgery';
  static const editSurgicalChecklist = 'edit_surgical_checklist';
  static const editAnesthesiaRecord = 'edit_anesthesia_record';
  static const editPerioperativeNursing = 'edit_perioperative_nursing';
  static const editOperativeNote = 'edit_operative_note';
  static const managePacu = 'manage_pacu';

  // --- Portals & Diagnostics ---
  static const accessErPortal = 'access_er_portal';
  static const accessOpdPortal = 'access_opd_portal';
  static const accessInpatientPortal = 'access_inpatient_portal';
  static const viewAllWards = 'view_all_wards';
  static const accessLabPortal = 'access_lab_portal';
  static const enterLabResults = 'enter_lab_results';

  /// Draw a specimen and send it. Ward work, and deliberately not
  /// [enterLabResults]: the person holding the tube is rarely the person who
  /// will run it, and receiving it stays the laboratory's to record.
  static const collectSpecimen = 'collect_specimen';

  /// Maintain the laboratory's test catalog: which tests are orderable, their
  /// components, reference ranges, panic thresholds, specimen types and
  /// send-out routing.
  ///
  /// Deliberately not [configureFacility]: the catalog is the laboratory's
  /// vocabulary, and a reference range is a clinical fact the laboratory
  /// owns. A facility administrator who manages wards and beds should not
  /// need, nor automatically hold, the power to change what "normal
  /// potassium" means. And not [enterLabResults] either: entering a value is
  /// routine bench work, while changing the range every value is flagged
  /// against reshapes every future result.
  static const manageLabCatalog = 'manage_lab_catalog';
  static const accessRadiologyPortal = 'access_radiology_portal';
  static const uploadImaging = 'upload_imaging';

  /// Keeping the imaging study catalog (20261224300000): which studies may
  /// be ordered, who performs each, whether it can be done at the bedside,
  /// and which are referred to another hospital. Not [uploadImaging]:
  /// reporting a study is not deciding what may be asked for.
  static const manageImagingCatalog = 'manage_imaging_catalog';

  /// Performing and reporting an ultrasound, and recording an eFAST
  /// (20261224300001). Ultrasound is a doctor's examination here, not the
  /// radiographers': [uploadImaging] does not report one.
  static const performUltrasound = 'perform_ultrasound';
  static const accessPharmacyPortal = 'access_pharmacy_portal';

  // --- Rehabilitation & Psychosocial ---
  static const accessPhysioPortal = 'access_physio_portal';
  static const recordPhysioSession = 'record_physio_session';
  static const accessMhpssPortal = 'access_mhpss_portal';
  static const recordMhpssSession = 'record_mhpss_session';

  /// Read a sealed MHPSS session narrative.
  ///
  /// Checked with `has_permission_strict()` rather than `has_permission()`.
  ///
  /// The two now behave identically — 20260922900000 removed the admin
  /// short-circuit from the ordinary check — and the seal keeps its own
  /// function anyway, with its own body rather than a wrapper, so that a
  /// convenience bypass re-added to `has_permission()` cannot reach a
  /// counselling narrative.
  ///
  /// Deliberately separate from [recordMhpssSession] as well: a clerk may
  /// book contacts and mark attendance without reading a word of anyone's
  /// counselling.
  ///
  /// It also lifts the confidentiality gate on a hidden MHPSS episode; see
  /// docs/therapies-design.md.
  static const readMhpssNote = 'read_mhpss_note';

  // --- Blood Bank ---
  /// See the unit registry and what is on the shelf.
  static const accessBloodBank = 'access_blood_bank';

  /// Receive, screen, discard. Deliberately separate from [accessBloodBank]:
  /// a clinician needs to know whether there are two O-negatives without
  /// being able to book them in or throw them away.
  static const manageBloodBank = 'manage_blood_bank';

  /// Put a unit into a named patient's hands: issue, return, emergency
  /// release, MTP. Separate from [manageBloodBank] so a facility that issues
  /// from a ward fridge can grant it to nursing without also handing over the
  /// power to book units in and discard them.
  static const issueBlood = 'issue_blood';

  // --- Staffing & Duty Roster ---
  /// Build and edit rosters: create shifts, add departments, assign staff.
  static const manageRoster = 'manage_roster';

  /// Move a roster out of draft. Deliberately separate from [manageRoster]:
  /// a ward clerk may draft the roster that only a matron publishes.
  static const publishRoster = 'publish_roster';

  /// Maintain the roster's vocabulary — departments, duty roles and the
  /// per-department templates. Changing these reshapes every future roster,
  /// so it is not the same privilege as filling in this week's.
  static const configureRoster = 'configure_roster';

  // --- Administration & Safety ---
  static const manageUsers = 'manage_users';
  static const manageRoles = 'manage_roles';
  static const viewAuditLogs = 'view_audit_logs';
  static const configureFacility = 'configure_facility';

  /// Build the checkpoint forms an encounter is asked to fill in: their
  /// fields, field types and options, when each falls due, and whether it
  /// holds discharge. Not [configureFacility]: the questions a department
  /// asks at admission or after an operation are clinical content, and a
  /// required form can stop a patient going home.
  static const manageCheckpointForms = 'manage_checkpoint_forms';

  /// Write the consent forms a patient is shown, in each language, and
  /// their listed risks. A form that has been used is not edited; a change
  /// is a new version. Not [configureFacility]: what a patient is told
  /// before an operation is clinical content.
  static const manageConsentTemplates = 'manage_consent_templates';
  static const deleteRecords = 'delete_records';

  static const List<AppPermissionItem> all = [
    // Intake & Encounters
    AppPermissionItem(
      code: createEncounter,
      label: 'Create Encounter',
      category: 'Intake & Encounters',
      description: 'Register and initiate new OPD, ER, or Inpatient encounters',
    ),
    AppPermissionItem(
      code: editEncounter,
      label: 'Edit Encounter',
      category: 'Intake & Encounters',
      description: 'Update encounter details, triage status, and encounter metadata',
    ),
    AppPermissionItem(
      code: closeEncounter,
      label: 'Discharge / Close Encounter',
      category: 'Intake & Encounters',
      description: 'Discharge patients, complete encounters, and generate discharge summaries',
    ),
    AppPermissionItem(
      code: accessPatientDirectory,
      label: 'Open Patient Directory',
      category: 'Intake & Encounters',
      description: 'Browse and search the register of every patient in the hospital',
    ),
    AppPermissionItem(
      code: viewPatientChart,
      label: 'Open Patient Chart',
      category: 'Intake & Encounters',
      description: "Open a patient's record, timeline, and encounter views",
    ),
    AppPermissionItem(
      code: triagePatient,
      label: 'Triage Patient',
      category: 'Intake & Encounters',
      description: 'Assign and update emergency triage level and acuity',
    ),

    // Measurements & Nursing Care
    AppPermissionItem(
      code: recordVitals,
      label: 'Record Vitals',
      category: 'Measurements & Nursing Care',
      description: 'Record and update blood pressure, heart rate, temperature, SpO2',
    ),
    AppPermissionItem(
      code: recordAnthropometrics,
      label: 'Record Anthropometrics',
      category: 'Measurements & Nursing Care',
      description: 'Log height, weight, BMI, and growth parameters',
    ),
    AppPermissionItem(
      code: recordFluids,
      label: 'Record Fluid Balance',
      category: 'Measurements & Nursing Care',
      description: 'Log input and output fluids, drains, urine, and IV balance',
    ),
    AppPermissionItem(
      code: nursingCarePlans,
      label: 'Nursing Care Plans',
      category: 'Measurements & Nursing Care',
      description: 'Create and document bedside nursing instructions and care activities',
    ),
    AppPermissionItem(
      code: enterVerbalOrder,
      label: 'Enter Verbal & Telephone Orders',
      category: 'Measurements & Nursing Care',
      description: 'Enter an order a doctor gave by voice or telephone, read back, for that doctor to cosign',
    ),

    // Clinical Decisions
    AppPermissionItem(
      code: addDiagnosis,
      label: 'Add & Manage Diagnoses',
      category: 'Clinical Decisions',
      description: 'Enter working, differential, and confirmed patient diagnoses',
    ),
    AppPermissionItem(
      code: createClinicalPlan,
      label: 'Create Clinical Plan',
      category: 'Clinical Decisions',
      description: 'Formulate physician orders, management plans, and consultations',
    ),
    AppPermissionItem(
      code: cosignVerbalOrder,
      label: 'Give & Cosign Verbal Orders',
      category: 'Clinical Decisions',
      description: 'Give an order by voice or telephone for the ward to enter, and cosign it afterwards',
    ),
    AppPermissionItem(
      code: enterProgressNote,
      label: 'Enter Progress Notes',
      category: 'Clinical Decisions',
      description: 'Write daily clinical progress notes and assessments',
    ),
    AppPermissionItem(
      code: signClinicalNote,
      label: 'Sign Clinical Notes',
      category: 'Clinical Decisions',
      description: 'Close and attest to your own clinical documentation; a signed note can no longer be edited',
    ),
    AppPermissionItem(
      code: cosignClinicalNote,
      label: 'Cosign Clinical Notes',
      category: 'Clinical Decisions',
      description: "Endorse another clinician's signed note as a supervising reviewer",
    ),
    AppPermissionItem(
      code: amendClinicalNote,
      label: 'Retract & Amend Clinical Notes',
      category: 'Clinical Decisions',
      description: 'Mark a signed note entered in error, with a recorded reason; the note is retained, never deleted',
    ),
    AppPermissionItem(
      code: recordConsent,
      label: 'Take Consent',
      category: 'Clinical Decisions',
      description:
          "Record a patient's consent, refusal or withdrawal, signed on paper "
          'or on the screen, or an emergency override',
    ),
    AppPermissionItem(
      code: cosignEmergencyConsent,
      label: 'Confirm Emergency Overrides',
      category: 'Clinical Decisions',
      description:
          "Confirm, as the second doctor, another doctor's decision to operate "
          'without consent in an emergency',
    ),
    AppPermissionItem(
      code: readSensitiveNote,
      label: 'Read Confidential Note Types',
      category: 'Clinical Decisions',
      description: 'Open notes whose type is marked confidential. Granted to no role by default, and not inherited by administrators',
    ),

    AppPermissionItem(
      code: recordAllergy,
      label: 'Record Allergies',
      category: 'Clinical Decisions',
      description: 'Record allergies and intolerances, record NKDA, and mark the allergy list reviewed',
    ),
    AppPermissionItem(
      code: verifyAllergy,
      label: 'Verify Allergies',
      category: 'Clinical Decisions',
      description: 'Confirm or refute a recorded allergy, or strike one out as entered in error',
    ),
    AppPermissionItem(
      code: updatePatientHistory,
      label: 'Record Patient History',
      category: 'Clinical Decisions',
      description: 'Record reported history (operations, transfusions, home medicines, family and social history, '
          'past conditions) and mark its sections reviewed',
    ),

    // Medication & Pharmacy
    AppPermissionItem(
      code: prescribeMedication,
      label: 'Prescribe Medication',
      category: 'Medication & Pharmacy',
      description: 'Author new medication prescriptions and fluid orders',
    ),
    AppPermissionItem(
      code: modifyMedicationOrder,
      label: 'Modify / Discontinue Medication',
      category: 'Medication & Pharmacy',
      description: 'Adjust dosages, hold, resume, or cancel active medication orders',
    ),
    AppPermissionItem(
      code: administerMedication,
      label: 'Administer Medication (MAR)',
      category: 'Medication & Pharmacy',
      description: 'Confirm dose administration on the Medication Administration Record',
    ),
    AppPermissionItem(
      code: dispenseMedication,
      label: 'Dispense Medication',
      category: 'Medication & Pharmacy',
      description: 'Pharmacy dispensing, inventory verification, and distribution',
    ),

    // Surgery & Perioperative
    AppPermissionItem(
      code: accessOtPortal,
      label: 'Access OT Portal',
      category: 'Surgery & Perioperative',
      description: 'View operating theater schedules, surgical lists, and calendar',
    ),
    AppPermissionItem(
      code: scheduleSurgery,
      label: 'Schedule Surgery',
      category: 'Surgery & Perioperative',
      description: 'Book theater time, prioritize procedures, and assign surgical teams',
    ),
    AppPermissionItem(
      code: editSurgicalChecklist,
      label: 'Edit WHO Checklist',
      category: 'Surgery & Perioperative',
      description: 'Complete Sign In, Time Out, and Sign Out surgical safety checks',
    ),
    AppPermissionItem(
      code: editAnesthesiaRecord,
      label: 'Edit Anesthesia Record',
      category: 'Surgery & Perioperative',
      description: 'Document pre-op anesthesia assessment and intra-operative monitoring',
    ),
    AppPermissionItem(
      code: editPerioperativeNursing,
      label: 'Edit Perioperative Nursing Record',
      category: 'Surgery & Perioperative',
      description:
          'Document intra-op nursing setup, drains, specimens and the surgical count sheet',
    ),
    AppPermissionItem(
      code: editOperativeNote,
      label: 'Edit Operative Note',
      category: 'Surgery & Perioperative',
      description: 'Write and sign surgical procedure operative notes and findings',
    ),
    AppPermissionItem(
      code: managePacu,
      label: 'Manage PACU & Recovery',
      category: 'Surgery & Perioperative',
      description: 'Record recovery room Aldrete scores and authorize PACU discharge',
    ),

    // Portals & Diagnostics
    AppPermissionItem(
      code: accessErPortal,
      label: 'Access ER Portal',
      category: 'Portals & Diagnostics',
      description: 'View emergency department board, triage queue, and beds',
    ),
    AppPermissionItem(
      code: accessOpdPortal,
      label: 'Access OPD Portal',
      category: 'Portals & Diagnostics',
      description: 'View outpatient clinics, appointment queues, and consults',
    ),
    AppPermissionItem(
      code: accessInpatientPortal,
      label: 'Access Inpatient Portal',
      category: 'Portals & Diagnostics',
      description: 'View hospital wards, bed census, and admitted patients',
    ),
    AppPermissionItem(
      code: viewAllWards,
      label: 'View All Wards',
      category: 'Portals & Diagnostics',
      description: 'Supervise all hospital wards, census, and cross-ward allocations (Team Leaders / Physicians)',
    ),
    AppPermissionItem(
      code: accessLabPortal,
      label: 'Access Laboratory Portal',
      category: 'Portals & Diagnostics',
      description: 'View laboratory request queue and test processing board',
    ),
    AppPermissionItem(
      code: enterLabResults,
      label: 'Enter Lab Results',
      category: 'Portals & Diagnostics',
      description: 'Input test values, flags, and publish verified lab reports',
    ),
    AppPermissionItem(
      code: collectSpecimen,
      label: 'Collect Specimens',
      category: 'Portals & Diagnostics',
      description: 'Mark a laboratory specimen drawn and sent to the lab',
    ),
    AppPermissionItem(
      code: manageLabCatalog,
      label: 'Maintain Test Catalog',
      category: 'Portals & Diagnostics',
      description:
          'Add and edit orderable tests, their components, reference ranges, '
          'panic thresholds, specimen types and send-out routing',
    ),
    AppPermissionItem(
      code: accessRadiologyPortal,
      label: 'Access Radiology Portal',
      category: 'Portals & Diagnostics',
      description: 'View radiology orders, modalities, and imaging worklist',
    ),
    AppPermissionItem(
      code: uploadImaging,
      label: 'Upload / Report Imaging',
      category: 'Portals & Diagnostics',
      description: 'Upload imaging studies, X-ray captures, and radiologist impressions',
    ),
    AppPermissionItem(
      code: manageImagingCatalog,
      label: 'Maintain Imaging Catalog',
      category: 'Portals & Diagnostics',
      description:
          'Add and edit orderable imaging studies: who performs each, whether it '
          'can be done at the bedside, and which are referred to another hospital',
    ),
    AppPermissionItem(
      code: performUltrasound,
      label: 'Perform Ultrasound',
      category: 'Portals & Diagnostics',
      description:
          'Perform and report ultrasound studies, and record eFAST findings at the bedside',
    ),
    AppPermissionItem(
      code: accessPharmacyPortal,
      label: 'Access Pharmacy Portal',
      category: 'Portals & Diagnostics',
      description: 'View the hospital-wide queue of active prescriptions',
    ),

    // Rehabilitation & Psychosocial
    AppPermissionItem(
      code: accessPhysioPortal,
      label: 'Access Physiotherapy Portal',
      category: 'Rehabilitation & Psychosocial',
      description: 'View the physiotherapy referral queue and active caseload',
    ),
    AppPermissionItem(
      code: recordPhysioSession,
      label: 'Record Physiotherapy',
      category: 'Rehabilitation & Psychosocial',
      description: 'Open rehabilitation episodes, record sessions, and set goals',
    ),
    AppPermissionItem(
      code: accessMhpssPortal,
      label: 'Access MHPSS Portal',
      category: 'Rehabilitation & Psychosocial',
      description: 'View the mental health and psychosocial support caseload',
    ),
    AppPermissionItem(
      code: recordMhpssSession,
      label: 'Record MHPSS Contact',
      category: 'Rehabilitation & Psychosocial',
      description:
          'Open MHPSS episodes, record contacts, risk and safety plans',
    ),
    AppPermissionItem(
      code: readMhpssNote,
      label: 'Read Sealed MHPSS Notes',
      category: 'Rehabilitation & Psychosocial',
      description:
          'Read the counselling narrative sealed to the MHPSS team, and see '
          'confidential episodes. Not implied by the admin role.',
    ),
    AppPermissionItem(
      code: accessBloodBank,
      label: 'Access Blood Bank',
      category: 'Blood Bank',
      description: 'See the unit registry and what is on the shelf, by component and group',
    ),
    AppPermissionItem(
      code: manageBloodBank,
      label: 'Manage Blood Bank',
      category: 'Blood Bank',
      description: 'Receive units, record screening, and discard',
    ),
    AppPermissionItem(
      code: issueBlood,
      label: 'Issue Blood',
      category: 'Blood Bank',
      description:
          'Issue a crossmatched unit to a patient, take one back, and release '
          'uncrossmatched blood in an emergency',
    ),
    AppPermissionItem(
      code: verifyMedicationOrder,
      label: 'Verify Medication Orders',
      category: 'Medication & Pharmacy',
      description: 'Check prescriptions, query the prescriber, and be notified of new orders',
    ),
    AppPermissionItem(
      code: manageStock,
      label: 'Manage Pharmacy Stock',
      category: 'Medication & Pharmacy',
      description: 'Receive, count, write off and transfer stock, set reorder levels, and be told of low or expiring stock',
    ),
    AppPermissionItem(
      code: requestWardStock,
      label: 'Request Ward Stock',
      category: 'Medication & Pharmacy',
      description: 'Raise a requisition asking the pharmacy to resupply a ward',
    ),

    // Staffing & Duty Roster
    AppPermissionItem(
      code: manageRoster,
      label: 'Manage Duty Roster',
      category: 'Staffing & Duty Roster',
      description: 'Create shifts, add departments, and assign staff to duty roles',
    ),
    AppPermissionItem(
      code: publishRoster,
      label: 'Publish Duty Roster',
      category: 'Staffing & Duty Roster',
      description: 'Move a roster out of draft so staff can rely on it',
    ),
    AppPermissionItem(
      code: configureRoster,
      label: 'Configure Departments & Duty Roles',
      category: 'Staffing & Duty Roster',
      description: 'Maintain departments, duty roles, and department staffing templates',
    ),

    // Administration & Safety
    AppPermissionItem(
      code: manageUsers,
      label: 'Manage Staff Users',
      category: 'Administration & Safety',
      description: 'Create staff accounts, toggle status, and reset credentials',
    ),
    AppPermissionItem(
      code: manageRoles,
      label: 'Manage Roles & Permissions',
      category: 'Administration & Safety',
      description: 'Create custom roles and configure permission matrices',
    ),
    AppPermissionItem(
      code: viewAuditLogs,
      label: 'View Audit Logs',
      category: 'Administration & Safety',
      description: 'Inspect clinical and administrative audit event trails',
    ),
    AppPermissionItem(
      code: configureFacility,
      label: 'Configure Facility & Settings',
      category: 'Administration & Safety',
      description: 'Manage wards, beds, clinics, theaters, and system config',
    ),
    AppPermissionItem(
      code: manageCheckpointForms,
      label: 'Build Care Prompts',
      category: 'Administration & Safety',
      description:
          'Add and edit the care prompts an encounter is asked to fill in: '
          'their fields, when they fall due, and whether they hold discharge',
    ),
    AppPermissionItem(
      code: manageConsentTemplates,
      label: 'Write Consent Forms',
      category: 'Administration & Safety',
      description:
          'Write the consent forms patients are shown, in each language, and '
          'the risks they list',
    ),
    AppPermissionItem(
      code: deleteRecords,
      label: 'Delete Clinical Records',
      category: 'Administration & Safety',
      description: 'Administrative deletion or archiving of erroneous records',
    ),

    // Emergency & Mass Casualty
    AppPermissionItem(
      code: declareMci,
      label: 'Declare / Stand Down MCI',
      category: 'Emergency & Mass Casualty',
      description: 'Activate hospital-wide Mass Casualty Incident mode and stand it down',
    ),
    AppPermissionItem(
      code: mergePatient,
      label: 'Merge Patient Records',
      category: 'Emergency & Mass Casualty',
      description: 'Reconcile and merge temporary disaster casualties into permanent patient records',
    ),
  ];

  /// Get permissions grouped by their category.
  static Map<String, List<AppPermissionItem>> get groupedByCategory {
    final Map<String, List<AppPermissionItem>> grouped = {};
    for (final item in all) {
      grouped.putIfAbsent(item.category, () => []).add(item);
    }
    return grouped;
  }

  /// Look up label by permission code.
  static String getLabel(String code) {
    return all.firstWhere((p) => p.code == code, orElse: () => AppPermissionItem(
      code: code,
      label: code,
      category: 'Other',
      description: '',
    )).label;
  }
}
