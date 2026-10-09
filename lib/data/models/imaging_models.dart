/// The imaging study catalog: what may be asked of imaging, who performs it,
/// whether it can be done at the bedside, and whether it is done here at all.
///
/// The studies used to be written into five ordering screens, and the
/// radiology form guessed a study's modality from its name. Every study is
/// now a row of `imaging_studies` (20261224300000), kept by whoever holds
/// manage_imaging_catalog.
library;

/// The kind of image a study takes.
enum ImagingModality {
  xray('xray', 'X-ray'),
  ultrasound('ultrasound', 'Ultrasound'),
  ct('ct', 'CT'),
  mri('mri', 'MRI'),
  fluoroscopy('fluoroscopy', 'Fluoroscopy'),
  echo('echo', 'Echocardiography');

  final String dbValue;
  final String label;

  const ImagingModality(this.dbValue, this.label);

  static ImagingModality fromDb(String? value) {
    for (final m in ImagingModality.values) {
      if (m.dbValue == value || m.name == value) return m;
    }
    return ImagingModality.xray;
  }

  /// The modality an order written before the catalog names, by the text it
  /// was given ("Ultrasound / FAST", "CT", "X-ray"). Null when it names none.
  static ImagingModality? fromLabel(String? text) {
    final t = (text ?? '').toLowerCase();
    if (t.isEmpty) return null;
    if (t.contains('echo')) return ImagingModality.echo;
    if (t.contains('ultrasound') || t.contains('fast') || t.contains('doppler')) {
      return ImagingModality.ultrasound;
    }
    if (t.contains('mri')) return ImagingModality.mri;
    if (RegExp(r'\bct\b').hasMatch(t)) return ImagingModality.ct;
    if (t.contains('fluoro')) return ImagingModality.fluoroscopy;
    if (t.contains('x-ray') || t.contains('xray') || t.contains('radiograph')) {
      return ImagingModality.xray;
    }
    return null;
  }
}

/// Who performs a study: the radiographer, from the radiology worklist, or
/// a doctor - ultrasound is a doctor's examination here, not a technician's.
enum ImagingPerformer {
  radiographer('radiographer', 'Radiographer'),
  clinician('clinician', 'Doctor');

  final String dbValue;
  final String label;

  const ImagingPerformer(this.dbValue, this.label);

  static ImagingPerformer fromDb(String? value) {
    for (final p in ImagingPerformer.values) {
      if (p.dbValue == value || p.name == value) return p;
    }
    return ImagingPerformer.radiographer;
  }
}

/// Where a study is done: here, or at another hospital the patient is
/// referred to for it.
enum ImagingAvailability {
  inHouse('in_house', 'In-house'),
  referral('referral', 'Referral to another hospital');

  final String dbValue;
  final String label;

  const ImagingAvailability(this.dbValue, this.label);

  static ImagingAvailability fromDb(String? value) {
    for (final a in ImagingAvailability.values) {
      if (a.dbValue == value || a.name == value) return a;
    }
    return ImagingAvailability.inHouse;
  }
}

/// A structured findings form a study is recorded on, instead of a free-text
/// report.
enum ImagingFindingsForm {
  efast('efast', 'eFAST');

  final String dbValue;
  final String label;

  const ImagingFindingsForm(this.dbValue, this.label);

  static ImagingFindingsForm? fromDb(String? value) {
    for (final f in ImagingFindingsForm.values) {
      if (f.dbValue == value || f.name == value) return f;
    }
    return null;
  }
}

/// One orderable imaging study.
class ImagingStudy {
  final String id;

  /// Stable key, kept on every order of the study ("xr_chest").
  final String code;
  final String name;
  final ImagingModality modality;

  /// "Chest", "Pelvis". Null for a study that names no single region.
  final String? bodyRegion;

  final ImagingPerformer performedBy;
  final ImagingAvailability availability;

  /// Whether the study can be done at the bedside, with a portable machine.
  /// Only a portable study is booked for a time; a department study is done
  /// as the patient arrives.
  final bool portableCapable;

  /// Whether the treating doctor performs and records the study at the
  /// bedside - eFAST - rather than requesting it of someone else.
  final bool pointOfCare;

  /// Whether the order must say which side ("Left", "Right").
  final bool requiresLaterality;

  /// Whether the study may be done with contrast.
  final bool contrastAvailable;

  /// The hospital the study is usually referred to. Free text; the order may
  /// name another.
  final String? referralFacility;

  /// Preparation and positioning the requester and the ward need to know.
  final String? instructions;

  final ImagingFindingsForm? findingsForm;
  final bool isActive;
  final int sortOrder;

  const ImagingStudy({
    required this.id,
    required this.code,
    required this.name,
    required this.modality,
    this.bodyRegion,
    this.performedBy = ImagingPerformer.radiographer,
    this.availability = ImagingAvailability.inHouse,
    this.portableCapable = false,
    this.pointOfCare = false,
    this.requiresLaterality = false,
    this.contrastAvailable = false,
    this.referralFacility,
    this.instructions,
    this.findingsForm,
    this.isActive = true,
    this.sortOrder = 0,
  });

  bool get isReferral => availability == ImagingAvailability.referral;
  bool get isDoctorPerformed => performedBy == ImagingPerformer.clinician;

  /// Whether the study reaches the radiology worklist: a radiographer's
  /// study done here.
  bool get isRadiographerWork => !isReferral && !isDoctorPerformed;

  /// The study [orderedTest] names, by code or by name, or null for a test
  /// typed in or ordered before the catalog.
  static ImagingStudy? forOrderedTest(String? orderedTest, Iterable<ImagingStudy> catalog) {
    final t = (orderedTest ?? '').trim().toLowerCase();
    if (t.isEmpty) return null;
    for (final s in catalog) {
      if (s.code.toLowerCase() == t || s.name.toLowerCase() == t) return s;
    }
    return null;
  }

  /// The study an order written before the catalog meant, by its modality
  /// and the site it named: "X-Ray" of "Chest (PA view)" is the chest
  /// X-ray. The first study, in catalog order, of that modality whose region
  /// begins the site. Null when none does.
  static ImagingStudy? matchLegacy(String? modality, String? bodySite, Iterable<ImagingStudy> catalog) {
    String norm(String? t) => (t ?? '').trim().toLowerCase().replaceAll('&', 'and').replaceAll(RegExp(r'\s+'), ' ');
    final m = ImagingModality.fromLabel(modality);
    final site = norm(bodySite);
    if (m == null || site.isEmpty) return null;
    final ordered = catalog.toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    for (final s in ordered) {
      final region = norm(s.bodyRegion);
      if (s.modality == m && region.isNotEmpty && site.startsWith(region)) return s;
    }
    return null;
  }

  factory ImagingStudy.fromMap(Map<String, dynamic> map) => ImagingStudy(
        id: map['id'] as String? ?? '',
        code: map['code'] as String? ?? '',
        name: map['name'] as String? ?? '',
        modality: ImagingModality.fromDb(map['modality'] as String?),
        bodyRegion: map['body_region'] as String?,
        performedBy: ImagingPerformer.fromDb(map['performed_by'] as String?),
        availability: ImagingAvailability.fromDb(map['availability'] as String?),
        portableCapable: map['portable_capable'] as bool? ?? false,
        pointOfCare: map['point_of_care'] as bool? ?? false,
        requiresLaterality: map['requires_laterality'] as bool? ?? false,
        contrastAvailable: map['contrast_available'] as bool? ?? false,
        referralFacility: map['referral_facility'] as String?,
        instructions: map['instructions'] as String?,
        findingsForm: ImagingFindingsForm.fromDb(map['findings_form'] as String?),
        isActive: map['is_active'] as bool? ?? true,
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'code': code,
        'name': name,
        'modality': modality.dbValue,
        'body_region': _blankToNull(bodyRegion),
        'performed_by': performedBy.dbValue,
        'availability': availability.dbValue,
        'portable_capable': portableCapable,
        'point_of_care': pointOfCare,
        'requires_laterality': requiresLaterality,
        'contrast_available': contrastAvailable,
        'referral_facility': _blankToNull(referralFacility),
        'instructions': _blankToNull(instructions),
        'findings_form': findingsForm?.dbValue,
        'is_active': isActive,
        'sort_order': sortOrder,
      };

  static String? _blankToNull(String? s) => (s ?? '').trim().isEmpty ? null : s!.trim();

  /// This study saved as [id]: the store's copy of a study it was handed.
  ImagingStudy withId(String id) => ImagingStudy.fromMap({...toMap(), 'id': id});
}

/// The studies a site starts with, and what ordering falls back to when the
/// site's catalog cannot be read. Mirrors the seed in 20261224300000.
class BuiltInImagingCatalog {
  BuiltInImagingCatalog._();

  static const _xr = ImagingModality.xray;
  static const _us = ImagingModality.ultrasound;
  static const _doctor = ImagingPerformer.clinician;
  static const _referral = ImagingAvailability.referral;

  static const List<ImagingStudy> standard = [
    // X-ray: the radiographer's, in the department or at the bedside.
    ImagingStudy(id: 'is_xr_chest', code: 'xr_chest', name: 'Chest X-ray', modality: _xr, bodyRegion: 'Chest', portableCapable: true, sortOrder: 10),
    ImagingStudy(id: 'is_xr_abdomen', code: 'xr_abdomen', name: 'Abdomen X-ray', modality: _xr, bodyRegion: 'Abdomen', portableCapable: true, sortOrder: 20),
    ImagingStudy(id: 'is_xr_pelvis', code: 'xr_pelvis', name: 'Pelvis X-ray (AP)', modality: _xr, bodyRegion: 'Pelvis', portableCapable: true, sortOrder: 30),
    ImagingStudy(id: 'is_xr_skull', code: 'xr_skull', name: 'Skull X-ray', modality: _xr, bodyRegion: 'Head', sortOrder: 40),
    ImagingStudy(id: 'is_xr_cspine', code: 'xr_cspine', name: 'Cervical spine X-ray', modality: _xr, bodyRegion: 'Cervical spine', portableCapable: true, sortOrder: 50),
    ImagingStudy(id: 'is_xr_tlspine', code: 'xr_tlspine', name: 'Thoracolumbar spine X-ray', modality: _xr, bodyRegion: 'Thoracolumbar spine', sortOrder: 60),
    ImagingStudy(id: 'is_xr_shoulder', code: 'xr_shoulder', name: 'Shoulder X-ray', modality: _xr, bodyRegion: 'Shoulder', requiresLaterality: true, sortOrder: 70),
    ImagingStudy(id: 'is_xr_humerus', code: 'xr_humerus', name: 'Humerus X-ray', modality: _xr, bodyRegion: 'Upper arm', portableCapable: true, requiresLaterality: true, sortOrder: 80),
    ImagingStudy(id: 'is_xr_elbow', code: 'xr_elbow', name: 'Elbow X-ray', modality: _xr, bodyRegion: 'Elbow', requiresLaterality: true, sortOrder: 90),
    ImagingStudy(id: 'is_xr_forearm', code: 'xr_forearm', name: 'Forearm X-ray', modality: _xr, bodyRegion: 'Forearm', portableCapable: true, requiresLaterality: true, sortOrder: 100),
    ImagingStudy(id: 'is_xr_wrist_hand', code: 'xr_wrist_hand', name: 'Wrist & hand X-ray', modality: _xr, bodyRegion: 'Wrist and hand', requiresLaterality: true, sortOrder: 110),
    ImagingStudy(id: 'is_xr_hip', code: 'xr_hip', name: 'Hip X-ray', modality: _xr, bodyRegion: 'Hip', requiresLaterality: true, sortOrder: 120),
    ImagingStudy(id: 'is_xr_femur', code: 'xr_femur', name: 'Femur X-ray', modality: _xr, bodyRegion: 'Thigh', portableCapable: true, requiresLaterality: true, sortOrder: 130),
    ImagingStudy(id: 'is_xr_knee', code: 'xr_knee', name: 'Knee X-ray', modality: _xr, bodyRegion: 'Knee', portableCapable: true, requiresLaterality: true, sortOrder: 140),
    ImagingStudy(id: 'is_xr_tibfib', code: 'xr_tibfib', name: 'Tibia & fibula X-ray', modality: _xr, bodyRegion: 'Lower leg', portableCapable: true, requiresLaterality: true, sortOrder: 150),
    ImagingStudy(id: 'is_xr_ankle_foot', code: 'xr_ankle_foot', name: 'Ankle & foot X-ray', modality: _xr, bodyRegion: 'Ankle and foot', requiresLaterality: true, sortOrder: 160),

    // Ultrasound: a doctor's, never on the radiographer's worklist.
    ImagingStudy(
      id: 'is_us_efast', code: 'us_efast', name: 'eFAST', modality: _us, bodyRegion: 'Chest and abdomen',
      performedBy: _doctor, portableCapable: true, pointOfCare: true, findingsForm: ImagingFindingsForm.efast,
      instructions: 'Extended focused assessment with sonography for trauma, recorded by the examining doctor.',
      sortOrder: 200,
    ),
    ImagingStudy(id: 'is_us_abdomen', code: 'us_abdomen', name: 'Abdominal ultrasound', modality: _us, bodyRegion: 'Abdomen', performedBy: _doctor, portableCapable: true, sortOrder: 210),
    ImagingStudy(id: 'is_us_pelvis', code: 'us_pelvis', name: 'Pelvic ultrasound', modality: _us, bodyRegion: 'Pelvis', performedBy: _doctor, portableCapable: true, sortOrder: 220),
    ImagingStudy(id: 'is_us_obstetric', code: 'us_obstetric', name: 'Obstetric ultrasound', modality: _us, bodyRegion: 'Pelvis', performedBy: _doctor, portableCapable: true, sortOrder: 230),
    ImagingStudy(id: 'is_us_soft_tissue', code: 'us_soft_tissue', name: 'Soft tissue ultrasound', modality: _us, bodyRegion: 'Soft tissue', performedBy: _doctor, portableCapable: true, instructions: 'Collection, abscess or foreign body: name the site.', sortOrder: 240),
    ImagingStudy(id: 'is_us_dvt', code: 'us_dvt', name: 'Leg venous Doppler (DVT)', modality: _us, bodyRegion: 'Lower limb', performedBy: _doctor, portableCapable: true, requiresLaterality: true, sortOrder: 250),
    ImagingStudy(id: 'is_echo_focused', code: 'echo_focused', name: 'Focused echocardiography', modality: ImagingModality.echo, bodyRegion: 'Heart', performedBy: _doctor, portableCapable: true, sortOrder: 260),

    // CT and MRI: not done here; the patient is referred.
    ImagingStudy(id: 'is_ct_head', code: 'ct_head', name: 'CT head', modality: ImagingModality.ct, bodyRegion: 'Head', availability: _referral, sortOrder: 300),
    ImagingStudy(id: 'is_ct_cspine', code: 'ct_cspine', name: 'CT cervical spine', modality: ImagingModality.ct, bodyRegion: 'Cervical spine', availability: _referral, sortOrder: 310),
    ImagingStudy(id: 'is_ct_chest', code: 'ct_chest', name: 'CT chest', modality: ImagingModality.ct, bodyRegion: 'Chest', availability: _referral, contrastAvailable: true, sortOrder: 320),
    ImagingStudy(id: 'is_ct_abdomen_pelvis', code: 'ct_abdomen_pelvis', name: 'CT abdomen & pelvis', modality: ImagingModality.ct, bodyRegion: 'Abdomen and pelvis', availability: _referral, contrastAvailable: true, sortOrder: 330),
    ImagingStudy(id: 'is_ct_angiography', code: 'ct_angiography', name: 'CT angiography', modality: ImagingModality.ct, bodyRegion: 'Vessels', availability: _referral, contrastAvailable: true, instructions: 'Name the vessel or limb.', sortOrder: 340),
    ImagingStudy(id: 'is_mri_brain', code: 'mri_brain', name: 'MRI brain', modality: ImagingModality.mri, bodyRegion: 'Head', availability: _referral, contrastAvailable: true, sortOrder: 400),
    ImagingStudy(id: 'is_mri_spine', code: 'mri_spine', name: 'MRI spine', modality: ImagingModality.mri, bodyRegion: 'Spine', availability: _referral, contrastAvailable: true, instructions: 'Name the level.', sortOrder: 410),
  ];
}

/// What an eFAST window is examined for: free fluid, or - over the lungs -
/// the sliding whose absence is a pneumothorax.
enum EfastSign { fluid, sliding }

/// The eight windows of an extended FAST.
enum EfastWindow {
  ruq('ruq', 'RUQ', "Hepatorenal (Morison's pouch)", EfastSign.fluid),
  luq('luq', 'LUQ', 'Splenorenal', EfastSign.fluid),
  pelvis('pelvis', 'Pelvis', 'Suprapubic', EfastSign.fluid),
  pericardial('pericardial', 'Pericardium', 'Subxiphoid', EfastSign.fluid),
  rightThorax('right_thorax', 'Right thorax', 'Haemothorax', EfastSign.fluid),
  leftThorax('left_thorax', 'Left thorax', 'Haemothorax', EfastSign.fluid),
  rightLung('right_lung', 'Right lung', 'Pneumothorax', EfastSign.sliding),
  leftLung('left_lung', 'Left lung', 'Pneumothorax', EfastSign.sliding);

  final String key;
  final String label;
  final String view;
  final EfastSign sign;

  const EfastWindow(this.key, this.label, this.view, this.sign);

  static EfastWindow? fromKey(String key) {
    for (final w in values) {
      if (w.key == key) return w;
    }
    return null;
  }
}

/// What one window showed.
enum EfastResult {
  negative,
  positive,
  indeterminate;

  static EfastResult? fromName(Object? name) {
    for (final r in values) {
      if (r.name == name) return r;
    }
    return null;
  }

  /// How the result reads for [w]: "Free fluid", "Sliding absent".
  String labelFor(EfastWindow w) => switch ((this, w.sign)) {
        (EfastResult.negative, EfastSign.fluid) => 'No free fluid',
        (EfastResult.positive, EfastSign.fluid) => 'Free fluid',
        (EfastResult.negative, EfastSign.sliding) => 'Sliding present',
        (EfastResult.positive, EfastSign.sliding) => 'Sliding absent',
        (EfastResult.indeterminate, _) => 'Indeterminate',
      };
}

/// An eFAST's findings, window by window: recorded by the examining doctor
/// (record_bedside_imaging, 20261224300001) instead of a free-text report.
class EfastFindings {
  final Map<EfastWindow, EfastResult> results;

  const EfastFindings(this.results);

  bool get isComplete => EfastWindow.values.every(results.containsKey);

  List<EfastWindow> get positive =>
      [for (final w in EfastWindow.values) if (results[w] == EfastResult.positive) w];

  List<EfastWindow> get indeterminate =>
      [for (final w in EfastWindow.values) if (results[w] == EfastResult.indeterminate) w];

  /// "eFAST positive: free fluid RUQ, Pericardium; pneumothorax right." The
  /// report the chart and the results inbox read.
  String get summary {
    final fluid = [for (final w in positive) if (w.sign == EfastSign.fluid) w.label];
    final ptx = [
      for (final w in positive)
        if (w.sign == EfastSign.sliding) w == EfastWindow.rightLung ? 'right' : 'left',
    ];
    final unclear = [for (final w in indeterminate) w.label];
    final parts = [
      if (fluid.isNotEmpty) 'free fluid ${fluid.join(', ')}',
      if (ptx.isNotEmpty) 'pneumothorax ${ptx.join(' and ')}',
    ];
    final head = parts.isEmpty
        ? 'eFAST negative: no free fluid, lung sliding present'
        : 'eFAST positive: ${parts.join('; ')}';
    return unclear.isEmpty ? '$head.' : '$head. Indeterminate: ${unclear.join(', ')}.';
  }

  Map<String, String> toMap() => {for (final e in results.entries) e.key.key: e.value.name};

  static EfastFindings? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final results = <EfastWindow, EfastResult>{};
    raw.forEach((k, v) {
      final w = EfastWindow.fromKey(k.toString());
      final r = EfastResult.fromName(v);
      if (w != null && r != null) results[w] = r;
    });
    return results.isEmpty ? null : EfastFindings(results);
  }
}
