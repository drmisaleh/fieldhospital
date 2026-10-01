-- Migration: 20261031100000_a_grouping_keeps_the_reported_group.sql
-- Description: record_blood_group keeps the patient record's reported group
-- in step with what the laboratory has determined.
--
-- The lab form wrote a grouping result straight onto patients.blood_group.
-- patients_update needs edit_encounter, which a laboratory technician does
-- not hold, and an update that row-level security filters out raises no
-- error: the technician's grouping vanished while the form reported it
-- saved. It also bypassed patient_blood_groups (20260916500000), so a
-- grouping done at the bench never counted towards the two-sample rule.
--
-- The lab form now records a grouping as what it is, a determination from
-- one specimen, through record_blood_group, which the technician may call.
-- What that left was the reported group on the patient record - free text
-- that the chart headers and the theatre list still show - so the function
-- now keeps it:
--
--   - a determination that agrees with every earlier one sets it, in the
--     spelling of the lab form's presets ("A+", "O-");
--   - one that disagrees clears it. Two disagreeing samples mean one tube
--     is the wrong patient's; until a regroup settles which, a header
--     showing either group invites trust nothing supports. The blood bank
--     is alerted as before.
--
-- Nothing else about the function changes: the same permission check, the
-- same refusal of a second determination from one specimen, the same alert.
--
-- DATABASE IMPACT
--   functions      record_blood_group updates patients.blood_group
--   schema / data  no change

create or replace function public.record_blood_group(
  p_patient_id               uuid,
  p_abo                      text,
  p_rh                       text,
  p_specimen_id              text,
  p_antibody_screen_positive boolean default false,
  p_antibody_specificity     text default null,
  p_notes                    text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_specimen text := nullif(trim(coalesce(p_specimen_id, '')), '');
  v_name     text;
  v_id       uuid;
  v_prior    public.patient_blood_groups;
  v_mismatch boolean;
begin
  if not (public.has_permission('enter_lab_results')
          or public.has_permission('manage_blood_bank')) then
    raise exception 'You do not have permission to record a blood group.'
      using errcode = '42501';
  end if;
  if v_specimen is null then
    raise exception 'Name the specimen this group came from.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.patients where id = p_patient_id) then
    raise exception 'Patient % was not found.', p_patient_id using errcode = 'P0002';
  end if;
  if exists (
    select 1 from public.patient_blood_groups
     where patient_id = p_patient_id
       and lower(trim(specimen_id)) = lower(v_specimen)
  ) then
    raise exception
      'Specimen % has already been grouped. The second sample must be an independent draw.',
      v_specimen using errcode = '23505';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  insert into public.patient_blood_groups
    (patient_id, abo, rh, antibody_screen_positive, antibody_specificity,
     specimen_id, determined_by, determined_by_id, notes)
  values
    (p_patient_id, p_abo, p_rh, coalesce(p_antibody_screen_positive, false),
     p_antibody_specificity, v_specimen, coalesce(v_name, 'Laboratory'),
     auth.uid(), nullif(trim(coalesce(p_notes, '')), ''))
  returning id into v_id;

  -- A disagreement means one of these samples is not this patient's. Say so
  -- loudly: until it is resolved the patient has no confirmed group, so
  -- nothing group-specific can be issued.
  select * into v_prior
    from public.patient_blood_groups
   where patient_id = p_patient_id
     and id <> v_id
     and (abo <> p_abo or rh <> p_rh)
   limit 1;
  -- Kept before the notification: PERFORM resets FOUND.
  v_mismatch := found;

  if v_mismatch then
    perform public.notify_users(
      p_recipients    => public.users_with_permission('manage_blood_bank'),
      p_category      => 'lab_result',
      p_severity      => 'critical',
      p_title         => 'Blood group mismatch',
      p_body          => format(
        'Specimen %s grouped %s %s but an earlier specimen grouped %s %s. '
        'Regroup before issuing anything group-specific.',
        v_specimen, upper(p_abo), p_rh, upper(v_prior.abo), v_prior.rh),
      p_dedupe_suffix => v_id::text,
      p_patient_id    => p_patient_id,
      p_source_table  => 'patient_blood_groups',
      p_source_id     => v_id
    );
  end if;

  -- The reported group on the patient record: this result when it agrees
  -- with everything before it, nothing while two samples disagree.
  update public.patients
     set blood_group = case
           when v_mismatch then null
           else upper(p_abo) || case p_rh when 'positive' then '+' else '-' end
         end
   where id = p_patient_id;

  return v_id;
end;
$$;

revoke execute on function public.record_blood_group(p_patient_id uuid, p_abo text, p_rh text, p_specimen_id text, p_antibody_screen_positive boolean, p_antibody_specificity text, p_notes text) from public, anon;
grant execute on function public.record_blood_group(p_patient_id uuid, p_abo text, p_rh text, p_specimen_id text, p_antibody_screen_positive boolean, p_antibody_specificity text, p_notes text) to authenticated, service_role;
