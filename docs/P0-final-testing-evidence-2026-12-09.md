# P0 Final Coverage and Release Evidence

Measured on `integration/campusconnect-final` at `81d0c55b36f70fb6660fe98072bc08ba0290ef8e`. Tracked production and test paths (`backend/app`, `backend/tests`, `features`, `mobile/lib`, `mobile/test`) match Docker release candidate `1a89ca19d6b64c47d48f92839ede70061692c4bd`. The review commit is based directly on that Docker release candidate.

## Backend

- Baseline release-candidate suite: **278 passed**, one existing AnyIO/Pytest deprecation warning, 258.09 seconds.
- Standard line coverage: **92.72% (2,190/2,362 statements)** using pytest-cov 7.1.0 and coverage.py 7.18.0. Every `backend/app/**/*.py` module is represented; no production module is excluded.
- The six tests in the separately staged `tests/test_cloud_demo_migration.py` were run separately: **6 passed**, one warning. They are not part of the release-candidate coverage denominator.
- The standalone Gherkin run collected the eight scenario wrappers: **8 passed**, one non-Gherkin discovery regression test deselected, one warning.

| Backend package | Coverage |
| --- | ---: |
| `app` root modules | 90.51% (124/137) |
| `app/auth` | 91.97% (458/498) |
| `app/clubs` | 90.64% (998/1,101) |
| `app/events` | 94.95% (301/317) |
| `app/models` | 100.00% (285/285) |
| `app/notifications` | 100.00% (24/24) |

Modules below 80% are `app/auth/provision_student_affairs.py` (78.49%), `app/config.py` (70.97%), and `app/database.py` (78.57%). The complete per-file missing-line report is in `backend/coverage/backend-html/`; the standard XML report is `backend/coverage/backend-coverage.xml`.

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
- Production line coverage: **83.37% (5,048/6,055 executable lines)** across all **43** production Dart files.
- `lib/app/routes.dart` contains only compile-time route constants and has zero executable lines. Flutter therefore emits no instrumented lines for that source; `mobile/tool/check_coverage.dart` verifies the source remains constants-only and adds a zero-line LCOV record. It does not add covered or uncovered executable lines.
- Formatting check: passed, zero files changed.
- Flutter analyzer: passed, no issues found.

| Flutter module | Coverage |
| --- | ---: |
| `app` | 81.62% (573/702) |
| `core` | 88.88% (743/836) |
| `features/auth` | 83.83% (674/804) |
| `features/clubs` | 81.29% (2,003/2,464) |
| `features/events` | 82.35% (779/946) |
| `main.dart` | 100.00% (2/2) |
| `shared` | 91.03% (274/301) |

The priority files now measure `club_requests_screen.dart` 86.07%, `club_cover_photo.dart` 98.84%, `club_lifecycle_screen.dart` 89.96%, and `account_screens.dart` 87.35%. Other files below 80% include `portal_role.dart`, `club_management_form.dart`, `club_details_screen.dart`, `saved_accounts_screen.dart`, `create_event_screen.dart`, `student_home.dart`, `profile_screen.dart`, and `design.dart`. The two placeholder screens have one covered line out of two each. All executable production source files are present in LCOV.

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

`backend-ci.yml` now installs `backend/requirements-dev.txt`, reports terminal/XML/HTML coverage, enforces 80%, excludes the staged migration utility test from baseline coverage, runs that test separately only when present, and uploads the reports. `flutter-student-journey.yml` collects serial coverage, enforces 80% across production Dart sources, and uploads LCOV. These local workflow changes have not been pushed, so their new GitHub checks are pending owner review.

Read-only status checks for release commit `1a89ca1` are green: Backend checks, Flutter student journey, Cross-component integration/reproducible setup, and Railway deployment. No GitHub or Jira writes were made.

## Railway live acceptance handoff

`backend/scripts/accept_railway_demo_api.ps1` is prepared and PowerShell syntax-checked. It pins requests to the Railway HTTPS production host, reads synthetic passwords from the existing Windows-protected CLIXML file, prompts securely for the existing Student Affairs password, and never prints tokens or passwords. It checks the DB health endpoint, role boundaries, all nine expected clubs, at least 24 gallery images, at least one logo, at least 15 upcoming catalogue events, event approval, capacity-one FIFO promotion, and the My Events reservations API.

After the owner completes the import and confirms the synthetic Club Admin is assigned to AIESEC, run from the repository root in the same Windows user session that owns the CLIXML file:

```powershell
.\backend\scripts\accept_railway_demo_api.ps1 -RunId 'live-20261209-1'
```

This creates one persistent, future capacity-one acceptance event. It cancels Student A's reservation, leaves Student B confirmed, and leaves Student C at waitlist position one. Reusing the same RunId is refused before any event write. The script has not been run because the owner's Railway import is still pending.

The script verifies the API reservation feed, not an Android runtime session. After it passes, the short device check is: sign in as Student B, open **My Events**, open the new event details, then confirm Student C shows waitlist position one after refreshing. Existing Flutter tests cover the calendar and cancellation UI behavior.
