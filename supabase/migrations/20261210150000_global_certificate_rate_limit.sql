begin;

create table if not exists public.vis_certificate_lookup_limits (
  bucket_hash text primary key check (bucket_hash ~ '^[0-9a-f]{64}$'),
  window_started_at timestamptz not null,
  attempt_count integer not null check (attempt_count between 1 and 601)
);

do $$
begin
  if exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'vis_certificate_lookup_limits'
      and column_name = 'client_hash'
  ) and not exists (
    select 1
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'vis_certificate_lookup_limits'
      and column_name = 'bucket_hash'
  ) then
    alter table public.vis_certificate_lookup_limits
      rename column client_hash to bucket_hash;
  end if;
end;
$$;

alter table public.vis_certificate_lookup_limits
  drop constraint if exists vis_certificate_lookup_limits_attempt_count_check;
alter table public.vis_certificate_lookup_limits
  add constraint vis_certificate_lookup_limits_attempt_count_check
  check (attempt_count between 1 and 601);

create index if not exists vis_certificate_lookup_limits_window_idx
on public.vis_certificate_lookup_limits (window_started_at);

alter table public.vis_certificate_lookup_limits enable row level security;
revoke all on table public.vis_certificate_lookup_limits from public, anon, authenticated, service_role;

create or replace function public.vis_reserve_certificate_lookup()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_now timestamptz := clock_timestamp();
  v_attempt_count integer;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Not authorized';
  end if;

  insert into public.vis_certificate_lookup_limits as limits
    (bucket_hash, window_started_at, attempt_count)
  values (repeat('0', 64), v_now, 1)
  on conflict (bucket_hash) do update
  set window_started_at = case
        when limits.window_started_at <= v_now - interval '1 minute' then v_now
        else limits.window_started_at
      end,
      attempt_count = case
        when limits.window_started_at <= v_now - interval '1 minute' then 1
        else least(limits.attempt_count + 1, 601)
      end
  returning attempt_count into v_attempt_count;

  delete from public.vis_certificate_lookup_limits
  where window_started_at < v_now - interval '1 day';

  return v_attempt_count <= 600;
end;
$$;

create or replace function public.vis_reserve_certificate_lookup(target_client text)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select public.vis_reserve_certificate_lookup();
$$;

revoke all on function public.vis_reserve_certificate_lookup() from public, anon, authenticated;
revoke all on function public.vis_reserve_certificate_lookup(text) from public, anon, authenticated;
grant execute on function public.vis_reserve_certificate_lookup() to service_role;
grant execute on function public.vis_reserve_certificate_lookup(text) to service_role;

commit;
