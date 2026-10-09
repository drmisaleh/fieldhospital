-- Two records that may be one person are flagged, so someone looks before
-- two charts of one patient grow apart.
--
-- identity_candidates pairs an unknown patient with a record that may be
-- the same person:
--
--   duplicate_unknown  another unknown patient: sex compatible, estimated
--                      ages within five years, registered within six hours,
--                      the same MCI or both outside one. The same casualty
--                      registered twice, at the door and again in resus.
--   existing_record    a known patient matching an identity someone entered
--                      for the unknown one (step 2): the same national ID,
--                      or the first and last name with a birth year within
--                      two. This person already has a record: merge, not
--                      identify.
--
-- The candidates are worked out by the database when an unknown patient is
-- registered and when an identity is entered for one, and again on request
-- (find_identity_candidates). An unknown patient with an open candidate is
-- 'suspected' (Possible match); dismissing the last one returns them to
-- 'unidentified'. A pair is dismissed once, with a note, and stays
-- dismissed. A merge closes the pairs of the record that goes.
--
-- The columns are unknown_patient_id and candidate_patient_id, not
-- patient_id: merge_patients repoints every column named patient_id, which
-- would carry a pair onto the survivor and collide with its own.

create table if not exists public.identity_candidates (
  id                    uuid primary key default gen_random_uuid(),
  unknown_patient_id    uuid not null references public.patients (id),
  candidate_patient_id  uuid not null references public.patients (id),
  kind                  text not null check (kind in ('duplicate_unknown', 'existing_record')),
  score                 int not null,
  reasons               text[] not null default '{}',
  status                text not null default 'open' check (status in ('open', 'dismissed', 'closed')),
  found_at              timestamptz not null default now(),
  decided_by            uuid references auth.users (id),
  decided_by_name       text,
  decided_at            timestamptz,
  decision_note         text,
  check (unknown_patient_id <> candidate_patient_id)
);

comment on table public.identity_candidates is
  'An unknown patient and a record that may be the same person, found by '
  'the database; open until dismissed (with a note) or closed by a merge.';

create unique index if not exists identity_candidates_pair_uniq
  on public.identity_candidates (least(unknown_patient_id, candidate_patient_id),
                                 greatest(unknown_patient_id, candidate_patient_id));
create index if not exists identity_candidates_unknown_idx on public.identity_candidates (unknown_patient_id);
create index if not exists identity_candidates_candidate_idx on public.identity_candidates (candidate_patient_id);
create index if not exists identity_candidates_decided_by_idx on public.identity_candidates (decided_by);

alter table public.identity_candidates enable row level security;

drop policy if exists identity_candidates_select on public.identity_candidates;
create policy identity_candidates_select on public.identity_candidates
  for select to authenticated
  using (exists (select 1 from public.patients p where p.id = unknown_patient_id));

revoke all on public.identity_candidates from anon;
revoke insert, update, delete on public.identity_candidates from authenticated;
grant select on public.identity_candidates to authenticated;

-- ---------------------------------------------------------------------------
-- Working them out (the database's own)
-- ---------------------------------------------------------------------------

-- Possible match while an unknown patient has an open pair; back to
-- unidentified when none is left. An identity awaiting a check or disputed
-- is not touched: that question is already being asked.
create or replace function public.identity_candidates_set_status(p_patient_id uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.patients p
     set identity_status = case
           when exists (
             select 1 from public.identity_candidates c
              where c.status = 'open'
                and p.id in (c.unknown_patient_id, c.candidate_patient_id))
           then 'suspected' else 'unidentified' end
   where p.id = p_patient_id
     and p.is_unidentified and not p.is_merged
     and p.identity_status in ('unidentified', 'suspected');
$$;

create or replace function public.refresh_identity_candidates(p_patient_id uuid)
returns int
language plpgsql
security definer
set search_path = public
as $$
declare
  v_p       record;
  v_prop    record;
  v_first   text;
  v_last    text;
  v_found   int := 0;
  v_other   uuid;
begin
  select * into v_p from public.patients where id = p_patient_id;
  if not found then
    return 0;
  end if;

  -- A record that is closed, or no longer unknown, has nothing to be
  -- matched for; an identified one's duplicates stay (they are still two
  -- charts of one person).
  if v_p.is_merged then
    update public.identity_candidates set status = 'closed', decided_at = now(),
           decision_note = coalesce(decision_note, 'Record merged')
     where status = 'open' and p_patient_id in (unknown_patient_id, candidate_patient_id);
    return 0;
  end if;
  if not v_p.is_unidentified then
    update public.identity_candidates set status = 'closed', decided_at = now(),
           decision_note = coalesce(decision_note, 'Patient identified')
     where status = 'open' and kind = 'existing_record' and unknown_patient_id = p_patient_id;
    return 0;
  end if;

  -- Another unknown patient who may be the same casualty.
  with pairs as (
    select o.id as other_id,
           array_remove(array[
             case when v_p.gender = o.gender then 'same sex'
                  when 'other' in (v_p.gender::text, o.gender::text) then 'sex not known on one' end,
             'estimated ages ' || abs(extract(year from age(v_p.date_of_birth, o.date_of_birth)))::int || ' years apart',
             'registered ' || round(abs(extract(epoch from v_p.created_at - o.created_at)) / 60)::int || ' minutes apart',
             case when v_p.mci_incident_id is not null and v_p.mci_incident_id = o.mci_incident_id then 'same MCI' end
           ], null) as reasons,
           (case when v_p.gender = o.gender then 2 else 1 end)
             + (5 - abs(extract(year from age(v_p.date_of_birth, o.date_of_birth)))::int)
             + case when v_p.mci_incident_id is not distinct from o.mci_incident_id then 1 else 0 end as score
      from public.patients o
     where o.id <> v_p.id
       and o.is_unidentified and not o.is_merged
       and (o.gender = v_p.gender or 'other' in (o.gender::text, v_p.gender::text))
       and abs(extract(year from age(v_p.date_of_birth, o.date_of_birth))) <= 5
       and abs(extract(epoch from v_p.created_at - o.created_at)) <= 6 * 3600
       and v_p.mci_incident_id is not distinct from o.mci_incident_id
  )
  insert into public.identity_candidates (unknown_patient_id, candidate_patient_id, kind, score, reasons)
  select v_p.id, other_id, 'duplicate_unknown', score, reasons from pairs
  on conflict do nothing;
  get diagnostics v_found = row_count;

  -- A known patient matching the identity someone entered for this one.
  select * into v_prop from public.patient_identity_proposals
   where patient_id = v_p.id and status in ('pending', 'rejected')
   order by proposed_at desc limit 1;
  if found then
    v_first := lower(split_part(trim(v_prop.name), ' ', 1));
    v_last := lower(regexp_replace(trim(v_prop.name), '^.*\s', ''));
    insert into public.identity_candidates (unknown_patient_id, candidate_patient_id, kind, score, reasons)
    select v_p.id, k.id, 'existing_record',
           case when same_nid then 10 else 5 end,
           array_remove(array[
             case when same_nid then 'same national ID' end,
             case when same_name then 'name ' || v_prop.name || ' and born ' || extract(year from k.date_of_birth)::int end
           ], null)
      from (
        select k.*,
               (v_prop.national_id is not null
                and upper(trim(k.national_id)) = upper(trim(v_prop.national_id))) as same_nid,
               (length(v_first) >= 2 and lower(k.name) like '%' || v_first || '%'
                and lower(k.name) like '%' || v_last || '%'
                and abs(extract(year from k.date_of_birth) - extract(year from v_prop.date_of_birth)) <= 2) as same_name
          from public.patients k
         where k.id <> v_p.id and not k.is_unidentified and not k.is_merged
      ) k
     where same_nid or same_name
    on conflict do nothing;
  end if;

  perform public.identity_candidates_set_status(v_p.id);
  for v_other in
    select case when unknown_patient_id = v_p.id then candidate_patient_id else unknown_patient_id end
      from public.identity_candidates
     where kind = 'duplicate_unknown' and v_p.id in (unknown_patient_id, candidate_patient_id)
  loop
    perform public.identity_candidates_set_status(v_other);
  end loop;
  return v_found;
end;
$$;

revoke execute on function public.identity_candidates_set_status(uuid) from public, anon, authenticated;
revoke execute on function public.refresh_identity_candidates(uuid) from public, anon, authenticated;

-- When an unknown patient is registered, when an identity is entered for
-- one, and when a record is merged or identified.
create or replace function public.identity_candidates_on_patient()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if new.is_unidentified then
      perform public.refresh_identity_candidates(new.id);
    end if;
  elsif (new.is_merged and not old.is_merged) or (old.is_unidentified and not new.is_unidentified) then
    perform public.refresh_identity_candidates(new.id);
    -- Whoever was paired with it may have nothing left open.
    perform public.identity_candidates_set_status(x.other)
       from (select case when unknown_patient_id = new.id then candidate_patient_id else unknown_patient_id end as other
               from public.identity_candidates
              where new.id in (unknown_patient_id, candidate_patient_id)) x;
  end if;
  return null;
end;
$$;

drop trigger if exists identity_candidates_on_patient on public.patients;
create trigger identity_candidates_on_patient
  after insert or update of is_merged, is_unidentified on public.patients
  for each row execute function public.identity_candidates_on_patient();

create or replace function public.identity_candidates_on_proposal()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.refresh_identity_candidates(new.patient_id);
  return null;
end;
$$;

drop trigger if exists identity_candidates_on_proposal on public.patient_identity_proposals;
create trigger identity_candidates_on_proposal
  after insert on public.patient_identity_proposals
  for each row execute function public.identity_candidates_on_proposal();

revoke execute on function public.identity_candidates_on_patient() from public, anon, authenticated;
revoke execute on function public.identity_candidates_on_proposal() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- What staff call
-- ---------------------------------------------------------------------------

-- Look again for [p_patient_id] (after a sex or age is corrected, say).
create or replace function public.find_identity_candidates(p_patient_id uuid)
returns int
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.has_permission('edit_encounter') then
    raise exception 'Permission denied: looking for matches requires the edit_encounter permission'
      using errcode = '42501';
  end if;
  return public.refresh_identity_candidates(p_patient_id);
end;
$$;

-- "Not the same person", with why. The pair is not raised again.
create or replace function public.dismiss_identity_candidate(p_candidate_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_c record;
begin
  if not public.has_permission('edit_encounter') then
    raise exception 'Permission denied: dismissing a match requires the edit_encounter permission'
      using errcode = '42501';
  end if;
  if nullif(trim(coalesce(p_note, '')), '') is null then
    raise exception 'Say why these are not the same person' using errcode = '22023';
  end if;
  select * into v_c from public.identity_candidates where id = p_candidate_id for update;
  if not found then
    raise exception 'Match % not found', p_candidate_id using errcode = 'P0002';
  end if;
  if v_c.status <> 'open' then
    raise exception 'This match was already %', v_c.status using errcode = '55000';
  end if;

  update public.identity_candidates
     set status = 'dismissed', decided_by = auth.uid(), decided_by_name = public.identity_actor_name(),
         decided_at = now(), decision_note = trim(p_note)
   where id = p_candidate_id;

  perform public.identity_candidates_set_status(v_c.unknown_patient_id);
  perform public.identity_candidates_set_status(v_c.candidate_patient_id);
  perform public.identity_audit(v_c.unknown_patient_id, 'identity_match_dismissed', trim(p_note),
    jsonb_build_object('candidate_id', p_candidate_id, 'candidate_patient_id', v_c.candidate_patient_id, 'kind', v_c.kind));
end;
$$;

revoke execute on function public.find_identity_candidates(uuid) from public, anon;
revoke execute on function public.dismiss_identity_candidate(uuid, text) from public, anon;
grant execute on function public.find_identity_candidates(uuid) to authenticated;
grant execute on function public.dismiss_identity_candidate(uuid, text) to authenticated;

-- Unknown patients already registered are looked at once.
do $$
declare
  r record;
begin
  for r in select id from public.patients where is_unidentified and not is_merged order by created_at loop
    perform public.refresh_identity_candidates(r.id);
  end loop;
end $$;

notify pgrst, 'reload schema';
