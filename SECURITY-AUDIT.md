# VIS Security Audit

## Scope and method

Final repository review on 2026-12-10 covered changed source files, browser authentication/data code, Supabase Edge Functions, database migrations and RLS policies, deployment workflows, dependency declarations, and repository history for credentials. No production data or real student accounts were used, and no deployment or database migration was performed.

## Findings

| # | Severity | File | Lines | Vulnerability | Confidence |
|---|----------|------|-------|---------------|------------|
| 1 | 🟠 HIGH | `supabase/migrations/20261120100000_multi_teacher_student_assignments.sql`; `supabase/migrations/20261011000000_initial_schema.sql`; `supabase/migrations/20261210140000_guard_admin_role_updates.sql`; `js/admin.js` | 112-135; 29-32, 100-138; 1-18; 28, 64, 78 | The existing broad manager update policy permits admins to update `app_records.admins`, including their own role. A restrictive owner-only policy is now authored in a local migration; it is not applied, so the deployed vulnerability remains unverified. | 9/10 |
| 2 | 🟡 MEDIUM | `supabase/migrations/20261011000000_initial_schema.sql`; `supabase/migrations/20261210130000_secure_certificate_verification.sql` | 261-268; 3-37 | The original policy exposes certificate rows to anonymous clients. A restrictive migration and replacement verifier are authored locally but not applied or deployed; live exposure is unverified. | 9/10 |
| 3 | ⚪ LOW | `supabase/functions/verify-certificate/index.ts` | 10-12 | Certificate rate limiting trusts the rightmost `x-forwarded-for` value. If the gateway does not supply a trusted address, callers could vary it to bypass the limit. | 9/10 |
| 4 | ⚪ LOW | `js/db.js`; `supabase/functions/_shared/http.ts` | 15; 1 | Both direct Supabase JS CDN imports are now pinned to v2.120.0. No project dependency manifest/lockfile exists, so the complete transitive dependency graph is not reproducible. OSV returned no advisory for v2.120.0. | 8/10 |
| 5 | ⚪ LOW | GitHub Pages static site; `supabase/functions/_shared/http.ts` | `index.html:6`; 7 | GitHub Pages cannot set response headers. Edge Function `X-Frame-Options` does not apply to static pages; a CSP meta policy cannot set `frame-ancestors` or HSTS. | 9/10 |
| 6 | ⚪ LOW | `supabase/functions/send-student-password-reset/index.ts`; Supabase Auth dashboard | 3-23 | The function now restricts redirects to exact production/local URLs. Deployment and the live Auth redirect allowlist are unverified. | 7/10 |

### Fixes implemented in source (deployment not verified)

1. Owner bootstrap requires `VIS_OWNER_SETUP_SECRET` (32-256 characters), validates input, compares the secret, and redacts provider errors. The UI clears the field after the request. Configure a random secret and remove it after bootstrap.
2. The shared CSV export function prefixes cells whose leading whitespace/control characters are followed by `=`, `+`, `-`, or `@`, then applies normal CSV quote escaping.
3. Added a meta Content Security Policy to the login page, allowing only the resources the page requires.
4. Browser and Edge Function failures use generic messages rather than raw provider/database details.
5. Password-reset redirects have a server-side exact allowlist.
6. Certificate verification queries one code server-side and returns only display fields. Newly issued codes use 128 bits from Web Crypto. The proposed migration removes anonymous certificate reads and adds a service-role-only rate-limit RPC. The migration and function remain undeployed; existing six-character codes remain lower entropy.
7. Added a restrictive RLS policy migration that allows updates to `admins` records only for owners. The migration is local and unapplied; the deployed database remains subject to the existing broad manager policy until it is deployed.

## Other reviewed controls

- Frontend Supabase URL and publishable/anon key are public configuration, not private credentials. No service-role/provider secret pattern was found in the worktree or scanned Git history.
- RLS migrations scope student records, submissions, exam results, and private storage by user, role, and assignment. The certificate restriction and owner-only admin update guard are only in unapplied migrations. Repository policies do not prove deployed policy state.
- Privileged Edge Function operations generally check authenticated identities and roles. The browser's `sessionStorage` role is a UI hint; data access must rely on Supabase Auth/RLS and server-side role checks. A local restrictive policy now blocks non-owners from updating `admins` records; the currently deployed policy state is unverified.
- Certificate verifier output is escaped by the page before HTML rendering. CSV fields are neutralized before export; reviewed forms and Edge Functions apply type/length checks.
- Static portal pages use CSP meta policies; several policies include inline scripts because those pages currently use inline handlers or scripts.
- The GitHub Pages workflow deploys static files only and does not deploy migrations or Edge Functions.

## Remaining risks and manual configuration

- Apply and verify `20261210130000_secure_certificate_verification.sql`, deploy `verify-certificate`, configure `VIS_CERTIFICATE_RATE_LIMIT_SECRET`, and publish the frontend as a coordinated release. Until then, the current deployed website/database behavior is unknown and may retain public certificate reads.
- Apply `20261210140000_guard_admin_role_updates.sql`, then test with a non-owner admin account that it cannot change any account role, especially its own. Do not rely on the staff-tab visibility check. This migration has not been applied.
- Verify Supabase's trusted client-IP forwarding behavior before relying on certificate lookup limits. Do not trust caller-controlled `x-forwarded-for` values.
- Configure the exact recovery redirect allowlist in Supabase Auth and deploy the updated reset function. Confirm owner, Resend, webhook, and service-role secrets exist only in Supabase Edge Function secrets; remove the owner setup secret after initial setup.
- Owner setup has no dedicated request-rate limit; rely on a randomly generated high-entropy secret and remove it immediately after bootstrap.
- Reissue legacy low-entropy certificate codes when operationally practical.
- Direct CDN imports now pin `@supabase/supabase-js@2.120.0`; no OSV advisory was returned. There is still no package manifest/lockfile for a full transitive dependency inventory, and GitHub Actions currently use version tags rather than immutable commit SHAs.
- Configure response headers through a hosting/CDN layer if static-page `X-Frame-Options`, `frame-ancestors`, HSTS, or `X-Content-Type-Options` are required. The shared Edge Function header does not protect GitHub Pages.
- Live Auth settings, deployed RLS/Storage policies, Realtime publication, network restrictions, organization MFA, and separate-account access tests require Supabase/GitHub administrative access.

## Tests and checks

- No package manifest, dependency lockfile, automated test suite, or production build command is present. The Pages workflow stages/copies static files rather than compiling them.
- `git diff --check`: passed.
- `node --check`: passed for all 14 JavaScript files; VS Code diagnostics reported no errors in `js` or Supabase Edge Function files.
- Focused CSV-formula neutralization check: passed for formula prefixes, leading whitespace/control characters, ordinary values, and quote escaping.
- Current worktree and Git history scans for common service-role, JWT, provider-token, and private-key formats returned no matches.
- OSV returned no advisory for `@supabase/supabase-js@2.120.0`; direct CDN imports are pinned to that version, but the absence of a dependency manifest/lockfile prevents a reproducible full transitive dependency audit.
- Deno, Supabase CLI, and `psql` are unavailable; Edge Function type-checking, migration dry-run, and database tests could not be performed.
- No browser/visual regression test, production build, live authentication/access test, deployment, or migration was run. No CSS/layout replacement was made, but full design/functionality cannot be confirmed until the verifier/backend release is deployed and tested.
- **This audit does not certify the live website as secure.** Production configuration and behavior remain unverified.
