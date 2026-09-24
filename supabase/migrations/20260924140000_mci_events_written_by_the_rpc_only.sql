-- mci_events had a write policy of using (true) for every authenticated
-- account, which let anyone insert, rewrite or delete incident events
-- straight through PostgREST and skip the permission check add_mci_event
-- makes. The app only ever reads the table directly; every write goes
-- through the RPC, which is security definer. So, as for mci_incidents,
-- the table takes no client writes at all.
drop policy if exists mci_events_write on public.mci_events;
