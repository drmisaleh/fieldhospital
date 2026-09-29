-- =============================================================================
-- dictionary_words: the words a clinician, or the hospital, adds to
-- spellcheck
-- =============================================================================
-- Phase 3 of the note composer's spellcheck. The bundled word lists and the
-- app's own catalogs (lib/data/services/lexicon/) know most of what a note
-- holds; this is for the rest: a local drug brand, a place name, a
-- surgeon's eponym.
--
--   personal  added by one clinician ("Add to my dictionary"), seen only by
--             them
--   shared    known to everyone, added or promoted by whoever configures
--             the facility
--
-- A personal word may be anything a clinician writes, a patient's surname
-- included, so nobody else reads another's list. popular_personal_words()
-- lets an administrator see which words several people have each added,
-- by count, never by who, and only once at least two have.
--
-- The word's shape is the Dart normaliser's, DictionaryWord.normalize in
-- lib/data/models/dictionary_word.dart; test/dictionary_words_test.dart
-- reads both.

create table if not exists public.dictionary_words (
  id uuid primary key default gen_random_uuid(),
  word text not null,
  normalized text generated always as (lower(word)) stored,
  scope text not null default 'personal',
  created_by uuid default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint dictionary_words_word_shape check (
    char_length(word) between 1 and 64
    and word ~ '^[A-Za-z]+(''[A-Za-z]+)*$'
  ),
  constraint dictionary_words_scope check (scope in ('personal', 'shared'))
);

comment on table public.dictionary_words is
  'Words added to the note composer''s spellcheck: a clinician''s own (personal) or the hospital''s (shared).';

-- A clinician adds a word once; the hospital knows a word once.
create unique index if not exists dictionary_words_personal_unique
  on public.dictionary_words (created_by, normalized)
  where scope = 'personal';

create unique index if not exists dictionary_words_shared_unique
  on public.dictionary_words (normalized)
  where scope = 'shared';

alter table public.dictionary_words enable row level security;

drop policy if exists dictionary_words_select on public.dictionary_words;
create policy dictionary_words_select on public.dictionary_words
  for select to authenticated
  using (
    (scope = 'shared' and public.is_active_user())
    or (scope = 'personal' and created_by = auth.uid())
  );

drop policy if exists dictionary_words_insert on public.dictionary_words;
create policy dictionary_words_insert on public.dictionary_words
  for insert to authenticated
  with check (
    (scope = 'personal' and created_by = auth.uid())
    or (scope = 'shared' and public.has_permission('configure_facility'))
  );

-- No update policy: a word is added or removed, never edited into another.
drop policy if exists dictionary_words_delete on public.dictionary_words;
create policy dictionary_words_delete on public.dictionary_words
  for delete to authenticated
  using (
    (scope = 'personal' and created_by = auth.uid())
    or (scope = 'shared' and public.has_permission('configure_facility'))
  );

-- -----------------------------------------------------------------------------
-- popular_personal_words(): what to consider promoting
-- -----------------------------------------------------------------------------
-- Words at least [min_users] clinicians (never fewer than two) have each
-- added to their own list and the hospital does not know yet, most added
-- first. Security definer so it can count across everyone's lists; it
-- returns nothing to anyone who cannot configure the facility.
create or replace function public.popular_personal_words(min_users int default 2)
returns table (word text, users bigint)
language sql stable security definer set search_path = public as $$
  select min(d.word) as word, count(distinct d.created_by) as users
    from public.dictionary_words d
   where d.scope = 'personal'
     and public.has_permission('configure_facility')
     and not exists (
       select 1 from public.dictionary_words s
        where s.scope = 'shared' and s.normalized = d.normalized
     )
   group by d.normalized
  having count(distinct d.created_by) >= greatest(coalesce(min_users, 2), 2)
   order by count(distinct d.created_by) desc, min(d.word);
$$;

revoke all on function public.popular_personal_words(int) from public;
grant execute on function public.popular_personal_words(int) to authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'dictionary_words'
     ) then
    alter publication supabase_realtime add table public.dictionary_words;
  end if;
end;
$$;

notify pgrst, 'reload schema';
