-- updated_at was whatever the client sent, on every clinical table. A
-- tablet with its clock wrong, or a code path that forgot the field, put
-- rows out of order in every "recently updated" view and sync query. The
-- roster tables already stamp it in a trigger; every other public table
-- with an updated_at column now does the same. A trigger a table already
-- has for this is left alone.

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

do $$
declare
  v_table text;
begin
  for v_table in
    select c.table_name
      from information_schema.columns c
      join information_schema.tables t
        on t.table_schema = c.table_schema and t.table_name = c.table_name
     where c.table_schema = 'public'
       and t.table_type = 'BASE TABLE'
       and c.column_name = 'updated_at'
       and c.data_type like 'timestamp%'
       and not exists (
         select 1 from information_schema.triggers tr
          where tr.event_object_schema = 'public'
            and tr.event_object_table = c.table_name
            and tr.event_manipulation = 'UPDATE'
            and (tr.trigger_name like '%updated_at%' or tr.trigger_name like '%\_touch')
       )
     order by c.table_name
  loop
    execute format('drop trigger if exists %I_touch_updated_at on public.%I', v_table, v_table);
    execute format(
      'create trigger %I_touch_updated_at before update on public.%I
         for each row execute function public.touch_updated_at()',
      v_table, v_table);
  end loop;
end $$;
