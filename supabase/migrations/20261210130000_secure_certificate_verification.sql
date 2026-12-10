begin;

drop policy if exists "Public records can be read" on public.app_records;
create policy "Public records can be read"
on public.app_records
for select
to anon, authenticated
using (
  collection in (
    'programs',
    'posts',
    'events',
    'gallery',
    'notifications',
    'instructors',
    'publicTimetable',
    'settings'
  )
);

drop policy if exists "Students and assigned teachers read certificates" on public.app_records;
create policy "Students and assigned teachers read certificates"
on public.app_records
for select
to authenticated
using (
  collection = 'certificates'
  and (
    data->>'studentId' = auth.uid()::text
    or (
      public.vis_role() = 'teacher'
      and public.vis_teacher_owns_student(data->>'studentId')
    )
  )
);

create table public.vis_certificate_lookup_limits (
  client_hash text primary key check (client_hash ~ '^[0-9a-f]{64}$'),
  window_started_at timestamptz not null,
  attempt_count integer not null check (attempt_count between 1 and 21)
);

create index vis_certificate_lookup_limits_window_idx
on public.vis_certificate_lookup_limits (window_started_at);

alter table public.vis_certificate_lookup_limits enable row level security;
revoke all on table public.vis_certificate_lookup_limits from public, anon, authenticated, service_role;

create or replace function public.vis_reserve_certificate_lookup(target_client text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_attempt_count integer;
begin
  if auth.role() is distinct from 'service_role'
    or target_client !~ '^[0-9a-f]{64}$' then
    raise exception 'Not authorized';
  end if;

  insert into public.vis_certificate_lookup_limits as limits
    (client_hash, window_started_at, attempt_count)
  values (target_client, v_now, 1)
  on conflict (client_hash) do update
  set window_started_at = case
        when limits.window_started_at <= v_now - interval '1 minute' then v_now
        else limits.window_started_at
      end,
      attempt_count = case
        when limits.window_started_at <= v_now - interval '1 minute' then 1
        else least(limits.attempt_count + 1, 21)
      end
  returning attempt_count into v_attempt_count;

  delete from public.vis_certificate_lookup_limits
  where window_started_at < v_now - interval '1 day';

  return v_attempt_count <= 20;
end;
$$;

revoke all on function public.vis_reserve_certificate_lookup(text) from public, anon, authenticated;
grant execute on function public.vis_reserve_certificate_lookup(text) to service_role;

commit;
