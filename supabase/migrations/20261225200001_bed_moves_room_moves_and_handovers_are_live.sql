-- Bed moves, ER room moves and ward handovers are sent live.
--
-- The app streams all three (getBedMovesStream, getErRoomMovesStream,
-- getWardHandoversStream), but they were never added to the realtime
-- publication (20261222200004, 20261224200001, 20261224200003): a screen
-- loaded them once and never heard of the next move or handover.
--
-- They are only ever inserted, so the default replica identity is enough
-- for the encounter and ward filters the streams use.
--
-- DATABASE IMPACT
--   publication supabase_realtime  three tables added
--   tables / data / RLS / indexes  none (realtime applies each table's select policy)

do $$
declare
  t text;
begin
  foreach t in array array['bed_moves', 'er_room_moves', 'ward_handovers'] loop
    if not exists (
      select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
