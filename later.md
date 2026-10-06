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

## Clinical modules

- [ ] **A user's role or line sets the default module order**: modules stay on the encounter, but the chart's module tabs open in an order that suits whoever is looking. An orthopaedic surgeon sees Orthopaedics first; a midwife sees Maternity first.
  - [ ] Default order comes from the user's service line, or from their role when they have no line.
  - [ ] Only the order changes: a module that isn't on the encounter never appears because of the user.
- [ ] **Suggest single forms and order sets, not only whole modules**: like Epic's BPAs, offer the right piece of content from what is already on the chart, the way `ModuleSuggestionContext` suggests whole modules today.
  - [ ] Problem list: diabetes or hypertension suggests the Chronic disease follow-up form.
  - [ ] Findings: an open wound or a dressing order suggests the Wound assessment form.
  - [ ] Results: a positive pregnancy test suggests the Maternity booking.
  - [ ] A suggestion can be dismissed per encounter and isn't shown again.
