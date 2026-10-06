# Later

Things to change in the app later. Tick an item when it's done.

## ER / triage

- [ ] **Green triage goes to the Red ER area**: creating an ER visit triaged Green sends the patient to the Red triage area of the ER instead of Green.

## Charts

- [ ] **Empty chart hides the filter buttons**: switching to a chart that has no data hides the filter buttons, so you can't change the filter to get back to data.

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
