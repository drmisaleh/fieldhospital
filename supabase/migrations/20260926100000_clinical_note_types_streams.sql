-- =============================================================================
-- clinical_note_types joins the Realtime publication
-- =============================================================================
-- 20260923400000_clinical_note_types created the note-type catalogue but never
-- added it to supabase_realtime, while the app subscribes to it with
-- getClinicalNoteTypesStream(). Every start therefore logged
--   RealtimeSubscribeException(status: channelError, ... table: clinical_note_types)
-- and the catalogue never updated live. Same idempotent pattern as
-- 20260923800000_smart_phrases.

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'clinical_note_types'
     ) then
    alter publication supabase_realtime add table public.clinical_note_types;
  end if;
end;
$$;
