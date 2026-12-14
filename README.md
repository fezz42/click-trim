# Click & Trim 3.0 — Supabase-connected development release

This is the Next.js App Router rebuild of the Click & Trim 2.2 portfolio prototype. It uses the existing Supabase V3.0.1 schema, public publishable key, and database RPC functions. This is a test environment, not a verified commercial service.

## Deploy using GitHub and Vercel (no local installation required)

1. Extract this ZIP. Create a private GitHub repository named `click-trim` and upload the **contents** of the `click-trim-v3` folder, including `app`, `lib`, `supabase`, `package.json`, `README.md`, `.gitignore` and `.env.example`. `package.json` must be at the repository root. Do not upload a secret or database password.
2. Visit https://vercel.com/new and import the repository. Select the Next.js framework preset, the root directory `.` and the default build settings. Use Node.js 22 or a supported current version.
3. Add both environment variables under Environment Variables before deployment (values in `.env.example`): `NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`. These are public client values, not service-role secrets. Redeploy after changes to build-time variables.
4. Deploy. The site should show the four seeded services from Supabase. If it shows an error, check the deployment logs and the two environment variables.
5. In Supabase Authentication > URL Configuration, set Site URL to the actual HTTPS Vercel production URL and add that exact URL with a trailing `/` to Redirect URLs. Keep Confirm email enabled. Use a custom SMTP provider before testing public self-registration; Supabase default email sending is restricted. The app uses the normal browser auth flow and redirects to `/`; the draft is held in the original browser tab until sign-in. Do not close the tab while confirming email.
6. Staff sign-in is at `/admin` or via the footer. Enter the email and password of the confirmed staff account you created in Supabase, not the old demo code. The website checks `staff_roles` and the database enforces staff privileges. Do not send password to ChatGPT or commit it. Fictional admin email is test-only; use a controlled email for production.

## Database

The SQL in `supabase/001-initial-schema.sql` is a reference/backup of the already installed V3.0.1 schema. **DO NOT run it again on the existing project.** The app reads `services`, `profiles`, `staff_roles` and `appointments`, and calls `get_availability`, `request_appointment`, and `change_appointment_status`. RLS and RPC permissions are enforced by Supabase. Direct browser storage is not the source of appointment records. This release uses client-side Supabase Auth and does not require a server secret or service-role key. A guest draft with contact and appointment details is stored in sessionStorage for up to 24 hours in that tab; it is deleted after success or explicit logout. A draft is not a reservation. Email confirmation may open a new tab; return to the original tab and sign in if needed.

## Test checklist after deployment

- Guest can see services and availability without login. Home slots are 10:00, 12:00, 14:00, 16:00, 18:00, 20:00. Shop slots are hourly 10:00–23:00 except 13:00.
- Fill a guest booking, request it, register using a controlled test email, confirm, sign in. Appointment should appear as Pending. For a preliminary test before SMTP setup, manually create a confirmed customer via Supabase Auth Users, then sign in to complete the guest draft.
- Open `/admin` in a separate browser profile/incognito window and sign in to the authorised account. Confirm the appointment, then use Refresh in the customer history to see Approved. Try completion and cancellation on separate test appointments. Test that an ordinary customer cannot access staff appointments or update statuses via the API.
- Use two customers trying the same home slot; only one should succeed. Check shop capacity three and that past/closed slots fail. Verify direct database permissions and session expiration; these security checks are required before real use.
- Check mobile layout and both languages. Prices and staff capacities are sample values from the earlier prototype; the shop and home staffing pools are separate.

## Local development (optional)

Use Node.js 22+, copy `.env.example` to `.env.local`, then run `npm install`, `npm run dev`. Run `npm run build` before releasing. Dependency versions are compatible-range declarations; the first successful install should generate a lockfile, which should be committed for reproducibility.

## Verification and limitations

JavaScript syntax passed `node --check`. Browser interaction tests with a mocked Supabase SDK passed for evening home service, no booking before login, signup requiring confirmation, sign-in and draft submission, cancellation, customer denial at staff login and authorised dashboard display. The npm registry was unreachable in the development container; dependency installation and a full Next.js build were not performed. No real Supabase auth or database requests were executed. The website is not deployed; real SMTP, live database integration and security testing are required. Availability is fetched on booking date/mode selection and checked again by the database at submission; history/admin use refresh rather than live subscriptions. Payment, interactive map, password-reset UI, staff management UI, stored home addresses and email/WhatsApp notifications are not implemented in this release. Some new error messages are English-only. Do not collect real customer data until launch prerequisites are met.
