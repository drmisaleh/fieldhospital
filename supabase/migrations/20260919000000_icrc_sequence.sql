-- Phase 1e: Server-Side ICRC Sequence Allocation
-- Replaces client-side in-memory scans with row-locked atomic sequences to prevent
-- concurrent registration collisions during surge or multi-station intake.
-- References: docs/mci-mode-design.md §Phase 1e

create table if not exists public.icrc_day_counters (
  day date primary key,
  seq int not null default 0
);

-- Enable RLS
alter table public.icrc_day_counters enable row level security;

-- Active users can view day counters (for diagnostics/previews if needed)
create policy "icrc_day_counters_select" on public.icrc_day_counters
  for select using (public.is_active_user());

-- Atomic row-locked sequence generator
create or replace function public.next_icrc_id(p_day date default current_date)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_seq int;
begin
  insert into public.icrc_day_counters (day, seq)
  values (p_day, 1)
  on conflict (day) do update
    set seq = public.icrc_day_counters.seq + 1
  returning seq into v_seq;

  return to_char(p_day, 'DD.MM.YY') || '.' || lpad(v_seq::text, 3, '0');
end $$;

grant execute on function public.next_icrc_id(date) to authenticated;
