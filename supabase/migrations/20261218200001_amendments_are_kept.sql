-- The history and the function for 20261218200000's amendments. In a file of
-- its own: a new enum value cannot be used in the transaction that adds it.

-- ---------------------------------------------------------------------------
-- 2. The history
-- ---------------------------------------------------------------------------
create table if not exists public.medication_administration_amendments (
  id                  uuid primary key default gen_random_uuid(),
  administration_id   uuid not null references public.medication_administration (id) on delete cascade,
  medication_order_id uuid not null references public.medication_orders (id) on delete cascade,
  encounter_id        uuid not null references public.encounters (id) on delete cascade,
  from_status         public.administration_status not null,
  to_status           public.administration_status not null,
  from_dose           text,
  to_dose             text,
  reason              text not null,
  amended_by          uuid not null references public.profiles (id),
  amended_by_name     text,
  amended_at          timestamptz not null default now()
);

create index if not exists medication_administration_amendments_admin_idx
  on public.medication_administration_amendments (administration_id, amended_at);
create index if not exists medication_administration_amendments_encounter_idx
  on public.medication_administration_amendments (encounter_id);

alter table public.medication_administration_amendments enable row level security;

drop policy if exists med_admin_amendments_select on public.medication_administration_amendments;
create policy med_admin_amendments_select on public.medication_administration_amendments
  for select using (public.is_active_user() and public.has_permission('view_patient_chart'));

-- Written only by amend_medication_administration, never changed.
revoke insert, update, delete on public.medication_administration_amendments from anon, authenticated;

comment on table public.medication_administration_amendments is
  'Every correction of a charted dose: from, to, why, who, when. Append-only.';

-- ---------------------------------------------------------------------------
-- 3. Amending
-- ---------------------------------------------------------------------------
create or replace function public.amend_medication_administration(
  p_administration_id uuid,
  p_to_status         text,
  p_reason            text,
  p_dose_given        text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid    uuid := auth.uid();
  v_row    public.medication_administration;
  v_to     public.administration_status;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_dose   text;
  v_name   text;
begin
  if v_uid is null then
    raise exception 'Sign in to amend a dose.' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'A charted dose is amended with a reason.' using errcode = '22023';
  end if;
  begin
    v_to := p_to_status::public.administration_status;
  exception when others then
    raise exception 'That is not a dose status.' using errcode = '22023';
  end;
  if v_to = 'scheduled' then
    raise exception 'A charted dose is amended to what happened, not back to scheduled.' using errcode = '22023';
  end if;

  select * into v_row from public.medication_administration where id = p_administration_id for update;
  if not found then
    raise exception 'That dose record no longer exists.' using errcode = 'P0002';
  end if;
  if v_row.event_type is not null and v_row.event_type not in ('bolusStart', 'bolusComplete') then
    raise exception 'An infusion or transfusion event is corrected from the infusion or transfusion controls.'
      using errcode = '22023';
  end if;
  if v_row.administered_by_id is distinct from v_uid::text
     and not public.has_permission('modify_medication_order') then
    raise exception 'A dose is amended by whoever charted it, or by whoever may change medication orders.'
      using errcode = '42501';
  end if;

  v_dose := coalesce(nullif(btrim(coalesce(p_dose_given, '')), ''), v_row.dose_given);
  if v_to = v_row.status and v_dose is not distinct from v_row.dose_given then
    raise exception 'Nothing would change.' using errcode = '22023';
  end if;

  -- Charted as given again, a slot can hold only one given dose.
  if v_to in ('given', 'delayed') and v_row.status not in ('given', 'delayed')
     and v_row.dose_occurrence_id is not null
     and exists (select 1 from public.medication_administration m
                  where m.dose_occurrence_id = v_row.dose_occurrence_id
                    and m.id <> v_row.id
                    and m.event_type is null
                    and m.status in ('given', 'delayed')) then
    raise exception 'Another dose is already charted as given for this slot.' using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = v_uid;

  insert into public.medication_administration_amendments
    (administration_id, medication_order_id, encounter_id, from_status, to_status,
     from_dose, to_dose, reason, amended_by, amended_by_name)
  values
    (v_row.id, v_row.medication_order_id, v_row.encounter_id, v_row.status, v_to,
     v_row.dose_given, v_dose, v_reason, v_uid, v_name);

  update public.medication_administration
     set status           = v_to,
         dose_given       = v_dose,
         previous_status  = v_row.status,
         is_amended       = true,
         amended_by_id    = v_uid::text,
         amended_at       = now(),
         amendment_reason = v_reason
   where id = v_row.id;

  if v_row.dose_occurrence_id is not null then
    update public.medication_occurrences
       set status = case v_to
                      when 'given' then 'administered'
                      when 'delayed' then 'administered'
                      when 'held' then 'held'
                      when 'refused' then 'refused'
                      when 'enteredInError' then 'scheduled'
                      else 'notGiven'
                    end::public.dose_occurrence_status,
           administration_event_id = case when v_to = 'enteredInError' then null else v_row.id end
     where id = v_row.dose_occurrence_id;
  end if;
end;
$$;

comment on function public.amend_medication_administration(uuid, text, text, text) is
  'Corrects a charted dose with a reason, for whoever charted it or may change medication orders; every correction is kept.';

revoke execute on function public.amend_medication_administration(uuid, text, text, text) from public, anon;
grant execute on function public.amend_medication_administration(uuid, text, text, text) to authenticated, service_role;
