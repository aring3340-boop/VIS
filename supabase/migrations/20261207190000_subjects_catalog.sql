begin;

create policy "Managers create subjects"
on public.app_records for insert to authenticated
with check (collection = 'subjects' and public.vis_is_manager());

create or replace function public.vis_restore_backup(backup_data jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  collection_name text;
  valid_collections text[] := array[
    'programs','posts','events','gallery','students','messages','certificates',
    'notifications','admins','accessRequests','schedule','assignments','materials',
    'submissions','instructors','resources','examResults','publicTimetable','subjects'
  ];
  item jsonb;
begin
  if auth.role() <> 'service_role' then
    raise exception 'Service role required.';
  end if;
  if backup_data->>'format' is distinct from 'VIS_APPLICATION_BACKUP'
    or backup_data->>'schemaVersion' is distinct from '1'
    or jsonb_typeof(backup_data->'data') is distinct from 'object'
    or jsonb_typeof(backup_data->'data'->'settings') is distinct from 'object' then
    raise exception 'Invalid backup.';
  end if;
  foreach collection_name in array valid_collections loop
    if jsonb_typeof(backup_data->'data'->collection_name) is distinct from 'array'
      and not (collection_name = 'subjects' and backup_data->'data'->'subjects' is null) then
      raise exception 'Invalid backup collection: %', collection_name;
    end if;
    for item in select value from jsonb_array_elements(coalesce(backup_data->'data'->collection_name, '[]'::jsonb)) loop
      if jsonb_typeof(item) <> 'object' or coalesce(item->>'id','') = ''
        or length(item->>'id') > 150 or position('/' in (item->>'id')) > 0 then
        raise exception 'Invalid record in %.', collection_name;
      end if;
    end loop;
  end loop;
  foreach collection_name in array valid_collections loop
    delete from public.app_records where collection = collection_name;
    insert into public.app_records(collection, id, data)
    select collection_name, item->>'id',
      case
        when collection_name = 'students' then item - 'feeTotal' - 'branchId'
        when collection_name in ('schedule', 'publicTimetable') then item - 'branchId'
        when collection_name = 'posts' then item - 'storyRole_en' - 'storyRole_ku'
        else item
      end
    from jsonb_array_elements(coalesce(backup_data->'data'->collection_name, '[]'::jsonb)) as records(item)
    where collection_name <> 'posts' or coalesce(item->>'type', '') <> 'alumni';
  end loop;
  insert into public.app_records(collection, id, data)
  values ('settings', 'main', backup_data->'data'->'settings' - 'employerPartners' - 'publicResources')
  on conflict (collection, id) do update
    set data = excluded.data, updated_at = now();
end;
$$;

commit;
