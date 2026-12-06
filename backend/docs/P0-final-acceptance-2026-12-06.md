# CampusConnect P0 final acceptance matrix

Date: 2026-12-06  
Branch: `feat/uat-final-improvements`  
Starting source: `58339fbadfa46ed21371a09854675ed143da8b8f`

## Result

The fresh backend and Flutter automated regression suites pass. These results do not establish Android acceptance. The existing Android emulator was not started in this run, no authenticated Android screenshots were captured, and no live multi-role device journey was performed. Consequently every in-scope Story remains **BLOCKED for final Product Owner acceptance** until the Android column is completed. No Story is marked accepted based only on widget or backend tests.

`PASS` below means the corresponding fresh automated regression suite passed and the cited test areas exercise the expected contract. `NOT RUN` means no fresh Android runtime evidence was captured. `BLOCKED` is the overall Story status while that required runtime evidence is absent.

## Story matrix

| Story | Expected result | Backend | Flutter | Android | Overall |
|---|---|---|---|---|---|
| CAMP-7 | Students discover only approved, active clubs. | PASS — `test_user_postgresql.py` | PASS — `widget_test.dart` | NOT RUN | BLOCKED |
| CAMP-8 | Club details show permitted club data and paged event details. | PASS — `test_user_postgresql.py` | PASS — `widget_test.dart` | NOT RUN | BLOCKED |
| CAMP-9 | Search, category filters, combined Technology categories and pagination remain server-backed. | PASS — PostgreSQL search and BDD tests | PASS — `widget_test.dart` | NOT RUN | BLOCKED |
| CAMP-10 | Authorized Club Admin creates a validated draft without publishing it. | PASS — `test_event_creation.py` | PASS — `event_workflow_test.dart` | NOT RUN | BLOCKED |
| CAMP-11 | A valid draft submits once; rejected work can be edited and resubmitted. | PASS — `test_event_submission.py` | PASS — `event_workflow_test.dart` | NOT RUN | BLOCKED |
| CAMP-12 | Student Affairs approves or rejects pending events and rejection reasons persist. | PASS — `test_event_approval.py` | PASS — `event_workflow_test.dart` | NOT RUN | BLOCKED |
| CAMP-13 | Approval publishes a future event to the public club view. | PASS — `test_event_approval.py` | PASS — `event_workflow_test.dart`, `reservation_flow_test.dart` | NOT RUN | BLOCKED |
| CAMP-14 | Reservations are unique and capacity cannot be exceeded, including concurrent requests. | PASS — `test_event_reservations.py` | PASS — `reservation_flow_test.dart` | NOT RUN | BLOCKED |
| CAMP-15 | Full events place students in FIFO waitlist order with accurate positions. | PASS — `test_event_reservations.py` | PASS — `reservation_flow_test.dart` | NOT RUN | BLOCKED |
| CAMP-16 | Cancellation is transactional and promotes the next eligible waiter. | PASS — `test_event_reservations.py` | PASS — `reservation_flow_test.dart` | NOT RUN | BLOCKED |
| CAMP-17 | FIFO promotion and waitlist positions remain correct under concurrent cancellation. | PASS — PostgreSQL concurrency tests in `test_event_reservations.py` | PASS — `reservation_flow_test.dart` | NOT RUN | BLOCKED |
| CAMP-18 | Students see only their own current reservations and accurate statuses. | PASS — `test_event_reservations.py` | PASS — `reservation_flow_test.dart` | NOT RUN | BLOCKED |
| CAMP-19 | Reservation details and cancellation are reachable from the student calendar. | PASS — `test_event_reservations.py` | PASS — `reservation_flow_test.dart` | NOT RUN | BLOCKED |
| CAMP-20 | Students submit club requests with duplicate and pending-request constraints. | PASS — `test_club_management.py` | PASS — `club_requests_test.dart` | NOT RUN | BLOCKED |
| CAMP-21 | Request owners can edit or withdraw; competing decisions have one winner. | PASS — `test_club_management.py` | PASS — `club_requests_test.dart` | NOT RUN | BLOCKED |
| CAMP-22 | Student Affairs reviews club requests and grants the creator the authorized role. | PASS — `test_club_management.py` | PASS — `club_requests_test.dart`, `role_portal_test.dart` | NOT RUN | BLOCKED |
| CAMP-23 | Students see their scoped request history and decision reasons. | PASS — `test_club_management.py` | PASS — `club_requests_test.dart` | NOT RUN | BLOCKED |
| CAMP-24 | Club Admin edits permitted profile fields while the club name stays immutable. | PASS — `test_club_management.py` | PASS — `club_requests_test.dart` | NOT RUN | BLOCKED |
| CAMP-25 | Archive preview, confirmation, cancellations, reasons and historical details remain consistent. | PASS — `test_event_creation.py`, `test_interview_lifecycle.py` | PASS — `role_portal_test.dart`, `club_requests_test.dart` | NOT RUN | BLOCKED |
| CAMP-26 | Reactivation preserves prior cancellations and allows only permitted new activity. | PASS — `test_event_creation.py`, `test_interview_lifecycle.py` | PASS — `role_portal_test.dart` | NOT RUN | BLOCKED |
| CAMP-27 | Committed lifecycle changes generate scoped, persistent notices. | PASS — `test_notifications.py`, lifecycle tests | PASS — `in_app_notification_host_test.dart`, `club_requests_test.dart` | NOT RUN | BLOCKED |
| CAMP-28 | Interview-day capacity and booking limits are enforced. | PASS — `test_interview_booking.py` | PASS — `interview_booking_test.dart` | NOT RUN | BLOCKED |
| CAMP-29 | Eligible applicants can select a day subject to capacity. | PASS — `test_interview_booking.py` | PASS — `interview_booking_test.dart` | NOT RUN | BLOCKED |
| CAMP-30 | Admin configures date, non-overlapping periods, duration and capacity. | PASS — `test_interview_booking.py` | PASS — `interview_booking_test.dart` | NOT RUN | BLOCKED |
| CAMP-31 | Schedule generation follows first-come-first-served selection order. | PASS — `test_interview_booking.py` | PASS — `interview_lifecycle_test.dart` | NOT RUN | BLOCKED |
| CAMP-32 | Admin reviews a generated schedule and can publish all or a permitted subset. | PASS — `test_interview_booking.py` | PASS — `interview_lifecycle_test.dart` | NOT RUN | BLOCKED |
| CAMP-33 | Unscheduled and expired applicants have consistent status and next-step behavior. | PASS — `test_interview_lifecycle.py` | PASS — `interview_lifecycle_test.dart` | NOT RUN | BLOCKED |
| CAMP-34 | Cancellation is scoped, previewed, reasoned and transactionally recorded. | PASS — `test_interview_lifecycle.py` | PASS — `interview_lifecycle_test.dart` | NOT RUN | BLOCKED |
| CAMP-35 | Attendance outcomes accept only valid state transitions. | PASS — `test_interview_lifecycle.py` | PASS — `interview_lifecycle_test.dart` | NOT RUN | BLOCKED |
| CAMP-36 | Interview notifications and calendar/history details reflect committed changes. | PASS — `test_notifications.py`, `test_interview_lifecycle.py` | PASS — `interview_lifecycle_test.dart`, `in_app_notification_host_test.dart` | NOT RUN | BLOCKED |
| CAMP-46 | Student registration, login and permitted self-profile changes work. | PASS — `test_user_postgresql.py`, `test_account_management.py` | PASS — `widget_test.dart` | NOT RUN | BLOCKED |
| CAMP-47 | Sessions restore securely, multiple remembered accounts remain isolated, logout revokes the selected session, and 401 requires reauthentication. | PASS — auth and portal tests | PASS — `saved_accounts_test.dart`, `role_portal_test.dart` | NOT RUN | BLOCKED |
| CAMP-48 | Profile fields persist with validation and role-appropriate permissions. | PASS — `test_user_postgresql.py`, `test_account_management.py` | PASS — profile coverage in `widget_test.dart` | NOT RUN | BLOCKED |
| CAMP-49 | Profile pictures can be selected, saved and removed without crossing accounts. | PASS — self-scoped account API tests | PASS — `widget_test.dart` | NOT RUN | BLOCKED |
| CAMP-50 | Registration/profile academic choices match the supported catalog and invalid faculty/department pairs are rejected or cleared. | PASS — `test_account_management.py`, `test_user_postgresql.py` | PASS — profile/registration regression suite | NOT RUN | BLOCKED |
| CAMP-51 | Password changes verify the current password; logout clears local session and revokes the server token. | PASS — `test_account_management.py`, `test_user_postgresql.py` | PASS — auth/session regressions | NOT RUN | BLOCKED |
| CAMP-52 | Student Affairs provisioning, role checks and role-specific navigation are server-authorized. | PASS — provisioning, portal and account tests | PASS — `role_portal_test.dart` | NOT RUN | BLOCKED |
| CAMP-56 | Archived clubs remain read-only with reason and retained history. | PASS — `test_event_creation.py`, `test_portal_access.py` | PASS — `role_portal_test.dart` | NOT RUN | BLOCKED |

**Count:** 38 in-scope Stories. The 11 deferred Stories remain `CAMP-37–44` and `CAMP-53–55`; their status has not changed.

## Fresh test cases and observed results

| Case | Expected | Observed | Status |
|---|---|---|---|
| Backend integration and transaction suite | All cases pass on disposable PostgreSQL; migrations upgrade and downgrade without touching personal data. | `261 passed in 266.35s`; disposable PostgreSQL 18 on port 55439 upgraded to head, `alembic check` was clean, downgrade removed the test schema. | PASS |
| Flutter regression suite | Account switching, membership decisions, event workflow, calendar, club UI, interviews and notifications regressions pass. | `85` tests passed after final edits. Earlier failing iterations are retained in `.release-local` logs; the final log is `flutter-full-uat-postlint.log`. | PASS |
| Remembered-account role denial | A 403 from an admin-only route preserves a valid Student token and changes the selected portal to Student; a true 401 still requires reauthentication. | Session restoration and active portal refresh now downgrade/persist the Student portal on 403; saved-account tests retain other accounts. This is automated evidence only. | PASS automation / BLOCKED Android |
| Membership accepted, list refresh forbidden | The successful decision response updates the status, keeps the session, and does not show the sign-in error if the next list refresh returns 403. | Flutter regression simulates POST 200 accepted followed by GET 403; the application remains signed in and displays `Accepted`. Backend authorized decision tests pass. No live Club Admin device session was exercised. | PASS automation / BLOCKED Android |
| Capacity-one FIFO and notifications | Student A confirmed; B and C waitlisted at 1 and 2; cancel A; B confirmed, C moves to 1; B/C receive the corresponding notifications. | PostgreSQL-backed FIFO test verifies promotion, changed position and each account's notification; concurrent cancellation test checks no overbooking. The full mobile reservation suite passes. | PASS automation / BLOCKED Android |
| Event fallback images | Use an event-uploaded image if the API supports one; otherwise use distinct title/category fallback artwork without claiming affiliation. | Event responses currently expose no event-image upload or image field. Flutter uses local event/category fallback artwork; widget regression verifies distinct event art. No storage/schema change was added. | PASS Flutter / BLOCKED Android |
| Interview management | Availability, generated schedule, publication, cancellation and attendance are distinguishable and operable. | Backend lifecycle/partial-publication tests and Flutter availability, schedule, cancellation and attendance regressions pass. No Android screenshot or manual walkthrough was captured. | PASS automation / BLOCKED Android |
| Private database details omitted from this publication. |
| Android and launcher runtime | The final APK opens from the single launcher and is validated on the existing emulator with actual workflow evidence. | One debug APK candidate was built from source commit `754b5fb38ad964dbb15803869475cf27f66256d5` and statically verified (ZIP valid, v2 signature valid, package/activity correct). No emulator was attached, the candidate was not installed, and no launcher package, shortcut update or screenshots were produced. The existing local API and PostgreSQL ports were occupied by the personal demo, so the APK was not directed at that database. | NOT RUN / BLOCKED |

## Evidence logs

- Backend full suite: `.release-local/backend-full-uat.log`
- Backend focused workflow regressions: `.release-local/backend-focused-uat.log`
- Flutter full suite, final run: `.release-local/flutter-full-uat-postlint.log`
- Flutter clean analyzer: `.release-local/flutter-analyze-uat-final.log`
- Dart format check: 57 files, zero changes (`dart format --output=none --set-exit-if-changed mobile/lib mobile/test`)
- Final affected workflow run: `.release-local/flutter-targeted-uat-final.log`
- APK build: `.release-local/final-uat-debug-apk-build.log`
- Candidate APK: `mobile/build/app/outputs/flutter-apk/app-debug.apk`; SHA-256 `36b790633273e2f4a11580e1fe4d32d0eb1614305b7e04573e4f70005fe7edc2`; ZIP check passed; `apksigner verify --verbose` passed with v2 signature; package `com.example.campusconnect`, activity `com.example.campusconnect.MainActivity`.
- Disposable PostgreSQL server: `.release-local/uat-postgres.stdout.log`, `.release-local/uat-postgres.stderr.log`

- Private database details omitted from this publication.
