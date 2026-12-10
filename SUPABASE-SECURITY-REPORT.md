# Supabase Security Report

**Review date:** 2026-12-10

**Scope:** Repository migrations, Supabase Edge Functions, browser Supabase integration, and the official Supabase Production Security Checklist.

## Executive summary

The repository defines RLS for its application tables and uses role- and ownership-based policies for student records, submissions, exam results, administrative actions, and private storage. No service-role key is present in browser code; Edge Functions read it from server-side environment configuration.

The review found that anonymous users could enumerate all certificate records. The repository now includes an ordered migration sequence that removes anonymous certificate reads while preserving student, assigned-teacher, and manager access, and enforces a database-backed global limit of 600 valid-format verification attempts per minute without trusting client IP forwarding headers. Newly issued codes use cryptographic randomness. These migrations and the Edge Function have **not** been applied or deployed. Existing six-character codes remain supported and retain their lower entropy until staff reissue them.

The repository review also found that the broad manager update policy lets an admin change their own `admins` record to the `owner` role, and that admins could delete administrator records through a separate broad delete policy. New restrictive owner-only policies cover administrator inserts, updates, and deletes. The Supabase deployment workflow is now manual-only and applies reviewed migrations before deploying functions. The repository review did not have read access to the live Supabase project. Live schema exposure, deployed policies, Auth settings, Storage state, Realtime publication, SSL/network restrictions, Security Advisor results, and organization security settings are therefore **not verified**. No SQL was executed, no migration was applied, and no records were read or changed.

## Findings

| # | Severity | File | Lines | Finding | Confidence |
|---|----------|------|-------|---------|------------|
| 1 | 🟠 HIGH | `supabase/migrations/20261120100000_multi_teacher_student_assignments.sql`; `supabase/migrations/20261011000000_initial_schema.sql`; `supabase/migrations/20261210140000_guard_admin_role_updates.sql`; `supabase/migrations/20261210160000_restrict_admin_account_mutations.sql` | 112-135; 321-356; 1-15; 1-20 | Broad manager update/delete policies let admins change roles and delete owner records. Restrictive owner-only insert/update/delete policies are authored locally but remain unapplied. | 9/10 |
| 2 | 🟡 MEDIUM | `supabase/migrations/20261011000000_initial_schema.sql`; `js/db.js`; `js/verify.js`; `js/admin.js`; `supabase/migrations/20261210130000_secure_certificate_verification.sql` | 262-268; 210; 6-15; 579-582; 3-37 | Anonymous clients could enumerate certificates and student identifiers/names. A replacement verifier and restrictive migration are authored in the repository; production remains exposed until deployed. | 9/10 |
| 3 | 🟡 MEDIUM | `.github/workflows/deploy-supabase.yml` | 4-48 | Previously, pushes deployed Edge Functions while migrations were skipped unless manually opted in. The workflow is now manual-only, requires explicit migration approval, and applies migrations before functions; this local change is not deployed. | 10/10 |
| 4 | ⚪ LOW | `supabase/migrations/20261210150000_global_certificate_rate_limit.sql`; `supabase/functions/verify-certificate/index.ts` | 1-79; 1-79 | A project-wide cap of 600 valid-format lookups per one-minute window avoids spoofable IP headers, but a burst can temporarily rate-limit all visitors. | 10/10 |
| 5 | 🟡 MEDIUM | `js/admin.js`; `supabase/functions/send-student-password-reset/index.ts` | 483, 1142-1143; 3-7, 22-23 | Password-reset redirects were caller-supplied. The Edge Function now enforces an exact allowlist; deployed Auth URL settings remain unverified. | 7/10 |

Finding 2 was configuration-dependent and not a confirmed open-redirect exploit. The source now constrains the redirect independently of the Supabase Auth URL allowlist.

## Proposed SQL changes — not applied

Review and apply these migrations in timestamp order. None has been applied by this review:

- `20261210130000_secure_certificate_verification.sql` removes anonymous certificate reads, retains public reads for unrelated public collections, and scopes authenticated certificate reads.
- `20261210140000_guard_admin_role_updates.sql` restricts updates to `admins` rows to owners.
- `20261210150000_global_certificate_rate_limit.sql` upgrades the initial per-client limiter to one database-enforced global bucket, capped at 600 attempts per one-minute window.
- `20261210160000_restrict_admin_account_mutations.sql` restricts administrator inserts and deletes to owners, preventing future permissive policies from bypassing the boundary.

The certificate migration creates the rate-limit table and a service-role-only RPC; the global-limit migration upgrades that RPC and retains a service-role-only compatibility wrapper for an already-deployed function version. The final limiter does not read or trust `x-forwarded-for`.

The admin-role migration uses a restrictive policy so the existing permissive manager policy cannot authorize non-owner updates to `admins` records:

```sql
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
```

The final administrator insert/delete protections are in the later migration:

```sql
begin;

create policy "Only owners create admin accounts"
on public.app_records as restrictive
for insert to authenticated
with check (collection <> 'admins' or public.vis_role() = 'owner');

create policy "Only owners delete admin accounts"
on public.app_records as restrictive
for delete to authenticated
using (collection <> 'admins' or public.vis_role() = 'owner');

commit;
```

The certificate migration also contains the following RLS changes:

```sql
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

commit;
```

This narrows anonymous reads and scopes authenticated certificate reads. Managers retain access through the existing manager policy. Do not apply these migrations until the reviewed release is ready. Applying the certificate-read restriction before deploying the verifier temporarily disables public certificate verification. The migrations do not delete production records or broaden existing permissions.

The `verify-certificate` Edge Function looks up one exact code and returns only the student name, program, issue date, and submitted code. New codes use 128 bits from the browser cryptographic random generator. Every well-formed lookup consumes the global database counter; RPC errors fail closed with an error response before any certificate query. The code and migrations are **not deployed/applied**.

### Read-only live verification queries

These are inspection queries, not migrations. Run them only in the Supabase SQL Editor after confirming the correct project. Check every schema exposed by the project's PostgREST `db_schemas` setting, not only `public`.

```sql
select
  n.nspname as schema_name,
  c.relname as table_name,
  c.relrowsecurity as rls_enabled,
  has_table_privilege('anon', c.oid, 'SELECT') as anon_select_granted,
  has_table_privilege('authenticated', c.oid, 'SELECT') as authenticated_select_granted
from pg_class c
join pg_namespace n on n.oid = c.relnamespace
where c.relkind in ('r', 'p')
  and n.nspname = 'public'
order by n.nspname, c.relname;
```

```sql
select
  p.schemaname,
  p.tablename,
  c.relrowsecurity as rls_enabled
from pg_publication_tables p
join pg_namespace n on n.nspname = p.schemaname
join pg_class c on c.relnamespace = n.oid and c.relname = p.tablename
where p.pubname = 'supabase_realtime'
order by p.schemaname, p.tablename;
```

## Repository review by area

### RLS and public database access

- `public.app_records` has RLS enabled. The browser has anon/authenticated table grants, but RLS policies constrain rows and operations.
- The original public-read policy included `certificates`, exposing student IDs and names; the new certificate migration removes that collection from anonymous reads but remains unapplied. See Finding 2.
- Anonymous inserts are limited to contact-form `messages` with field-length checks. No anonymous update/delete policy was found.
- Authenticated user policies scope student records to the student, assigned/shared teachers, or managers. Submission reads/writes check student identity and assignment access; exam-result reads are student-scoped. The prepared certificate policy preserves student-own, assigned-teacher, and manager reads.
- `vis_ai_usage` and `vis_notification_deliveries` have RLS enabled and are granted to `service_role`, not anon/authenticated.
- Signup-related tables were created in an earlier migration and later removed by a subsequent migration. Confirm the deployed schema reflects that removal.
- Repository policies do not prove the live database has exactly these tables or policy definitions.

### Administrator and authentication permissions

- Manager roles are resolved from `app_records.admins`; account creation and backup restore perform server-side role checks.
- The broad manager update policy also matched `admins` records, permitting admin self-promotion to owner. The new restrictive owner-only update policy addresses this in source, but remains unapplied. Test it with a non-owner admin account after deployment.
- Only the owner can create administrator records. Privileged bootstrap, restore, and quota RPCs are restricted to `service_role`; helper RPCs are granted to authenticated users.
- Student and staff sign-in use Supabase Auth and then verify the matching application record. Password updates require an authenticated recovery/change session.
- The repository does not establish live settings for email confirmation, password rules, leaked-password protection, MFA, session lifetime, Auth rate limits, test phone numbers, SMTP, or sign-up availability.

### Storage

- `vis-gallery` is intentionally public for published gallery assets; writes/deletes are manager-restricted and constrained by file type and size.
- `vis-private` is configured non-public. Policies restrict resources, submissions, and exam-result access by role, student identity, assignment/class, file path, MIME type, and size.
- Live bucket visibility, extra policies, limits, and signed-URL settings still require dashboard verification.

### Database functions and RPC permissions

- Migration grants revoke public/anon/authenticated execution from privileged RPCs and grant them to `service_role`.
- `vis_assignment_is_open` is granted to authenticated and service roles; its result is limited to whether an assignment is open.
- No migration-backed privileged RPC lacking an explicit role/grant boundary was found. Verify live grants and Security Advisor output.

### Service-role credentials

- The frontend uses the public publishable/anon key. The service-role key is referenced only as `SUPABASE_SERVICE_ROLE_KEY` in Edge Function server environment setup.
- No service-role key value was found in the repository source reviewed. Never place the service-role key in `js/supabase-config.js`, static files, or GitHub Actions artifacts.
- Live Edge Function secrets and historical content outside the reviewed repository are not verifiable here.

### Realtime

- No client `.channel()`/`.subscribe()` use or Realtime publication migration was found in the repository.
- Live `supabase_realtime` publication membership and any dashboard-created subscriptions are unknown. Keep sensitive tables out of the publication unless needed, and verify RLS for each replicated table. RLS does not filter Postgres Changes `DELETE` events; use Realtime Broadcast Authorization if sensitive change notifications are required.

### Password reset and account recovery

- The reset Edge Function restricts callers to owner/admin/teacher and validates a teacher's access to the target student before generating a recovery link.
- The Edge Function now accepts only exact production and local recovery redirect URLs. Configure the Supabase Auth URL allowlist to match; live settings remain unverified.
- Email provider configuration, confirmation/recovery template, OTP length/expiry, and recovery-link policy are live settings and could not be checked.

## Recommended Supabase dashboard configuration

Following the [Supabase Production Security Checklist](https://supabase.com/docs/guides/security/production-checklist):

1. **Database > Tables / Policies:** confirm every table in every PostgREST-exposed schema has RLS and intended policies. Run Security Advisor. Review and apply the four prepared migrations in timestamp order as a coordinated release, then verify a non-owner admin cannot change account roles or insert/delete administrator records, and confirm anonymous clients cannot read certificate rows. Confirm owner, student, teacher, and manager access still works.
2. **Database > Publications:** verify the actual `supabase_realtime` table list. Enable RLS on every sensitive replicated table; remove unneeded tables.
3. **Database > Settings:** enable SSL enforcement and network restrictions appropriate to the deployment. Validate that restrictions do not block Supabase Auth, Edge Functions, or required app clients.
4. **Authentication > Sign In / Providers:** enable email confirmations where appropriate; remove test phone numbers; set OTP/recovery expiry to 3600 seconds or less; enable MFA for higher-risk accounts; configure trusted custom SMTP.
5. **Authentication > URL Configuration:** set the production Site URL and allow only the exact production and required local recovery redirects listed in `README.md`. Do not use broad wildcards.
6. **Organization > Team / Security:** protect Supabase and GitHub administrator accounts with MFA/2FA, enable organization MFA enforcement when available, and maintain at least two organization owners.
7. **Edge Functions > Secrets:** verify provider and service-role credentials exist only as server-side secrets. Configure `RESEND_API_KEY`, `EMAIL_FROM`, and `VIS_NOTIFICATION_WEBHOOK_SECRET` as required by the deployed functions. Keep `VIS_OWNER_SETUP_SECRET` high-entropy and remove it after bootstrap. Supabase provides the URL and service-role key to Edge Functions; do not copy them into the frontend or workflow files.
8. **Operational review:** inspect Security Advisor and Auth/database rate limits. The certificate verifier uses a 600-request global one-minute window; monitor legitimate traffic and abuse after deployment. Review signup, recovery, contact, and certificate-verification abuse controls before production use.

## Checklist result and limitations

| Checklist area | Repository evidence | Live status |
|---|---|---|
| RLS on application tables | Policies present; restrictive certificate migration prepared but not applied | Cannot verify deployed schema/policies |
| Student record isolation | Student/submission/exam-result ownership checks present | Cannot run live cross-account tests |
| Administrator permissions | Role checks and proposed restrictive `admins` insert/update/delete policies present | Migrations unapplied; cannot verify deployed roles |
| Storage buckets | Public gallery and private bucket policies present | Cannot verify live buckets/policies |
| RPC permissions | Explicit grants/revokes in migrations | Cannot verify live grants |
| Public access and service-role key | Publishable key is public; no service-role value in reviewed source | Cannot inspect live project secrets |
| Realtime | No repository subscription/publication code found | Cannot inspect live publication |
| Auth/recovery | Role checks present; recovery redirect allowlist enforced in function source | Auth dashboard settings unknown |
| SSL, network, organization MFA | Not represented by repository configuration | Dashboard/organization access required |

## Validation performed

- `node --test supabase/tests/verify-certificate.test.mjs` passed (2 tests).
- `node --check` passed for all 14 browser JavaScript files.
- `git diff --check` passed.
- `supabase/tests/security_rls.psql` covers anonymous/student/teacher isolation, admin self-promotion and account CRUD, owner account management, RPC grants, and rate-limit boundaries. It was not run because `psql` and a disposable local Supabase database are unavailable.
- Deno, the Supabase CLI, and `psql` are not installed, so Edge Function type-checking and a migration dry run could not be performed.
- No YAML validator is installed; the manual-only Supabase workflow was reviewed but not machine-validated.
- No live Supabase project access was provided. No live rows, student data, or secret values were queried, and no SQL was executed or migration applied.

The backend workflow requires `SUPABASE_ACCESS_TOKEN` and `SUPABASE_DB_PASSWORD` as GitHub Actions secrets and explicit manual dispatch with migrations enabled. No workflow was run. No deployed schema, function, secret, or dashboard setting was changed.
