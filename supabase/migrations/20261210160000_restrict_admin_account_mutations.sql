begin;

drop policy if exists "Only owners create admin accounts" on public.app_records;
create policy "Only owners create admin accounts"
on public.app_records as restrictive
for insert
to authenticated
with check (
  collection <> 'admins'
  or public.vis_role() = 'owner'
);

drop policy if exists "Only owners delete admin accounts" on public.app_records;
create policy "Only owners delete admin accounts"
on public.app_records as restrictive
for delete
to authenticated
using (
  collection <> 'admins'
  or public.vis_role() = 'owner'
);

commit;
