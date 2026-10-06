-- Migration: 20261125200000_clinical_modules_are_a_catalogue.sql
-- Description: Clinical modules become catalogue rows an administrator can
-- edit and add to.
--
-- 1. Which modules exist was a list in the app's code.
--
--    20260916200000 made a module something a service line carries and a
--    chart can add or drop, but the modules themselves - their names, where
--    they are used, who they are for - were fixed in code. Renaming one, or
--    saying the ER at this hospital does not use Physiotherapy, took a build.
--    clinical_modules makes each one a row, keyed by the value
--    service_lines.capabilities and encounters.modules already hold.
--
-- 2. Built-in and composed.
--
--    The eight modules the app already has are seeded as built-in: their
--    page (the partograph, the stoma pathway, ...) is code, so the row can
--    rename, recolour, rescope or switch one off, but its key never changes
--    and it is never anything but built-in. A row an administrator adds is a
--    composed module: its page is assembled from what the catalogue already
--    lets an administrator build - checkpoint forms, note types and order sets
--    tagged with it (the clinical_module columns below).
--
-- 3. Switched off, never deleted.
--
--    Charts and lines name a module by key and there is no foreign key to
--    stop a delete orphaning them, so a module is retired with is_active and
--    the guard refuses a delete outright.
--
-- 4. One floor stays in the database.
--
--    Maternity is pregnancy and delivery; a row that let it onto a man's
--    chart would be a data error, not a setting. The guard keeps its genders
--    to female, which a row may restate but never widen.
--
-- 5. A key is also the module tab's address.
--
--    A composed module's chart tab lives at /encounters/:id/<key>, beside
--    the chart's own tabs, so a key may not be one of their names or one of
--    the routes that share that position (vital, plan, ...). The tab names
--    that are module keys (maternity, burns, ...) belong to the built-in
--    rows, which the primary key already protects.
--
-- DATABASE IMPACT
--   table  clinical_modules            new; catalogue, read by any active
--                                      user, written with configure_facility;
--                                      the 8 built-in modules seeded
--   func   clinical_modules_guard      new; trigger; immutable key and
--                                      built-in flag, no delete, maternity
--                                      floor
--   column checkpoint_forms.clinical_module      new, references a module
--   column clinical_note_types.clinical_module   new, references a module
--   column clinical_plan_templates.clinical_module  now references a module;
--                                      old Dart-name values normalised
--   comments service_lines.capabilities, encounters.modules
--   realtime clinical_modules joins supabase_realtime
--   breaking none; service_lines.capabilities and encounters.modules stay
--            unconstrained text[], as 20260916200000 decided

-- ---------------------------------------------------------------------------
-- 1. The catalogue
-- ---------------------------------------------------------------------------
create table if not exists public.clinical_modules (
  key           text primary key,
  name          text not null,
  description   text not null default '',
  -- An icon name the app knows ('baby', 'flame'); an unknown one falls back
  -- to a generic icon rather than failing.
  icon          text,
  -- '#RRGGBB', or null for the app's default for this module.
  color         text,
  services      text[] not null default array['er', 'opd', 'admission'],
  genders       public.gender[] not null default '{}',
  is_built_in   boolean not null default false,
  is_active     boolean not null default true,
  sort_order    int not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  history       jsonb not null default '[]'::jsonb,

  constraint clinical_modules_key_format
    check (key ~ '^[a-z][a-z0-9_]{1,39}$'),
  constraint clinical_modules_key_not_a_route check (key <> all (array[
    'overview', 'timeline', 'notes', 'charts', 'medications', 'diagnoses',
    'orders', 'disposition', 'stoma', 'stump', 'physio',
    'vital', 'anthropometric', 'plan', 'order', 'module', 'new'
  ])),
  constraint clinical_modules_name_present
    check (length(trim(name)) > 0),
  constraint clinical_modules_color_format
    check (color is null or color ~ '^#[0-9A-Fa-f]{6}$'),
  constraint clinical_modules_services_known
    check (services <@ array['er', 'opd', 'admission']
           and cardinality(services) > 0)
);

comment on table public.clinical_modules is
  'Clinical modules: the specialised layers a chart can carry. Built-in rows '
  'have a page in code; the rest are composed from checkpoint forms, note '
  'types and order sets tagged with them. Switched off, never deleted.';
comment on column public.clinical_modules.key is
  'The value service_lines.capabilities and encounters.modules hold, and a '
  'composed module''s tab address. Never changes.';
comment on column public.clinical_modules.services is
  'Where the module is used: er, opd, admission.';
comment on column public.clinical_modules.genders is
  'Who it may ever be attached for; empty means anyone. A hard gate.';

-- ---------------------------------------------------------------------------
-- 2. The modules the app already has
-- ---------------------------------------------------------------------------
insert into public.clinical_modules
  (key, name, description, icon, color, services, genders, is_built_in, sort_order)
values
  ('maternity', 'Maternity',
   'Pregnancy, partograph, delivery and the newborn',
   'baby', '#DB2777', array['er', 'opd', 'admission'],
   array['female']::public.gender[], true, 10),
  ('stoma_closure', 'Stoma Closure',
   'A diverting stoma, its contrast study and its takedown',
   'circle_dot', '#0891B2', array['opd', 'admission'], '{}', true, 20),
  ('stump_revision', 'Stump Revision',
   'A residual limb, its revision and prosthetic fitting',
   'person_standing', '#7C3AED', array['opd', 'admission'], '{}', true, 30),
  ('burns', 'Burns',
   'Burn surface area and fluid resuscitation',
   'flame', '#EA580C', array['er', 'admission'], '{}', true, 40),
  ('pediatrics', 'Paediatrics',
   'Growth, feeding and nutritional status',
   'toy_brick', '#0284C7', array['er', 'opd', 'admission'], '{}', true, 50),
  ('trauma', 'Trauma',
   'Injury pattern, scoring and damage control',
   'siren', '#DC2626', array['er', 'admission'], '{}', true, 60),
  ('physiotherapy', 'Physiotherapy',
   'Function, goals and the road back to walking',
   'activity', '#059669', array['opd', 'admission'], '{}', true, 70),
  ('mhpss', 'MHPSS',
   'Psychosocial support, risk and safety planning',
   'heart_handshake', '#6366F1', array['er', 'opd', 'admission'], '{}', true, 80)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 3. The guard
-- ---------------------------------------------------------------------------
create or replace function public.clinical_modules_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'A clinical module is switched off, never deleted: charts and service lines name % by key.', old.key
      using errcode = '23503';
  end if;

  if tg_op = 'UPDATE' then
    if new.key is distinct from old.key then
      raise exception 'A clinical module''s key never changes (% -> %).', old.key, new.key
        using errcode = '23514';
    end if;
    if new.is_built_in is distinct from old.is_built_in then
      raise exception 'Whether % is built-in is not a setting.', old.key
        using errcode = '23514';
    end if;
    new.updated_at := now();
  end if;

  if new.key = 'maternity'
     and not (cardinality(new.genders) > 0
              and new.genders <@ array['female']::public.gender[]) then
    raise exception 'Maternity is for female patients only; its genders may not be widened.'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

drop trigger if exists clinical_modules_guard on public.clinical_modules;
create trigger clinical_modules_guard
  before insert or update or delete on public.clinical_modules
  for each row execute function public.clinical_modules_guard();

-- ---------------------------------------------------------------------------
-- 4. Row level security
--
-- Read by anyone at work; written by whoever configures the facility, as
-- note types and service lines are. A built-in row comes only from a
-- migration (which bypasses RLS): the app may add composed modules only.
-- No delete policy, and the guard refuses one anyway.
-- ---------------------------------------------------------------------------
alter table public.clinical_modules enable row level security;

drop policy if exists clinical_modules_select on public.clinical_modules;
create policy clinical_modules_select on public.clinical_modules
  for select using (public.is_active_user());

drop policy if exists clinical_modules_insert on public.clinical_modules;
create policy clinical_modules_insert on public.clinical_modules
  for insert with check (
    public.has_permission('configure_facility') and not is_built_in
  );

drop policy if exists clinical_modules_update on public.clinical_modules;
create policy clinical_modules_update on public.clinical_modules
  for update using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

grant select, insert, update on public.clinical_modules to authenticated;

-- ---------------------------------------------------------------------------
-- 5. What a composed module is made of
-- ---------------------------------------------------------------------------
alter table public.checkpoint_forms
  add column if not exists clinical_module text
    references public.clinical_modules (key);
comment on column public.checkpoint_forms.clinical_module is
  'The module whose page lists this form, or null. Separate from triggers: '
  'this says where the form is found, triggers say when it falls due.';
create index if not exists checkpoint_forms_clinical_module_idx
  on public.checkpoint_forms (clinical_module)
  where clinical_module is not null;

alter table public.clinical_note_types
  add column if not exists clinical_module text
    references public.clinical_modules (key);
comment on column public.clinical_note_types.clinical_module is
  'The module whose page lists notes of this type, or null.';

-- clinical_plan_templates.clinical_module has existed since 20261012200000,
-- written with the app's Dart name for the module ('stomaClosure') until
-- 7eb9268. Bring any such value to its key, drop one that names nothing,
-- then hold it to the catalogue.
update public.clinical_plan_templates
   set clinical_module = case lower(trim(clinical_module))
                           when 'stomaclosure' then 'stoma_closure'
                           when 'stumprevision' then 'stump_revision'
                           else lower(trim(clinical_module))
                         end
 where clinical_module is not null;
update public.clinical_plan_templates t
   set clinical_module = null
 where clinical_module is not null
   and not exists (select 1 from public.clinical_modules m
                    where m.key = t.clinical_module);

alter table public.clinical_plan_templates
  drop constraint if exists clinical_plan_templates_clinical_module_fkey;
alter table public.clinical_plan_templates
  add constraint clinical_plan_templates_clinical_module_fkey
  foreign key (clinical_module) references public.clinical_modules (key);
comment on column public.clinical_plan_templates.clinical_module is
  'The module whose charts are offered this order set first, or null.';

-- ---------------------------------------------------------------------------
-- 6. The columns that name modules, described as they now are
-- ---------------------------------------------------------------------------
comment on column public.service_lines.capabilities is
  'Keys of clinical_modules every chart on this line shows. Deliberately '
  'unconstrained - an app build may meet a key it does not know and must '
  'keep it, not lose it on the next save.';
comment on column public.encounters.modules is
  'The clinician''s own module set for this chart, as clinical_modules keys. '
  'NULL means follow the service line''s capabilities; a list, the empty one '
  'included, overrides them. Not inherited from parent_encounter_id.';

-- ---------------------------------------------------------------------------
-- 7. Realtime: a renamed or switched-off module shows on every chart at once
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    return;
  end if;
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'clinical_modules'
  ) then
    alter publication supabase_realtime add table public.clinical_modules;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if (select count(*) from public.clinical_modules where is_built_in) <> 8 then
    raise exception 'Expected the 8 built-in clinical modules to be seeded.';
  end if;
end $$;
