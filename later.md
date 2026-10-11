# Later

Things to change in the app later. Tick an item when it's done.

## Clinical notes

- [ ] **Interactive heading headers with section-level actions**: turn each heading into an interactive module bar inside the note, with its own controls:
  - [ ] 📋 Copy Forward: import only this section from the previous encounter (for example only Allergies or Past Medical History).
  - [ ] ✨ Section AI Assistant: "Summarize", "Fix grammar" or "Draft from vitals", limited to that heading.
  - [ ] 🗑️ Delete / Clear Section: wipe or remove the section in one click.
  - [ ] 🏷️ Required Badge: show when a heading is mandatory for signing the note type.
- [ ] **Modular section presets / sub-templates**: let clinicians insert whole standard modules while writing:
  - [ ] SBAR module: `## Situation`, `## Background`, `## Assessment`, `## Recommendation`.
  - [ ] Trauma secondary survey: `## Head & Neck`, `## Chest & Lungs`, `## Abdomen`, `## Extremities`.
  - [ ] Procedure module: `## Indications`, `## Pre-procedure Prep`, `## Findings`, `## Complications`.
- [ ] **Outline status chips (completeness and clinical safety)**: show each section's clinical completeness in the outline sidebar:
  - [ ] ⚪ Empty: needs documentation.
  - [ ] 🟢 Complete: has signed or validated clinical narrative.
  - [ ] 🟡 Pending Review: AI text not yet reviewed, or a differential still pending.
  - [ ] 🔴 Required for Sign-off: the note cannot be signed until this is filled in.

## Clinical modules

- [ ] **A user's role or line sets the default module order**: modules stay on the encounter, but the chart's module tabs open in an order that suits whoever is looking. An orthopaedic surgeon sees Orthopaedics first; a midwife sees Maternity first.
  - [ ] Default order comes from the user's service line, or from their role when they have no line.
  - [ ] Only the order changes: a module that isn't on the encounter never appears because of the user.
- [ ] **Suggest single forms and order sets, not only whole modules**: like Epic's BPAs, offer the right piece of content from what is already on the chart, the way `ModuleSuggestionContext` suggests whole modules today.
  - [ ] Problem list: diabetes or hypertension suggests the Chronic disease follow-up form.
  - [ ] Findings: an open wound or a dressing order suggests the Wound assessment form.
  - [ ] Results: a positive pregnancy test suggests the Maternity booking.
  - [ ] A suggestion can be dismissed per encounter and isn't shown again.

- [ ] **The tertiary survey falls due by itself**: on an admission with the Trauma module, 24 hours after admission (docs/trauma-assessment-design.md, phase 5). Today it is a care prompt started by hand from the Trauma tab.
  - [ ] Care prompt rules gain a filter for a module on the chart.
  - [ ] Care prompt rules gain a delay after the event ("24 h after admission").

## Diagnoses

- [ ] **A real diagnosis catalogue, injuries first**: "Add Dx" searches a hard-coded list of 14 conditions (`diagnosis_dictionary_service.dart`: appendicitis, MI, pneumonia, diabetes...), with no injuries, burns or war wounds, so an ER doctor types every trauma diagnosis by hand, uncoded. Found in the ER walkthrough, 2026-10-10.
  - [ ] Injury chapter of ICD-10 (S00-T98) and external causes (blast, gunshot, landmine), searchable by plain words ("open wound thigh", "fragment", "GSW").
  - [ ] Burns by site, depth and % TBSA (T20-T32).
  - [ ] Body site and laterality picked from the coded injury, not typed again.
  - [ ] The catalogue lives in the database, editable in Settings like the presenting complaints, so the hospital can add local terms.
  - [ ] Suggested diagnoses follow the presenting complaint and the injury records (an "Explosive / shrapnel injury" with a thigh wound offers "Open wound of thigh"), not the generic symptom list (right iliac fossa pain, chest pain...) shown today.

## Inpatient wards

- [ ] **NEWS2 early-warning score on the ward**: the ward board flags critical vitals one by one today. NEWS2 would score each set (respiratory rate, SpO2 on scale 1 or 2, supplemental oxygen, systolic BP, pulse, consciousness, temperature) and drive the escalation.
  - [ ] Score shown on each bed tile and in the patient list, with the set it came from.
  - [ ] Bands (0-4, 5-6, 7+, or 3 in any single parameter) set how often vitals are due, in place of the order's fixed interval.
  - [ ] A score of 5 or more, or 7 or more, prompts the response the hospital sets (review by the clinician, or the emergency team).

## Medical record number (MRN)

The MRN is already on the chart headers, the patient profile, the wristband, specimen labels, the lab bench sheet, the visit summary, the prescription sheet, dispensing labels and the discharge and transfer printouts. Use `Patient.mrnLabel` / `MedicalRecordNumber.value` everywhere; never print `patient.id`.

- [ ] **Boards and worklists show the MRN on each patient**: today they show the name, sometimes with the Visit ID or national ID.
  - [ ] ER board cards (`er_visit_card.dart`) and the OPD board.
  - [ ] Inpatient bed matrix and patient list (`inpatient_portal/bed_matrix.dart`, `patient_list.dart`).
  - [ ] MCI casualty rows and the MCI merge dialog.
  - [ ] Surgery calendar and OT list.
  - [ ] Lab and radiology worklists and request forms (`lab_form_view.dart`, `radiology_form_view.dart`).
  - [ ] Pharmacy queue cards.
- [ ] **Board searches find by MRN**: use `Patient.matchesSearch`. The ER, OPD, inpatient, MCI and surgery calendar searches, the MCI merge dialog and the lab/radiology worklists still match on name and Visit ID only.
- [ ] **Remaining prints carry the MRN**:
  - [ ] Consent form (`consent_print.dart`).
  - [ ] Clinical note PDF (`clinical_markdown_pdf.dart`).
  - [ ] Ward handover sheet (`ward_handover_print.dart`).
  - [ ] Fluid balance report and generated documents (`fluid_balance_report_dialog.dart`, `generate_document_dialog.dart`).
- [ ] **Blood bank checks the MRN against the wristband**: the patient picker tells staff to check the name and Visit ID against the band (`blood_patient_picker.dart`); it should be the name and MRN, and accept a scan of the band's barcode.
- [x] **Scan a wristband anywhere to open the chart** (done: "Scan a Wristband or Tag" in the command palette and on Unidentified Patients; MRN, retired MRN, alias or casualty tag): scanning the band's barcode (from the command palette or a scan button) finds the patient by MRN and opens their chart.
- [ ] **Registration shows the new MRN**: after registering a patient (and after MCI rapid intake), show the issued MRN and offer "Print wristband" straight away.
- [ ] **A merged record names the survivor's MRN**: an MCI record merged into another keeps its own MRN, and says "merged into MRN …" wherever it still appears. The chart banner does (step 3 of the identity work); the MCI casualty rows and boards do not yet.
- [ ] **Clinical form headers show the MRN beside the name**: vitals, anthropometrics, encounter form, verbal order dialog, delivery card.
- [ ] **Note templates use `@MRN@`**: the built-in Discharge Summary template names the patient by `@NAME@` but not by record number (`smart_phrase.dart`).
- [ ] **Lower the surgical dossier's design-system allowance**: its MRN chip became an `AppBadge`, so `test/design_system_baseline.json` can come down (`dart run tool/design_system_baseline.dart`, keeping only that file's entry).
