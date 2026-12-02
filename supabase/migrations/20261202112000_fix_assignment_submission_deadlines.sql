begin;

create or replace function public.vis_assignment_is_open(target_assignment_id text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare assignment_due_date date;
begin
  select nullif(data->>'dueDate', '')::date
  into assignment_due_date
  from public.app_records
  where collection = 'assignments' and id = target_assignment_id;

  return assignment_due_date is not null
    and assignment_due_date >= timezone('UTC', now())::date;
exception
  when invalid_datetime_format or datetime_field_overflow then
    return false;
end;
$$;

revoke all on function public.vis_assignment_is_open(text) from public, anon;
grant execute on function public.vis_assignment_is_open(text) to authenticated, service_role;

create or replace function public.vis_valid_submission(record jsonb)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    record->>'studentId' = auth.uid()::text
    and length(coalesce(record->>'answer', '')) <= 10000
    and length(coalesce(record->>'fileName', '')) <= 200
    and length(coalesce(record->>'filePath', '')) <= 300
    and coalesce(record->>'fileData', '') = ''
    and (
      coalesce(record->>'filePath', '') = ''
      or record->>'filePath' like 'submissions/' || (record->>'assignmentId') || '/' || (record->>'studentId') || '/%'
    )
    and exists (
      select 1
      from public.app_records assignment
      join public.app_records student on student.collection = 'students'
        and student.id = auth.uid()::text
      where assignment.collection = 'assignments'
        and assignment.id = record->>'assignmentId'
        and assignment.data->>'dept' = student.data->>'dept'
        and (assignment.data->>'stage')::numeric = (student.data->>'stage')::numeric
        and assignment.data->>'teacherId' = record->>'teacherId'
        and public.vis_assignment_is_open(assignment.id)
    );
$$;

drop policy if exists "Institute accounts upload private files" on storage.objects;
create policy "Institute accounts upload private files"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'vis-private'
  and (
    (
      name like 'resources/%'
      and (public.vis_is_manager() or (
        public.vis_role() = 'teacher'
        and (
          not exists (
            select 1 from public.app_records
            where collection = 'resources' and id = split_part(name, '/', 2)
          )
          or exists (
            select 1 from public.app_records
            where collection = 'resources' and id = split_part(name, '/', 2)
              and data->>'addedBy' = auth.uid()::text
          )
        )
      ))
      and storage.extension(name) = 'pdf'
      and coalesce(metadata->>'mimetype', '') = 'application/pdf'
      and coalesce((metadata->>'size')::bigint, 0) <= 10485760
    )
    or (
      name like 'submissions/%'
      and public.vis_student_matches_class(
        (select data->>'dept' from public.app_records
          where collection = 'assignments' and id = split_part(name, '/', 2)),
        (select (data->>'stage')::numeric from public.app_records
          where collection = 'assignments' and id = split_part(name, '/', 2))
      )
      and split_part(name, '/', 3) = auth.uid()::text
      and public.vis_assignment_is_open(split_part(name, '/', 2))
      and (metadata->>'size')::bigint <= 2097152
      and coalesce(metadata->>'mimetype', '') in (
        'application/pdf', 'application/msword',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'text/plain', 'image/jpeg', 'image/png'
      )
    )
  )
);

drop policy if exists "Institute accounts update their private files" on storage.objects;
create policy "Institute accounts update their private files"
on storage.objects for update to authenticated
using (
  bucket_id = 'vis-private'
  and (
    public.vis_is_manager()
    or (name like 'resources/%' and public.vis_role() = 'teacher'
      and exists (
        select 1 from public.app_records
        where collection = 'resources' and id = split_part(name, '/', 2)
          and data->>'addedBy' = auth.uid()::text
      ))
    or (name like 'submissions/%'
      and split_part(name, '/', 3) = auth.uid()::text
      and public.vis_submission_access(split_part(name, '/', 2), split_part(name, '/', 3)))
  )
)
with check (
  bucket_id = 'vis-private'
  and (
    (
      name like 'resources/%'
      and (public.vis_is_manager() or (
        public.vis_role() = 'teacher'
        and storage.extension(name) = 'pdf'
        and coalesce(metadata->>'mimetype', '') = 'application/pdf'
        and coalesce((metadata->>'size')::bigint, 0) <= 10485760
        and exists (
          select 1 from public.app_records
          where collection = 'resources' and id = split_part(name, '/', 2)
            and data->>'addedBy' = auth.uid()::text
        )
      ))
    )
    or (
      name like 'submissions/%'
      and split_part(name, '/', 3) = auth.uid()::text
      and public.vis_student_matches_class(
        (select data->>'dept' from public.app_records
          where collection = 'assignments' and id = split_part(name, '/', 2)),
        (select (data->>'stage')::numeric from public.app_records
          where collection = 'assignments' and id = split_part(name, '/', 2))
      )
      and public.vis_assignment_is_open(split_part(name, '/', 2))
      and (metadata->>'size')::bigint <= 2097152
      and coalesce(metadata->>'mimetype', '') in (
        'application/pdf', 'application/msword',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'text/plain', 'image/jpeg', 'image/png'
      )
    )
  )
);

commit;
