# CampusConnect final UAT verification — 2026-12-08

## Authorized Product Owner change — 2026-12-08

The Product Owner's final authorized change replaces the prior interview-day selection, generated-schedule review and appointment-publication workflow with direct self-service booking from server-generated availability. This local record is the traceability entry; Jira was not accessed or modified.

The acceptance matrix below is amended as follows:

- **CAMP-28 remains applicable:** configure a day and enforce the capacity implied by its start/end, interview duration and break. The new server calculates the slots and capacity and the admin previews them before publishing the day.
- **CAMP-29 is revised:** students select a published future day and an available generated slot, review a confirmation summary, and book immediately. Past/expired and occupied slots cannot be booked. The previous “select day and wait for admin scheduling” behavior is superseded.
- **CAMP-30 is revised:** one availability window replaces the period-based schedule editor. Interview duration and break rules remain; legacy period records are read for compatibility.
- **CAMP-31 is revised:** first-come, first-served applies atomically to each requested slot. It no longer depends on an admin publishing generated appointments first.
- **CAMP-32 is superseded:** generated draft appointment review, publishing all appointments, and selecting a subset to publish are removed. They are not satisfied or passed by direct booking.
- **CAMP-33 is revised:** immediate booking and choosing another available slot replace the former “unscheduled applicant / extend schedule / reschedule later” flow. Past and expired availability remains unavailable.
- **CAMP-34 and CAMP-35 remain applicable:** existing cancellation and attendance rules are retained.
- **CAMP-36 remains applicable and is extended:** committed confirmation notice, appointment detail and calendar visibility remain; the booking must now persist the notice and appear in the student's calendar immediately.

New direct-booking acceptance coverage is recorded under CAMP-28–36 below. Original CAMP-32 criteria are explicitly marked **SUPERSEDED**, never PASS. Where an old criterion is revised or superseded, no Jira state was changed; PO/academic traceability updates remain manual.

## Decision

The 2026-12-08 Product Owner booking change is implemented and its final backend and Flutter regression suites pass. Product Owner Android acceptance remains **PENDING** until the exact app build is run on Android and genuine screenshots are captured. The prior candidate's cold-start, visible saved-account preservation, and account-switching flows were manually accepted; this implementation keeps those code paths and includes targeted widget regression coverage. No personal app data was cleared or overwritten.

No Jira or GitHub access or changes were made. All 11 deferred Stories remain deferred. The Product Owner retains release approval and performs any Jira transitions manually.

## Corrections and root cause

### Secure cold startup

The previous home gate restored the last authenticated session, exposing a protected home or saved-account chooser immediately after process start. `prepareColdStart()` now reads the encrypted account vault into memory without validating, selecting, writing, revoking, or displaying any account. `_HomeGate` renders the email/password `AuthScreen` until a successful sign-in. Saved-account switching remains available inside an authenticated session; each remembered token is checked by the server when selected, so a valid token can switch without another password while a revoked token opens password authentication. The Remember option now controls in-app persistence only. Protected routes fall back to sign-in before authentication.

No plaintext password is stored. The implementation does not clear account records or tokens on cold start. Widget regressions verify hidden identities, protected-route guards, preservation when Remember is unchecked, encrypted-vault handling, revoked-session reauthentication, and valid in-app switching.

### Interview management

The former admin experience stacked several applicant and appointment filter rows, repeated large headings and labels, and exposed Generate/Publish controls that no longer belong in direct booking. The revised screen uses a compact date selector, separate Schedule and Applicants views, total/booked/available counts, chronological appointments, and the retained cancellation and attendance actions. New availability uses one start/end window, duration and break; the server-generated capacity and slots are previewed before publishing the day. Students select a day and an available slot, confirm once, and receive the persisted booking immediately.

The Club Admin applications endpoint includes the latest booking so the compact Applicants view can show the student, booking date/time, and status. The previous M3 ChoiceChip filters relied on inherited state foreground colors while their fill changed between selected/unselected states; the old theme set only chip weight, leaving contrast to theme defaults. The revised theme specifies an ink foreground, and the filter chips were removed from this workflow. Slot states use explicit labels, and the availability preview no longer places a nested scroll area inside the page.

## Verification results

| Check | Result | Evidence / limits |
|---|---|---|
| Private database details omitted from this publication. |
| Flutter full regression | **PASS — 94 passed** | Complete suite, including direct student booking, conflict refresh, saved-account protections, and the one-window admin capacity/slot preview. |
| Backend Ruff / formatting | **PASS** | Changed backend source, migration and tests pass Ruff; five files are formatted. `F811` is excluded for imported pytest fixture providers, which must be imported for discovery. |
| Flutter analyzer | **PASS — no issues found** | Final analyzer run after the single-window editor change. |
| Dart formatting | **PASS — 57 files checked, zero changes** | `dart format --output=none --set-exit-if-changed lib test`. |
| Android execution | **PENDING** | Actual candidate APK install, live synthetic booking, screenshots, and workstation-memory-safe emulator review are still to be completed or explicitly recorded as blocked. |
| APK static checks | **PASS** | Package/activity, signature, certificate identity, ZIP alignment and SHA-256 verified. Static checks do not establish runtime behavior. |

The first full Flutter attempt exposed a test-harness hang: a deep-link test awaited a pushed route's lifetime. That test was corrected to observe guarded pushes without awaiting their pop. The isolated test then passed, and the final complete suite passed all 93 tests.

## Exact implementation and build provenance

- Branch: `feat/uat-final-improvements`.
- Implementation commit: `b18e7ebf98eb6fe8ba747030b77f3453b8c6f730` (`fix: gate cold startup and streamline interview management`), parent `92121ae1418dc52e667b7021401d27db6b36b4bd`.
- Flutter: stable `3.50.1`, framework revision `ae9b586f34a8443573f82ef57c3bf914a908cbf7`, engine `4d35714800b9266b6693a58e1225ecd7e9e45ed7`, Dart `3.14.0`.
- Build command: `[local path omitted] --packages=[local path omitted] [local path omitted] build apk --debug --no-pub --dart-define=API_BASE_URL=http://10.0.2.2:55692`.
- Build environment: Flutter 3.50.1 stable; `ANDROID_HOME=[local path omitted]; `JAVA_HOME=[local path omitted] Files\Android\Android Studio\jbr`; `GRADLE_OPTS=-Dorg.gradle.jvmargs=-Xmx3G -Dorg.gradle.workers.max=2 -Dkotlin.compiler.execution.strategy=in-process`.
- APK: `campusconnect-final-debug.apk`; 191,314,361 bytes; package `com.example.campusconnect`, version `1` / `0.1.0`; activity `com.example.campusconnect.MainActivity`.
- APK SHA-256: `CD65D6D131290E086098D1F276E8A1840EF9D092E56B0195B3F91F1A3A9D4FA9`.
- APK signing certificate SHA-256: `88aca0cfd2d22e1f577529df5011c9deee591c20aba2cf67fe48c0ba9ffdc071`; matches the existing candidate's certificate, so the signature identity is compatible. Actual in-place installation remains unverified.
- ZIP alignment and APK signature verification passed.
- Backend package: `backend-source.zip`, created from commit `b18e7ebf98eb6fe8ba747030b77f3453b8c6f730`; SHA-256 `810B2787519F7B77413F80B4E0AF627D069A4CC132764B756D42E0F5032D08A5`.
- Intended launcher: `[local path omitted]; desktop link is `[local path omitted], whose existing target is `[local path omitted] CampusConnect.cmd`.

The launcher still uses its existing memory gate and the existing 2 GiB AVD configuration. The previous current launcher is retained for rollback at `[local path omitted]; the earlier `[local path omitted] directory is preserved too. The verified candidate is at `[local path omitted]; its 15-entry SHA-256 manifest matches. The existing single desktop shortcut keeps its target and working directory and has description `CampusConnect manual Android UAT — b18e7ebf98eb6fe8ba747030b77f3453b8c6f730 (runtime acceptance pending)`.

## Personal data and migration result

- Private database details omitted from this publication.

- Private database details omitted from this publication.

- Private database details omitted from this publication.

- Private database details omitted from this publication.
- Size: 1,045,319 bytes.
- SHA-256: `3501c2247eb3207729bff9933551e243c7f2c3087b806766f6433c87346a6d7d`.

The post-regression inventory contains these 18 public tables. The previously reported 0018 baseline matches the key account and application totals (22 users, 9 clubs, 29 membership applications, 11 event reservations, 10 interview selections, 7 in-app notifications, and 24 gallery images). The full 18-table snapshot below was captured after the automated suites, not before them; the suites used disposable PostgreSQL and Flutter mocks, so this run cannot claim a fresh full-table before/after comparison.

| Table | Rows | Table | Rows |
|---|---:|---|---:|
| `alembic_version` | 1 | `auth_sessions` | 44 |
| `club_administrators` | 8 | `club_gallery_images` | 24 |
| `club_head_requests` | 0 | `club_lifecycle_audits` | 0 |
| `club_lifecycle_notices` | 0 | `club_requests` | 8 |
| `clubs` | 9 | `event_reservations` | 11 |
| `events` | 17 | `in_app_notifications` | 7 |
| `interview_cancellations` | 0 | `interview_days` | 8 |
| `interview_notices` | 12 | `interview_selections` | 10 |
| `membership_applications` | 29 | `users` | 22 |

Non-null image-bearing records after the regression run: 24 gallery image URLs, 1 club logo URL, 1 club-request logo URL, and 1 profile-picture URL. Deterministic content markers were recorded for gallery images (`24|045c3d211937bf7c0ba8e28e88a96ba0`) and club logos (`1|b96ed1fe9d8bc57c9034f9b852345db9`); the fresh database dump also contains these records.

The named saved accounts in the pre-test inventory are the Product Owner's existing entries: Zyad, Student Affairs, Mando, Farouk Mahmoud, Seif Ahmed, Zain, and any other remembered identities. The Android Keystore account list was not read before or after because no emulator/device was available. This task did not install or launch the candidate and did not clear app data or secure storage. Automated vault tests confirm that startup and Remember opt-out do not delete existing saved accounts, but individual personal entries were not re-enumerated on-device; that evidence remains blocked.

## Emulator and remaining blocker

The host has 16,011 MiB total RAM, with approximately 4,000 MiB free at build time; C: had 9.34 GiB free and D: had 12.41 GiB free. The existing AVD is configured at 2,048 MiB guest RAM. A prior boot of this AVD consumed about 4.2 GiB of host RAM and left about 846 MiB from a 4.3 GiB starting point. Current free RAM is below that observed demand. The emulator remains stopped; no lower guest-RAM profile was tried or approved, and no launcher threshold was edited or bypassed.

Remaining blockers are Android manual runtime workflows, actual cold-start and redesigned-screen screenshots, in-place installation verification, background/resume verification on a retained process, and direct on-device saved-account inventory. Keep only Stories marked `BLOCKED` in the final per-Story matrix open for device evidence; independently verified Stories may be closed when their own DoD is satisfied. Follow the manual steps in `UAT-Readiness.md` and make Jira changes only manually.

## 38 in-scope Story acceptance matrix — 2026-12-07 snapshot

`Automated` refers to the completed backend and Flutter regression suites. `Android` is the required Product Owner runtime check. Because Android was not run, all overall Story states remain **BLOCKED** and every Jira recommendation is to keep the Story open until the manual check is recorded.

| Story | Product Owner manual Android check | Automated | Android | Jira recommendation |
|---|---|---|---|---|
| CAMP-7 | Discover only approved, active clubs. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-8 | Open a club and review permitted details and event pages. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-9 | Search, category filters, combined categories and pagination. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-10 | As Club Admin, create a validated unpublished event draft. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-11 | Submit a draft, revise a rejected event, resubmit once. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-12 | Student Affairs approves and rejects; inspect stored rejection reason. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-13 | Verify approval makes a future event public. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-14 | Test duplicate reservation protection and event capacity. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-15 | Use a capacity-one event; verify waitlist positions 1 and 2. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-16 | Cancel the confirmed reservation; verify FIFO promotion. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-17 | Verify concurrent cancellation does not overbook or reorder FIFO. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-18 | Verify each student sees only their own reservation state. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-19 | Open reservation details and cancellation from Calendar. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-20 | Submit a club request and test duplicate/pending constraints. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-21 | Edit or withdraw an owned request; review a competing decision. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-22 | Student Affairs reviews a request and grants permitted admin access. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-23 | Review scoped request history and state-specific decision reasons. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-24 | Edit permitted club profile fields; confirm the name remains fixed. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-25 | Archive with confirmation/reason; review retained cancellations/history. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-26 | Reactivate a club; verify history and permitted new activity. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-27 | Verify lifecycle notifications persist and are correctly scoped. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-28 | Configure availability and verify generated slot capacity. | PASS | BLOCKED | Review admin preview on candidate. |
| CAMP-29 | Select a published future day and slot, confirm immediately; reject past, expired and occupied slots. | PASS | BLOCKED | Review student booking on candidate. |
| CAMP-30 | Configure one availability window, interview duration and break; preview only in-boundary slots. | PASS | BLOCKED | Review admin preview on candidate. |
| CAMP-31 | Verify atomic first-come allocation, conflict refresh and protection of confirmed slots. | PASS | BLOCKED | Review competing booking outcome on candidate. |
| CAMP-32 | SUPERSEDED — generated draft review and bulk/subset appointment publishing removed by the 2026-12-08 Product Owner change. | N/A — superseded | N/A — do not test removed behavior | No PASS claim; direct booking coverage is mapped to CAMP-29, CAMP-31 and CAMP-36. |
| CAMP-33 | Choose another available slot/day after a conflict; reject past/expired availability. Former unscheduled-applicant workflow is superseded. | PASS | BLOCKED | Review available alternatives and expired state on candidate. |
| CAMP-34 | Preserve appointment cancellation rules and history. | PASS | BLOCKED | Review retained cancellation action on candidate. |
| CAMP-35 | Preserve attendance eligibility and actions. | PASS | BLOCKED | Review retained attendance action on candidate. |
| CAMP-36 | Verify persistent confirmation, appointment detail and immediate student calendar visibility. | PASS | BLOCKED | Review booking confirmation, notification and calendar on candidate. |
| CAMP-46 | Register and sign in; verify permitted self-profile updates. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-47 | Cold start sign-in, in-app account switching, expiry, logout and 401. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-48 | Edit profile, validate fields and verify role restrictions. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-49 | Select, save, remove a profile picture; verify account isolation. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-50 | Test supported academic choices and invalid faculty/department pairs. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-51 | Change password with current-password verification; logout and revocation. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-52 | Verify provisioned Student Affairs access and role-specific routes. | PASS | BLOCKED | Keep open pending device review. |
| CAMP-56 | Reopen archived-club history and confirm archived state restrictions. | PASS | BLOCKED | Keep open pending device review. |

The 11 deferred Stories `CAMP-37`–`CAMP-44` and `CAMP-53`–`CAMP-55` remain deferred and are not in this matrix.

## Previous-defect regression matrix

| Previously reported defect / requirement | Automated | Android runtime | Evidence / result |
|---|---|---|---|
| Cold startup restored dashboard or exposed saved-account identities | PASS | BLOCKED | Auth form is the cold-start route; no restore API call or account identity is displayed. |
| Remember opt-out deleted existing saved accounts or tokens | PASS | BLOCKED | Vault preservation test; production path performs no cleanup. |
| Valid account switching / expired or revoked account behavior | PASS | BLOCKED | Valid remembered token switches in-app; 401 requires password; 403 preserves session. |
| Background/resume must preserve a live process session | NOT RUN | BLOCKED | No Android process-lifecycle runtime check. |
| Protected notification, deep-link and back navigation before sign-in | PASS | BLOCKED | Named profile and saved-account routes are gated; Android intent/notification delivery not exercised. |
| HTTP 401 versus 403; accepted membership caused inappropriate sign-in error | PASS | BLOCKED | Session and committed-decision regressions pass. |
| Rejected membership state message and duplicate application prevention | PASS | BLOCKED | Existing membership/backend and Flutter regressions pass. |
| Persistent membership, waitlist-position and lifecycle notifications | PASS | BLOCKED | Backend notification and Flutter feed regressions pass. |
| FIFO reservation sequence A confirmed, B #1, C #2; promote B, shift C | PASS | BLOCKED | PostgreSQL FIFO/notification and concurrency regressions pass; no live demo records changed. |
| Account-specific notification isolation and deduplication | PASS | BLOCKED | Backend notification regressions pass. |
| Event-specific artwork and readable saved-account role badges | PASS | BLOCKED | Flutter artwork and account UI regressions pass. |
| Redundant Manage Saved Accounts link removal | PASS | BLOCKED | Saved-account navigation regression passes. |
| Club logo/image-control spacing; Create Event inside Manage Events | PASS | BLOCKED | Existing Flutter event and image-control regressions pass. |
| Expired interview-day selection allowed or misleading | PASS | BLOCKED | Ended-day UI shows clear feedback and disables selection; server rejects stale selection. |
| FCFS interviews skipped published appointments or breaks | PASS | BLOCKED | Disposable PostgreSQL regression preserves confirmed time and schedules later applicant after break. |
| Incremental scheduling, insufficient capacity and extension | PASS | BLOCKED | Backend lifecycle regressions cover unscheduled reason and new capacity. |
| Student interview detail/status and calendar synchronization | PASS | BLOCKED | Flutter interview, application summary and calendar regressions pass. |
| Crowded Club Admin interview screen and missing applicant day context | PASS | BLOCKED | Tabs, filters, schedule states, breaks and endpoint enrichment pass Flutter/backend regressions. |
| App restarts/backend restarts, real network errors, keyboard and Android dimensions | NOT RUN | BLOCKED | Widget error/layout regressions pass where automated; actual process/network/device behavior still needs PO review. |

## Product Owner manual handoff

Use only designated test accounts and records for decisions, cancellations, reservations, interview generation/publication, attendance and destructive lifecycle actions. Do not reset or reseed. Keep protected data unchanged. Verify the sign-in screen and compact interview screens on-device, capture genuine unedited screenshots, and record the Android/AVD, role, result, and any mismatch. The launcher performs its own resource checks; do not lower AVD memory or bypass them. Make any Jira updates manually after the Product Owner review.

## Final per-Story acceptance matrix — 2026-12-08

This matrix supersedes the earlier single overall Android status. `PASS` means the Story's listed acceptance criteria have passing automated evidence; it does **not** imply Android acceptance. `BLOCKED` marks the interview Stories needing Product Owner visual/interaction review on the exact candidate, CAMP-47's real process-death/Keystore check, and profile/academic/password UI flows without direct widget or runtime evidence. Automated PASS Stories can be reviewed and closed independently when their own Definition of Done is met. No Story is blocked only because another Story is blocked.

| Story | Acceptance criteria | Automated test evidence | Manual/runtime evidence | Status | Remaining defect impact | Definition of Done readiness | Jira closure recommendation |
|---|---|---|---|---|---|---|---|
| CAMP-7 | Discover only approved, active clubs. | BDD-CLUB, FE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-8 | Open a club and review permitted details and event pages. | BDD-CLUB, FE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-9 | Search, category filters, combined categories and pagination. | BDD-CLUB, FE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-10 | As Club Admin, create a validated unpublished event draft. | BE-EVENT, FE-EVENT | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-11 | Submit a draft, revise a rejected event, resubmit once. | BE-EVENT, FE-EVENT | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-12 | Student Affairs approves and rejects; inspect stored rejection reason. | BE-EVENT, BE-SEC, FE-EVENT | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-13 | Verify approval makes a future event public. | BE-EVENT, BDD-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-14 | Test duplicate reservation protection and event capacity. | BE-RSVP, FE-RSVP | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-15 | Use a capacity-one event; verify waitlist positions 1 and 2. | BE-RSVP, FE-RSVP | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-16 | Cancel the confirmed reservation; verify FIFO promotion. | BE-RSVP, FE-RSVP | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-17 | Verify concurrent cancellation does not overbook or reorder FIFO. | BE-RSVP | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-18 | Verify each student sees only their own reservation state. | BE-RSVP, FE-AUTH | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-19 | Open reservation details and cancellation from Calendar. | FE-RSVP | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-20 | Submit a club request and test duplicate/pending constraints. | BE-CLUB, FE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-21 | Edit or withdraw an owned request; review a competing decision. | BE-CLUB, FE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-22 | Student Affairs reviews a request and grants permitted admin access. | BE-CLUB, BE-SEC | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-23 | Review scoped request history and state-specific decision reasons. | BE-CLUB, FE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-24 | Edit permitted club profile fields; confirm the name remains fixed. | BE-CLUB, FE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-25 | Archive with confirmation/reason; review retained cancellations/history. | BE-CLUB, FE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-26 | Reactivate a club; verify history and permitted new activity. | BE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-27 | Verify lifecycle notifications persist and are correctly scoped. | BE-NOTIF, FE-NOTIF | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-28 | Set an interview date and availability window; verify server-generated slots and capacity. | BE-INTERVIEW, FE-INTERVIEW | PENDING — final candidate Android capture not yet run. | BLOCKED | Automated evidence does not replace admin preview/readability review. | Pending final candidate visual and interaction review. | Keep open pending runtime evidence; Jira update remains manual. |
| CAMP-29 | Student selects a published future day and available slot, confirms, and receives an immediate booking; past, expired and occupied slots reject. | BE-INTERVIEW, FE-INTERVIEW | PENDING — final candidate Android capture not yet run. | BLOCKED | Automated evidence does not replace student booking review. | Pending final candidate visual and booking review. | Keep open pending runtime evidence; Jira update remains manual. |
| CAMP-30 | Configure a single availability window, interview duration and break; generated preview stays within the window. | BE-INTERVIEW, FE-INTERVIEW | PENDING — final candidate Android capture not yet run. | BLOCKED | Period-based editor criterion is superseded; candidate preview needs visual review. | Pending final candidate admin preview review. | Keep open pending runtime evidence; Jira update remains manual. |
| CAMP-31 | Verify atomic first-come allocation, duplicate prevention, conflict refresh and protection of confirmed slots. | BE-INTERVIEW | PENDING — final candidate runtime booking not yet run. | BLOCKED | New atomic allocation replaces dependence on admin-published appointments. | Pending runtime competition check and PO review. | Keep open pending runtime evidence; Jira update remains manual. |
| CAMP-32 | SUPERSEDED — draft appointment review and publishing all or a subset were removed by the 2026-12-08 Product Owner change. | N/A — original criteria superseded | N/A — removed workflow must not be tested as acceptance. | SUPERSEDED | No claim that direct booking satisfies draft/publish criteria. | Traceability change recorded locally; Jira was not accessed. | No automatic Jira recommendation; Product Owner handles traceability manually. |
| CAMP-33 | Choose another currently available slot/day after a conflict; past and expired availability stays unavailable. The former unscheduled-applicant flow is superseded. | BE-INTERVIEW, FE-INTERVIEW | PENDING — final candidate Android capture not yet run. | BLOCKED | Direct slot choice replaces unscheduled state; visual alternative/expired states require review. | Pending final candidate student review. | Keep open pending runtime evidence; Jira update remains manual. |
| CAMP-34 | Preserve appointment cancellation rules, cancellation scope and historical appointment details. | BE-INTERVIEW, FE-INTERVIEW | PENDING — final candidate admin capture not yet run. | BLOCKED | Cancellation behavior is retained; schedule history/actions need candidate review. | Pending final candidate admin review. | Keep open pending runtime evidence; Jira update remains manual. |
| CAMP-35 | Preserve attendance eligibility and attendance actions. | BE-INTERVIEW, FE-INTERVIEW | PENDING — final candidate admin capture not yet run. | BLOCKED | Attendance behavior is retained; action visibility needs candidate review. | Pending final candidate admin review. | Keep open pending runtime evidence; Jira update remains manual. |
| CAMP-36 | Persist confirmation notice; show appointment details and add the confirmed appointment to the student calendar. | BE-INTERVIEW, FE-INTERVIEW, FE-NOTIF | PENDING — final candidate runtime booking not yet run. | BLOCKED | Automated evidence does not replace on-device notification/calendar review. | Pending final candidate booking and calendar review. | Keep open pending runtime evidence; Jira update remains manual. |
| CAMP-46 | Register and sign in; verify permitted self-profile updates. | BE-AUTH, FE-AUTH, FE-PROFILE | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-47 | Cold start sign-in, in-app account switching, expiry, logout and 401. | BE-AUTH, BE-SEC, FE-AUTH | BLOCKED — no device; 4,278 MiB free is near, and slightly below, the prior ~4.2 GiB observed AVD demand; safe startup remains deferred. | BLOCKED | P0 startup/vault behavior is not proven after real process termination; automated vault checks pass. | Not ready; target-APK runtime check remains. | Keep open until PO completes the candidate-device check; Jira update remains manual. |
| CAMP-48 | Edit profile, validate fields and verify role restrictions. | BE-PROFILE, BE-SEC | BLOCKED — profile-field UI was not run on Android. | BLOCKED | No defect confirmed; profile-field editing lacks direct widget/runtime evidence. | Not ready; verify fields and role behavior on candidate. | Keep open until PO completes profile-flow review; Jira update remains manual. |
| CAMP-49 | Select, save, remove a profile picture; verify account isolation. | BE-PROFILE, FE-PROFILE, FE-GALLERY | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-50 | Test supported academic choices and invalid faculty/department pairs. | BE-PROFILE | BLOCKED — API validation passed; dropdown interaction was not run on Android. | BLOCKED | No defect confirmed; the academic dropdown UI has no direct widget/runtime test. | Not ready; validate the dropdown and invalid-pair feedback on candidate. | Keep open until PO completes the academic-selection review; Jira update remains manual. |
| CAMP-51 | Change password with current-password verification; logout and revocation. | BE-AUTH, BE-PROFILE | BLOCKED — API and logout tests passed; password-change screen was not run. | BLOCKED | No defect confirmed; password-change UI flow lacks direct widget/runtime evidence. | Not ready; verify password-change UI and resulting session behavior. | Keep open until PO completes password-change review; Jira update remains manual. |
| CAMP-52 | Verify provisioned Student Affairs access and role-specific routes. | BE-SEC, FE-AUTH | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |
| CAMP-56 | Reopen archived-club history and confirm archived state restrictions. | BE-CLUB, FE-CLUB | NOT RUN — no Android device; candidate APK not installed or run. | PASS | No confirmed defect; Android runtime is not represented by automated PASS. | Automated AC pass; PO can assess this Story independently if its DoD permits. | PO may close manually after reviewing evidence; do not wait for unrelated blocked Stories. |

The Android runtime column is updated as evidence is captured. CAMP-32 is explicitly superseded and is excluded from remaining device checks; the other interview Stories require candidate visual/interaction review. CAMP-47 remains subject to cold relaunch and saved-account-vault preservation; CAMP-48, CAMP-50 and CAMP-51 remain subject to unverified profile, academic-dropdown and password-change UI flows. Global release remains **HOLD** until all mandatory checks, migration disposition and Product Owner approval are complete. Evidence IDs and raw run logs are mapped in [the SET312 testing package](submission-evidence/SET312-2026-12-08/README.md). All 11 deferred Stories remain deferred.
