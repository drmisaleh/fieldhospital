# Field Hospital

An open-source hospital information system designed for field hospitals, built with Flutter and Supabase by a practising surgeon.

Field hospitals work with sudden surges of trauma patients, shared devices, rotating staff and unreliable internet. This project is built around those conditions. The backend runs on a computer inside the hospital, and phones and tablets connect to it over the local network.

> **Status: early development.** This software is not a certified medical device. Do not use it for patient care without your own clinical validation, security review and approval from your facility. Never put real patient data in issues, screenshots or test files.

## What it covers

- **Emergency:** registration, presenting complaints, triage, and trauma assessment with a repeatable primary survey and injury records
- **Mass-casualty mode:** casualty tags, and registration of unidentified patients who can be identified later
- **Patient chart:** visits, vitals, clinical notes, orders, care plans, medication and fluids
- **Surgery:** cases, procedures, operative notes and calendar
- **Support services:** pharmacy, laboratory, radiology and blood bank
- **Operations:** duty roster, notifications, and roles and permissions

## Technology

- Flutter, with GetX for state management and go_router for navigation
- Supabase: PostgreSQL, authentication, storage, realtime and edge functions
- Row-level security and role-based permissions in the database

## Getting started

You need:

- Flutter with Dart 3.12.2 or later
- Docker
- The [Supabase CLI](https://supabase.com/docs/guides/local-development)

```bash
git clone https://github.com/drmisaleh/fieldhospital.git
cd fieldhospital
flutter pub get
supabase start
flutter run
```

`supabase start` creates the local database and applies the migrations. By default the app connects to `http://127.0.0.1:54321`.

Public sign-up is disabled, so a new installation needs an administrator account before anyone can sign in. A step-by-step guide for this is not written yet.

### Connecting other devices

To use phones or tablets on the same network, create a file named `local_lan.env`:

```
SUPABASE_URL=https://your-server-address
SUPABASE_ANON_KEY=your-anon-key
```

Then run:

```bash
flutter run --dart-define-from-file=local_lan.env
```

Never put the `service_role` key in the app or in this file. An example reverse-proxy configuration is in `tool/Caddyfile`.

### Demo data

`supabase/seeds/demo_60_patients.sql` adds 60 fictional patients. Use it only on a development database. The notes at the top of the file explain how to load it and which test accounts it needs.

## Tests

```bash
flutter test
```

Database tests are described in `supabase/tests/README.md`.

## Project layout

| Path | Contents |
| --- | --- |
| `lib/app` | Routes, theme, bindings and utilities |
| `lib/data` | Models, repositories and services |
| `lib/ui` | Design system, shared widgets and feature screens |
| `supabase` | Migrations, edge functions, seeds and database tests |
| `docs` | Design documents |

## Contributing

Issues and pull requests are welcome, especially from clinicians and developers who have worked in field hospitals or other low-resource settings.

Before you start, read `docs/design_system.md` for interface work and `.agents/AGENTS.md` for project rules. Every database change needs a migration in `supabase/migrations`.

## License

Released under the [MIT License](LICENSE).

Third-party components keep their own licenses. In particular:

- The surgery calendar uses Syncfusion Flutter packages, which are covered by Syncfusion's own license terms. Check that you qualify before using or distributing the app.
- Noto Naskh Arabic is under the SIL Open Font License (`assets/fonts/OFL.txt`).
- The English word list comes from SCOWL (`assets/lexicon/SCOWL-LICENSE.txt`).
