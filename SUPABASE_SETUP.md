# Supabase setup for OrgLedger

This project now includes Supabase client bootstrap and a starter SQL schema for shared online data. The app remains offline-first locally, but **shared multi-device data requires finishing the Supabase migration** (Auth, remote repositories, RLS/RPC, Storage).

## 1) Project values (already provided)

- Project URL: `https://yknnqfqeindgfwpbracr.supabase.co`
- Publishable key (client-safe with RLS): `sb_publishable_cgGh2V80Px_J8Ph7o6EJJA_9ptyLVGd`

These are wired as defaults in `lib/core/config/supabase_config.dart`. You can override at build time:

```bash
flutter run --dart-define=SUPABASE_URL=https://yknnqfqeindgfwpbracr.supabase.co --dart-define=SUPABASE_ANON_KEY=sb_publishable_cgGh2V80Px_J8Ph7o6EJJA_9ptyLVGd
```

## 2) Supabase Dashboard steps

1. **Authentication > Providers > Email**: enable Email. Decide signup policy.
   - For org-managed accounts, prefer disabling public signup and creating users from Adviser/admin flow.
   - If public signup remains, enforce `role='Member'` server-side.
2. **SQL Editor**: run `supabase/schema.sql` from this repo.
3. **Storage**: create a private bucket named `receipts`.
4. **Storage policies**: allow officer uploads and reads only for users allowed to view the related expense; use signed URLs in app.
5. **RLS review**: tighten policies before production. Review TODOs in `schema.sql`.
6. **Review transitions**: implement a Postgres RPC (security definer) for expense review/approve/reject/flag so status transitions, `expectedStatus`, remarks>=5, and expense-only audit insert happen atomically.
7. **Last active Adviser guard**: add DB trigger/RPC check preventing deactivation/removal/demotion of the last active Adviser.

## 3) Important security notes

- Do **not** put `service_role` key in the Flutter app.
- Publishable/anon key is safe only when RLS is correctly configured.
- Keep Member read-only, no role switcher, reject/flag remarks >= 5, expense-only audit, Adviser_Approved-only official totals, and no last-active-Adviser lockout enforced server-side.

## 4) Current app status

- `supabase_flutter` dependency added.
- Supabase initializes at startup when config is present (`lib/main.dart`).
- Existing local SQLite/offline behavior still exists; full shared-data sync/auth migration requires repository/provider refactor to use Supabase as shared source of truth and SQLite as cache/outbox.

## 5) Recommended next implementation pass

1. Migrate auth to Supabase Auth + `profiles`.
2. Add remote repositories/RPCs for events/expenses/audit/members.
3. Implement bidirectional sync (outbox + pull deltas + conflict rules).
4. Move receipts to Supabase Storage with local cache.
5. Add integration tests for RBAC and approval invariants.