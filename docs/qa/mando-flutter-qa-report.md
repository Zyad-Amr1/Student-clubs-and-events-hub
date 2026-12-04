# Mando Flutter QA Report

## Scope reviewed
- Flutter application source supplied in `app.zip`
- Existing Flutter test suite supplied in `api_client_test.zip` (9 Dart test files)

## Existing baseline reported by the project owner
- `flutter test --reporter expanded`: 45 tests passed
- `flutter analyze`: no issues found
- These are user-provided execution results from the local Windows environment; they were not rerun in this review environment.

## Review observations
- Existing tests cover authentication/session security, registration/login/logout, club discovery and pagination, club details, event reservations/calendar cancellation, role portals, and interview booking/lifecycle.
- The supplied source and tests do not include `pubspec.yaml`, Android/iOS project files, or `integration_test/`; therefore this review cannot verify dependency resolution, native integration tests, or reproduce the local test run.

## QA-only change prepared
Updated `mobile/test/widget_test.dart` with two narrow-viewport regression tests:
1. Authentication registration form remains scrollable at a 320x640 logical-pixel viewport.
2. Club discovery renders and exposes its search field at a 320x640 logical-pixel viewport.

No production source, backend code, or dependency files were changed.

## Verification status
- Existing baseline: passed according to the supplied terminal output (45 tests; analyzer clean).
- New tests: added but **not executed** in this environment because the Flutter SDK and complete Flutter project root (`pubspec.yaml`) were not supplied.
- Do not mark the new tests as passed until they are run locally.

## Required local verification
From `mobile/`:
```powershell
flutter test test\widget_test.dart --reporter expanded
flutter analyze
flutter test --reporter expanded
```

Then inspect:
```powershell
git status --short --branch
git diff -- mobile/lib backend
git diff -- mobile/test/widget_test.dart
```

Only after the new tests pass should the QA test file and this report be committed and pushed on `test/mando-flutter-qa`. Do not use `git add .`; the three `*-source.txt` scratch files previously observed should remain untracked and excluded.
