begin;

drop policy if exists "Only owners update admin accounts" on public.app_records;
create policy "Only owners update admin accounts"
on public.app_records as restrictive
for update
to authenticated
using (
  collection <> 'admins'
  or public.vis_role() = 'owner'
)
with check (
  collection <> 'admins'
  or public.vis_role() = 'owner'
);

commit;
