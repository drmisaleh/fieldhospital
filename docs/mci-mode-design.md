# MCI Mode — Mass Casualty Incident Efficiency

A declared operational state that accelerates triage, casualty intake, ER clinical tracking, situational command awareness, and post-incident record reconciliation during sudden mass casualty influxes.

## Context & Problem

Under a mass casualty incident (blast, artillery, building collapse, major transport accident), an influx of 30–80+ trauma casualties over a short period breaks standard hospital operations in four measurable ways:

1. **Intake paralysis**: `patients` requires non-null `name`, `date_of_birth`, `national_id`, and `gender`. `schedule_visit_dialog.dart` is 2,851 lines and executes three sequential round trips (patient, encounter, vitals/anthropometrics). Unidentified or unconscious casualties cannot be registered without fabricating identifiers, causing queues at facility gates.
2. **Board blindness**: `erVisits` in `er_portal_view.dart` is unsorted, meaning a RED (immediate) patient can render below a GREEN (minor) patient. The board provides no wait clocks, no live per-colour counts, and no audit trail for re-triage events.
3. **Ergonomic friction**: Standard small buttons (<48 dp), low-contrast themes unsuited to sunlit triage tents, and free-text entry requirements slow bedside documentation.
4. **Performance degradation under load**: `getAllEncountersStream()` streams every hospital encounter without limit or filter. It is subscribed twice per client (`DashboardController` and `PatientController`). Per-encounter lookups like `patients.firstWhereOrNull(...)` on every keystroke cause massive UI rendering lag under large datasets.
5. **Concurrency sequence race**: `getNextVisitSequence` derives IDs by scanning in-memory lists, creating collisions when multiple clerks intake casualties simultaneously.

## Architectural Decisions

| Decision | Choice | Rationale |
|---|---|---|
| **Triage Sort Order** | `untriaged (null)` → **RED** → **BLUE** → **YELLOW** → **GREEN** → BLACK | An unassessed casualty is the highest clinical risk (airway compromise, massive hemorrhage). Expectant directly follows immediate. |
| **Ordering Stability** | Tiebreak by `timestamp` ASC (longest wait first), then `encounter.id` | Prevents CDC updates from reshuffling the board continuously. |
| **Concurrent Incidents** | **One live incident at a time**, enforced by partial unique index | Prevents conflicting hospital-wide alert states. |
| **Casualty Tag Storage** | Dedicated `encounters.casualty_tag` column separate from `visit_id` | Preserves both official facility sequences and disaster wristband/barcode numbers. |
| **Unidentified Patients** | Sentinels + explicit flags (`is_unidentified`, `dob_is_estimated`), **no Dart nullability changes** | `Patient.dateOfBirth` remains non-nullable `DateTime`, safeguarding paediatric medication dosage formulas, growth charts, and fluid calculations. |
| **Intake Payload** | Single atomic RPC (`admit_mci_casualty`), **zero vitals at intake** | Primary triage is a 10-second check: tag + color + age band. Vitals are recorded in treatment bays. |
| **Tag Idempotency** | Existing tag returns `was_existing = true` | Prevents crashes or duplicate records if a wristband is scanned twice. |
| **Stream Scoping** | MCI Board binds to narrow `getIncidentEncountersStream(incidentId)` | Bounded to active incident; shields board from hospital-wide encounter volume. |
| **Command Telemetry** | Dedicated Command Dashboard with real-time bottleneck alarms (Blood Bank O-Neg, OR backlog, ER/tent capacity) and Wallboard TV mode | Gives medical coordinators and triage officers unified situational awareness. |
| **Post-MCI Merge** | Atomic `merge_mci_patient` stored procedure | Transactionally re-points all child records (encounters, vitals, labs, blood transfusions, surgeries) to the official patient profile while preserving the disaster tag in `unidentified_label` and audit trails. |

---

## Schema & Migration Roadmap

### Phase 1e — Server-side visit sequence (`20260919000000_icrc_sequence.sql`)
- Table `public.visit_day_counters (day date primary key, seq int not null)`.
- RPC `public.next_visit_id(p_day date)` taking a row lock on `UPDATE ... RETURNING` to guarantee atomic collision-free sequence numbers across concurrent intake stations.

### Phase 2 — Incident Entity & Permissions (`20260919100000_mci_incidents.sql`)
- Enum `public.mci_incident_type ('trauma','conflict','explosion','rta','outbreak','natural_disaster','other')`.
- Table `public.mci_incidents` tracking declaration, tag prefixes, sequence counter, and stand-down metadata.
- Partial unique index `mci_incidents_one_live` on `(stood_down_at is null) where stood_down_at is null`.
- Columns `mci_incident_id` and `casualty_tag` added to `public.encounters`.
- RPCs `declare_mci_incident` and `stand_down_mci_incident` (security definer, permission gated).
- Added to `supabase_realtime` publication.

### Phase 3 — Unidentified Patients & Rapid Intake (`20260919200000_unidentified_patients.sql` & `20260919300000_mci_rapid_intake.sql`)
- Sentinel columns on `public.patients`: `is_unidentified`, `dob_is_estimated`, `unidentified_label`, `identified_at`, `identified_by_id`.
- Single-round-trip RPC `admit_mci_casualty`:
  - Validates `create_encounter` and `triage_patient`.
  - Idempotent tag resolution or auto-incremented incident tag sequence.
  - Inserts patient with age-derived DoB (`adult` → -30y, `child` → -8y, `infant` → -6m).
  - Inserts ER encounter with triage level, casualty tag, and arrival timestamp.

### Phase 5 — Triage History & Audit Trail (`20260919400000_triage_events.sql`)
- Table `public.triage_events (id, encounter_id, patient_id, level, previous_level, recorded_at, recorded_by, reason, mci_incident_id)`.
- AFTER INSERT OR UPDATE trigger on `encounters.triage_level` executing `log_triage_event()`.
- RPC `retriage_encounter(p_encounter_id, p_level, p_reason)` passing reason via session variable `set_config('app.triage_reason', ..., true)`.

### Phase 6 — Post-MCI Identity Merging (`20260919500000_mci_patient_merge.sql`)
- Stored procedure `merge_mci_patient(p_source_id, p_target_id, p_notes)`:
  - Validates permissions and distinct IDs.
  - Atomically updates foreign keys in `encounters`, `vitals`, `anthropometrics`, `diagnoses`, `clinical_plans`, `prescriptions`, `medication_administrations`, `dispensings`, `clinical_actions`, `transfusions`, `blood_crossmatches`, `emergency_release_events`, `surgical_procedures`, `surgical_case_dossiers`, and `triage_events`.
  - Soft-deactivates source patient (`is_merged = true`, `merged_into_id = p_target_id`).
  - Sets `unidentified_label` on target patient for disaster tag cross-referencing.
  - Logs entry in `audit_events`.

---

## UI & Ergonomics

1. **Embedded Modes on `ErPortalTab`**:
   - `visits`: Standard ER list and metrics.
   - `board`: Acuity-ranked casualty board with 30s elapsed wait clocks and virtualized 56 px `CasualtyRow` widgets.
   - `command`: MCI Tactical Command Dashboard with real-time bottleneck alarms and full-screen Wallboard display.
   - `intake`: Continuous rapid intake mode (`ScanField` barcode input, 1–5 keyboard shortcuts, 64×64 dp touch targets).
2. **Tactical Command Dashboard**:
   - Live triage distribution (`RED`, `YELLOW`, `GREEN`, `BLACK`).
   - Bottleneck alarms: Blood Bank uncrossmatched O-Neg (<4 units), OR surgical backlog, Holding Tent occupancy.
3. **Austere Conditions Ergonomics**:
   - Minimum 64×64 dp touch targets with ≥12 dp spacing for gloved operators.
   - High-contrast emergency theme with saturated triage badges for outdoor tent visibility.
   - Interactive 2D vector body silhouette (`anatomical_injury_selector.dart`) for rapid wound mapping without typing.
