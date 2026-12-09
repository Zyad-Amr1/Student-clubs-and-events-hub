# P0 Final Coverage and Release Evidence

The initial local coverage snapshot was captured at `81d0c55b36f70fb6660fe98072bc08ba0290ef8e`; its application source matches the Docker integration baseline `1a89ca19d6b64c47d48f92839ede70061692c4bd`. The coverage candidate `4f9e848e85e9101ad02081f53f3982b0a5a20dda` is based directly on that baseline. Fresh GitHub Actions results for the consolidated candidate are recorded below.

## Final consolidated candidate CI (2026-12-09)

The following GitHub Actions run completed successfully for PR #39 candidate `d7fbe0f0868eb8c777eed2d90becc7a7863a5b2c`. The production app source did not change from the integration baseline in this consolidation. Two previous complete runs on the same app and test source measured 93.09% and 92.97%; this final run measured 93.13%, so the report uses the latest value. Both exceed the 80% gate.

| Check | Result |
| --- | --- |
| Backend checks | 278 passed, one warning, 352.61 seconds; **93.13% (2,330/2,502 statements)**. The 80% gate passed. |
| Flutter student journey | 109 passed, 2 skipped; **83.42% (5,051/6,055 lines)** across all 43 Dart production files. The 80% gate passed; formatting, analyzer, and Android debug build passed. |
| Alembic and application BDD | Migration upgrade/check/downgrade/re-upgrade passed; **9 passed** in the combined existing and cross-workflow BDD suite. |
| Flutter/FastAPI/PostgreSQL integration | **2 passed**; disposable PostgreSQL provisioning, readiness, and live cross-component scenarios passed. |
| Lab 6 and Lab 7 assignment | Lab 6 **21 passed at 100% branch coverage**; Lab 7 **11 passed**; Behave **7 scenarios and 29 steps passed**; Ruff passed. |

Current backend package coverage from the CI coverage.py report:

| Backend package | Coverage |
| --- | ---: |
| `app` root modules | 90.58% (125/138) |
| `app/auth` | 92.37% (484/524) |
| `app/clubs` | 91.29% (1,080/1,183) |
| `app/events` | 95.40% (332/348) |
| `app/models` | 100.00% (285/285) |
| `app/notifications` | 100.00% (24/24) |

The backend modules below 80% are `app/auth/provision_student_affairs.py` (78.49%), `app/config.py` (71.88%), and `app/database.py` (78.57%). All production modules are included in the denominator.

The Actions run links and retained artifacts are:

- [Backend checks and `backend-coverage` artifact](https://github.com/Zyad-Amr1/Student-clubs-and-events-hub/actions/runs/48393662679) — coverage XML and HTML; expires 2027-03-09.
- [Flutter journey and `flutter-coverage-lcov` artifact](https://github.com/Zyad-Amr1/Student-clubs-and-events-hub/actions/runs/48393662488) — LCOV; expires 2027-03-09.
- [Alembic, BDD, and Flutter/API/PostgreSQL integration](https://github.com/Zyad-Amr1/Student-clubs-and-events-hub/actions/runs/48393662580).
- [Lab 6/Lab 7 assignment checks](https://github.com/Zyad-Amr1/Student-clubs-and-events-hub/actions/runs/48393662653).

The combined application BDD run executes nine wrappers; the earlier isolated Gherkin report counts eight named product scenarios. The combined mobile/API/PostgreSQL job ran two Flutter integration tests. These are automated checks, not a physical Android device session.

The staged cloud migration utility's six tests passed in an earlier separate local run, but the utility test file is not part of this repository candidate; the backend Actions log explicitly reported that no such test file was present. Those six tests are not included in the 278-test CI count or the coverage denominator.


## Backend

- The final GitHub Actions run passed the 278-test suite with one warning in 352.61 seconds.
- The latest standard CI coverage.py report is **93.13% (2,330/2,502 statements)** using pytest-cov 7.1.0 and coverage.py 7.18.0. Every `backend/app/**/*.py` module is represented; no production module is excluded.
- Six tests for the staged migration utility passed in a separate earlier local run; that utility test file is not tracked in this candidate or run in current CI.
- The standalone Gherkin run passed eight product scenarios. The final combined CI BDD job passed nine wrappers, including the cross-workflow check.

| Backend package | Coverage |
| --- | ---: |
| `app` root modules | 90.58% (125/138) |
| `app/auth` | 92.37% (484/524) |
| `app/clubs` | 91.29% (1,080/1,183) |
| `app/events` | 95.40% (332/348) |
| `app/models` | 100.00% (285/285) |
| `app/notifications` | 100.00% (24/24) |

Modules below 80% are `app/auth/provision_student_affairs.py` (78.49%), `app/config.py` (71.88%), and `app/database.py` (78.57%). The complete per-file missing-line report is in `backend/coverage/backend-html/`; the standard XML report is `backend/coverage/backend-coverage.xml`.

Reproduce on the disposable PostgreSQL service used by CI, from `backend/`:

```powershell
python -m pip install -r requirements-dev.txt
$env:CAMPUSCONNECT_AUTH_TEST_PG_PORT = '55486'
python -m pytest -q --ignore=tests/test_cloud_demo_migration.py `
  --cov-config=coverage.ini --cov=app --cov-report=term-missing `
  --cov-report=xml:coverage/backend-coverage.xml `
  --cov-report=html:coverage/backend-html --cov-fail-under=80
```

The disposable cluster must be empty and listen on the selected non-default test port. Do not point this command at a personal or Railway database.

The separate migration utility safety command is `python -m pytest -q tests/test_cloud_demo_migration.py`; it uses no database. The eight executable feature scenarios can be rerun with:

```powershell
$env:CAMPUSCONNECT_AUTH_TEST_PG_PORT = '55486'
python -m pytest -vv -k 'e2e_onboarding_club_event_waitlist or club_head_revocation_transfers or deactivated_waitlisted_student or approved_club_discovery or unauthorized_access or student_affairs_cannot_browse or club_details_hide_nonpublic or hidden_clubs_are_not_disclosed' tests/bdd/test_club_discovery_bdd.py tests/bdd/test_cross_workflow_integration_bdd.py
```

## Flutter

- Complete suite: **109 passed, 2 skipped**; coverage collection completed without the earlier VM service disconnection when run serially.
- Latest GitHub Actions production line coverage: **83.42% (5,051/6,055 executable lines)** across all **43** production Dart files. The earlier local run measured 83.37%.
- `lib/app/routes.dart` contains only compile-time route constants and has zero executable lines. Flutter therefore emits no instrumented lines for that source; `mobile/tool/check_coverage.dart` verifies the source remains constants-only and adds a zero-line LCOV record. It does not add covered or uncovered executable lines.
- Formatting check: passed, zero files changed.
- Flutter analyzer: passed, no issues found.

| Flutter module (earlier local breakdown; latest aggregate is above) | Coverage |
| --- | ---: |
| `app` | 81.62% (573/702) |
| `core` | 88.88% (743/836) |
| `features/auth` | 83.83% (674/804) |
| `features/clubs` | 81.29% (2,003/2,464) |
| `features/events` | 82.35% (779/946) |
| `main.dart` | 100.00% (2/2) |
| `shared` | 91.03% (274/301) |

In the earlier local module breakdown, the priority files measured `club_requests_screen.dart` 86.07%, `club_cover_photo.dart` 98.84%, `club_lifecycle_screen.dart` 89.96%, and `account_screens.dart` 87.35%. Other files below 80% include `portal_role.dart`, `club_management_form.dart`, `club_details_screen.dart`, `saved_accounts_screen.dart`, `create_event_screen.dart`, `student_home.dart`, `profile_screen.dart`, and `design.dart`. The two placeholder screens have one covered line out of two each. All executable production source files are present in LCOV.

From `mobile/`, CI-equivalent commands are:

```powershell
flutter test --coverage --concurrency=1 --reporter expanded --timeout 60s
dart run tool/check_coverage.dart
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze
```

The local run used the Flutter SDK's bundled `flutter_tools.snapshot` because the `flutter` launcher hangs in this shell. From `mobile/`, the exact passing test command was:

```powershell
& 'C:\FlutterSDK\flutter\bin\cache\dart-sdk\bin\dart.exe' `
  'C:\FlutterSDK\flutter\bin\cache\flutter_tools.snapshot' `
  --no-version-check test --no-pub --coverage --concurrency=1 `
  --reporter expanded --timeout 60s
```

The final LCOV file is `mobile/coverage/lcov.info`.

## CI and Gherkin

`backend-ci.yml` now installs `backend/requirements-dev.txt`, reports terminal/XML/HTML coverage, enforces 80%, excludes the staged migration utility test from baseline coverage, runs that test separately only when present, and uploads the reports. `flutter-student-journey.yml` collects serial coverage, enforces 80% across production Dart sources, and uploads LCOV. The coverage gates and artifact uploads have now run successfully on the candidate.

All five candidate PR checks passed on `d7fbe0f0868eb8c777eed2d90becc7a7863a5b2c`. The commit was pushed as a fast-forward to PR #39; PR #39 remains open. No Jira changes, main merge, branch deletion, or release tag were made.

## Railway live acceptance handoff

`backend/scripts/accept_railway_demo_api.ps1` is prepared and PowerShell syntax-checked. It pins requests to the Railway HTTPS production host, reads synthetic passwords from the existing Windows-protected CLIXML file, prompts securely for the existing Student Affairs password, and never prints tokens or passwords. It checks the DB health endpoint, role boundaries, all nine expected clubs, at least 24 gallery images, at least one logo, at least 15 upcoming catalogue events, event approval, capacity-one FIFO promotion, and the My Events reservations API.

After the owner completes the import and confirms the synthetic Club Admin is assigned to AIESEC, run from the repository root in the same Windows user session that owns the CLIXML file:

```powershell
.\backend\scripts\accept_railway_demo_api.ps1 -RunId 'live-20261209-1'
```

This creates one persistent, future capacity-one acceptance event. It cancels Student A's reservation, leaves Student B confirmed, and leaves Student C at waitlist position one. Reusing the same RunId is refused before any event write. The script has not been run because owner confirmation of the imported catalogue, AIESEC administrator assignment, and persistent-write authorization has not been received.

The script verifies the API reservation feed, not an Android runtime session. After it passes, the short device check is: sign in as Student B, open **My Events**, open the new event details, then confirm Student C shows waitlist position one after refreshing. Existing Flutter tests cover the calendar and cancellation UI behavior.
