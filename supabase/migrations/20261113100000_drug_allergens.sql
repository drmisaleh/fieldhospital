-- =============================================================================
-- A drug's ingredients are tagged on the drug; a product adds its own
-- =============================================================================
-- drug_product_allergens (20260927200000) tags each formulary product with
-- the allergens it contains, so Paracetamol 500 mg tablet and Paracetamol
-- 1 g/100 mL infusion were each tagged paracetamol, and a third form added
-- later started with no tags at all. What a medicine is made of belongs to
-- the drug (20261112100000); what one form adds - an excipient, a latex
-- stopper, a sulfite preservative - belongs to that form.
--
--   - drug_allergens: the drug's allergens, every form of it containing
--     them. Read by any active user, written with configure_facility,
--     through set_drug_allergens, which records the change on the drug's
--     audit trail.
--   - drug_product_allergens keeps a product's own additions only.
--     set_drug_allergens and set_drug_product_allergens both leave a
--     product's set without what its drug already has.
--   - drug_allergen_codes(), which allergy_conflicts() and so every order's
--     server-side check reads, is the drug's tags and the product's
--     together, and still falls back to the names when neither has any.
--
-- The backfill tags each drug with the allergens every one of its products
-- has, and takes those off the products: the union a check sees is the same
-- before and after.
--
-- DATABASE IMPACT
--   drug_allergens             new table, RLS, realtime
--   drug_product_allergens     rows now covered by the drug deleted (moved)
--   set_drug_allergens         new definer RPC, authenticated only
--   set_drug_product_allergens replaced: drops what the drug already has
--   drug_allergen_codes        replaced: drug tags + product tags
--   breaking                   an older client reads only product tags, so
--                              until it reloads its own prescribing check
--                              falls back to matching names; the server's
--                              check on every order sees both

create table if not exists public.drug_allergens (
  drug_id        uuid not null references public.drugs (id) on delete cascade,
  allergen_code  text not null references public.allergens (code),
  created_at     timestamptz not null default now(),
  created_by     uuid default auth.uid(),
  primary key (drug_id, allergen_code)
);

comment on table public.drug_allergens is
  'What a drug contains, as allergens: every form of it contains these. A product''s own additions are drug_product_allergens.';

alter table public.drug_allergens enable row level security;

drop policy if exists drug_allergens_select on public.drug_allergens;
create policy drug_allergens_select on public.drug_allergens
  for select using (public.is_active_user());

drop policy if exists drug_allergens_write on public.drug_allergens;
create policy drug_allergens_write on public.drug_allergens for all
  using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

alter table public.drug_allergens replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'drug_allergens'
  ) then
    alter publication supabase_realtime add table public.drug_allergens;
  end if;
exception when undefined_object then
  raise notice 'No supabase_realtime publication; drug_allergens is not streamed.';
end $$;

-- ---------------------------------------------------------------------------
-- Backfill: what every form of a drug has is the drug's.
-- ---------------------------------------------------------------------------
insert into public.drug_allergens (drug_id, allergen_code)
select p.drug_id, a.allergen_code
  from public.drug_products p
  join public.drug_product_allergens a on a.drug_product_id = p.id
 group by p.drug_id, a.allergen_code
having count(distinct p.id) = (select count(*) from public.drug_products q where q.drug_id = p.drug_id)
on conflict do nothing;

delete from public.drug_product_allergens dpa
 using public.drug_products p, public.drug_allergens da
 where p.id = dpa.drug_product_id
   and da.drug_id = p.drug_id
   and da.allergen_code = dpa.allergen_code;

-- ---------------------------------------------------------------------------
-- What a check reads: the drug's tags and the product's, else the names.
-- ---------------------------------------------------------------------------
create or replace function public.drug_allergen_codes(p_drug_product_id uuid, p_names text[])
returns text[]
language plpgsql stable set search_path = public as $$
declare
  v_codes text[];
begin
  if p_drug_product_id is not null then
    select array_agg(distinct c order by c) into v_codes
      from (
        select dpa.allergen_code c
          from public.drug_product_allergens dpa
         where dpa.drug_product_id = p_drug_product_id
        union
        select da.allergen_code
          from public.drug_products p
          join public.drug_allergens da on da.drug_id = p.drug_id
         where p.id = p_drug_product_id
      ) tags;
    if cardinality(v_codes) > 0 then
      return v_codes;
    end if;
  end if;
  select coalesce(array_agg(distinct c), '{}') into v_codes
    from unnest(coalesce(p_names, '{}')) n, unnest(public.allergen_codes_in(n)) c;
  return v_codes;
end;
$$;

-- ---------------------------------------------------------------------------
-- Tagging a drug: the whole set at once, on the drug's audit trail.
-- ---------------------------------------------------------------------------
create or replace function public.set_drug_allergens(
  p_drug_id uuid,
  p_codes text[]
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_before text[];
  v_after  text[];
  v_unknown text;
begin
  if not public.has_permission('configure_facility') then
    raise exception 'Only someone who configures the facility can change a drug''s allergens.'
      using errcode = '42501';
  end if;
  if not exists (select 1 from public.drugs where id = p_drug_id) then
    raise exception 'No drug %.', p_drug_id using errcode = 'P0002';
  end if;

  select c into v_unknown
    from unnest(coalesce(p_codes, '{}')) c
   where not exists (select 1 from public.allergens a where a.code = c)
   limit 1;
  if v_unknown is not null then
    raise exception 'Unknown allergen %.', v_unknown using errcode = '22023';
  end if;

  select coalesce(array_agg(allergen_code order by allergen_code), '{}') into v_before
    from public.drug_allergens where drug_id = p_drug_id;
  select coalesce(array_agg(distinct c order by c), '{}') into v_after
    from unnest(coalesce(p_codes, '{}')) c;

  if v_before = v_after then
    return;
  end if;

  delete from public.drug_allergens
   where drug_id = p_drug_id
     and allergen_code <> all (v_after);
  insert into public.drug_allergens (drug_id, allergen_code)
  select p_drug_id, c from unnest(v_after) c
  on conflict do nothing;

  -- What the drug now has, its forms need not repeat.
  delete from public.drug_product_allergens dpa
   using public.drug_products p
   where p.id = dpa.drug_product_id
     and p.drug_id = p_drug_id
     and dpa.allergen_code = any (v_after);

  update public.drugs
     set history = jsonb_build_array(jsonb_build_object(
           'eventId', gen_random_uuid()::text,
           'timestamp', now(),
           'userId', coalesce(auth.uid()::text, ''),
           'userName', coalesce((select name from public.profiles where id = auth.uid()), ''),
           'action', 'allergens',
           'reason', 'Allergen tags changed',
           'changes', jsonb_build_object(
             'allergens', jsonb_build_object('from', to_jsonb(v_before), 'to', to_jsonb(v_after)))))
   where id = p_drug_id;
end;
$$;

comment on function public.set_drug_allergens(uuid, text[]) is
  'Replaces a drug''s allergen tags, takes them off its forms'' own tags, and records the change on the drug.';

revoke all on function public.set_drug_allergens(uuid, text[]) from public, anon;
grant execute on function public.set_drug_allergens(uuid, text[]) to authenticated;

-- ---------------------------------------------------------------------------
-- Tagging a product: its own additions, without what its drug has.
-- ---------------------------------------------------------------------------
create or replace function public.set_drug_product_allergens(
  p_drug_product_id uuid,
  p_codes text[]
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_before text[];
  v_after  text[];
  v_unknown text;
begin
  if not public.has_permission('configure_facility') then
    raise exception 'Only someone who configures the facility can change a product''s allergens.'
      using errcode = '42501';
  end if;
  if not exists (select 1 from public.drug_products where id = p_drug_product_id) then
    raise exception 'No formulary product %.', p_drug_product_id using errcode = 'P0002';
  end if;

  select c into v_unknown
    from unnest(coalesce(p_codes, '{}')) c
   where not exists (select 1 from public.allergens a where a.code = c)
   limit 1;
  if v_unknown is not null then
    raise exception 'Unknown allergen %.', v_unknown using errcode = '22023';
  end if;

  select coalesce(array_agg(allergen_code order by allergen_code), '{}') into v_before
    from public.drug_product_allergens where drug_product_id = p_drug_product_id;
  -- An older client sends the drug's tags with the product's; they stay
  -- on the drug.
  select coalesce(array_agg(distinct c order by c), '{}') into v_after
    from unnest(coalesce(p_codes, '{}')) c
   where not exists (
     select 1 from public.drug_products p
       join public.drug_allergens da on da.drug_id = p.drug_id
      where p.id = p_drug_product_id and da.allergen_code = c);

  if v_before = v_after then
    return;
  end if;

  delete from public.drug_product_allergens
   where drug_product_id = p_drug_product_id
     and allergen_code <> all (v_after);
  insert into public.drug_product_allergens (drug_product_id, allergen_code)
  select p_drug_product_id, c from unnest(v_after) c
  on conflict do nothing;

  update public.drug_products
     set history = jsonb_build_array(jsonb_build_object(
           'eventId', gen_random_uuid()::text,
           'timestamp', now(),
           'userId', coalesce(auth.uid()::text, ''),
           'userName', coalesce((select name from public.profiles where id = auth.uid()), ''),
           'action', 'allergens',
           'reason', 'Allergen tags changed',
           'changes', jsonb_build_object(
             'allergens', jsonb_build_object('from', to_jsonb(v_before), 'to', to_jsonb(v_after)))))
   where id = p_drug_product_id;
end;
$$;

revoke all on function public.set_drug_product_allergens(uuid, text[]) from public, anon;
grant execute on function public.set_drug_product_allergens(uuid, text[]) to authenticated;
