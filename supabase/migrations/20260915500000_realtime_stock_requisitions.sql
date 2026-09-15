-- Migration: 20260915500000_realtime_stock_requisitions.sql
-- Description: Enable Supabase Realtime (postgres_changes) and full replica identity
-- on stock_requisitions, stock_requisition_lines, and stock_locations so the
-- Pharmacy Portal and Ward Stock cards receive live updates without requiring a page reload.

alter table public.stock_requisitions replica identity full;
alter table public.stock_requisition_lines replica identity full;

do $$
declare
  t text;
begin
  foreach t in array array['stock_requisitions', 'stock_requisition_lines', 'stock_locations'] loop
    if not exists (
      select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
exception when undefined_object then
  raise notice 'No supabase_realtime publication found; skipping realtime publication addition.';
end $$;
