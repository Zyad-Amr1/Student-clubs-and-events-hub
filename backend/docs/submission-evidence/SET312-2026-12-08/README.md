# CampusConnect - SET312 final testing evidence

**Current candidate:** `2441323d49f6bf481e12e8651558e8784b8e88c1` (implementation commit).
**Current acceptance status:** The Product Owner reports manual verification of the final candidate's specified interview workflows. That scoped evidence does not establish full-app sign-off.

This update records the final direct-booking candidate, the separately authorized personal migration, scoped Product Owner manual results, and remaining evidence limits. Earlier candidate hashes and test counts below remain historical records for the build named in those sections. Secure cold startup and saved-account switching were manually verified on the previous candidate only. Post-interview attendance recording remains automated-only evidence.

## Final candidate and migration update - 2026-12-08

- Backend and Flutter full regressions for implementation commit 244: 264 backend and 94 Flutter passed. Analyzer, formatting and Ruff results are in [release provenance](release-provenance.md). These suites were not repeated for the database-only migration.
- Current APK SHA-256: `6282BD1AA23DE6586C22E21113899004F03166ED06C550C9EE031BFFA4CE29B7`. Current backend archive SHA-256: `A939A270AE225B9454F364C5E5F70121051938726E8A040B53D197B56EFBBA16`.
- Private database details omitted from this publication.
- Private database details omitted from this publication.
- All 18 table counts, four image-reference fingerprints and all eight timed/published appointment hashes match pre/post migration. No existing rows were changed. `pg_amcheck` was unavailable because the extension is not installed; it was not installed.
- Private database details omitted from this publication.
- The exact APK was not installed and no Android screenshots or runtime booking were captured. Release remains HOLD until PO visual and interaction review.

---

## Historical evidence

# CampusConnect — SET312 final testing evidence

**Verification date:** 2026-12-08\
**Candidate source:** `b18e7ebf98eb6fe8ba747030b77f3453b8c6f730`\
**Branch:** `feat/uat-final-improvements`\
**Acceptance scope:** The Product Owner reports manual verification for the interview flows listed in the acceptance matrix. Full-app Product Owner sign-off remains separate.

This package records final automated verification for the corrected candidate and the evidence still needed for academic Android acceptance. `PASS` in the Story matrix means the listed automated acceptance evidence passed. It does not mean that the APK was installed, run or accepted on Android.

## Candidate provenance

- The cold-start authentication gate and compact interview-management correction are in implementation commit `b18e7ebf98eb6fe8ba747030b77f3453b8c6f730`, parent `92121ae1418dc52e667b7021401d27db6b36b4bd`.
- The deployed debug APK is `[local path omitted]; SHA-256 `CD65D6D131290E086098D1F276E8A1840EF9D092E56B0195B3F91F1A3A9D4FA9`.
- The matching backend source archive is `[local path omitted]; SHA-256 `810B2787519F7B77413F80B4E0AF627D069A4CC132764B756D42E0F5032D08A5`.
- Launcher script `[local path omitted] SHA-256 `F0137517CA5C914463D86436669F5122C61AE507B114801E2E16CB600A570078`; entry command `Start CampusConnect.cmd` SHA-256 `9A4B9F79227AA7C78B8234BDEDAC8F86B620A26D9E61B39D9C8B5A578B3ADE90`. The 15-entry launcher manifest file SHA-256 is `FFA8BD5B2BD6DA9227EF5FB60A650D82E8D83C426E466ADF2064C22B504E69DB`; all entries matched during verification.
- The APK package/activity are `com.example.campusconnect` / `com.example.campusconnect.MainActivity`; signer SHA-256 `88aca0cfd2d22e1f577529df5011c9deee591c20aba2cf67fe48c0ba9ffdc071`.
- Flutter was stable `3.50.1`, framework `ae9b586f34a8443573f82ef57c3bf914a908cbf7`, engine `4d35714800b9266b6693a58e1225ecd7e9e45ed7`, Dart `3.14.0`.
- The exact build command and environment are recorded in [release-provenance.md](release-provenance.md).
- No new APK was built for this verification. The source and binary remain those of implementation commit `b18e7eb`; documentation commits do not alter the candidate.

## Test strategy and results

| Layer | Command / target | Result | Limits |
|---|---|---|---|
| Backend unit, integration and BDD | `python -m pytest -q`; disposable PostgreSQL 18 on `127.0.0.1:55492`, database `campusconnect_auth_test` | **264 passed** in 260.53 seconds | One `PytestCacheWarning`: the sandbox denied writing `.pytest_cache`; application tests passed. |
| Flutter unit and widget regression | Final full suite reported for the candidate | **94 passed** | Runs in Flutter's test harness with mocked transports; it is not an APK runtime test. The included `flutter-regression.log` records the earlier 93-test run. |
| Flutter analyzer | `flutter analyze` | **No issues found** | Candidate source unchanged. |
| Dart formatting | `dart format --output=none --set-exit-if-changed lib test` | **57 files, 0 changed** | Read-only formatting check. |
| Automated Android integration | `mobile/integration_test/` suites | **NOT RUN** | The scoped manual interview results are recorded separately; this does not claim that the automated on-device integration suite ran. |

The four raw outputs are included beside this document: `backend-regression.log`, `flutter-regression.log`, `flutter-analyzer.log`, and `dart-format.log`.

| Evidence file | SHA-256 |
|---|---|
| `backend-regression.log` | `BC0B69CFB15AB903086F8CFCE25772BDB67E889FFFB8724FAD0EFB9AB150E73E` |
| `flutter-regression.log` | `E1AD37077DD38AF0E65515EEBDE2A29EE8A8D436577C698100F857745EDECDDA` |
| `flutter-analyzer.log` | `C12B4B1E9E3B95FC135248AB24AB8008A5B2FACB52775C626C0DA14CFFA5FABD` |
| `dart-format.log` | `00F9F9D3F9029EC281982A1E2E52415AE8E385BDD4F91D013F36A94588726D29` |

- Private database details omitted from this publication.

## Evidence index

The expanded per-Story matrix is in [acceptance-matrix.md](acceptance-matrix.md). It records 25 independently PASS automated Stories and 13 BLOCKED Stories: CAMP-28–36, CAMP-47, CAMP-48, CAMP-50 and CAMP-51. Evidence IDs in that matrix map to the following source files, exercised by the full passing suites unless explicitly marked as Android integration:

| ID | Automated evidence |
|---|---|
| `BDD-CLUB` | Gherkin feature `features/campusconnect_scenarios.feature`; executable steps `backend/tests/bdd/test_club_discovery_bdd.py`. Scenarios cover approved discovery, unauthorized access, Student Affairs denial, nonpublic events and indistinguishable hidden-club results. |
| `BE-CLUB` | `backend/tests/test_club_management.py`, `test_club_admin_assignment.py`, `test_club_head.py`, `test_club_gallery.py`, and `test_role_access_corrections.py`. |
| `BE-EVENT` | `backend/tests/test_event_creation.py`, `test_event_submission.py`, `test_event_approval.py`, and `test_event_model.py`. |
| `BE-RSVP` | `backend/tests/test_event_reservations.py`: duplicate and capacity enforcement, concurrent cancellation, FIFO promotion, account scoping and eligible-event rules. |
| `BE-MEMBER` | `backend/tests/test_membership_applications.py`: submission, scope, acceptance, rejection and persisted decisions. |
| `BE-NOTIF` | `backend/tests/test_notifications.py` and membership/reservation notification assertions. |
| `BE-INTERVIEW` | `backend/tests/test_interview_booking.py` and `test_interview_lifecycle.py`: ended availability, capacity, FCFS, breaks, incremental scheduling, publication, cancellation and attendance. |
| `BE-AUTH` | `backend/tests/test_registration.py`, `test_account_management.py`, `test_user.py`, and `test_auth_resource_limits.py`. |
| `BE-SEC` | `backend/tests/test_portal_access.py`, `test_role_access_corrections.py`, and authorization assertions in the club, event and reservation suites. |
| `FE-AUTH` | `mobile/test/api_client_test.dart`, `saved_accounts_test.dart`, `role_portal_test.dart`, and cold-start cases in `widget_test.dart`. |
| `FE-CLUB` | `mobile/test/widget_test.dart`, `club_requests_test.dart`, `membership_discovery_test.dart`, and `club_gallery_test.dart`. |
| `FE-EVENT` | `mobile/test/event_workflow_test.dart` and event-related widget cases. |
| `FE-RSVP` | `mobile/test/reservation_flow_test.dart`: reservation, cancellation, calendar and retry states. |
| `FE-MEMBER` | `mobile/test/membership_discovery_test.dart`. |
| `FE-NOTIF` | `mobile/test/in_app_notification_host_test.dart`. |
| `FE-INTERVIEW` | `mobile/test/interview_booking_test.dart` and `interview_lifecycle_test.dart`, including the redesigned admin tabs and expired-day feedback. |
| `FE-PROFILE` | Profile-picture UI in `mobile/test/widget_test.dart`; profile-field and academic catalog API validation in `backend/tests/test_account_management.py`. No Flutter widget case currently covers profile-field or academic-dropdown interaction. |
| `FE-GALLERY` | `mobile/test/club_gallery_test.dart` and gallery API checks in `backend/tests/test_club_gallery.py`. |
| `ANDROID-IT` | `mobile/integration_test/auth_acceptance_test.dart`, `club_discovery_acceptance_test.dart`, and `reservation_calendar_acceptance_test.dart`. These real Android/Keystore/live-backend suites exist but **were not run** in this verification. See [android-integration-runbook.md](android-integration-runbook.md) for the isolated acceptance-environment procedure. |

The passing suites include automated coverage for input validation, server authorization, 401/403 handling, membership decisions, notification scoping, event capacity, FIFO ordering, interview availability, and account-vault behavior. The vault tests use test storage and do not enumerate the Product Owner's physical Android Keystore.

## Manual end-to-end cases and runtime result

| Case | Candidate workflow | Expected evidence | Result |
|---|---|---|---|
| `E2E-AUTH-01` | Terminate the process, launch the installed candidate, inspect startup before signing in. | Email/password screen; no dashboard, protected route or saved identity visible. | **BLOCKED** — no Android device; candidate not installed/run. |
| `E2E-AUTH-02` | Sign in, background/resume, switch between valid remembered accounts; exercise revoked/expired session and logout. | Live process session survives background/resume; valid switch needs no password; expired/revoked account requires authentication; logout gates protected routes. | **BLOCKED** — privileged sign-in and Android Keystore not exercised. |
| `E2E-AUTH-03` | Deliver a notification/deep link and use Back before sign-in. | No protected page or saved identity appears before authentication. | **BLOCKED** — Android intent/notification delivery not exercised. |
| `E2E-AUTH-04` | Change password with current-password verification, then authenticate and confirm session behavior. | Wrong current password is rejected; valid change works; revoked sessions require sign-in. | **BLOCKED** — API tests pass; password-change screen and real session flow not run on Android. |
| `E2E-LAUNCH-01` | Start from the existing desktop shortcut and allow its resource checks to run. | Candidate launcher starts only when its RAM/hardware gates pass; packaged backend/API health is shown. | **BLOCKED** — no ADB device; 4,278 MiB free is near, and slightly below, the prior ~4.2 GiB observed AVD demand; safe startup remains deferred although the configured 3,072 MiB floor passes. |
| `E2E-PERSIST-01` | Restart the backend and application using the candidate's approved test environment. | Disposable records and published schedule remain consistent; no personal data is targeted. | **NOT RUN** — requires a running isolated acceptance environment. |
| `E2E-CLUB-01` | Student discovers/searches clubs; Student Affairs reviews a disposable request and grants scoped administration. | Only approved active clubs shown; scoped permissions and notifications persist. | **NOT RUN on Android** — backend and widget evidence passed. |
| `E2E-EVENT-01` | Admin creates/submits event; Student Affairs approves/rejects; student reserves/cancels. | Correct publication, capacity, FIFO position/promotion and notices. | **NOT RUN on Android** — backend and widget evidence passed. |
| `E2E-MEMBER-01` | Apply, accept/reject, retry duplicate and view state-specific notification. | Correct state, no session invalidation, no duplicate application. | **NOT RUN on Android** — backend and widget evidence passed. |
| `E2E-INTERVIEW-01` | Configure ten-minute interviews/five-minute breaks; generate, publish, add a later applicant and regenerate. | Confirmed time unchanged; subsequent FCFS slot follows the break; student sees notice and calendar entry. | **BLOCKED** — redesigned screens not viewed on the target APK. |
| `E2E-INTERVIEW-02` | Select an ended day; test insufficient capacity, extension, cancellation and attendance. | Clear disabled expired-day feedback; server rejection; correct availability and attendance rules. | **BLOCKED** — backend/widget checks passed; Android runtime not run. |
| `E2E-PROFILE-01` | Edit profile fields and academic selections; try an invalid faculty/department pair. | Valid fields persist; invalid academic pair is rejected with clear UI feedback. | **BLOCKED** — backend API checks pass; profile-field and dropdown UI were not exercised. |
| `E2E-PROFILE-02` | Select, save and remove a profile picture; verify account isolation. | Picture state is persisted to the active account and removal is confirmed. | **NOT RUN on Android** — widget and backend image-control evidence passed. |
| `E2E-UI-01` | Check responsive layout, keyboard navigation, loading/empty/error states and retry on-device. | Important titles/actions remain legible and touchable; failures provide retry or clear feedback. | **BLOCKED** — no candidate Android runtime. |

### Runtime blocker and shortest safe procedure

- `adb devices -l` returned no devices. `emulator -list-avds` lists `Medium_Phone_API_37.0`; it remains stopped and configured at 2,048 MiB guest RAM.
- A fresh host-memory sample at 2026-12-08 16:45:55 +02:00 reported 4,278 MiB available. This clears the unchanged 3,072 MiB launcher floor for the 2 GiB AVD, but remains slightly below the prior approximately 4.2 GiB host-memory demand. With no physical Android device and no practical headroom, the AVD and launcher were left stopped. No lower-RAM AVD profile was tested and no safety gate was changed. C: had about 8.7 GiB free and D: about 11.88 GiB free; disk was not the blocker.
- A prior AVD boot consumed about 4.2 GiB of host RAM. No lower-RAM profile was tried, and no safety threshold was changed.
- No candidate APK installation, Android end-to-end flow, cold-process test, in-place upgrade, or candidate screenshot exists. Earlier-version screenshots are not presented as evidence for this build.
- The existing local API on port 55692 was left untouched; PID 29512 is the previous implementation and the current launcher recognizes it for replacement on the next start. The launcher was not started during this verification.

- Private database details omitted from this publication.

## Personal data and migration evidence

- Private database details omitted from this publication.
- Its existing Alembic revision is `0018_interview_breaks`; no personal migration was run. The backend test migration upgrade/check/downgrade used only the empty disposable port-55492 database.
- Private database details omitted from this publication.
- The previously recorded inventory has 22 users, 9 clubs, 29 membership applications, 11 reservations, 10 interview selections, 7 notifications and 24 gallery-image references. No application-data clear, uninstall, secure-storage write, password reset, personal-row mutation or image-storage write was performed. The latest regression run used only port 55492 and Flutter test fixtures.
- Existing saved identities were not re-enumerated on a device. Source and widget tests show cold startup and Remember opt-out do not delete vault records; the installed personal vault was not touched. The 0018 revision was confirmed in the preceding read-only acceptance check. A fresh direct `psql` re-read failed because no password was supplied; no password was retrieved or requested, and no database operation was performed.

## Defect history and limitations

1. Cold startup previously restored an authenticated route and exposed the saved-account chooser. The explicit startup authentication gate is implemented and widget/API regressions pass. Actual process termination/relaunch and Android Keystore preservation remain unverified.
2. Interview management previously stacked repetitive sections and omitted the latest booking context from the admin application response. Compact Applicants/Schedule tabs and booking enrichment are implemented; Flutter/backend tests pass. Visual acceptance on the target APK remains unverified.
3. Expired interview-day availability is disabled with clear student feedback and rejected by the backend; automated regressions pass.
4. The test run found no confirmed Critical or High application defect. The pytest cache warning is a local permission warning and did not fail a test.

All 11 deferred Stories remain deferred. The Product Owner performs every Jira transition manually. No Jira or GitHub access or changes occurred.
