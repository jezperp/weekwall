# WeekWall – agent guide

A shared family calendar for families with small children. Parents add, edit and remove events for every family member in one place; a full-screen **wall mode** (tablet/screen on the wall) shows the family's day/week, which is also how the children see their activities. Existing calendars (iCloud, Outlook) are pulled in so nothing is missed because it only lives in one parent's phone. Personal family use first, possible public launch later. Sister project of WeekPay (`~/Repos/weekpay`), same stack and conventions.

## How to work in this project (READ FIRST)

1. **Start of session:** read this file, especially "Current status" and "Next steps", then run `git status` and `git log --oneline -10`. Continue from where the last agent stopped. Don't re-ask decisions already recorded here.
2. **During work:** follow the conventions below. List what you intend to do and get an OK before executing.
3. **End of session / when wrapping up a step:** update "Current status", "Next steps" and "Decisions" in this file so the next agent can pick up seamlessly. Keep it short and factual. Do this every time, even if the user doesn't ask.
4. Never commit or push without explicit approval for that specific action. Commit messages in English.
5. Never run `npm run dev` for the user (they run it themselves). Only run `npm run build` when wrapping up, not after every small edit.
6. When in doubt about a pattern (auth, router guard, i18n, theme, SCSS structure, deploy), look at how `~/Repos/weekpay` does it and reuse it. Don't copy WeekPay-specific features.

## Stack

- Vue 3 + TypeScript (Vite), Vue Router (hash history), Pinia, vue-i18n (sv + en, Swedish default)
- Supabase: Auth (email/password, PKCE), Postgres with Row Level Security, Realtime, Edge Functions (Deno) + pg_cron/pg_net for calendar sync (from phase 4)
- Bootstrap 5 via Sass source (not CDN) + own SCSS partials
- Icons: Lucide (`lucide-vue-next`)
- Recurrence: `rrule` (client-side expansion). ICS parsing in Edge Functions: `ical.js` (via `npm:`)
- Calendar views are **built in-house** (CSS grid + Bootstrap), no FullCalendar: the views are display-oriented, not drag-and-drop editors, and must follow the SCSS/BEM conventions
- Deploy: GitHub Pages (`base: '/weekwall/'` in `vite.config.ts`), workflow copied from WeekPay

## Repo

- GitHub: `jezperp/weekwall` (**public**, personal account – not the company org)
- Local git identity set per-repo: Jesper Pettersson `<jezperp@gmail.com>`. Don't change global git config.
- Because the repo is public: never commit secrets. `.env` is gitignored; only the Supabase **publishable** key is used client-side; security relies on **RLS on every table**. The secret key is only ever used inside Edge Functions (Supabase-managed env), never in the repo or the client.
- ICS URLs that users paste (iCloud/Outlook published calendars) are secrets too: they're stored in the DB behind RLS, never logged, never committed.

## Conventions

- Maximize Bootstrap classes, minimize custom CSS.
- **No CSS in Vue `<style>` blocks.** SCSS partials in `src/assets/styles/` (imported in `main.scss`), nested BEM (`&__element`, `&--modifier`).
- Semantic HTML (`h1`–`h6`, `p`, …) with global type styles in `_type.scss`; helper classes (e.g. `<h3 class="h2">`) instead of new typography classes. Scope component overrides to the parent BEM block.
- Bootstrap variable overrides in `_variables.scss`.
- `@` alias for `src`.
- Look and feel: family-friendly, warm and playful but **not childish**. Light theme default, dark optional (System/Light/Dark like WeekPay). Each person has a color (+ optional emoji avatar) that is used consistently on events. Big tap targets. Mobile first for parents; wall mode is designed for a landscape tablet/screen read from a distance.
- User communicates in Swedish; reply in Swedish. Code, comments, docs and commits in English.
- Time: all timed events stored as `timestamptz`; all-day events stored as `date`. Family timezone defaults to `Europe/Stockholm`. Weeks start on Monday, show ISO week numbers.
- Every new table needs RLS **and** an explicit `GRANT` to `authenticated` (new Supabase projects don't auto-grant).

## Concepts

- **Account (user):** someone who logs in. Adults only in v1.
- **Family:** one per account for now (`unique(user_id)` in `family_members`, like WeekPay).
- **Person:** a family member profile (adult or child) with name, color, avatar. May be linked to an account (`user_id`) – children never are in v1. Events are attached to people, not accounts.
- **Calendar:** a source of events. `local` = created in WeekWall; `ics` = imported, read-only, synced from a URL. A calendar has an optional default person (e.g. "Dad's work" → Dad).
- **Event:** belongs to a calendar; has 0..n people via `event_people` (e.g. "Swimming: Elsa + Dad drives").
- **Wall mode:** a full-screen, read-only view on a device logged in as a parent. No child accounts in v1.

## Data model (target for `0001_init.sql`)

```
families        id, name, timezone (default 'Europe/Stockholm'), created_at
family_members  family_id, user_id (unique), role ('owner'|'adult'), created_at   -- accounts in a family
people          id, family_id, name, kind ('adult'|'child'), color, avatar (emoji, nullable),
                user_id (nullable, unique), sort_order, created_at
calendars       id, family_id, name, color (nullable), source ('local'|'ics'), ics_url (nullable),
                default_person_id (nullable), enabled, last_synced_at, sync_error, created_at
events          id, family_id, calendar_id, title, description, location,
                all_day bool, starts_at/ends_at timestamptz (timed) | start_date/end_date date (all-day),
                rrule text (nullable), exdates timestamptz[] / date[],
                recurrence_parent_id (nullable – detached edited occurrence), original_start (nullable),
                external_uid, external_recurrence_id (ICS import), created_by, created_at, updated_at
event_people    event_id, person_id, role ('participant'|'drop_off'|'pick_up') default 'participant'
invites         id, family_id, token (random, unique), email (nullable), created_by,
                expires_at, accepted_at, accepted_by
```

- RLS: everything scoped by `family_id = my_family_id()` (SECURITY DEFINER helper, same as WeekPay `0006_families.sql`). `event_people` scoped through its event.
- RPCs (SECURITY DEFINER where needed, `search_path` set, execute granted to `authenticated` only):
  - `create_family(name, my_name, my_color)` – creates family + owner membership + the caller's person + a default local calendar. Fails if the caller already has a family.
  - `create_invite(email?)` → token (owner/adult only).
  - `accept_invite(token)` – joins the family, creates/links the caller's person, marks invite accepted. Fails if expired/used or caller already in a family.
- Imported (`source = 'ics'`) events are read-only: enforced in RLS (insert/update/delete only on events whose calendar is `local`); the sync function writes with the service role.
- Realtime enabled on `events`, `event_people`, `people`.
- Later migration (phase 5): `feed_tokens` (family_id, person_id nullable, token) for ICS export.

## Screens

- **Login / sign up / forgot password** (WeekPay pattern, PKCE). `?invite=<token>` is kept through sign-up and accepted afterwards.
- **Onboarding:** create family → add people (name, adult/child, color, avatar) → invite partner (copy/share link).
- **Overview (home):** upcoming events as a list grouped by day ("Today", "Tomorrow", weekday…), filter chips per person.
- **Calendar:** Day / Week / Month views with person colors; tap an empty slot/day to add.
- **Event modal:** title, people (+ drop-off/pick-up), all-day/time, repeat (none/daily/weekly on days/monthly/yearly + end), location, notes, calendar. Editing a recurring event: "this occurrence" or "all".
- **Wall mode (`/wall`):** landscape, large type, clock + today + rest of week per person, auto-scroll to now, Screen Wake Lock, Realtime updates, periodic re-fetch fallback, no editing. Exit via a discreet button (+ confirm).
- **Settings:** family name, people, calendars (add ICS import, sync status, default person; export links in phase 5), members & invites, theme, language, account/password, sign out.
- PWA manifest + icons so it can be added to the home screen (phone and wall tablet).

## Roadmap

### Phase 0 – Setup (done by a separate setup agent)

Goal: an empty but working app, deployed, logged in against the real Supabase project, with the full core schema in place.

1. Scaffold in `~/Repos/weekwall` with Vite (`vue-ts`). Dependencies as WeekPay: `vue-router`, `pinia`, `vue-i18n`, `@supabase/supabase-js`, `bootstrap`, `lucide-vue-next`, `sass`, a rounded sans font via `@fontsource-variable/*` (proposal: Nunito; confirm with the user). `rrule` is added in phase 2.
2. Bring over base plumbing from WeekPay (adapted, not WeekPay features): `lib/supabase.ts` (PKCE), `lib/authLinkError.ts`, `lib/theme.ts` + inline theme script in `index.html`, `lib/language.ts`, `i18n.ts` + `locales/sv.json`/`en.json`, `stores/auth.ts`, router with hash history + auth guard, `assets/styles/` (`main.scss`, `_variables.scss`, `_type.scss`), `vite.config.ts` with `base: '/weekwall/'` and `@` alias, `.github/workflows/deploy.yml`.
3. `git init`, set per-repo identity, `.gitignore` (incl. `.env`, `dist`), `.env.example` (`VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`). Create `jezperp/weekwall` (public) with `gh repo create` – **ask before creating/pushing**.
4. **User** creates the Supabase project in the dashboard (Free tier, EU region, e.g. Stockholm/Frankfurt) and gives the agent URL + publishable key → `.env`.
5. Agent writes `supabase/migrations/0001_init.sql` (data model above: tables, constraints, indexes on `(family_id, starts_at)` / `(family_id, start_date)`, RLS, GRANTs, helper + RPCs, Realtime publication) with a rollback note at the top. **User runs it in the SQL Editor.** Keep migrations idempotent-friendly and numbered; never edit a migration that has been run – add a new one.
6. Supabase dashboard settings (user does them, agent lists them): Authentication → URL Configuration: Site URL = `https://jezperp.github.io/weekwall/`, Redirect URLs = that + `http://localhost:5173/weekwall/`; email sign-ups **enabled** (needed for invites), email confirmation on.
7. GitHub: Pages source = GitHub Actions; repo secrets `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` (`gh secret set`, with approval).
8. Minimal UI to prove the chain: login/sign-up page and an empty "Hello, <email>" home behind the guard + sign out. `npm run build` passes; user verifies locally and on Pages.
9. Update "Current status" in this file.

### Phase 1 – Family, people, invites
Onboarding flow, people CRUD (color/avatar pickers like WeekPay `palette.ts`/`avatars.ts`), invite link create/accept, settings skeleton. Design direction (type, colors, components) settled here – use the `frontend-design` skill.

### Phase 2 – Events
Event modal + local events CRUD, `event_people`, recurrence (`rrule`, exdates, "this/all"), Overview list, Day/Week/Month views, person filter.

### Phase 3 – Wall mode + PWA
`/wall`, Realtime subscription, wake lock, PWA manifest/icons.

### Phase 4 – Sync A: ICS import (read-only)
Edge Function `sync-ics`: fetch each enabled `ics` calendar (convert `webcal://` → `https://`), parse with `ical.js`, upsert by `(calendar_id, external_uid, external_recurrence_id)`, delete events no longer present, store `last_synced_at`/`sync_error`. Scheduled every 15 min with pg_cron + pg_net (secret header check). "Sync now" button in Settings. Imported events get the calendar's default person.
- iCloud: Calendar app → calendar info → **Public Calendar** → share link.
- Outlook / Microsoft 365: Settings → Calendar → Shared calendars → **Publish a calendar** → ICS link. Work tenants often disable publishing – then wait for phase 6.
- Edge Functions are deployed with `supabase functions deploy` (needs `supabase login` + `supabase link`) – confirm with the user at that point; SQL migrations stay manual.

### Phase 5 – Sync B: ICS export
Edge Function `ics-feed` (public, `--no-verify-jwt`, auth by unguessable token in the URL) serving `text/calendar` for the whole family or one person. Settings shows subscribe links (webcal) + regenerate token. Note: iPhone refreshes subscribed calendars fairly often; Outlook/Google can lag hours.

### Phase 6 – Later / ideas
- Sync C: two-way Microsoft Graph (OAuth, tokens in DB via Edge Functions) if ICS isn't enough. Google only if a Google user joins (needs app verification for public use). iCloud two-way (CalDAV) is out of scope.
- Push reminders (iOS needs the PWA on the home screen), child PIN / child logins, dedicated wall-device pairing instead of a parent session, custom SMTP + public launch, Vercel/custom domain.

## Current status

- Phase 0 steps 1–5 done locally (not committed, no GitHub repo yet):
  - Vite vue-ts scaffold + deps (Nunito font), plumbing from WeekPay (`lib/supabase.ts`, `authLinkError.ts`, `theme.ts`, `language.ts`, `i18n.ts`, `stores/auth.ts`, router + guard, styles, deploy workflow).
  - `lib/invite.ts`: keeps `?invite=<token>` in localStorage through sign-up/confirmation; login opens in sign-up mode when an invite is pending. Accepting happens in phase 1.
  - Views: `LoginView` (sign in / sign up / forgot), `PasswordView`, placeholder `HomeView` ("Hej, <email>" + sign out).
  - `.env` filled in (Supabase project `yryfeefdpkwwdzfowkwt`). `git init` on `main` with per-repo identity.
  - `supabase/migrations/0001_init.sql` written — **not yet run** (could not be test-run locally: no Postgres/Docker running).
  - `npm run build` passes.

## Next steps

- User: run `0001_init.sql` in the SQL Editor; set Auth URL config (Site URL `https://jezperp.github.io/weekwall/`, Redirect URLs that + `http://localhost:5173/weekwall/`), keep email sign-ups + confirmation on.
- User: verify sign up / sign in / reset locally (`npm run dev`).
- Agent (ask first, one by one): `gh repo create jezperp/weekwall --public`, `gh secret set` for the two `VITE_` vars, Pages source = GitHub Actions, first commit + push. Then verify on Pages.
- Then Phase 1.

## Decisions

- Name: **WeekWall** (sister of WeekPay).
- Ambition: own family first, built so a public launch is possible later (sign-up + invites from the start).
- Calendars in use: iCloud and Outlook/Microsoft 365 (no Google).
- Sync in steps: A ICS import → B ICS export → C two-way Microsoft only if needed.
- Children: no logins in v1; they are profiles and see the calendar via wall mode.
- Design: mobile first for parents + separate wall mode; family-friendly, not childish; light default + dark option; sv + en.
- Supabase: new project; SQL migrations kept in the repo and **run manually** by the user in the SQL Editor.
- Repo public under `jezperp`, GitHub Pages, hash router.
- Calendar views built in-house (no FullCalendar).
- Font: Nunito (`@fontsource-variable/nunito`). Provisional primary `#e8734a` (warm orange) until the phase 1 design pass.
- Schema details (0001): all-day `end_date` is **exclusive** (iCalendar style); `rrule` stores only the RRULE part; exdates split into `exdates timestamptz[]` + `exdate_dates date[]`; detached occurrences use `original_start` / `original_date`; `external_recurrence_id` is `''` (not null) for masters so `unique (calendar_id, external_uid, external_recurrence_id)` works for upserts.
- Cross-family references blocked with composite FKs `(id, family_id)`; a calendar's `source` can't change (trigger).
- `accept_invite(token, person_id?, my_name?, my_color?)`: either links an existing unlinked adult person or creates one. If the invite has an email, it must match the caller's email. Invites expire after 7 days.
- Invite token kept in localStorage (not sessionStorage) because the confirmation email opens a new tab.
