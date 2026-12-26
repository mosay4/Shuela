# شعلة — SHUELA Education · Architecture & Plan

Two apps, one API:

| Part | Path | Runs on |
|---|---|---|
| Student app «شعلة» | `apps/student` | Android · iOS (same code and design) |
| Admin app «شعلة — الإدارة» | `apps/admin` | Android · iOS · Web (served by the API at `/admin/`) |
| Shared design system | `packages/shuela_ui` | used by both apps, so they always look and behave the same |
| API | `server` | Node 24+ now (zero runtime dependencies); the same code is written to move to Cloudflare Workers + D1 |
| UI contract | `contracts/ui_catalog.json` | every editable text, theme token, rule and element, with safe bounds |

## 1. Principles
* **The server decides.** Prices, entitlements, exam timing, results, certificates and device binding are all checked on the server. The app only shows them.
* **No fake results.** Every button calls a real endpoint. A feature with no provider set up (mail, Google sign-in, the Farouq AI key, push notifications) says plainly that it is off. It never pretends to work.
* **No secrets in the repository.** API keys are stored in `settings` on the server and shown back masked (`••••last4`). Signing keys live only in GitHub Secrets.
* **Light server load.** The catalogue is one cached document with an ETag, so a phone with the current version gets `304`. Watch progress is sent as merged ranges every 20 seconds. Images and videos are streamed with HTTP Range from short-lived signed links. Heavy work (notifications, reminders, expiry, scheduled publishing) runs as durable jobs.

## 2. Scaling to hundreds of courses and thousands of students
* **Catalogue.** Categories, courses and banners are rows in the database, not code, so a new course or category needs no app update. The home screen and the course list are built from the published catalogue and the config's `homeOrder`.
* **Packages and prices.** `course_prices` has one row per course × currency (YER/SAR/USD), with a compare-at price and a renewal price. Coupons can target all courses, one course or one student, with use limits and stacking rules. A grant (gift, contest, compensation, scholarship, cash) creates a subscription without a payment and is fully audited.
* **Data.** SQLite in WAL mode with indexes on every lookup path. `Db` is an interface, and `NodeSqliteDb` and `D1Db` implement the same calls. All writes use claim-then-apply statements, so a double-tap or two admins can't apply the same action twice (for example `UPDATE … WHERE status='pending_review'`, followed by a check of `changes`). Unique keys (`UNIQUE(source, source_id)`) make retries idempotent.
* **Progress.** Watched ranges are merged on the server. Each sync can add at most `2 × elapsed + 15 s` of new watched time, so a modified app can't fake completion. A lesson is complete at `completion.thresholdPct`.
* **Exams.** Publishing freezes a copy of the questions as an exam version, so an attempt never changes under a student. The result is published after `exam.resultDelayHours` (24 h by default). Retakes follow the published rules. The certificate is issued with a public verification code and QR link (`/verify/:code`).
* **Load path.** For more scale: move the API to Workers + D1 and the media to R2 with signed URLs, behind Cloudflare. The client contract stays the same.

## 3. Security
* **One device per account.** A login from another device gets `device_conflict` with a signed ticket. The student can ask for a transfer, and the admin approves or rejects it.
* **Video protection.** Links expire in 15 minutes and are bound to the session. Playback carries a moving watermark with the student ID. `FLAG_SECURE` is set on Android, and the app reacts to screen capture on iOS. Each subscription has its own entitlement window.
* **Sign-in and limits.** Admin sessions are separate from student sessions (header `x-admin: 1`). Every endpoint has rate limits. Every admin action is written to the audit log.
* **Private CA.** For now the API is served on its own port (19443) with a private CA, which the apps pin (Android `network_security_config` and a Dart `SecurityContext`). Before an iOS release a real domain and certificate are needed, because AVPlayer does not trust private CAs.

## 4. Control centre (no app update needed)
The admin edits a **draft** of: all 263 interface texts (Arabic and English), the theme (colours, radius, shadow, ambient light, motion speed, splash timings), rules (subscription days, completion %, exam timing and retakes, reminders, learner count refresh), element visibility, home order and the info pages. Then the admin:
1. saves the draft (optimistic revision, so two admins can't overwrite each other);
2. reviews the field-level diff against the live version;
3. publishes now or at a set time;
4. can roll back to any earlier version.
Every value is checked against the bounds in `contracts/ui_catalog.json`. Required elements can't be hidden.

## 5. Delivery
* **CI (`.github/workflows/ci.yml`)** runs on every push and pull request: server typecheck, unit + API + regression tests, `flutter analyze` and tests for all three Flutter packages, and a web build of the admin app.
* **Builds (`.github/workflows/build.yml`)** run manually or on a `v*` tag: release APKs for both apps (signed with the keystore in Secrets), the admin web bundle, and an unsigned iOS build check for both apps.
* **iOS.** Bundle IDs `com.shuela.student` and `com.shuela.admin`, icons, launch screen, Arabic and English localisation and permission strings are already in place. Distribution needs the owner's Apple account.

See `OWNER_INPUTS.md` for what is waiting on the owner.

## Round of 24-12

- **Push**: `services/push.ts` sends FCM HTTP v1 straight from an outbox (retries, dead tokens dropped). The apps register through `PhoneNotes` (shuela_ui); without the key, an open app polls every 15 s.
- **Video uploads**: 2 MB pieces, four at a time, resumable (`upload_sessions`); MP4s are made fast-start and the length is read on the server.
- **Farouq and videos**: `shuela-video.service` (`src/video_worker.ts`) transcribes speech and reads on-screen text into `auto_transcript`. Tools live in `/opt/shuela/tools`.
- **Certificates**: one per passing attempt, handed over `exam.certDelayHours` after the result. The QR holds a signed link (ES256, key in `/var/lib/shuela/certificate.key`) that `site/c/index.html` checks in the browser without contacting this server — so revoking a certificate does not change that page.
- **Admin app**: home shows eight sections only; anything rarely needed sits under «خيارات إضافية» or Settings → Advanced.

## Round of 26-12

- **Live line**: `GET /api/v1/live` (students) and `/api/v1/admin/live` wait up to 25 s and answer the moment something changes; the apps' `Live` class asks again at once. It replaces the polling timers.
- **Pictures**: `/media/p/:id?w=` serves light webp copies made once; the apps keep them on disk (`CachedPicture`).
- **Video**: the video worker prepares a light 720p copy; `play` returns it as `url` and the original as `hdUrl`. `?ahead=1` prepares a lesson without marking it as watched.
- **Store** (`services/tools.ts`, `tool_pack.ts`, `tool_open.ts`): tool files are encrypted at rest with `/var/lib/shuela/tools.key` (never lose or regenerate it: every sold copy depends on it). Each buyer gets their own encrypted zip; the bound phone issues codes that live 24 h. An AI cannot name the device it runs on, so the server checks happen only when the AI has internet access (`strict` makes that mandatory).
- **Repeating messages**: `auto_messages`, sent by the job loop.
- **Certificate link**: the signed payload also carries the course title when the QR stays small.
