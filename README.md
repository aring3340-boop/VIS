# Vocational Institute of Sulaimanyah

A bilingual English and Kurdish Sorani institute website with student, teacher, and admin portals. The application runs locally and stores its records in the current browser.

## Free online deployment

The static website is deployed with GitHub Pages at <https://aring3340-boop.github.io/VIS/>. The workflow in `.github/workflows/deploy-pages.yml` publishes the site when changes are pushed to `main`. In GitHub, set **Settings → Pages → Build and deployment → Source** to **GitHub Actions**.

The live website and its cloud services are separate:

1. Use the active Supabase project and its publishable/anon key in `js/supabase-config.js`. Do not use a service-role key in the browser.
2. Deploy the Edge Functions. The Supabase workflow is manual-only and runs from `main`. Add `SUPABASE_ACCESS_TOKEN` and `SUPABASE_DB_PASSWORD` as GitHub Actions repository secrets under **Settings → Secrets and variables → Actions**, review every pending migration, then run **Actions → Deploy Supabase backend → Run workflow** with **apply_migrations** enabled. It applies the migrations before deploying functions. Alternatively, install and authenticate the Supabase CLI and run:

   ```text
   supabase login
   supabase link --project-ref YOUR_PROJECT_REF
   supabase db push
   supabase functions deploy
   ```

3. Configure `RESEND_API_KEY`, `EMAIL_FROM`, and `VIS_NOTIFICATION_WEBHOOK_SECRET` as Supabase Edge Function secrets. Certificate verification uses a database-enforced global limit of 600 well-formed lookups per one-minute window and does not trust forwarded IP headers. It remains unavailable until its migrations, Edge Function, and frontend are deployed.

   In the Supabase Dashboard, open **Project Settings → Edge Functions → Secrets** (wording may vary by dashboard version), add those secrets, and save. Create Supabase Database Webhooks for `app_records` inserts and updates, set the `x-vis-webhook-secret` header to the same webhook secret, and point them to `https://<project-ref>.supabase.co/functions/v1/notify-students`.
4. Review `supabase/migrations/20261210130000_secure_certificate_verification.sql`, `supabase/migrations/20261210140000_guard_admin_role_updates.sql`, `supabase/migrations/20261210150000_global_certificate_rate_limit.sql`, and `supabase/migrations/20261210160000_restrict_admin_account_mutations.sql` before applying them. Coordinate the certificate migrations with deployment of the `verify-certificate` Edge Function and frontend because anonymous certificate reads are removed. The role migrations limit administrator account inserts, updates, and deletes to owners. None were applied during this repository review; proposed SQL is documented in `SUPABASE-SECURITY-REPORT.md`.
5. In Supabase Auth URL settings, allow the exact recovery redirect `https://aring3340-boop.github.io/VIS/login.html?reset=1` and the local development redirect(s) `http://localhost:8000/login.html?reset=1` and `http://127.0.0.1:8000/login.html?reset=1`. Keep this allowlist synchronized with `send-student-password-reset`. Test sign-in and password recovery using accounts created by institute staff.

Before creating the first owner account, generate a random secret of at least 32 characters and add it as `VIS_OWNER_SETUP_SECRET` in **Project Settings → Edge Functions → Secrets**. Enter that secret in the first-time setup form; it is sent only to the Supabase Edge Function over HTTPS and is not stored by the website. Remove the secret from Supabase after the owner account is created. Do not put it in this repository, GitHub Actions variables, or any frontend file.

The GitHub Pages workflow publishes only the static website; it does not deploy database migrations or Edge Functions. Do not put a Supabase service-role key or provider credentials in `js/supabase-config.js`, GitHub Pages files, or any public commit. The website can be hosted free.

## Run locally

From this folder, run:

```powershell
python -m http.server 8000 --bind 127.0.0.1
```

Open `http://localhost:8000`. Serving the folder lets the app cache its pages and assets for later offline use. The first visit must happen while the local server is running.

### Security checks

Run the focused certificate-code tests with:

```powershell
node --test supabase\tests\verify-certificate.test.mjs
```

The SQL authorization tests in `supabase\tests\security_rls.psql` are for a disposable local Supabase/PostgreSQL database only. Do not run them against production; the script inserts test rows inside a transaction and rolls back.

## Production data and security

- Records, settings, and uploaded files are stored in Supabase.
- Staff accounts and student accounts use Supabase Auth.
- On or after June 25 each year, admins can review grades, select students who passed, and approve those promotions together. Students without recorded grades require an admin decision, and promotion stops at stage 5.
- Managers can assign a student to multiple teacher accounts. Apply the latest Supabase migration with `supabase db push` (or the deployment workflow's **apply_migrations** option) before using this feature.
- Managers can create subjects scoped to a public department and stage, then assign them to teachers and students. Apply the latest Supabase migration before using the Subjects panel.
- Use **Backup / restore** to export or restore an authorized backup. Keep backups private because they contain student and institute data.
- PDF uploads use the limits configured by the Supabase Storage buckets and Edge Functions.
- Certificate and transcript documents use the browser's print dialog; choose its save-as-PDF option if you need a PDF file.
