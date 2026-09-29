-- Demo data: one simulated inpatient stay, admitted a week before this runs.
--
-- Yousef Al-Masri, 28, blast fragment injuries to the right leg: an open
-- tibia/fibula fracture (Gustilo IIIA) and fragment wounds of the thigh. He
-- comes through the ER, has wound excision and an external fixator on day 0,
-- a post-operative fever on day 3 (thigh wound cellulitis, blood culture
-- negative), delayed primary closure on day 5, and on day 7 - today - is on
-- oral antibiotics with discharge planned. Every day has its ward-round plan
-- with its orders, prescriptions and charted doses, vitals, fluids, labs,
-- imaging, and signed medical and nursing notes.
--
-- Every time is relative to when this runs, in the facility's timezone
-- (v_tz below): "day 0" is seven days before today. Before 11:00 local the
-- whole stay shifts a day back, so that today's 09:00 ward round has already
-- happened.
--
-- Authorship: the notes, orders and doses are written as the facility's own
-- active staff - the first surgeon (else doctor, else admin) for medical
-- work, nurse, pharmacist, lab technician and physiotherapist where those
-- roles exist, each falling back to the surgeon. With no active profile at
-- all there is nobody to sign a note, and this does nothing.
--
-- Alerts: the rows are history, not events. The notify_users triggers are
-- switched off for the length of this seed, so no pharmacist, lab or doctor
-- inbox is filled with a week of someone else's past. So are the
-- touch_updated_at triggers, which would otherwise stamp every signed note
-- and verified prescription as changed today.
--
-- Idempotent: the patient has a fixed id; a second run finds it and stops.
-- To remove it, delete by patient_id = '5eed0000-0000-4000-8000-000000000001'
-- (national_id DEMO-SIM-0001) from the child tables, then the patient.

create temp table seed_ctx (
  tz          text not null,
  day0        date not null,
  pid         uuid not null,
  er          uuid not null,
  adm         uuid not null,
  sur         uuid not null,
  sur_name    text not null,
  sur_role    text not null,
  nurse       uuid not null,
  nurse_name  text not null,
  nurse_role  text not null,
  pharm       uuid not null,
  pharm_name  text not null,
  lab         uuid,
  physio      uuid not null,
  physio_name text not null,
  physio_role text not null
);

-- Day d at local time hh:mm.
create function pg_temp.seed_at(p_day int, p_time text)
returns timestamptz language sql stable as $$
  select ((c.day0 + p_day) + p_time::time) at time zone c.tz from pg_temp.seed_ctx c
$$;

-- "Tue 22 Sep" for day d.
create function pg_temp.seed_label(p_day int)
returns text language sql stable as $$
  select to_char(c.day0 + p_day, 'Dy DD Mon') from pg_temp.seed_ctx c
$$;

create function pg_temp.seed_plan(
  p_enc uuid, p_type text, p_title text, p_summary text, p_at timestamptz)
returns uuid language plpgsql as $$
declare
  c pg_temp.seed_ctx;
  v_id uuid;
begin
  select * into c from pg_temp.seed_ctx;
  insert into public.plans
    (patient_id, encounter_id, title, plan_type, summary, created_by_id,
     created_at, updated_at, status)
  values (c.pid, p_enc, p_title, p_type::public.plan_type, p_summary, c.sur::text,
          p_at, p_at, 'active')
  returning id into v_id;
  return v_id;
end $$;

-- A non-medication order. Done orders get details.completedAt = p_done.
create function pg_temp.seed_act(
  p_enc uuid, p_plan uuid, p_cat text, p_title text, p_status text,
  p_priority text, p_at timestamptz, p_details jsonb,
  p_done timestamptz default null, p_urgency text default null,
  p_description text default null)
returns uuid language plpgsql as $$
declare
  c pg_temp.seed_ctx;
  v_id uuid;
  v_details jsonb := p_details;
begin
  select * into c from pg_temp.seed_ctx;
  if p_done is not null and not v_details ? 'completedAt' then
    v_details := v_details || jsonb_build_object('completedAt', p_done);
  end if;
  insert into public.actions
    (patient_id, encounter_id, plan_id, requested_by_id, created_at, updated_at,
     priority, status, category, title, description, details, urgency)
  values (c.pid, p_enc, p_plan, c.sur::text, p_at, coalesce(p_done, p_at),
          p_priority::public.action_priority, p_status,
          p_cat::public.action_category, p_title, p_description, v_details, p_urgency)
  returning id into v_id;
  return v_id;
end $$;

-- A lab order for one catalogue test, and its results when it has them.
-- p_values maps component code to value. A reviewed result is signed off by
-- the surgeon at p_reviewed; null leaves it awaiting review.
create function pg_temp.seed_lab(
  p_enc uuid, p_plan uuid, p_test text, p_priority text, p_at timestamptz,
  p_status text, p_collected timestamptz, p_completed timestamptz,
  p_values jsonb, p_reviewed timestamptz, p_notes text,
  p_text_result text default null)
returns uuid language plpgsql as $$
declare
  c pg_temp.seed_ctx;
  t public.lab_tests;
  v_id uuid;
  v_summary text;
  v_details jsonb;
begin
  select * into c from pg_temp.seed_ctx;
  select * into t from public.lab_tests where code = p_test;
  if not found then
    raise exception 'Lab test % is not in the catalogue', p_test;
  end if;

  v_details := jsonb_build_object(
    'tests', jsonb_build_array(t.name),
    'specimenSource', coalesce(t.specimen_type, 'Venous blood'),
    'clinicalNotes', p_notes);
  if p_collected is not null then
    v_details := v_details || jsonb_build_object(
      'collectedAt', p_collected, 'collectedBy', c.nurse_name, 'collectedById', c.nurse::text,
      'receivedAt', p_collected + interval '10 minutes');
  end if;

  v_id := pg_temp.seed_act(p_enc, p_plan, 'laboratory', t.name, p_status, p_priority,
                           p_at, v_details, null);

  if p_completed is null then
    return v_id;
  end if;

  insert into public.lab_results
    (action_id, patient_id, encounter_id, component_id, component_code,
     component_name, unit, numeric_value, text_value, ref_range_low,
     ref_range_high, status, reported_by, reported_at, created_at)
  select v_id, c.pid, p_enc, lc.id, lc.code, lc.name, lc.unit,
         (v.value #>> '{}')::numeric, v.value #>> '{}',
         coalesce(lc.ref_male_low, lc.ref_range_low),
         coalesce(lc.ref_male_high, lc.ref_range_high),
         'final', c.lab, p_completed, p_completed
    from jsonb_each(coalesce(p_values, '{}'::jsonb)) v
    join public.lab_test_components lc on lc.lab_test_id = t.id and lc.code = v.key;

  -- The order's own summary line, as the lab form writes it: "Hb: 9.6 g/dL | WBC: ..."
  select string_agg(
           coalesce(nullif(substring(lc.name from '\(([^)]*)\)'), ''), upper(lc.code))
             || ': ' || (v.value #>> '{}') || coalesce(' ' || lc.unit, ''),
           ' | ' order by lc.sort_order)
    into v_summary
    from jsonb_each(coalesce(p_values, '{}'::jsonb)) v
    join public.lab_test_components lc on lc.lab_test_id = t.id and lc.code = v.key;
  v_summary := coalesce(v_summary, p_text_result);

  v_details := v_details || jsonb_build_object(
    'completedAt', p_completed,
    'testResults', jsonb_build_object(t.name, v_summary),
    'result', v_summary);
  if p_reviewed is not null then
    v_details := v_details || jsonb_build_object(
      'resultReviewedAt', p_reviewed,
      'resultReviewedById', c.sur::text,
      'resultReviewedBy', c.sur_name,
      'resultReviewedFor', p_completed);
  end if;

  update public.actions set details = v_details, updated_at = p_completed where id = v_id;
  return v_id;
end $$;

-- A signed note. The body is the note type's template: one "## Title"
-- heading per section, as the editor composes it, over the same keys.
create function pg_temp.seed_note(
  p_enc uuid, p_type text, p_at timestamptz, p_who text, p_payload jsonb)
returns uuid language plpgsql as $$
declare
  c pg_temp.seed_ctx;
  v_id uuid := gen_random_uuid();
  v_author uuid;
  v_name text;
  v_role text;
  v_doc text;
  v_signed timestamptz := p_at + interval '12 minutes';
begin
  select * into c from pg_temp.seed_ctx;
  if p_who = 'nurse' then
    v_author := c.nurse; v_name := c.nurse_name; v_role := c.nurse_role;
  elsif p_who = 'physio' then
    v_author := c.physio; v_name := c.physio_name; v_role := c.physio_role;
  else
    v_author := c.sur; v_name := c.sur_name; v_role := c.sur_role;
  end if;

  select string_agg('## ' || (s ->> 'title') || E'\n' || coalesce(p_payload ->> (s ->> 'key'), ''),
                    E'\n\n' order by o)
    into v_doc
    from public.clinical_note_types t,
         jsonb_array_elements(t.sections) with ordinality as x(s, o)
   where t.code = p_type;

  insert into public.clinical_entries
    (id, encounter_id, patient_id, type, author_id, author_name, author_role,
     author_department, created_at, updated_at, payload, author_profile_id)
  values (v_id, p_enc, c.pid, p_type, v_author::text, v_name, v_role,
          case when p_enc = c.er then 'Emergency Department' else 'Inpatient Ward' end,
          p_at, p_at, p_payload || jsonb_build_object('document', coalesce(v_doc, '')),
          v_author);

  perform set_config('app.clinical_note_transition', '1', true);
  update public.clinical_entries
     set status = 'signed', signed_by = v_name, signed_by_id = v_author, signed_at = v_signed
   where id = v_id;
  perform set_config('app.clinical_note_transition', '', true);

  update public.clinical_note_versions
     set created_at = case change_type when 'created' then p_at else v_signed end,
         created_by_id = v_author, created_by = v_name
   where note_id = v_id;
  return v_id;
end $$;

-- A prescription from the formulary, verified by the pharmacist 40 minutes
-- after it was written (stat and one-time doses need no verification).
create function pg_temp.seed_med(
  p_enc uuid, p_plan uuid, p_generic text, p_form text, p_dose text, p_unit text,
  p_route text, p_schedule jsonb, p_course jsonb, p_start timestamptz,
  p_stop timestamptz, p_status text, p_indication text,
  p_priority text default 'routine', p_instructions text default null)
returns uuid language plpgsql as $$
declare
  c pg_temp.seed_ctx;
  d public.drug_products;
  v_id uuid;
  v_written timestamptz := p_start - interval '20 minutes';
begin
  select * into c from pg_temp.seed_ctx;
  select * into d from public.drug_products
   where generic_name = p_generic and form = p_form and coalesce(is_active, true)
   order by sort_order limit 1;

  insert into public.medication_orders
    (patient_id, encounter_id, plan_id, medication_id, medication_name, generic_name,
     dose, unit, route, schedule, course, start_at, stop_at, indication, priority,
     instructions, created_at, updated_at, status, drug_product_id, formulation,
     order_kind, prescribed_by_id, version,
     discontinued_at, discontinued_by, discontinued_by_id)
  values (c.pid, p_enc, p_plan, p_generic, p_generic, coalesce(d.generic_name, p_generic),
          p_dose, p_unit, p_route, p_schedule, p_course, p_start, p_stop, p_indication,
          p_priority::public.action_priority, p_instructions, v_written,
          coalesce(p_stop, v_written), p_status::public.medication_order_status, d.id,
          case when d.id is not null then d.strength || ' ' || d.form end,
          'administered', c.sur, 1,
          case when p_status = 'discontinued' then p_stop end,
          case when p_status = 'discontinued' then c.sur_name end,
          case when p_status = 'discontinued' then c.sur::text end)
  returning id into v_id;

  insert into public.medication_order_actions
    (medication_order_id, medication_name, action_type, performed_at, performed_by_id, plan_id, notes)
  values (v_id, p_generic, 'add', v_written, c.sur::text, p_plan, p_indication);

  if (select verification_status from public.medication_orders where id = v_id) = 'pending' then
    perform set_config('app.medication_verification', 'on', true);
    update public.medication_orders
       set verification_status = 'verified', verified_by = c.pharm_name,
           verified_by_id = c.pharm, verified_at = v_written + interval '40 minutes'
     where id = v_id;
    perform set_config('app.medication_verification', 'off', true);
    insert into public.medication_order_actions
      (medication_order_id, medication_name, action_type, performed_at, performed_by_id)
    values (v_id, p_generic, 'verify', v_written + interval '40 minutes', c.pharm::text);
  end if;

  if p_status = 'completed' then
    insert into public.medication_order_actions
      (medication_order_id, medication_name, action_type, performed_at, reason)
    values (v_id, p_generic, 'autoComplete', p_stop, 'Course complete');
  end if;
  return v_id;
end $$;

-- Stops an order from a later plan, the way the plan form does.
create function pg_temp.seed_stop(p_order uuid, p_plan uuid, p_reason text)
returns void language plpgsql as $$
declare
  c pg_temp.seed_ctx;
  o public.medication_orders;
begin
  select * into c from pg_temp.seed_ctx;
  select * into o from public.medication_orders where id = p_order;
  update public.medication_orders set discontinue_reason = p_reason where id = p_order;
  insert into public.medication_order_actions
    (medication_order_id, medication_name, action_type, performed_at, reason, performed_by_id, plan_id)
  values (o.id, o.medication_name, 'stop', o.stop_at, p_reason, c.sur::text, p_plan);
end $$;

-- Charts one dose: its occurrence (for a scheduled slot), and the nurse's
-- administration record.
create function pg_temp.seed_dose(
  p_order uuid, p_slot timestamptz, p_given timestamptz, p_status text,
  p_reason text default null, p_notes text default null)
returns void language plpgsql as $$
declare
  c pg_temp.seed_ctx;
  o public.medication_orders;
  v_occ uuid;
  v_adm uuid;
begin
  select * into c from pg_temp.seed_ctx;
  select * into o from public.medication_orders where id = p_order;

  if p_slot is not null then
    insert into public.medication_occurrences
      (medication_order_id, patient_id, encounter_id, scheduled_date_time, status,
       dose, dose_unit, route, created_at)
    values (o.id, o.patient_id, o.encounter_id, p_slot,
            (case p_status when 'given' then 'administered' else p_status end)::public.dose_occurrence_status,
            o.dose, o.unit, o.route, o.start_at)
    returning id into v_occ;
  end if;

  insert into public.medication_administration
    (medication_order_id, dose_occurrence_id, medication_name, patient_id, encounter_id,
     scheduled_time, administered_time, dose_given, administered_dose_unit, route_used,
     status, reason_not_given, notes, created_at, administered_by_id)
  values (o.id, v_occ, o.medication_name, o.patient_id, o.encounter_id, p_slot,
          case when p_status = 'given' then p_given end,
          case when p_status = 'given' then o.dose end, o.unit, o.route,
          p_status::public.administration_status, p_reason, p_notes, p_given, c.nurse::text)
  returning id into v_adm;

  if v_occ is not null then
    update public.medication_occurrences set administration_event_id = v_adm where id = v_occ;
  end if;
end $$;

-- Charts every scheduled slot of an order that has come due: given a few
-- minutes after the slot, except the slots in p_exceptions (slot number ->
-- {"status", "reason"}). Slots still ahead are left to the MAR.
create function pg_temp.seed_mar(p_order uuid, p_exceptions jsonb default '{}')
returns void language plpgsql as $$
declare
  o public.medication_orders;
  v_step interval;
  v_slot timestamptz;
  v_end timestamptz;
  n int := 0;
  x jsonb;
begin
  select * into o from public.medication_orders where id = p_order;
  v_end := least(coalesce(o.stop_at, 'infinity'), now() - interval '10 minutes');
  v_step := case o.schedule ->> 'kind'
              when 'fixedInterval' then make_interval(hours => (o.schedule ->> 'intervalHours')::int)
            end;
  v_slot := o.start_at;
  while v_slot < v_end or (v_step is null and v_slot <= v_end) loop
    x := p_exceptions -> n::text;
    if x is null then
      perform pg_temp.seed_dose(o.id, v_slot, v_slot + make_interval(mins => 3 + (n * 7) % 22), 'given');
    else
      perform pg_temp.seed_dose(o.id, v_slot, v_slot + interval '5 minutes',
                                x ->> 'status', x ->> 'reason', x ->> 'notes');
    end if;
    exit when v_step is null;
    v_slot := v_slot + v_step;
    n := n + 1;
  end loop;
end $$;

do $seed$
declare
  c        pg_temp.seed_ctx;
  v_tz     text := 'Asia/Gaza';
  v_pid    uuid := '5eed0000-0000-4000-8000-000000000001';
  v_er     uuid := '5eed0000-0000-4000-8000-000000000002';
  v_adm    uuid := '5eed0000-0000-4000-8000-000000000003';
  v_sur    record;
  v_nurse  record;
  v_pharm  record;
  v_physio record;
  v_lab    uuid;
  v_ward   public.wards;
  v_bed    text;
  v_icrc   text;
  v_day0   date;
  r        record;
  p_er uuid; p0 uuid; p1 uuid; p2 uuid; p3 uuid; p4 uuid; p5 uuid; p6 uuid; p7 uuid;
  v_id uuid; m_ceftr uuid; m_metro uuid; m_pcm_iv uuid; m_morph uuid; m_enox uuid;
  m_pcm_po uuid; m_tram uuid; m_coamox uuid; s_first uuid; s_dpc uuid;
  d_fx uuid;
  v_ts timestamptz;
  v_day int;
  v_hour int;
  v_temp numeric;
  v_hr int;
  v_pain int;
begin
  if exists (select 1 from public.patients where id = v_pid) then
    raise notice 'Demo inpatient already seeded; nothing to do.';
    return;
  end if;

  -- Staff. Medical work falls to a surgeon, else a doctor, else an admin.
  select p.id, p.name, p.role into v_sur
    from public.profiles p
   where coalesce(p.is_active, true)
   order by array_position(array['surgeon', 'doctor', 'admin'], p.role) nulls last, p.created_at
   limit 1;
  if v_sur.id is null then
    raise notice 'No active staff profile to author the demo stay; nothing seeded.';
    return;
  end if;
  select p.id, p.name, p.role into v_nurse from public.profiles p
   where coalesce(p.is_active, true) and p.role = 'nurse' order by p.created_at limit 1;
  select p.id, p.name, p.role into v_pharm from public.profiles p
   where coalesce(p.is_active, true) and p.role = 'pharmacist' order by p.created_at limit 1;
  select p.id, p.name, p.role into v_physio from public.profiles p
   where coalesce(p.is_active, true) and p.role = 'physiotherapist' order by p.created_at limit 1;
  select p.id into v_lab from public.profiles p
   where coalesce(p.is_active, true) and p.role = 'labTech' order by p.created_at limit 1;

  -- Day 0 is a week before today; before 11:00 local, a week before yesterday.
  v_day0 := ((now() at time zone v_tz) - interval '11 hours')::date - 7;

  insert into pg_temp.seed_ctx values (
    v_tz, v_day0, v_pid, v_er, v_adm,
    v_sur.id, v_sur.name, coalesce(v_sur.role, 'doctor'),
    coalesce(v_nurse.id, v_sur.id), coalesce(v_nurse.name, v_sur.name), coalesce(v_nurse.role, v_sur.role, 'doctor'),
    coalesce(v_pharm.id, v_sur.id), coalesce(v_pharm.name, v_sur.name),
    v_lab,
    coalesce(v_physio.id, v_sur.id), coalesce(v_physio.name, v_sur.name), coalesce(v_physio.role, v_sur.role, 'doctor'));
  select * into c from pg_temp.seed_ctx;

  -- Quiet the alerts and the updated_at stamps for the seed; see the header.
  create temp table seed_disabled as
    select t.tgrelid::regclass as tbl, t.tgname
      from pg_trigger t
      join pg_proc f on f.oid = t.tgfoid
      join pg_class k on k.oid = t.tgrelid
      join pg_namespace n on n.oid = k.relnamespace
     where n.nspname = 'public' and not t.tgisinternal and t.tgenabled <> 'D'
       and (f.prosrc ilike '%notify_users%' or f.proname = 'touch_updated_at');
  for r in select * from seed_disabled loop
    execute format('alter table %s disable trigger %I', r.tbl, r.tgname);
  end loop;

  -- A surgical ward that takes men, with a free bed; else a demo ward.
  select w.* into v_ward
    from public.wards w
    left join public.service_lines s on s.id = w.service_line_id
   where coalesce(w.is_active, true)
     and (w.gender_restriction is null or w.gender_restriction = 'male')
     and (cardinality(coalesce(s.eligible_genders, '{}')) = 0 or 'male' = any (s.eligible_genders))
   order by (w.name ilike '%surg%' or w.code ilike '%surg%') desc, w.name
   limit 1;
  if v_ward.id is null then
    insert into public.wards (name, code, capacity, is_active)
    values ('Demo Surgical Ward', 'DEMO-SURG', 20, true)
    returning * into v_ward;
  end if;
  select b::text into v_bed
    from generate_series(1, greatest(v_ward.capacity, 1)) b
   where b not in (
     select (substring(e.bed_number from '\d+'))::int
       from public.encounters e
      where e.ward_id = v_ward.id and e.type = 'admission'
        and e.discharge_date_time is null and e.bed_number ~ '\d')
   order by b limit 1;

  v_icrc := public.next_icrc_id(v_day0);

  -- ── Patient ────────────────────────────────────────────────────────────
  insert into public.patients
    (id, name, date_of_birth, national_id, gender, phone_numbers, created_at, updated_at, created_by)
  values (v_pid, 'Yousef Khaled Al-Masri', date '1998-04-12', 'DEMO-SIM-0001', 'male', '{}',
          pg_temp.seed_at(0, '10:25'), pg_temp.seed_at(0, '10:25'), c.sur::text);

  insert into public.patient_allergies
    (patient_id, allergen_code, substance, type, criticality, severity, reactions,
     reaction_note, source, verification_status, clinical_status,
     recorded_at, recorded_by_id, recorded_by_name, created_at, updated_at)
  values (v_pid, 'sulfonamide_antibiotics', 'Sulfonamide antibiotics', 'allergy', 'low', 'mild',
          array['rash'], 'Itchy rash after co-trimoxazole as a teenager.', 'patient',
          'unverified', 'active',
          pg_temp.seed_at(0, '10:55'), c.sur, c.sur_name,
          pg_temp.seed_at(0, '10:55'), pg_temp.seed_at(0, '10:55'));

  -- ── ER visit ───────────────────────────────────────────────────────────
  insert into public.encounters
    (id, patient_id, type, "timestamp", created_by, icrc_id, triage_level,
     referral_source, arrival_mode, arrival_mobility, accompanied_by,
     discharge_date_time, disposition, discharged_by_id)
  values (v_er, v_pid, 'er', pg_temp.seed_at(0, '10:25'), c.sur::text, v_icrc, 'urgent',
          'Scene of injury', 'Ambulance', 'Stretcher', 'Brother',
          pg_temp.seed_at(0, '13:05'), 'inpatientAdmission', c.sur::text);

  insert into public.vitals
    (patient_id, encounter_id, "timestamp", blood_pressure, heart_rate, temperature, weight,
     respiratory_rate, spo2, pain_level, respiratory_distress, oxygen_source,
     capillary_refill, conscious_level, created_by, taken_by, is_critical, critical_summary)
  values
    (v_pid, v_er, pg_temp.seed_at(0, '10:30'), '96/60', 128, 36.3, 72, 24, 95, 9, 'mild',
     'Room Air', '≥ 3 sec', 'A', c.nurse::text, c.nurse::text, true,
     'Heart rate 128 bpm; systolic BP 96 mmHg'),
    (v_pid, v_er, pg_temp.seed_at(0, '11:30'), '108/66', 112, 36.6, null, 20, 97, 6, 'none',
     'Room Air', '< 2 sec', 'A', c.nurse::text, c.nurse::text, false, null),
    (v_pid, v_er, pg_temp.seed_at(0, '12:40'), '112/70', 104, 36.8, null, 18, 98, 5, 'none',
     'Room Air', '< 2 sec', 'A', c.nurse::text, c.nurse::text, false, null);

  insert into public.fluid_records
    (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
     recorded_by, recorded_by_id, status, source)
  values (v_pid, v_er, pg_temp.seed_at(0, '11:20'), 'input', 'ivFluid', 1000,
          'Ringer''s lactate 1 L, resuscitation', c.nurse_name, c.nurse::text, 'active', 'manual');

  p_er := pg_temp.seed_plan(v_er, 'initialManagement', 'ER resuscitation and work-up',
    'Blast fragment injuries right leg. Haemorrhage controlled with pressure dressing, '
    || 'fluid-responsive. Analgesia, tetanus cover, first antibiotic dose, splint. '
    || 'X-ray and CBC. Admit under surgery for wound excision today.',
    pg_temp.seed_at(0, '10:40'));

  v_id := pg_temp.seed_med(v_er, p_er, 'Morphine', 'injection', '5', 'mg', 'IV',
    '{"kind": "oneTime"}', '{"kind": "singleDose"}', pg_temp.seed_at(0, '10:45'),
    pg_temp.seed_at(0, '10:45'), 'completed', 'Severe pain, open fracture', 'stat');
  perform pg_temp.seed_mar(v_id);
  v_id := pg_temp.seed_med(v_er, p_er, 'Tetanus immunoglobulin', 'injection', '250', 'units', 'IM',
    '{"kind": "oneTime"}', '{"kind": "singleDose"}', pg_temp.seed_at(0, '11:05'),
    pg_temp.seed_at(0, '11:05'), 'completed', 'Tetanus-prone wound, vaccination status unknown', 'stat');
  perform pg_temp.seed_mar(v_id);
  v_id := pg_temp.seed_med(v_er, p_er, 'Ceftriaxone', 'injection', '2', 'g', 'IV',
    '{"kind": "oneTime"}', '{"kind": "singleDose"}', pg_temp.seed_at(0, '11:10'),
    pg_temp.seed_at(0, '11:10'), 'completed', 'Open fracture prophylaxis - first dose', 'stat');
  perform pg_temp.seed_mar(v_id);

  perform pg_temp.seed_lab(v_er, p_er, 'CBC', 'stat', pg_temp.seed_at(0, '10:45'), 'completed',
    pg_temp.seed_at(0, '10:50'), pg_temp.seed_at(0, '11:35'),
    '{"hb": 11.8, "wbc": 13.9, "rbc": 4.3, "hct": 35.2, "plt": 262, "mcv": 84}',
    pg_temp.seed_at(0, '11:50'), 'Blast injury, estimated blood loss 500-800 mL on scene');

  perform pg_temp.seed_act(v_er, p_er, 'radiology', 'X-ray right tibia/fibula', 'completed', 'stat',
    pg_temp.seed_at(0, '10:45'), jsonb_build_object(
      'modality', 'X-ray', 'bodySite', 'Right tibia/fibula (AP and lateral, including knee and ankle)',
      'clinicalIndication', 'Blast fragment wounds, deformity mid right leg', 'contrast', false,
      'reportSummary', 'Comminuted fracture of the right tibial mid-shaft with a segmental fibular '
        || 'fracture. Multiple radio-opaque metallic fragments in the soft tissues of the leg and '
        || 'distal thigh, the largest 11 mm. Knee and ankle joints spared.',
      'resultReviewedAt', pg_temp.seed_at(0, '12:00'), 'resultReviewedById', c.sur::text,
      'resultReviewedBy', c.sur_name, 'resultReviewedFor', pg_temp.seed_at(0, '11:40')),
    pg_temp.seed_at(0, '11:40'));

  perform pg_temp.seed_act(v_er, p_er, 'bedsideIntervention', 'Wound dressing and splint', 'completed',
    'stat', pg_temp.seed_at(0, '10:45'), jsonb_build_object(
      'interventionName', 'Pressure dressing to wounds and long-leg back-slab',
      'instructions', 'Photograph wounds before dressing. Check distal pulses after splinting.'),
    pg_temp.seed_at(0, '11:15'));

  perform pg_temp.seed_act(v_er, p_er, 'disposition', 'Admit to surgical ward', 'executed', 'urgent',
    pg_temp.seed_at(0, '12:50'), jsonb_build_object(
      'disposition', 'inpatientAdmission', 'isImmediate', true,
      'targetDepartment', 'Surgery', 'targetWardId', v_ward.id::text,
      'targetWardName', v_ward.name, 'bedNumber', v_bed,
      'instructions', 'For theatre today: wound excision and external fixation.',
      'conditionAtDisposition', 'Stable', 'executedAt', pg_temp.seed_at(0, '13:05'),
      'executedById', c.sur::text, 'linkedEncounterId', v_adm::text),
    pg_temp.seed_at(0, '13:05'));

  perform pg_temp.seed_note(v_er, 'initialAssessment', pg_temp.seed_at(0, '10:50'), 'surgeon',
    jsonb_build_object(
      'chiefComplaint', 'Injuries to the right leg from an explosion, about 90 minutes before arrival.',
      'hpi', 'Caught by a blast in the street. Unable to stand afterwards; bleeding from the right '
        || 'leg controlled by a bystander with a cloth tourniquet (applied ~40 min, released on '
        || 'arrival with pressure dressing, bleeding controlled). No head injury, no loss of '
        || 'consciousness, no chest or abdominal pain. Last meal 6 hours ago.',
      'pastMedicalHistory', 'Nil. No previous operations.',
      'allergies', 'Sulfonamide antibiotics - rash (co-trimoxazole, as a teenager).',
      'currentMedications', 'None.',
      'physicalExam', jsonb_build_object(
        'generalAppearance', 'Alert, pale, in severe pain.',
        'vitalsReference', 'HR 128, BP 96/60, RR 24, SpO2 95% RA, T 36.3',
        'systemExam', jsonb_build_object(
          'Primary survey', 'Airway patent, chest clear bilaterally, abdomen soft, pelvis stable, GCS 15.',
          'Right leg', 'Deformity mid-leg. 4 x 3 cm wound anteromedial mid-shin with exposed bone '
            || 'and contaminated muscle; several 0.5-1.5 cm fragment wounds lateral thigh. Foot warm, '
            || 'dorsalis pedis and posterior tibial pulses palpable, sensation intact.',
          'Left forearm', 'Two superficial fragment wounds, no neurovascular deficit.')),
      'initialImpression', 'Open fracture right tibia/fibula (Gustilo IIIA) with fragment wounds; '
        || 'class II haemorrhage, responding to fluids.',
      'differentialDiagnosis', 'Compartment syndrome (not present now - monitor); vascular injury (pulses intact).'));

  -- ── Admission ──────────────────────────────────────────────────────────
  insert into public.encounters
    (id, patient_id, type, "timestamp", created_by, admission_date_time, ward_id, ward_number,
     bed_number, parent_encounter_id, icrc_id, service_line_id, modules)
  values (v_adm, v_pid, 'admission', pg_temp.seed_at(0, '13:05'), c.sur::text,
          pg_temp.seed_at(0, '13:05'), v_ward.id, v_ward.name, v_bed, v_er, v_icrc,
          v_ward.service_line_id, array['trauma', 'physiotherapy']);

  insert into public.diagnoses
    (patient_id, encounter_id, scope, diagnosis_name, icd10_code, icd10_title, body_system,
     body_site, laterality, severity, certainty, stage, status, priority, onset_date, is_primary,
     suspected_cause, notes, diagnosed_by_id, diagnosed_by_name, diagnosed_by_role, created_at, updated_at)
  values (v_pid, v_adm, 'encounter', 'Open fracture of right tibia and fibula shaft, Gustilo IIIA',
          'S82.21', 'Fracture of shaft of tibia, open', 'Musculoskeletal', 'Tibia and fibula, shaft',
          'right', 'severe', 'confirmed', 'confirmed', 'improving', 'primary', v_day0, true,
          'Blast fragments', 'External fixator day 0; delayed primary closure day 5.',
          c.sur::text, c.sur_name, c.sur_role, pg_temp.seed_at(0, '13:45'), pg_temp.seed_at(5, '11:00'))
  returning id into d_fx;

  insert into public.diagnoses
    (patient_id, encounter_id, scope, diagnosis_name, icd10_code, icd10_title, body_system,
     body_site, laterality, severity, certainty, stage, status, priority, onset_date, is_primary,
     resolution_date, resolved_by_id, resolved_by_name, resolved_at, suspected_cause, notes,
     diagnosed_by_id, diagnosed_by_name, diagnosed_by_role, created_at, updated_at)
  values
    (v_pid, v_adm, 'encounter', 'Fragment wounds, right thigh and left forearm', 'S71.1',
     'Open wound of thigh', 'Integumentary', 'Right lateral thigh; left forearm', 'bilateral',
     'moderate', 'confirmed', 'confirmed', 'improving', 'secondary', v_day0, false,
     null, null, null, null, 'Blast fragments', 'Excised day 0, left open; closed day 5 except one thigh wound.',
     c.sur::text, c.sur_name, c.sur_role, pg_temp.seed_at(0, '13:45'), pg_temp.seed_at(0, '13:45')),
    (v_pid, v_adm, 'encounter', 'Acute blood loss anaemia', 'D62', 'Acute posthaemorrhagic anaemia',
     'Haematological', null, null, 'mild', 'confirmed', 'confirmed', 'improving', 'secondary',
     v_day0 + 1, false, null, null, null, null, 'Haemorrhage at injury and operative loss',
     'Hb 9.6 on day 1, no transfusion needed; iron-rich diet.',
     c.sur::text, c.sur_name, c.sur_role, pg_temp.seed_at(1, '10:00'), pg_temp.seed_at(1, '10:00')),
    (v_pid, v_adm, 'encounter', 'Cellulitis around right thigh fragment wound', 'L03.1',
     'Cellulitis of other parts of limb', 'Integumentary', 'Right lateral thigh', 'right',
     'mild', 'confirmed', 'complication', 'resolved', 'secondary', v_day0 + 3, false,
     pg_temp.seed_at(6, '09:00'), c.sur::text, c.sur_name, pg_temp.seed_at(6, '09:00'),
     'Wound infection', 'Fever 38.6 on day 3; blood culture no growth; settled within 48 h.',
     c.sur::text, c.sur_name, c.sur_role, pg_temp.seed_at(3, '09:00'), pg_temp.seed_at(6, '09:00'));

  -- Day 0: admission plan, first operation.
  p0 := pg_temp.seed_plan(v_adm, 'initialManagement', 'Admission plan - blast injury right leg',
    'Emergency wound excision of all wounds and external fixation of the right tibia today. '
    || 'IV antibiotics for 5 days (ceftriaxone + metronidazole). Wounds left open; planned '
    || 'delayed primary closure day 5. Neurovascular observations, analgesia, limb elevation.',
    pg_temp.seed_at(0, '13:20'));

  s_first := pg_temp.seed_act(v_adm, p0, 'surgery',
    'Wound excision right leg and thigh; external fixation right tibia', 'completed', null,
    pg_temp.seed_at(0, '13:25'), jsonb_build_object(
      'procedureName', 'Wound excision right leg and thigh; external fixation right tibia',
      'sequence', 1, 'preferredDate', pg_temp.seed_at(0, '15:30'),
      'operatingRoom', 'OT 1', 'consentObtained', true, 'isTimeTBD', false,
      'calledAt', pg_temp.seed_at(0, '15:10'), 'preOpCheckedInAt', pg_temp.seed_at(0, '15:30'),
      'wheelsInAt', pg_temp.seed_at(0, '15:45'), 'pacuArrivedAt', pg_temp.seed_at(0, '17:20'),
      'dischargedAt', pg_temp.seed_at(0, '18:05'),
      'preOpNotes', 'Consent signed. Fasted 6 h. Crossmatched 2 units, not used.',
      'pacuNotes', 'Comfortable on morphine. Foot warm, pulses present.',
      'dischargeNotes', 'Back to ward. Neurovascular obs hourly.',
      'operativeReport', jsonb_build_object(
        'primarySurgeon', c.sur_name, 'primarySurgeonId', c.sur::text,
        'patientPosition', 'Supine, tourniquet not used',
        'preOpDiagnosis', 'Open fracture right tibia/fibula; fragment wounds right thigh, left forearm',
        'postOpDiagnosis', 'Same; Gustilo IIIA',
        'procedureDescription', 'Wound excision of the leg wound: skin edges 2 mm, dead muscle '
          || 'excised to bleeding and contracting tissue, loose bone fragments without soft-tissue '
          || 'attachment removed, 9 L saline irrigation. Thigh and forearm fragment wounds excised, '
          || 'accessible fragments removed. Uniplanar external fixator right tibia, 2 pins '
          || 'proximal, 2 distal. All wounds left open, bulky dressing.',
        'findings', 'Anteromedial wound 4 x 3 cm, comminuted mid-shaft tibia, periosteal stripping '
          || '3 cm, tibialis anterior partly devitalised. No vascular injury.',
        'specimens', 'None', 'estimatedBloodLossMl', 350,
        'postOpPlan', 'IV antibiotics, elevate, neurovascular obs hourly 24 h, DPC day 5.',
        'completedAt', pg_temp.seed_at(0, '17:15'), 'completedBy', c.sur_name)),
    pg_temp.seed_at(0, '18:05'), 'emergency');

  insert into public.surgery_procedures
    (surgery_id, patient_id, encounter_id, procedure_name, anatomical_region, laterality, specialty,
     is_primary, surgeon_id, surgeon_name, start_time, end_time, findings, procedure_description,
     implants_or_hardware, created_by, created_by_id, created_at, updated_at,
     pre_op_diagnosis, post_op_diagnosis, patient_position, post_op_plan, estimated_blood_loss_ml)
  values
    (s_first, v_pid, v_adm, 'Wound excision (debridement), right leg and thigh', 'Lower limb', 'right',
     'General Surgery', true, c.sur, c.sur_name, pg_temp.seed_at(0, '15:55'), pg_temp.seed_at(0, '16:40'),
     'Devitalised tibialis anterior; loose cortical fragments', 'Excision to healthy tissue, 9 L irrigation, left open',
     null, c.sur_name, c.sur, pg_temp.seed_at(0, '17:15'), pg_temp.seed_at(0, '17:15'),
     'Open fracture right tibia/fibula', 'Same', 'Supine', 'DPC day 5', 250),
    (s_first, v_pid, v_adm, 'External fixation, right tibia', 'Lower limb', 'right',
     'Orthopedics', false, c.sur, c.sur_name, pg_temp.seed_at(0, '16:40'), pg_temp.seed_at(0, '17:10'),
     'Acceptable length and alignment', 'Uniplanar frame, 2 + 2 pins', 'Uniplanar external fixator, 4 Schanz pins',
     c.sur_name, c.sur, pg_temp.seed_at(0, '17:15'), pg_temp.seed_at(0, '17:15'),
     'Open fracture right tibia/fibula', 'Same', 'Supine', 'Pin-site care twice daily', 100);

  perform pg_temp.seed_lab(v_adm, p0, 'LYTES', 'urgent', pg_temp.seed_at(0, '13:25'), 'completed',
    pg_temp.seed_at(0, '13:35'), pg_temp.seed_at(0, '14:30'),
    '{"na": 137, "k": 3.9, "cl": 102, "hco3": 21}', pg_temp.seed_at(0, '15:00'), 'Pre-operative');

  perform pg_temp.seed_act(v_adm, p0, 'nursingInstruction', 'Nil by mouth until theatre', 'completed',
    'urgent', pg_temp.seed_at(0, '13:25'),
    jsonb_build_object('instruction', 'Nil by mouth until theatre', 'notes', 'Last meal 04:30.'),
    pg_temp.seed_at(0, '19:00'));
  perform pg_temp.seed_act(v_adm, p0, 'monitoring', 'Neurovascular observations right foot', 'completed',
    'urgent', pg_temp.seed_at(0, '13:25'), jsonb_build_object(
      'parameter', 'Neurovascular status right foot (colour, warmth, pulses, sensation, movement, pain on passive stretch)',
      'frequency', 'q1h', 'instructions', 'Hourly for 24 h after theatre. Call surgeon for pain on passive stretch or loss of pulse.'),
    pg_temp.seed_at(1, '18:00'));
  perform pg_temp.seed_act(v_adm, p0, 'monitoring', 'Vital signs', 'active', 'routine',
    pg_temp.seed_at(0, '13:25'), jsonb_build_object(
      'parameter', 'Vital signs (HR, BP, RR, SpO2, temperature, pain)', 'frequency', 'q4h',
      'instructions', 'Inform doctor if T > 38.0, HR > 120 or SBP < 90.'));
  perform pg_temp.seed_act(v_adm, p0, 'nursingInstruction', 'Elevate right leg', 'acknowledged', 'routine',
    pg_temp.seed_at(0, '13:25'),
    jsonb_build_object('instruction', 'Keep right leg elevated on pillows, heel free', 'notes', 'Until mobilising.'));

  m_metro := pg_temp.seed_med(v_adm, p0, 'Metronidazole', 'infusion', '500', 'mg', 'IV',
    '{"kind": "fixedInterval", "intervalHours": 8}', '{"kind": "duration", "durationDays": 5}',
    pg_temp.seed_at(0, '14:00'), pg_temp.seed_at(5, '14:00'), 'completed',
    'Open fracture - anaerobic cover', 'routine', 'Infuse over 30 minutes.');
  perform pg_temp.seed_mar(m_metro);
  m_ceftr := pg_temp.seed_med(v_adm, p0, 'Ceftriaxone', 'injection', '2', 'g', 'IV',
    '{"kind": "fixedInterval", "intervalHours": 24}', '{"kind": "duration", "durationDays": 4}',
    pg_temp.seed_at(1, '11:00'), pg_temp.seed_at(5, '11:00'), 'completed',
    'Open fracture - 5 days in all with the ER dose', 'routine', 'First dose given in ER.');
  perform pg_temp.seed_mar(m_ceftr);
  m_pcm_iv := pg_temp.seed_med(v_adm, p0, 'Paracetamol', 'infusion', '1', 'g', 'IV',
    '{"kind": "fixedInterval", "intervalHours": 6}', '{"kind": "untilDiscontinued"}',
    pg_temp.seed_at(0, '18:00'), pg_temp.seed_at(2, '12:00'), 'discontinued',
    'Post-operative pain', 'routine', null);
  perform pg_temp.seed_mar(m_pcm_iv);
  m_morph := pg_temp.seed_med(v_adm, p0, 'Morphine', 'injection', '5', 'mg', 'IV',
    '{"kind": "prn", "minIntervalMinutes": 240, "maxDosesPer24h": 6, "prnIndication": "Pain score 5 or more"}',
    '{"kind": "untilDiscontinued"}', pg_temp.seed_at(0, '18:00'), pg_temp.seed_at(3, '09:30'),
    'discontinued', 'Post-operative pain', 'routine', 'Check RR and sedation before each dose.');

  -- Day 1: first ward round.
  p1 := pg_temp.seed_plan(v_adm, 'wardRoundPlan', 'Ward Round Plan - ' || pg_temp.seed_label(1),
    'POD 1. Foot well perfused. Hb 9.6 - no transfusion, recheck day 3. Start LMWH tonight. '
    || 'Diet as tolerated, remove catheter. Physiotherapy: non-weight-bearing with crutches.',
    pg_temp.seed_at(1, '08:45'));
  perform pg_temp.seed_lab(v_adm, p1, 'CBC', 'routine', pg_temp.seed_at(1, '08:50'), 'completed',
    pg_temp.seed_at(1, '09:05'), pg_temp.seed_at(1, '10:10'),
    '{"hb": 9.6, "wbc": 12.1, "rbc": 3.5, "hct": 29.1, "plt": 241, "mcv": 84}',
    pg_temp.seed_at(1, '11:00'), 'Post-op day 1');
  perform pg_temp.seed_act(v_adm, p1, 'radiology', 'X-ray right tibia/fibula - post-fixation', 'completed',
    'routine', pg_temp.seed_at(1, '08:50'), jsonb_build_object(
      'modality', 'X-ray', 'bodySite', 'Right tibia/fibula', 'contrast', false,
      'clinicalIndication', 'Check alignment after external fixation',
      'reportSummary', 'External fixator in situ, 4 pins well placed. Tibial length restored, '
        || 'alignment acceptable (< 5 degrees varus). Residual small metallic fragments in thigh.',
      'resultReviewedAt', pg_temp.seed_at(1, '12:30'), 'resultReviewedById', c.sur::text,
      'resultReviewedBy', c.sur_name, 'resultReviewedFor', pg_temp.seed_at(1, '11:20')),
    pg_temp.seed_at(1, '11:20'));
  perform pg_temp.seed_act(v_adm, p1, 'bedsideIntervention', 'Remove urinary catheter', 'completed',
    'routine', pg_temp.seed_at(1, '08:50'), jsonb_build_object(
      'interventionName', 'Remove urinary catheter',
      'instructions', 'Remove at 12:00. Check void within 6 h.'), pg_temp.seed_at(1, '12:10'));
  perform pg_temp.seed_act(v_adm, p1, 'nursingInstruction', 'Diet as tolerated', 'completed', 'routine',
    pg_temp.seed_at(1, '08:50'), jsonb_build_object(
      'instruction', 'Oral fluids, then normal diet as tolerated; encourage protein and iron-rich food',
      'notes', 'Stop IV fluids once drinking well.'), pg_temp.seed_at(1, '14:00'));
  perform pg_temp.seed_act(v_adm, p1, 'monitoring', 'Fluid balance chart', 'completed', 'routine',
    pg_temp.seed_at(1, '08:50'), jsonb_build_object(
      'parameter', 'Fluid input and output', 'frequency', 'Per shift',
      'instructions', 'Until drinking well and passing urine after catheter removal.'),
    pg_temp.seed_at(2, '08:00'));
  perform pg_temp.seed_act(v_adm, p1, 'consultation', 'Physiotherapy', 'seen', 'routine',
    pg_temp.seed_at(1, '08:55'), jsonb_build_object(
      'specialty', 'physiotherapy',
      'reason', 'External fixator right tibia. Non-weight-bearing mobilisation with crutches, '
        || 'knee and ankle range of movement, chest physiotherapy.',
      'consultantNotes', 'Assessed day 2 - see physiotherapy note.'),
    pg_temp.seed_at(2, '11:30'));
  m_enox := pg_temp.seed_med(v_adm, p1, 'Enoxaparin', 'injection', '40', 'mg', 'SC',
    '{"kind": "fixedInterval", "intervalHours": 24}', '{"kind": "untilDiscontinued"}',
    pg_temp.seed_at(1, '20:00'), null, 'active', 'VTE prophylaxis - lower limb fracture, immobile',
    'routine', 'Hold the evening before any further surgery if told.');
  perform pg_temp.seed_mar(m_enox);

  -- Day 2.
  p2 := pg_temp.seed_plan(v_adm, 'wardRoundPlan', 'Ward Round Plan - ' || pg_temp.seed_label(2),
    'POD 2. Comfortable, eating. Switch paracetamol to oral. Pin-site care. Continue IV antibiotics.',
    pg_temp.seed_at(2, '08:40'));
  perform pg_temp.seed_stop(m_pcm_iv, p2, 'Switched to oral');
  m_pcm_po := pg_temp.seed_med(v_adm, p2, 'Paracetamol', 'tablet', '1000', 'mg', 'PO',
    '{"kind": "fixedInterval", "intervalHours": 6}', '{"kind": "untilDiscontinued"}',
    pg_temp.seed_at(2, '12:00'), null, 'active', 'Pain', 'routine', null);
  perform pg_temp.seed_mar(m_pcm_po, jsonb_build_object(
    '7', jsonb_build_object('status', 'refused', 'reason', 'Asleep, pain 1/10 - declined when woken'),
    '19', jsonb_build_object('status', 'refused', 'reason', 'Pain free, declined')));
  perform pg_temp.seed_act(v_adm, p2, 'nursingInstruction', 'Pin-site care', 'acknowledged', 'routine',
    pg_temp.seed_at(2, '08:45'), jsonb_build_object(
      'instruction', 'Pin-site care twice daily with chlorhexidine; dry gauze',
      'notes', 'Report redness, discharge or loosening.'));
  perform pg_temp.seed_act(v_adm, p2, 'bedsideIntervention', 'Dressing check right leg', 'completed',
    'routine', pg_temp.seed_at(2, '08:45'), jsonb_build_object(
      'interventionName', 'Check dressings - do not take down',
      'instructions', 'Reinforce if soaked; wounds stay dressed until theatre day 5.'),
    pg_temp.seed_at(2, '10:30'));

  -- Day 3: fever.
  p3 := pg_temp.seed_plan(v_adm, 'wardRoundPlan', 'Ward Round Plan - ' || pg_temp.seed_label(3),
    'Fever 38.6 overnight, HR 108. Thigh fragment wound red and tender - cellulitis. '
    || 'Leg wound clean at dressing check. Blood culture, CBC. Continue ceftriaxone + '
    || 'metronidazole. Stop morphine, oral tramadol PRN.',
    pg_temp.seed_at(3, '08:30'));
  perform pg_temp.seed_lab(v_adm, p3, 'CBC', 'urgent', pg_temp.seed_at(3, '08:35'), 'completed',
    pg_temp.seed_at(3, '08:45'), pg_temp.seed_at(3, '09:50'),
    '{"hb": 9.9, "wbc": 14.8, "rbc": 3.6, "hct": 30.0, "plt": 286, "mcv": 83}',
    pg_temp.seed_at(3, '10:30'), 'Fever 38.6');
  perform pg_temp.seed_lab(v_adm, p3, 'BCX_EXT', 'urgent', pg_temp.seed_at(3, '08:35'), 'completed',
    pg_temp.seed_at(3, '08:45'), pg_temp.seed_at(6, '10:30'), null,
    pg_temp.seed_at(6, '11:15'), 'Fever 38.6, on ceftriaxone + metronidazole since day 0',
    'No growth after 72 hours.');
  perform pg_temp.seed_act(v_adm, p3, 'bedsideIntervention', 'Wound inspection and swab', 'completed',
    'urgent', pg_temp.seed_at(3, '08:35'), jsonb_build_object(
      'interventionName', 'Take down thigh and leg dressings, inspect, swab any pus',
      'instructions', 'Leg wound: clean, pink muscle, no pus. Thigh: 3 cm erythema around one '
        || 'fragment wound, no collection. Redressed.'),
    pg_temp.seed_at(3, '09:30'));
  perform pg_temp.seed_act(v_adm, p3, 'monitoring', 'Temperature', 'completed', 'urgent',
    pg_temp.seed_at(3, '08:35'), jsonb_build_object(
      'parameter', 'Temperature', 'frequency', 'q2h',
      'instructions', 'Until afebrile for 24 h. Mark the edge of the thigh erythema.'),
    pg_temp.seed_at(4, '12:00'));
  perform pg_temp.seed_stop(m_morph, p3, 'Pain controlled; step down to oral');
  m_tram := pg_temp.seed_med(v_adm, p3, 'Tramadol', 'capsule', '50', 'mg', 'PO',
    '{"kind": "prn", "minIntervalMinutes": 360, "maxDosesPer24h": 4, "prnIndication": "Pain score 4 or more"}',
    '{"kind": "untilDiscontinued"}', pg_temp.seed_at(3, '09:30'), null, 'active', 'Breakthrough pain',
    'routine', null);

  -- Day 4.
  p4 := pg_temp.seed_plan(v_adm, 'wardRoundPlan', 'Ward Round Plan - ' || pg_temp.seed_label(4),
    'Afebrile since 14:00 yesterday, thigh erythema receding. For delayed primary closure tomorrow '
    || '09:00. Consent, pre-op electrolytes, nil by mouth from midnight.',
    pg_temp.seed_at(4, '08:40'));
  perform pg_temp.seed_lab(v_adm, p4, 'LYTES', 'routine', pg_temp.seed_at(4, '08:45'), 'completed',
    pg_temp.seed_at(4, '09:00'), pg_temp.seed_at(4, '10:05'),
    '{"na": 139, "k": 4.1, "cl": 103, "hco3": 24}', pg_temp.seed_at(4, '11:00'), 'Pre-operative');
  perform pg_temp.seed_act(v_adm, p4, 'nursingInstruction', 'Nil by mouth from midnight', 'completed',
    'routine', pg_temp.seed_at(4, '08:45'), jsonb_build_object(
      'instruction', 'Nil by mouth from 00:00 for theatre 09:00', 'notes', 'Clear fluids until 06:00.'),
    pg_temp.seed_at(5, '09:00'));
  s_dpc := pg_temp.seed_act(v_adm, p4, 'surgery', 'Delayed primary closure, right leg and thigh wounds',
    'completed', null, pg_temp.seed_at(4, '09:10'), jsonb_build_object(
      'procedureName', 'Delayed primary closure, right leg and thigh wounds',
      'sequence', 1, 'preferredDate', pg_temp.seed_at(5, '09:00'),
      'operatingRoom', 'OT 2', 'consentObtained', true, 'isTimeTBD', false,
      'calledAt', pg_temp.seed_at(5, '08:30'), 'preOpCheckedInAt', pg_temp.seed_at(5, '08:45'),
      'wheelsInAt', pg_temp.seed_at(5, '09:05'), 'pacuArrivedAt', pg_temp.seed_at(5, '10:10'),
      'dischargedAt', pg_temp.seed_at(5, '10:55'),
      'preOpNotes', 'Consent signed. Fasted. Enoxaparin last given 20:00.',
      'pacuNotes', 'Uneventful recovery.', 'dischargeNotes', 'Back to ward.',
      'operativeReport', jsonb_build_object(
        'primarySurgeon', c.sur_name, 'primarySurgeonId', c.sur::text,
        'patientPosition', 'Supine',
        'preOpDiagnosis', 'Open fracture right tibia after wound excision; open fragment wounds',
        'postOpDiagnosis', 'Same - wounds clean, suitable for closure',
        'procedureDescription', 'Dressings removed in theatre. Leg wound: healthy granulating base, '
          || 'no dead tissue, no pus; closed without tension with interrupted 2-0 nylon. Two thigh '
          || 'wounds closed; the inflamed one left open to heal by secondary intention. Fixator checked.',
        'findings', 'Clean wounds, healthy muscle. Thigh cellulitis resolving.',
        'specimens', 'None', 'estimatedBloodLossMl', 50,
        'postOpPlan', 'Oral antibiotics 5 days. Sutures out day 14. Mobilise NWB.',
        'completedAt', pg_temp.seed_at(5, '10:00'), 'completedBy', c.sur_name)),
    pg_temp.seed_at(5, '10:55'), 'elective');
  insert into public.surgery_procedures
    (surgery_id, patient_id, encounter_id, procedure_name, anatomical_region, laterality, specialty,
     is_primary, surgeon_id, surgeon_name, start_time, end_time, findings, procedure_description,
     created_by, created_by_id, created_at, updated_at, pre_op_diagnosis, post_op_diagnosis,
     patient_position, post_op_plan, estimated_blood_loss_ml)
  values (s_dpc, v_pid, v_adm, 'Delayed primary closure, right leg and thigh wounds', 'Lower limb',
          'right', 'General Surgery', true, c.sur, c.sur_name, pg_temp.seed_at(5, '09:20'),
          pg_temp.seed_at(5, '09:55'), 'Clean, healthy wounds', 'Tension-free closure, interrupted 2-0 nylon',
          c.sur_name, c.sur, pg_temp.seed_at(5, '10:00'), pg_temp.seed_at(5, '10:00'),
          'Open wounds after excision', 'Same', 'Supine', 'Sutures out day 14', 50);

  -- Day 5: theatre, IV antibiotics end, oral course starts.
  p5 := pg_temp.seed_plan(v_adm, 'postOpPlan', 'Post-op plan - delayed primary closure',
    'DPC done. IV antibiotics complete today; oral co-amoxiclav 5 days. Neurovascular obs 2-hourly '
    || 'for 12 h. Mobilise non-weight-bearing from tomorrow.',
    pg_temp.seed_at(5, '11:10'));
  perform pg_temp.seed_act(v_adm, p5, 'monitoring', 'Neurovascular observations right foot', 'completed',
    'routine', pg_temp.seed_at(5, '11:10'), jsonb_build_object(
      'parameter', 'Neurovascular status right foot', 'frequency', 'q2h',
      'instructions', 'For 12 hours after closure.'), pg_temp.seed_at(5, '23:30'));
  m_coamox := pg_temp.seed_med(v_adm, p5, 'Amoxicillin + clavulanic acid', 'tablet', '625', 'mg', 'PO',
    '{"kind": "fixedInterval", "intervalHours": 8}', '{"kind": "duration", "durationDays": 5}',
    pg_temp.seed_at(5, '22:00'), pg_temp.seed_at(10, '22:00'), 'active',
    'Open fracture after closure; thigh cellulitis', 'routine', 'With food.');
  perform pg_temp.seed_mar(m_coamox);

  -- Day 6.
  p6 := pg_temp.seed_plan(v_adm, 'wardRoundPlan', 'Ward Round Plan - ' || pg_temp.seed_label(6),
    'POD 1 after closure. Wounds dry. Blood culture negative. Hb recovering. Crutch walking with '
    || 'physio. Start discharge teaching; OPD review arranged.',
    pg_temp.seed_at(6, '08:40'));
  perform pg_temp.seed_lab(v_adm, p6, 'CBC', 'routine', pg_temp.seed_at(6, '08:45'), 'completed',
    pg_temp.seed_at(6, '09:00'), pg_temp.seed_at(6, '10:00'),
    '{"hb": 10.4, "wbc": 9.2, "rbc": 3.8, "hct": 31.5, "plt": 318, "mcv": 83}',
    pg_temp.seed_at(6, '11:15'), 'Follow-up');
  perform pg_temp.seed_act(v_adm, p6, 'nursingInstruction', 'Discharge teaching', 'acknowledged', 'routine',
    pg_temp.seed_at(6, '08:45'), jsonb_build_object(
      'instruction', 'Teach pin-site care, wound signs of infection and crutch use to patient and brother',
      'notes', 'Use the illustrated leaflet.'));
  perform pg_temp.seed_act(v_adm, p6, 'followUp', 'Orthopaedic OPD review', 'ordered', 'routine',
    pg_temp.seed_at(6, '08:45'), jsonb_build_object(
      'followUpTitle', 'Orthopaedic OPD review - sutures out, fixator check',
      'targetDate', pg_temp.seed_at(19, '09:00'),
      'reminderNotes', 'Day 14 after closure: remove sutures. X-ray at 6 weeks for fixator removal plan.'));

  -- Day 7 (today).
  p7 := pg_temp.seed_plan(v_adm, 'wardRoundPlan', 'Ward Round Plan - ' || pg_temp.seed_label(7),
    'Well, afebrile 4 days, walking with crutches. Check CBC and electrolytes, check X-ray of '
    || 'the fixator, dressing change. Home in 48 h if wounds stay dry.',
    pg_temp.seed_at(7, '09:00'));
  perform pg_temp.seed_lab(v_adm, p7, 'CBC', 'routine', pg_temp.seed_at(7, '09:05'), 'completed',
    pg_temp.seed_at(7, '09:25'), pg_temp.seed_at(7, '10:35'),
    '{"hb": 10.9, "wbc": 8.4, "rbc": 3.95, "hct": 33.0, "plt": 344, "mcv": 84}',
    null, 'Pre-discharge');
  perform pg_temp.seed_lab(v_adm, p7, 'LYTES', 'routine', pg_temp.seed_at(7, '09:05'), 'requested',
    null, null, null, null, 'Pre-discharge');
  perform pg_temp.seed_act(v_adm, p7, 'radiology', 'X-ray right tibia/fibula - fixator check', 'scheduled',
    'routine', pg_temp.seed_at(7, '09:05'), jsonb_build_object(
      'modality', 'X-ray', 'bodySite', 'Right tibia/fibula', 'contrast', false,
      'clinicalIndication', 'Check alignment before discharge'));
  perform pg_temp.seed_act(v_adm, p7, 'bedsideIntervention', 'Wound dressing change', 'ordered', 'routine',
    pg_temp.seed_at(7, '09:05'), jsonb_build_object(
      'interventionName', 'Dressing change right leg and thigh',
      'instructions', 'Dry dressing. Open thigh wound: saline gauze. Photograph for the chart.'));
  perform pg_temp.seed_act(v_adm, p7, 'consultation', 'Physiotherapy', 'requested', 'routine',
    pg_temp.seed_at(7, '09:05'), jsonb_build_object(
      'specialty', 'physiotherapy',
      'reason', 'Stair practice with crutches; confirm safe for discharge home (2nd floor, no lift).'));
  perform pg_temp.seed_act(v_adm, p7, 'disposition', 'Discharge home', 'ordered', 'routine',
    pg_temp.seed_at(7, '09:10'), jsonb_build_object(
      'disposition', 'dischargeHome', 'isImmediate', false,
      'scheduledDate', pg_temp.seed_at(9, '10:00'),
      'followUpDate', pg_temp.seed_at(19, '09:00'),
      'instructions', 'Home if wounds dry and physio confirms stairs. Non-weight-bearing right leg.',
      'takeHomeMedications', jsonb_build_array(
        'Amoxicillin + clavulanic acid 625 mg PO every 8 hours - complete the 5-day course',
        'Paracetamol 1 g PO every 6 hours as needed for pain'),
      'checklistItems', jsonb_build_array('Crutches issued', 'Dressing supplies', 'OPD appointment card')));

  -- ── Doses given as needed ─────────────────────────────────────────────
  for r in select * from (values
      (m_morph, 0, '19:10', 'Pain 7/10'), (m_morph, 0, '23:40', 'Pain 6/10'),
      (m_morph, 1, '05:15', 'Pain 6/10 before wash'), (m_morph, 1, '13:30', 'Pain 5/10'),
      (m_morph, 2, '02:00', 'Pain 6/10, woke'),
      (m_tram, 3, '21:30', 'Pain 5/10'), (m_tram, 4, '22:10', 'Pain 4/10'),
      (m_tram, 5, '12:30', 'Pain 6/10 after closure'), (m_tram, 5, '20:00', 'Pain 5/10'),
      (m_tram, 6, '22:00', 'Pain 4/10 after walking')) as x(ord, d, t, why)
  loop
    perform pg_temp.seed_dose(r.ord, null, pg_temp.seed_at(r.d, r.t), 'given', null, r.why);
  end loop;

  -- ── Vitals every 4 hours on the ward ──────────────────────────────────
  for v_ts in
    select g from generate_series(pg_temp.seed_at(0, '14:00'), now() - interval '20 minutes',
                                  interval '4 hours') g
  loop
    v_day := ((v_ts at time zone v_tz)::date - v_day0);
    v_hour := extract(hour from v_ts at time zone v_tz)::int;
    -- The fever: from 22:00 on day 2 to the afternoon of day 3.
    v_temp := case
      when v_ts between pg_temp.seed_at(2, '21:00') and pg_temp.seed_at(2, '23:59') then 38.2
      when v_ts between pg_temp.seed_at(3, '01:00') and pg_temp.seed_at(3, '03:00') then 38.6
      when v_ts between pg_temp.seed_at(3, '05:00') and pg_temp.seed_at(3, '07:00') then 38.4
      when v_ts between pg_temp.seed_at(3, '09:00') and pg_temp.seed_at(3, '11:00') then 37.9
      when v_ts between pg_temp.seed_at(3, '13:00') and pg_temp.seed_at(3, '15:00') then 37.5
      else 36.7 + ((v_day * 3 + v_hour) % 5) / 10.0
    end;
    v_hr := greatest(72, 104 - v_day * 4 + (v_hour % 3) * 2)
            + case when v_temp >= 38 then 14 else 0 end;
    v_pain := case v_day when 0 then 7 when 1 then 6 when 2 then 4 when 3 then 4
                         when 4 then 3 when 5 then 5 when 6 then 3 else 2 end
              - case when v_hour between 0 and 5 then 1 else 0 end;
    insert into public.vitals
      (patient_id, encounter_id, "timestamp", blood_pressure, heart_rate, temperature,
       respiratory_rate, spo2, pain_level, respiratory_distress, oxygen_source, oxygen_flow_rate,
       capillary_refill, conscious_level, created_by, taken_by, is_critical)
    values (v_pid, v_adm, v_ts,
            (110 + v_day * 2 + (v_hour % 4) * 2)::text || '/' || (66 + v_day + (v_hour % 3))::text,
            v_hr, v_temp, case when v_temp >= 38 then 22 else 16 + (v_hour % 3) end,
            case when v_day = 0 and v_hour < 22 then 96 else 97 + (v_hour % 3) end,
            greatest(v_pain, 0), 'none',
            case when v_day = 0 and v_hour = 18 then 'Nasal Cannula' else 'Room Air' end,
            case when v_day = 0 and v_hour = 18 then 2 end,
            '< 2 sec', 'A', c.nurse::text, c.nurse::text, false);
  end loop;

  -- ── Fluid balance, days 0-2 (the chart was stopped on day 2) ──────────
  insert into public.fluid_records
    (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
     recorded_by, recorded_by_id, status, source)
  values
    (v_pid, v_adm, pg_temp.seed_at(0, '17:15'), 'input', 'ivFluid', 1500,
     'Ringer''s lactate, intra-operative (anaesthesia chart)', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(0, '17:15'), 'output', 'urine', 300,
     'Catheter, intra-operative', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(0, '22:00'), 'input', 'ivFluid', 500,
     'Ringer''s lactate, ward', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(0, '22:00'), 'output', 'urine', 350,
     'Catheter', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(1, '06:00'), 'input', 'ivFluid', 750,
     'Ringer''s lactate, ward', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(1, '06:00'), 'output', 'urine', 600,
     'Catheter', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(1, '14:00'), 'input', 'oral', 900,
     'Water and tea', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(1, '14:00'), 'output', 'urine', 500,
     'Catheter removed 12:00', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(1, '22:00'), 'input', 'oral', 1100,
     'Oral fluids and soup', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(1, '22:00'), 'output', 'urine', 700,
     'Voided x3', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(2, '06:00'), 'input', 'oral', 400,
     'Oral', c.nurse_name, c.nurse::text, 'active', 'manual'),
    (v_pid, v_adm, pg_temp.seed_at(2, '06:00'), 'output', 'urine', 450,
     'Voided x2', c.nurse_name, c.nurse::text, 'active', 'manual');

  -- ── Medical notes ─────────────────────────────────────────────────────
  perform pg_temp.seed_note(v_adm, 'fullHxEx', pg_temp.seed_at(0, '13:45'), 'surgeon',
    jsonb_build_object(
      'chiefComplaint', 'Blast fragment injuries, right leg; admitted from ER for surgery.',
      'hpi', 'Injured in an explosion about 4 hours ago. Bystander tourniquet ~40 min, released in '
        || 'ER with bleeding controlled by pressure. Resuscitated with 1 L Ringer''s lactate; HR '
        || '128 to 104, BP 96/60 to 112/70. Morphine, tetanus immunoglobulin and ceftriaxone given.',
      'pastMedicalHistory', 'Nil.',
      'familySocialHistory', 'Construction worker. Lives with parents and brother, second floor, '
        || 'no lift. Smokes 10/day. No alcohol.',
      'allergies', 'Sulfonamide antibiotics - rash.',
      'currentMedications', 'None before admission.',
      'rosNarrative', 'No chest pain, breathlessness, abdominal pain, headache or visual symptoms.',
      'physicalExamNarrative', 'Alert, GCS 15. HR 104, BP 112/70, SpO2 98% RA. Chest and abdomen '
        || 'normal. Right leg: 4 x 3 cm anteromedial wound mid-shin with exposed comminuted tibia, '
        || 'contaminated; four fragment wounds lateral thigh. Compartments soft. Foot warm, pulses '
        || 'palpable, sensation and toe movement normal. Left forearm: two superficial fragment wounds.',
      'physicalExam', jsonb_build_object(
        'generalAppearance', 'Alert, pale, in pain', 'vitalsReference', 'HR 104, BP 112/70',
        'systemExam', jsonb_build_object('Right leg', 'Open fracture mid-shaft tibia, NV intact')),
      'clinicalImpression', 'Open fracture right tibia/fibula, Gustilo IIIA, with fragment wounds '
        || 'of the thigh and forearm. Haemodynamically stable after 1 L.',
      'differentialDiagnosis', 'Evolving compartment syndrome; occult vascular injury.',
      'assessmentAndPlan', 'Theatre today: wound excision of all wounds, external fixation of '
        || 'the tibia, wounds left open. Ceftriaxone + metronidazole 5 days. Hourly neurovascular '
        || 'obs. Delayed primary closure day 5. Physio from day 1.',
      'linkedDiagnosisIds', jsonb_build_array(d_fx::text)));

  perform pg_temp.seed_note(v_adm, 'operativeNote', pg_temp.seed_at(0, '17:25'), 'surgeon',
    jsonb_build_object(
      'preoperativeDiagnosis', 'Open fracture right tibia/fibula; fragment wounds right thigh and left forearm.',
      'postoperativeDiagnosis', 'Same. Gustilo IIIA.',
      'procedure', 'Wound excision right leg, thigh and forearm; uniplanar external fixation right tibia.',
      'findings', 'Anteromedial wound 4 x 3 cm, comminuted mid-shaft tibia with 3 cm periosteal '
        || 'stripping, tibialis anterior partly devitalised. No vascular injury. Thigh fragments '
        || 'superficial, 3 retrieved.',
      'technique', 'Skin edges excised 2 mm, dead muscle excised to bleeding, contracting tissue. '
        || 'Loose bone fragments removed. 9 L saline. Fixator: 2 proximal and 2 distal Schanz pins, '
        || 'single bar. All wounds left open, bulky dressing, back-slab.',
      'complications', 'None. EBL 350 mL.',
      'postoperativePlan', 'Elevate. Hourly neurovascular obs for 24 h. IV ceftriaxone + '
        || 'metronidazole. Do not take down dressings until theatre day 5 unless fever or smell.'));

  perform pg_temp.seed_note(v_adm, 'clinicalProgress', pg_temp.seed_at(0, '21:00'), 'surgeon',
    jsonb_build_object(
      'subjective', 'Post-op evening review. Pain 6/10, eased by morphine. Nauseous earlier, now settled.',
      'objective', 'HR 98, BP 114/68, T 36.9, SpO2 96% on 2 L. Dressing dry. Foot warm, pulses '
        || 'present, passive toe stretch painless. Catheter 350 mL since theatre.',
      'assessment', 'Stable after wound excision and external fixation.',
      'plan', 'Continue plan. Wean oxygen. Call if pain on passive stretch.',
      'patientCondition', 'Stable'));

  for r in select * from (values
      (1, 'Pain 5/10, slept on and off. Drinking.',
          'HR 96, BP 112/68, T 37.1. Foot warm, pulses present, compartments soft. Dressing dry. Hb 9.6.',
          'POD 1 after wound excision/external fixation. Mild blood loss anaemia, asymptomatic.',
          'Diet, remove catheter, stop IV fluids when drinking. LMWH tonight. Physio. X-ray fixator done - acceptable.',
          'Improving'),
      (2, 'Pain 3/10. Eating. Walked to the toilet with a frame.',
          'HR 92, T 37.0. Pin sites clean. Dressings dry. NV intact.',
          'POD 2, progressing.',
          'Oral paracetamol. Pin-site care. Continue IV antibiotics. Physio twice daily.',
          'Improving'),
      (3, 'Hot and shivery overnight. Leg pain unchanged; thigh sore.',
          'T 38.6 at 02:00, HR 108, BP 118/70. Leg wound: clean, pink, no pus. Right thigh: 3 cm '
            || 'erythema and tenderness around one fragment wound, no fluctuance. Chest clear, '
            || 'IV site clean, urine clear. WBC 14.8.',
          'Cellulitis around a thigh fragment wound. Leg wound and fracture site look clean.',
          'Blood culture, mark the erythema, temperature 2-hourly. Continue ceftriaxone + '
            || 'metronidazole. Stop morphine; tramadol PRN. Review this evening.',
          'Guarded'),
      (4, 'Feels better. No fever since yesterday afternoon.',
          'T 36.9, HR 86. Thigh erythema inside the marked line. Leg wound clean. Na 139, K 4.1.',
          'Cellulitis responding. Fit for delayed primary closure.',
          'Theatre 09:00 tomorrow for DPC. Consent taken. Nil by mouth from midnight.',
          'Improving'),
      (5, 'Pre-op check: fasted, consented. No fever.',
          'T 36.8, HR 84, BP 120/72. Thigh erythema almost gone.',
          'Ready for delayed primary closure.',
          'To theatre. Afterwards oral co-amoxiclav 5 days when IV course ends; mobilise from tomorrow.',
          'Stable'),
      (6, 'Pain 3/10. Walked the corridor on crutches with physio.',
          'T 36.8, HR 80. Wounds dry, sutures intact. Open thigh wound granulating. Hb 10.4, WBC 9.2. '
            || 'Blood culture: no growth at 72 h.',
          'Day 1 after DPC. Cellulitis resolved.',
          'Continue oral antibiotics and LMWH. Discharge teaching. OPD review booked.',
          'Improving'),
      (7, 'Slept well. Pain 2/10. Keen to go home.',
          'T 36.7, HR 76, BP 124/74. Wounds dry. Pin sites clean. Walking independently NWB on crutches.',
          'Day 2 after DPC, recovering well.',
          'CBC and electrolytes, X-ray fixator check, dressing change. Physio stairs assessment. '
            || 'Home in 48 h if wounds stay dry.',
          'Improving')) as x(d, s, o, a, p, cond)
  loop
    perform pg_temp.seed_note(v_adm, 'clinicalProgress',
      pg_temp.seed_at(r.d, case when r.d = 5 then '08:20' else '08:45' end), 'surgeon',
      jsonb_build_object('subjective', r.s, 'objective', r.o, 'assessment', r.a,
                         'plan', r.p, 'patientCondition', r.cond));
  end loop;

  perform pg_temp.seed_note(v_adm, 'operativeNote', pg_temp.seed_at(5, '10:05'), 'surgeon',
    jsonb_build_object(
      'preoperativeDiagnosis', 'Open wounds right leg and thigh after wound excision (day 5).',
      'postoperativeDiagnosis', 'Same - clean, suitable for closure.',
      'procedure', 'Delayed primary closure, right leg and thigh wounds.',
      'findings', 'Healthy granulating leg wound, no dead tissue or pus. Thigh cellulitis resolving.',
      'technique', 'Dressings removed in theatre. Leg wound closed without tension, interrupted 2-0 '
        || 'nylon. Two thigh wounds closed; the inflamed one left open. Fixator checked and tightened.',
      'complications', 'None. EBL 50 mL.',
      'postoperativePlan', 'Oral co-amoxiclav 5 days. Neurovascular obs 2-hourly for 12 h. '
        || 'Sutures out day 14. Mobilise non-weight-bearing.'));

  perform pg_temp.seed_note(v_adm, 'genericNote', pg_temp.seed_at(2, '11:30'), 'physio',
    jsonb_build_object(
      'title', 'Physiotherapy assessment',
      'content', 'External fixator right tibia, non-weight-bearing. Chest clear. Knee flexion '
        || '0-70 degrees, ankle dorsiflexion to neutral with help. Transferred bed to chair with '
        || 'supervision; 10 m with a frame NWB. Plan: twice daily - knee and ankle range of '
        || 'movement, quadriceps exercises, progress to crutches.',
      'category', 'Physiotherapy', 'attachments', jsonb_build_array()));
  perform pg_temp.seed_note(v_adm, 'genericNote', pg_temp.seed_at(6, '11:00'), 'physio',
    jsonb_build_object(
      'title', 'Physiotherapy progress',
      'content', 'Independent on crutches NWB, 60 m. Knee flexion 0-100 degrees. Stairs not yet '
        || 'practised - home is on the second floor. Plan: stairs tomorrow, then fit for discharge '
        || 'from a mobility point of view.',
      'category', 'Physiotherapy', 'attachments', jsonb_build_array()));

  -- ── Nursing notes: evening day 0, then night and morning shifts ───────
  perform pg_temp.seed_note(v_adm, 'nurseProgress', pg_temp.seed_at(0, '22:30'), 'nurse',
    jsonb_build_object(
      'shift', 'Evening Shift',
      'nursingAssessment', 'Back from theatre 18:05. Drowsy but rousable, then alert. Leg elevated.',
      'interventions', 'Hourly neurovascular obs - foot warm, pulses present. Morphine 5 mg IV at 19:10. '
        || 'IV paracetamol and metronidazole as charted. Catheter care.',
      'vitalSignsSummary', 'HR 98-104, BP 110-114/66-68, T 36.9, SpO2 96% on 2 L.',
      'nursingPlanHandover', 'Continue hourly NV obs. Wean oxygen. Dressing dry - do not take down.',
      'patientCondition', 'Stable'));

  for r in select * from (values
      (1, 'Night Shift', 'Slept in short spells. Pain 6/10 at 05:00, morphine given.',
          'NV obs hourly, all normal. Catheter draining, 600 mL overnight. IV fluids running.',
          'HR 94-100, T 37.0-37.2.', 'Catheter out at 12:00 per plan. Physio today.', 'Stable'),
      (1, 'Morning Shift', 'Sat out in the chair. Eating light food.',
          'Catheter removed 12:10. IV fluids stopped. Enoxaparin due 20:00. Dressings dry.',
          'HR 92-96, BP 112/68, T 37.1.', 'Check he voids within 6 h.', 'Improving'),
      (2, 'Night Shift', 'Slept better. Morphine once at 02:00.',
          'Voiding well. NV obs 4-hourly normal.', 'HR 90, T 36.9.',
          'IV paracetamol to change to oral today.', 'Improving'),
      (2, 'Morning Shift', 'Mobilised with physio. Eating well.',
          'Pin-site care x2. Oral paracetamol started 12:00. Metronidazole and ceftriaxone given on time.',
          'HR 88-92, T 37.0.', 'Continue pin-site care.', 'Improving'),
      (3, 'Night Shift', 'Rigors at 01:30. Complained of a sore right thigh.',
          'T 38.6 at 02:00 - doctor informed. Paracetamol given. Blood culture to be taken on the ward round.',
          'T 38.2-38.6, HR 104-110, BP 116/70.', 'Doctor to review the thigh wound first thing.', 'Guarded'),
      (3, 'Morning Shift', 'Fever settling since 14:00. Thigh redness marked with pen.',
          'Blood culture taken 08:45. Temperature 2-hourly. Tramadol replaces morphine.',
          'T 37.9 falling to 37.5, HR 96.', 'Continue 2-hourly temperatures; check the redness stays inside the line.', 'Improving'),
      (4, 'Night Shift', 'Afebrile all night. Slept well.',
          'Temperature 2-hourly normal. Tramadol once.', 'T 36.8-37.0, HR 86.',
          'Theatre tomorrow - consent on the ward round.', 'Improving'),
      (4, 'Morning Shift', 'Consented for closure tomorrow 09:00.',
          'Pre-op electrolytes sent. Nil by mouth from midnight explained. Enoxaparin 20:00 given.',
          'T 36.9, HR 84, BP 120/72.', 'Fast from 00:00, clear fluids to 06:00.', 'Stable'),
      (5, 'Night Shift', 'Slept. Fasting from midnight.',
          'Pre-op checklist completed. Theatre gown on.', 'T 36.8, HR 82.',
          'To OT 2 at 08:30.', 'Stable'),
      (5, 'Morning Shift', 'Back from theatre 10:55. Pain 6/10 after closure, tramadol given.',
          'NV obs 2-hourly - normal. Oral co-amoxiclav from 22:00. IV antibiotics completed.',
          'HR 86, BP 118/70, T 36.9.', 'NV obs 2-hourly until 23:30.', 'Stable'),
      (6, 'Night Shift', 'Slept well. First dose of co-amoxiclav given 22:00.',
          'NV obs normal.', 'T 36.7, HR 80.', 'Physio crutches today.', 'Improving'),
      (6, 'Morning Shift', 'Walked the corridor on crutches.',
          'Discharge teaching started with the brother: pin-site care, signs of infection.',
          'T 36.8, HR 78, BP 122/72.', 'Continue teaching; leaflet given.', 'Improving'),
      (7, 'Night Shift', 'Slept through. Tramadol once at 22:00.',
          'Pin-site care done. Wounds dry.', 'T 36.7, HR 76.',
          'Bloods on the ward round; dressing change due today.', 'Improving')) as x(d, sh, a, i, v, h, cond)
  loop
    perform pg_temp.seed_note(v_adm, 'nurseProgress',
      pg_temp.seed_at(r.d, case r.sh when 'Night Shift' then '07:00' else '14:30' end), 'nurse',
      jsonb_build_object('shift', r.sh, 'nursingAssessment', r.a, 'interventions', r.i,
                         'vitalSignsSummary', r.v, 'nursingPlanHandover', r.h,
                         'patientCondition', r.cond));
  end loop;

  -- A plan whose every order is finished is completed; the rest stay open.
  update public.plans p
     set status = 'completed'
   where p.encounter_id in (v_er, v_adm)
     and not exists (
       select 1 from public.actions a
        where a.plan_id = p.id
          and a.status not in ('completed', 'reviewed', 'discontinued', 'executed', 'seen',
                               'performed', 'reported', 'cancelled'))
     and not exists (
       select 1 from public.medication_orders m
        where m.plan_id = p.id and m.status in ('active', 'onHold'));

  for r in select * from seed_disabled loop
    execute format('alter table %s enable trigger %I', r.tbl, r.tgname);
  end loop;
  drop table seed_disabled;

  raise notice 'Seeded demo inpatient % (%), ward %, bed %.', v_pid, v_icrc, v_ward.name, coalesce(v_bed, 'unplaced');
end
$seed$;

drop function pg_temp.seed_mar(uuid, jsonb);
drop function pg_temp.seed_dose(uuid, timestamptz, timestamptz, text, text, text);
drop function pg_temp.seed_stop(uuid, uuid, text);
drop function pg_temp.seed_med(uuid, uuid, text, text, text, text, text, jsonb, jsonb, timestamptz, timestamptz, text, text, text, text);
drop function pg_temp.seed_note(uuid, text, timestamptz, text, jsonb);
drop function pg_temp.seed_lab(uuid, uuid, text, text, timestamptz, text, timestamptz, timestamptz, jsonb, timestamptz, text, text);
drop function pg_temp.seed_act(uuid, uuid, text, text, text, text, timestamptz, jsonb, timestamptz, text, text);
drop function pg_temp.seed_plan(uuid, text, text, text, timestamptz);
drop function pg_temp.seed_label(int);
drop function pg_temp.seed_at(int, text);
drop table pg_temp.seed_ctx;
