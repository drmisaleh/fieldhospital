-- Migration: 20260922300000_mhpss_open_layer.sql
-- Description: Mental health and psychosocial support gets the patient-scoped
-- record physiotherapy just got — and nothing else. There is deliberately no
-- narrative field anywhere in this file.
--
-- MHPSS is the one record in this system where the clinical value and the
-- confidentiality requirement pull in opposite directions. The night nurse
-- must know this patient should not be left alone. The surgical team has no
-- business reading what was said in a counselling session. Building both at
-- once would mean shipping a free-text box before the policy that protects
-- it, and a narrative written into an unprotected column cannot be unwritten.
--
-- So this migration ships the layer that is *designed* to be shared: the fact
-- of a contact, the risk, the safety plan, and a summary the counsellor
-- writes deliberately for the chart. Every column here is one a treating
-- clinician is meant to read. The narrative gets its own table and its own
-- policy in the next migration, and until then it has no home at all —
-- which is the point.
--
-- Note mhpss_sessions has no `notes` column. That is not an oversight.
--
-- CONFIDENTIALITY (section 5)
--
-- Sealing the narrative is not always enough. For a sexual-violence
-- disclosure, a detention-related case or a protection referral, the
-- *existence* of an MHPSS episode is itself the sensitive fact: a chart row
-- reading "MHPSS episode, concern, self-harm" can put a patient at risk from
-- whoever brought them in.
--
-- is_confidential hides the episode and everything under it. That collides
-- head-on with the rule that risk always reaches the treating team, and the
-- collision is resolved rather than ignored: a confidential episode carrying
-- real risk must name a safety contact outside MHPSS who is still let in.
-- Confidentiality narrows the audience to one person. It never empties it.
--
-- DATABASE IMPACT
--   fn    has_permission_strict   new; no admin short-circuit, unlike has_permission
--   table mhpss_episodes          new; guard trigger; 2 check constraints; 4 indexes
--   table mhpss_sessions          new; 3 indexes; encounter_id NULLABLE; NO narrative
--   table mhpss_safety_plans      new; 1 index
--   RLS                           new; confidential rows gated per section 5
--   realtime                      3 tables, replica identity full
--   data migration                none
--   breaking                      no

-- ---------------------------------------------------------------------------
-- 1. The strict permission check
--
-- public.has_permission() contains `if v_role = 'admin' then return true`
-- (20260904000000, line 116), and app_permissions.dart documents that as
-- deliberate and non-revocable. That is right for every operational
-- permission and wrong for exactly one.
--
-- The hospital administrator, the IT focal point and the data manager all
-- carry 'admin' in practice. A confidentiality guarantee the sysadmin
-- transparently reads is a guarantee the patient has been misled about.
-- Administering a hospital is not counselling in it.
--
-- If the MHPSS supervisor genuinely also holds admin, grant read_mhpss_note
-- on the admin ROW from the roles screen. That is a deliberate, local,
-- auditable act by a named person — which is exactly the property a blanket
-- short-circuit destroys.
-- ---------------------------------------------------------------------------
create or replace function public.has_permission_strict(p_perm text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from public.profiles p
      join public.roles r on r.id = p.role
     where p.id = auth.uid()
       and coalesce(p.is_active, true)
       and p_perm = any (r.permissions)
  );
$$;

grant execute on function public.has_permission_strict(text) to authenticated;

comment on function public.has_permission_strict(text) is
  'Permission check with NO admin short-circuit, unlike has_permission(). '
  'For MHPSS confidentiality only. Do not use for operational permissions, '
  'and do not add an admin branch: see section 1 of 20260922300000.';

-- ---------------------------------------------------------------------------
-- 2. mhpss_episodes — the open layer
-- ---------------------------------------------------------------------------
create table if not exists public.mhpss_episodes (
  id                        uuid primary key default gen_random_uuid(),
  patient_id                uuid not null references public.patients (id),

  status                    text not null default 'referred'
                            check (status in ('referred', 'engaged', 'active',
                                              'onHold', 'closedResolved',
                                              'closedDeclined', 'lostToFollowUp')),

  entry_route               text not null default 'clinicalReferral'
                            check (entry_route in ('self', 'clinicalReferral',
                                                   'wardRound', 'outreachAfterIncident',
                                                   'family', 'protectionActor')),

  referral_action_id        uuid,
  opened_encounter_id       uuid references public.encounters (id),

  -- Needs-led, not a diagnosis. text[] with a GIN index because the caseload
  -- filters on it ("show me the bereavement group").
  presenting_concerns       text[] not null default '{}',

  -- The layer that crosses to the treating team by design.
  risk_level                text not null default 'notAssessed'
                            check (risk_level in ('notAssessed', 'none',
                                                  'concern', 'imminent')),
  risk_domains              text[] not null default '{}',

  -- Consent gates the summary. It does NOT gate risk_level or the safety
  -- plan. A patient may decline to have their bereavement discussed with the
  -- surgical team; they cannot decline to have "do not leave alone" reach the
  -- night nurse.
  consent_to_share_summary  boolean not null default false,
  summary_for_chart         text,
  summary_updated_at        timestamptz,

  -- See the header, section 5.
  is_confidential           boolean not null default false,
  safety_contact_id         uuid references public.profiles (id),

  interpreter_used          boolean not null default false,
  language                  text,

  next_contact_due          date,
  assigned_to               uuid references public.profiles (id),

  created_by                uuid default auth.uid(),
  created_at                timestamptz not null default now(),
  updated_at                timestamptz,
  ended_at                  timestamptz,
  history                   jsonb not null default '[]'::jsonb,

  -- The two invariants this design turns on, held in the schema rather than
  -- in prose so that no code path can route around them.
  constraint mhpss_summary_requires_consent check (
    summary_for_chart is null or consent_to_share_summary
  ),
  constraint mhpss_confidential_risk_needs_contact check (
    not (is_confidential
         and risk_level in ('concern', 'imminent')
         and safety_contact_id is null)
  )
);

create index if not exists mhpss_episodes_patient_idx
  on public.mhpss_episodes (patient_id);
create index if not exists mhpss_episodes_caseload_idx
  on public.mhpss_episodes (assigned_to, next_contact_due) where ended_at is null;
-- The only index in this schema that exists to find danger.
create index if not exists mhpss_episodes_risk_idx
  on public.mhpss_episodes (risk_level, next_contact_due)
  where ended_at is null and risk_level in ('concern', 'imminent');
create index if not exists mhpss_episodes_concerns_idx
  on public.mhpss_episodes using gin (presenting_concerns);

comment on table public.mhpss_episodes is
  'A course of mental health and psychosocial support. Every column here is '
  'one a treating clinician is meant to be able to read; the narrative lives '
  'in mhpss_session_notes behind its own policy.';

comment on column public.mhpss_episodes.safety_contact_id is
  'The clinician outside MHPSS who is let in when this episode is hidden. '
  'Required once a confidential episode carries real risk: confidentiality '
  'may narrow the audience, it may not empty it.';

-- ---------------------------------------------------------------------------
-- 3. mhpss_sessions — the fact of a contact, never its content
--
-- Splitting the fact from the content is what makes the seal survivable. A
-- treating clinician sees "seen four times, last 18 Sep, risk concern, safety
-- plan on file" and can act on all of it, without reading a word of what was
-- said.
--
-- encounter_id is nullable for the same reason as physio_sessions: a
-- counsellor runs a bereavement group after a mass casualty, and nobody in
-- the room has a booked visit.
-- ---------------------------------------------------------------------------
create table if not exists public.mhpss_sessions (
  id                 uuid primary key default gen_random_uuid(),
  episode_id         uuid not null references public.mhpss_episodes (id) on delete cascade,
  patient_id         uuid not null references public.patients (id),
  encounter_id       uuid references public.encounters (id),

  contact_at         timestamptz not null default now(),
  contact_type       text not null default 'individualSupport'
                     check (contact_type in ('psychologicalFirstAid',
                                             'individualSupport', 'familySession',
                                             'group', 'psychoeducation',
                                             'followUp', 'remote')),
  attendance         text not null default 'attended'
                     check (attendance in ('attended', 'declined', 'absent',
                                           'interrupted')),

  -- Observed and locally worded. Not a screening scale.
  distress_level     text check (distress_level in ('settled', 'distressed',
                                                    'veryDistressed',
                                                    'cannotBeConsoled')),
  -- Which parts of life are affected. A list, not a score: "cannot sleep and
  -- cannot care for her children" is the finding, and a number erases it.
  functional_impact  text[] not null default '{}',

  risk_level         text not null default 'notAssessed'
                     check (risk_level in ('notAssessed', 'none', 'concern',
                                           'imminent')),
  risk_domains       text[] not null default '{}',

  -- Look, Listen, Link.
  pfa_actions        text[] not null default '{}',
  referred_onward_to text,

  -- Says a sealed note exists without revealing it, so the chart can render a
  -- placeholder instead of lying by omission. Absence of rows in the sealed
  -- table is indistinguishable from "no note was written", which is why this
  -- flag lives out here. Set by the trigger that accepts the note in
  -- 20260922400000; nothing writes it by hand.
  has_sealed_note    boolean not null default false,

  next_contact_due   date,
  recorded_by        uuid default auth.uid(),
  recorded_by_name   text,
  created_at         timestamptz not null default now()

  -- No notes column. No narrative column. See the migration header.
);

create index if not exists mhpss_sessions_episode_idx
  on public.mhpss_sessions (episode_id, contact_at desc);
create index if not exists mhpss_sessions_encounter_idx
  on public.mhpss_sessions (encounter_id);
create index if not exists mhpss_sessions_today_idx
  on public.mhpss_sessions (recorded_by, contact_at desc);

-- ---------------------------------------------------------------------------
-- 4. mhpss_safety_plans — what the night nurse needs at 03:00
-- ---------------------------------------------------------------------------
create table if not exists public.mhpss_safety_plans (
  id                 uuid primary key default gen_random_uuid(),
  episode_id         uuid not null references public.mhpss_episodes (id) on delete cascade,
  patient_id         uuid not null references public.patients (id),
  warning_signs      text,
  coping_strategies  text,
  -- Who to call, in order. jsonb because a contact is a name, a relationship
  -- and a way of reaching them, and the shape varies by context.
  contacts           jsonb not null default '[]'::jsonb,
  means_restriction  text,
  reviewed_at        timestamptz,
  created_by         uuid default auth.uid(),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz
);

create index if not exists mhpss_safety_plans_episode_idx
  on public.mhpss_safety_plans (episode_id, created_at desc);

-- ---------------------------------------------------------------------------
-- 5. Lifecycle guard
--
-- Two rules beyond the ordinary transition table.
--
-- An episode at imminent risk cannot be closed. Two people on two devices is
-- exactly the race the stoma migration cites, and here the consequence is a
-- patient closed out with an unresolved risk.
--
-- And a change to is_confidential is appended to history with who and when.
-- Hiding a record is precisely the action that must itself be visible.
-- ---------------------------------------------------------------------------
create or replace function public.mhpss_episodes_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' then
    new.updated_at := now();

    if new.status is distinct from old.status
       and not (new.status = any (case old.status
         when 'referred'       then array['engaged', 'closedDeclined', 'lostToFollowUp']
         when 'engaged'        then array['active', 'closedDeclined', 'lostToFollowUp']
         when 'active'         then array['onHold', 'closedResolved', 'closedDeclined', 'lostToFollowUp']
         when 'onHold'         then array['active', 'closedResolved', 'closedDeclined', 'lostToFollowUp']
         when 'closedResolved' then array['active']
         when 'closedDeclined' then array['active']
         when 'lostToFollowUp' then array['active', 'closedDeclined']
         else array[]::text[]
       end)) then
      raise exception 'An MHPSS episode cannot go straight from % to %.',
        old.status, new.status using errcode = 'P0001';
    end if;

    if new.status in ('closedResolved', 'closedDeclined', 'lostToFollowUp')
       and old.status not in ('closedResolved', 'closedDeclined', 'lostToFollowUp')
       and new.risk_level = 'imminent' then
      raise exception
        'This episode records an imminent risk. Reassess the risk before '
        'closing it.' using errcode = 'P0001';
    end if;

    if new.status in ('closedResolved', 'closedDeclined', 'lostToFollowUp')
       and old.status not in ('closedResolved', 'closedDeclined', 'lostToFollowUp')
       and new.ended_at is null then
      new.ended_at := now();
    end if;

    if new.status = 'active'
       and old.status in ('closedResolved', 'closedDeclined', 'lostToFollowUp') then
      new.ended_at := null;
    end if;

    if new.is_confidential is distinct from old.is_confidential then
      new.history := coalesce(new.history, '[]'::jsonb) || jsonb_build_object(
        'at', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'by', auth.uid(),
        'field', 'is_confidential',
        'from', old.is_confidential,
        'to', new.is_confidential
      );
    end if;

    if new.summary_for_chart is distinct from old.summary_for_chart then
      new.summary_updated_at := now();
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists mhpss_episodes_guard on public.mhpss_episodes;
create trigger mhpss_episodes_guard
  before insert or update on public.mhpss_episodes
  for each row execute function public.mhpss_episodes_guard();

grant execute on function public.mhpss_episodes_guard() to authenticated;

-- ---------------------------------------------------------------------------
-- 6. RLS
--
-- An ordinary episode reads like any other clinical record: the treating team
-- is meant to see it. A confidential one is visible only to MHPSS and to the
-- named safety contact.
--
-- The children carry the same clause through an `exists` on the parent, so
-- hiding an episode really does hide its contacts and its safety plan rather
-- than leaving them addressable by anyone who guesses an id.
-- ---------------------------------------------------------------------------
alter table public.mhpss_episodes enable row level security;
alter table public.mhpss_sessions enable row level security;
alter table public.mhpss_safety_plans enable row level security;

drop policy if exists mhpss_episodes_select on public.mhpss_episodes;
create policy mhpss_episodes_select on public.mhpss_episodes
  for select using (
    public.is_active_user()
    and (
      not is_confidential
      or public.has_permission_strict('read_mhpss_note')
      or safety_contact_id = auth.uid()
    )
  );

do $$
declare
  t text;
begin
  foreach t in array array['mhpss_sessions', 'mhpss_safety_plans'] loop
    execute format('drop policy if exists %I_select on public.%I', t, t);
    execute format(
      'create policy %I_select on public.%I for select using (
         public.is_active_user()
         and exists (
           select 1 from public.mhpss_episodes e
            where e.id = %I.episode_id
              and (not e.is_confidential
                   or public.has_permission_strict(''read_mhpss_note'')
                   or e.safety_contact_id = auth.uid())
         ))', t, t, t);
  end loop;

  foreach t in array array['mhpss_episodes', 'mhpss_sessions', 'mhpss_safety_plans'] loop
    execute format('drop policy if exists %I_insert on public.%I', t, t);
    execute format(
      'create policy %I_insert on public.%I for insert with check (
         public.has_permission(''record_mhpss_session''))', t, t);
    execute format('drop policy if exists %I_update on public.%I', t, t);
    execute format(
      'create policy %I_update on public.%I for update using (
         public.has_permission(''record_mhpss_session''))', t, t);
    execute format('drop policy if exists %I_delete on public.%I', t, t);
    execute format(
      'create policy %I_delete on public.%I for delete using (
         public.has_permission(''delete_records''))', t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 7. Realtime
-- ---------------------------------------------------------------------------
alter table public.mhpss_episodes     replica identity full;
alter table public.mhpss_sessions     replica identity full;
alter table public.mhpss_safety_plans replica identity full;

do $$
begin
  alter publication supabase_realtime add table
    public.mhpss_episodes, public.mhpss_sessions, public.mhpss_safety_plans;
exception when duplicate_object then
  null;
end $$;

-- Who is at risk and still open, soonest contact first:
--   select p.name, e.risk_level, e.next_contact_due
--     from public.mhpss_episodes e
--     join public.patients p on p.id = e.patient_id
--    where e.ended_at is null and e.risk_level in ('concern', 'imminent')
--    order by e.risk_level desc, e.next_contact_due nulls last;
