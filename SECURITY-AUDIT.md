# VIS Security Audit

## Scope and method

Final repository review on 2026-12-10 covered changed source files, browser authentication/data code, Supabase Edge Functions, database migrations and RLS policies, deployment workflows, dependency declarations, and repository history for credentials. No production data or real student accounts were used, and no deployment or database migration was performed.

## Findings

| # | Severity | File | Lines | Vulnerability | Confidence |
|---|----------|------|-------|---------------|------------|
| 1 | 🟠 HIGH | `supabase/migrations/20261120100000_multi_teacher_student_assignments.sql`; `supabase/migrations/20261011000000_initial_schema.sql`; `supabase/migrations/20261210140000_guard_admin_role_updates.sql`; `supabase/migrations/20261210160000_restrict_admin_account_mutations.sql` | 112-135; 321-356; 1-15; 1-20 | Broad manager update/delete policies let admins change roles and delete administrator records. Restrictive owner-only insert, update, and delete policies are authored locally but remain unapplied. | 9/10 |
| 2 | 🟡 MEDIUM | `supabase/migrations/20261011000000_initial_schema.sql`; `supabase/migrations/20261210130000_secure_certificate_verification.sql` | 261-268; 3-37 | The original policy exposes certificate rows to anonymous clients. A restrictive migration and replacement verifier are authored locally but not applied or deployed; live exposure is unverified. | 9/10 |
| 3 | 🟡 MEDIUM | `.github/workflows/deploy-supabase.yml` | 1-54 | Backend deployment was triggered by pushes and migrations were optional. It is now manual-only, requires explicit migration approval, and applies migrations before functions; this local change is not deployed. | 10/10 |
| 4 | 🟡 MEDIUM | `supabase/functions/send-student-password-reset/index.ts`; Supabase Auth dashboard | 3-23 | The function now restricts redirects to exact production/local URLs. Deployment and the live Auth redirect allowlist are unverified. | 7/10 |
| 5 | ⚪ LOW | `supabase/migrations/20261210150000_global_certificate_rate_limit.sql`; `supabase/functions/verify-certificate/index.ts` | 1-79; 1-79 | The global limiter avoids spoofable IP headers and allows 600 valid-format lookups/minute; one burst can temporarily rate-limit all visitors. | 10/10 |
| 6 | ⚪ LOW | `js/db.js`; `supabase/functions/_shared/http.ts` | 15; 1 | Both direct Supabase JS CDN imports are pinned to v2.120.0. No project dependency manifest/lockfile exists, so the complete transitive dependency graph is not reproducible. OSV returned no advisory for v2.120.0. | 8/10 |
| 7 | ⚪ LOW | GitHub Pages static site; `supabase/functions/_shared/http.ts` | `index.html:6`; 7 | GitHub Pages cannot set response headers. Edge Function `X-Frame-Options` does not apply to static pages; a CSP meta policy cannot set `frame-ancestors` or HSTS. | 9/10 |

### Fixes implemented in source (deployment not verified)

1. Owner bootstrap requires `VIS_OWNER_SETUP_SECRET` (32-256 characters), validates input, compares the secret, and redacts provider errors. The UI clears the field after the request. Configure a random secret and remove it after bootstrap.
2. The shared CSV export function prefixes cells whose leading whitespace/control characters are followed by `=`, `+`, `-`, or `@`, then applies normal CSV quote escaping.
3. Added a meta Content Security Policy to the login page, allowing only the resources the page requires.
4. Browser and Edge Function failures use generic messages rather than raw provider/database details.
5. Password-reset redirects have a server-side exact allowlist.
6. Certificate verification queries one code server-side and returns only display fields. Newly issued codes use 128 bits from Web Crypto. The proposed migration removes anonymous certificate reads and adds a service-role-only rate-limit RPC. The migration and function remain undeployed; existing six-character codes remain lower entropy.
7. Added restrictive RLS policy migrations that allow only owners to insert, update, or delete `admins` records. The migrations are local and unapplied; the deployed database remains subject to the existing broad policies until they are applied.
8. Certificate lookup rate limiting no longer trusts `x-forwarded-for`; it counts only well-formed codes in a global database bucket and fails closed if the RPC fails. The cap is 600 valid-format attempts per one-minute window.
9. The Supabase GitHub Actions workflow is manual-only and applies reviewed migrations before deploying functions. No workflow was run.

## Files changed in this repair

- `.github/workflows/deploy-supabase.yml` — make backend deployment manual-only and order migration application before Edge Function deployment.
- `README.md` — document the migration sequence, manual deployment process, and global certificate limit.
- `SECURITY-AUDIT.md` and `SUPABASE-SECURITY-REPORT.md` — record findings, changes, tests, and remaining manual checks.
- `supabase/functions/verify-certificate/index.ts` and `supabase/functions/verify-certificate/certificate-code.mjs` — validate and bound requests, normalize codes, avoid forwarded-IP trust, and rate-limit before certificate lookup.
- `supabase/migrations/20261210150000_global_certificate_rate_limit.sql` — upgrade the existing certificate limiter to a global service-role-only counter without editing the earlier migration.
- `supabase/migrations/20261210160000_restrict_admin_account_mutations.sql` — restrict administrator inserts/deletes to owners.
- `supabase/tests/verify-certificate.test.mjs` and `supabase/tests/security_rls.psql` — add focused code-normalization and database authorization/rate-limit tests.

## Other reviewed controls

- Frontend Supabase URL and publishable/anon key are public configuration, not private credentials. No service-role/provider secret pattern was found in the worktree or scanned Git history.
- RLS migrations scope student records, submissions, exam results, and private storage by user, role, and assignment. The certificate restriction and owner-only admin mutation guards are only in unapplied migrations. Repository policies do not prove deployed policy state.
- Privileged Edge Function operations generally check authenticated identities and roles. The browser's `sessionStorage` role is a UI hint; data access must rely on Supabase Auth/RLS and server-side role checks. Local restrictive policies block non-owners from inserting, updating, or deleting `admins` records; deployed policy state is unverified.
- Certificate verifier output is escaped by the page before HTML rendering. CSV fields are neutralized before export; reviewed forms and Edge Functions apply type/length checks.
- Static portal pages use CSP meta policies; several policies include inline scripts because those pages currently use inline handlers or scripts.
- The GitHub Pages workflow deploys static files only and does not deploy migrations or Edge Functions.

## Remaining risks and manual configuration

- Apply and verify, in order, migrations `20261210130000_secure_certificate_verification.sql`, `20261210140000_guard_admin_role_updates.sql`, `20261210150000_global_certificate_rate_limit.sql`, and `20261210160000_restrict_admin_account_mutations.sql`; then deploy the updated Edge Functions and frontend as a coordinated release. Until then, deployed website/database behavior is unknown and may retain public certificate reads.
- Test that a non-owner admin cannot promote themselves, alter another account, insert an administrator, or delete an administrator; test owner role management and student/teacher isolation. Do not rely on staff-tab visibility checks.
- The 600/minute limit is global, not per visitor. A burst can temporarily reject legitimate verification requests; monitor it after deployment and adjust only with a trusted rate-limiting design.
- Configure the exact recovery redirect allowlist in Supabase Auth and deploy the updated reset function. Confirm owner, Resend, webhook, and service-role secrets exist only in Supabase Edge Function secrets; remove the owner setup secret after initial setup.
- The manual Supabase workflow requires `SUPABASE_ACCESS_TOKEN` and `SUPABASE_DB_PASSWORD` as GitHub Actions secrets and explicit dispatch from `main` with migration approval enabled. The Pages workflow remains configured for pushes to `main`; no push or workflow run was made during this repair.
- Review and deploy the security-updated Edge Functions: `ask-tutor`, `create-account`, `get-submission-download`, `notify-students`, `request-student-access`, `restore-application-backup`, `send-student-password-reset`, `setup-owner`, and `verify-certificate`. The backend workflow deploys all functions after migrations.
- Owner setup has no dedicated request-rate limit; rely on a randomly generated high-entropy secret and remove it immediately after bootstrap.
- Reissue legacy low-entropy certificate codes when operationally practical.
- Direct CDN imports now pin `@supabase/supabase-js@2.120.0`; no OSV advisory was returned. There is still no package manifest/lockfile for a full transitive dependency inventory, and GitHub Actions currently use version tags rather than immutable commit SHAs.
- Configure response headers through a hosting/CDN layer if static-page `X-Frame-Options`, `frame-ancestors`, HSTS, or `X-Content-Type-Options` are required. The shared Edge Function header does not protect GitHub Pages.
- Live Auth settings, deployed RLS/Storage policies, Realtime publication, network restrictions, organization MFA, and separate-account access tests require Supabase/GitHub administrative access.

## Production verification steps

1. Review the four listed migrations and the Edge Function/frontend diff; apply the migrations only to the intended Supabase project through an approved release.
2. Deploy updated Edge Functions and the frontend, then confirm the verifier returns only code, student display name, program, and date. Confirm anonymous direct database reads cannot return certificate rows.
3. Use disposable non-production accounts to test student-to-student isolation, teacher assignment boundaries, manager permissions, owner role changes, and non-owner administrator insert/update/delete denial.
4. Review Supabase Security Advisor, Auth URL and recovery settings, Storage visibility/policies, Realtime publications, Edge Function secrets, and GitHub Actions secrets.
5. Verify security headers on the live static Pages response at its actual host/CDN; the Edge Function header does not configure static-page headers.

## Tests and checks

- No package manifest, dependency lockfile, automated test suite, or production build command is present. The Pages workflow stages/copies static files rather than compiling them.
- `git diff --check`: passed.
- `node --check`: passed for all 14 JavaScript files; VS Code diagnostics reported no errors in `js` or Supabase Edge Function files.
- Focused CSV-formula neutralization check: passed for formula prefixes, leading whitespace/control characters, ordinary values, and quote escaping.
- Current worktree and Git history scans for common service-role, JWT, provider-token, and private-key formats returned no matches.
- OSV returned no advisory for `@supabase/supabase-js@2.120.0`; direct CDN imports are pinned to that version, but the absence of a dependency manifest/lockfile prevents a reproducible full transitive dependency audit.
- Deno, Supabase CLI, and `psql` are unavailable; Edge Function type-checking, migration dry-run, and SQL authorization tests could not be performed. Node certificate normalization tests pass.
- No YAML validator is installed; the manual-only Supabase workflow was reviewed but not machine-validated.
- No browser/visual regression test, production build, live authentication/access test, deployment, or migration was run. No CSS/layout replacement was made, but full design/functionality cannot be confirmed until the verifier/backend release is deployed and tested.
- **This audit does not certify the live website as secure.** Production configuration and behavior remain unverified.
