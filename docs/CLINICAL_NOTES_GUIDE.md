# Clinical Notes & SmartTools Guide
**ICRC Field Hospital Documentation Reference**

This guide provides clinicians with a complete cheatsheet of templates, dynamic chart links, interactive picklists, and markdown formatting available in the Clinical Note Composer.

---

## 1. SmartTools & Automation

### 1.1 Expand Templates (Dot Phrases)
Type a period (`.`) at the start of any line or phrase to open the autocomplete catalog.

* `.soap` — Standard Subjective, Objective, Assessment, and Plan note.
* `.mci` — Mass Casualty Incident triage, primary survey (ABCDE), and secondary survey.
* `.vitals` — Structured vital signs observation grid.
* `.discharge` — Discharge summary with medication reconciliation and follow-up plan.

> **Tip:** You can manage or create custom dot phrases via the **.Phrases** menu in the action bar.

---

### 1.2 Pull Real-Time Patient Chart Data (@ Tokens)
Type an at-symbol (`@`) to pull live patient data directly from the chart without copying and pasting.

* `@name` — Patient full name (or unknown alias).
* `@age` — Formatted age (e.g. `34 yo` or `8 mo`).
* `@gender` — Patient gender.
* `@mrn` — Medical Record Number / Patient Identifier.
* `@vitals` — Latest vital signs snapshot (BP, HR, RR, Temp, SpO2, GCS).
* `@allergies` — Documented active allergies and reactions.
* `@meds` — Current active inpatient and outpatient medications.
* `@arrival` — Time and mode of arrival.

---

## 2. Interactive SmartLists & Picklists

Picklists allow rapid documentation of clinical options without manual typing.

### 2.1 Single-Choice SmartList
* **Syntax:** `{Option 1|Option 2|Option 3}`
* **Example:** `Lungs are {clear bilaterally|wheezes present|crackles at bases}.`
* **Interaction:** 
  * Tap or move cursor into the bracket to open the inline popover.
  * Press **1–9** to immediately select an option.
  * Automatically replaces the bracket and advances focus to the next SmartList.

---

### 2.2 Multi-Select SmartList (Oxford English Grammar)
* **Syntax:** `{;Option 1|Option 2|Option 3}` or `{+Option 1|Option 2|Option 3}`
* **Example:** `Patient reports {;fever|cough|chills|shortness of breath}.`
* **Interaction:** 
  * Displays interactive checkboxes with an **"Apply (N)"** button.
  * Selected items are joined with natural English grammar:
    * 1 item: `"fever"`
    * 2 items: `"fever and cough"`
    * 3+ items: `"fever, cough, and chills"`

---

### 2.3 Default Normals & 1-Tap "Accept Normals"
* **Syntax:** `{*Normal Option|Abnormal Option}` or `{default:Normal|Abnormal}`
* **Example:**
  ```text
  Abdomen is {*soft, non-tender|tender to palpation|rigid with guarding}.
  Pupils are {*equal and reactive to light|sluggish|fixed}.
  ```
* **Interaction:**
  * When a note contains default-marked options, the floating **HUD capsule** in the bottom-right corner shows an **"Accept X Normals"** chip.
  * Tapping **"Accept Normals"** resolves all default items across the entire note in a single pass.

---

### 2.4 Nested / Cascading Picklists
* **Syntax:** `{Pain {Mild (1-3)|Moderate (4-6)|Severe (7-10)}|No pain}`
* **Interaction:** 
  * Choosing the parent choice expands the nested child list inline for progressive refinement.

---

## 3. Clinical Markdown Formatting

| Feature | Markdown Syntax | Description |
| :--- | :--- | :--- |
| **Section Heading** | `### SUBJECTIVE`<br>`### OBJECTIVE` | Structured section headers. Registers into the top navigation bar for 1-tap jumping and reordering. |
| **Important Alerts** | `==PENICILLIN ALLERGY==` | High-contrast yellow highlight block for red-flag symptoms and critical safety warnings. |
| **Task Checklists** | `- [ ] Crossmatch 2 units PRBC`<br>`- [x] IV line 18G secured` | Checkable orders and task list for bedside rounds and nursing orders. |
| **Result Tables** | `\| Test \| Value \| Ref \|`<br>`\|---|---|---\|`<br>`\| Hb \| 11.2 \| 12-16 \|` | Structured tables for laboratory values, fluid intake/output, or medication schedules. |
| **Clinical Callouts** | `> **Handover Notice:** Patient NPO` | Callout block with accent border for supervisor notes and ward handovers. |
| **Bold Emphasis** | `**alert and oriented x 3**` | Bold text emphasis. Shortcut: `Cmd / Ctrl + B`. |
| **Italic Notes** | `*per triage report*` | Italic text emphasis. Shortcut: `Cmd / Ctrl + I`. |

---

## 4. Note Workflow & Management

* **Top Section Navigator & Reordering:**
  * Displays every section in the note as a chip.
  * Drag and drop any section chip left or right to re-sequence entire paragraphs without cutting and pasting.
* **Copy Forward Previous Encounters:**
  * Tap **"Copy Forward"** to safely pull forward findings from previous notes (H&E, triage, prior progress notes).
  * Stale vitals and lab numbers are withheld for patient safety, and copied exams are highlighted for clinician verification.
* **Live Preview:**
  * Tap the **Eye icon** (`👁️`) in the toolbar to preview formatted markdown. On wide screens / iPad landscape, it displays side-by-side.
* **Official PDF Export:**
  * Tap **"Export PDF"** to create a printable, QR-verified ICRC field hospital clinical document.

---

## 5. Keyboard & Touch Shortcuts

| Shortcut | Action | Where |
| :--- | :--- | :--- |
| **`F2`** | Jump to Next SmartList `{ }` | Editor canvas |
| **`Shift + F2`** | Jump to Previous SmartList `{ }` | Editor canvas |
| **`1` – `9`** | Instant pick option | In SmartList popover |
| **`Esc`** | Dismiss popover or autocomplete menu | Active popover / menu |
| **`Cmd / Ctrl + B`** | Toggle **bold** formatting | Selected text |
| **`Cmd / Ctrl + I`** | Toggle *italic* formatting | Selected text |
| **`.`** | Open Dot Phrase template menu | Editor canvas |
| **`@`** | Open SmartLink patient chart token menu | Editor canvas |
