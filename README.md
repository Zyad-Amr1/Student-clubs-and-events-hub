# CampusConnect — Student Clubs and Events Hub

CampusConnect is an Android application and FastAPI service for discovering university clubs and events, managing club membership and interviews, reviewing club and event requests, reserving event seats, and tracking a student's events.

## Release status

The final integration candidate is maintained on `integration/campusconnect-final` while review is in progress. The Railway backend and PostgreSQL readiness endpoint have returned healthy. The production catalogue import and Club Admin-to-AIESEC assignment still require owner confirmation and live acceptance; see [final testing evidence](docs/P0-final-testing-evidence-2026-12-09.md).

## Product capabilities

- Student registration, login, logout, profile management, password changes, and role-aware navigation.
- Approved active club discovery with category/search filtering, club details, cover photos, and gallery images.
- Club creation requests, membership applications, interview-required applications, and interview-slot booking.
- Club-scoped administration for event drafts and submissions.
- Student Affairs review of club and event requests, including event approval or rejection.
- Published event discovery, capacity-limited reservations, FIFO waiting lists, cancellation, and automatic promotion.
- A My Events calendar and event notifications.

## Architecture

```mermaid
flowchart LR
  A[Flutter Android app] -->|HTTPS JSON API| B[FastAPI v1]
  B --> C[Authentication and role checks]
  B --> D[Clubs, events, memberships, interviews, reservations, notifications]
  C --> E[SQLAlchemy session and models]
  D --> E
  E --> F[(PostgreSQL)]
  G[Alembic migrations] --> F
  H[GitHub Actions] --> I[Backend, Flutter, BDD and integration checks]
```

The Flutter client calls the versioned API and stores authenticated sessions with Android Keystore-backed encryption. FastAPI enforces account and club-scoped permissions on the server. SQLAlchemy manages persistence, while Alembic applies the ordered schema history. Reservation and promotion operations use database transactions and PostgreSQL locking to enforce capacity and queue order.

## Technology

| Component | Technology |
| --- | --- |
| Android client | Flutter and Dart |
| API | Python 3.12, FastAPI, Pydantic, SQLAlchemy |
| Database | PostgreSQL 18 |
| Schema changes | Alembic |
| Local services | Docker Engine and Docker Compose |
| CI | GitHub Actions |
| Agile and academic evidence | Jira baseline, executable Gherkin, weekly and lab deliverables |

## Run the backend and database with Docker

Prerequisites: Git, Docker Desktop with Linux containers, and Docker Compose v2.

1. Copy `.env.example` to `.env` at the repository root.
2. Set a generated URL-safe `POSTGRES_PASSWORD` and an independent random `JWT_SECRET_KEY` in `.env`. Keep `.env` private; it is ignored by Git.
3. Start the database, apply Alembic migrations, and start the API:

```powershell
Copy-Item .env.example .env
# Edit .env locally, then:
docker compose up --build -d
```

The Compose migration service applies the current Alembic head before the API starts. Check readiness and open the API docs:

```powershell
curl.exe -fsS http://127.0.0.1:8000/api/v1/health/db
Start-Process http://127.0.0.1:8000/docs
```

The API is bound to loopback by default. Compose stores PostgreSQL data in the named `postgres-data` volume. `docker compose down` preserves that volume; do not use `docker compose down --volumes` when you need to keep local data.

For backend-only setup, PostgreSQL configuration, and disposable PostgreSQL test instructions, see [backend/README.md](backend/README.md).

## Run the Android application

Install the Flutter SDK and Android SDK, start an emulator or connect a device, then:

```powershell
Set-Location mobile
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

The `10.0.2.2` address is for an Android emulator reaching a host API bound on the development computer. Use an HTTPS endpoint on a physical device. The Flutter client rejects non-HTTPS URLs outside the permitted debug emulator host. See [mobile/README.md](mobile/README.md) for device and platform details.

## Database migrations

The checked-in migration chain is under `backend/migrations/versions`; its current head is `0019_interview_slot_unique`. Docker Compose applies migrations through the `migrate` service. For a separately configured local backend, run from `backend/` with `DATABASE_URL` set to the intended development or disposable database:

```powershell
python -m alembic current
python -m alembic upgrade head
python -m alembic check
```

Review generated migrations before applying them. Never point development or test commands at the personal demo database or Railway production unless a reviewed procedure explicitly requires it.

## Tests and quality checks

The release candidate includes backend unit/API tests, Flutter unit and widget tests, PostgreSQL-backed integration checks, and executable Gherkin scenarios.

```powershell
# Backend, from backend/ with dependencies installed
python -m pytest -q

# Flutter, from mobile/
flutter test --coverage --concurrency=1 --reporter expanded --timeout 60s
dart run tool/check_coverage.dart
dart format --output=none --set-exit-if-changed lib test tool
flutter analyze
```

The latest successful candidate CI recorded 278 backend tests passing at 93.13% coverage and 109 Flutter tests passing with 2 skipped at 83.42% coverage across all 43 production Dart files. The combined application BDD run passed 9 wrappers, and the Flutter/API/PostgreSQL integration job passed 2 tests. The Lab 6/Lab 7 workflow passed 21 Lab 6 tests at 100% branch coverage, 11 Lab 7 unit tests, and 7 Behave scenarios. Both release coverage gates require 80%. Per-module results, reproducing commands, artifact links, and a distinction between candidate CI and prior scratch migration tests are in [P0 final testing evidence](docs/P0-final-testing-evidence-2026-12-09.md).

The eight product acceptance scenarios are consolidated in [CampusConnect Gherkin scenarios](features/campusconnect_scenarios.feature).

GitHub Actions runs backend coverage, Flutter coverage/analyzer/format checks, cross-component PostgreSQL and Flutter/API scenarios, and the Lab 6/Lab 7 assignment checks for the pull request. The [successful candidate GitHub Actions run](https://github.com/Zyad-Amr1/Student-clubs-and-events-hub/actions/runs/48393662679) uploaded backend XML/HTML coverage, and the [Flutter run](https://github.com/Zyad-Amr1/Student-clubs-and-events-hub/actions/runs/48393662488) uploaded LCOV.

## Deployment

The deployed API is `https://student-clubs-and-events-hub-production.up.railway.app`. The database readiness endpoint is `/api/v1/health/db` and OpenAPI documentation is at `/docs`. The health endpoint returned `{"status":"ok"}` on a fresh read-only check on 2026-12-09. Confirm the imported catalogue and Club Admin assignment, then run the authorized API acceptance procedure in the [release evidence](docs/P0-final-testing-evidence-2026-12-09.md). The acceptance procedure creates a persistent capacity-one demonstration event and must only be run after the owner approves those live writes.

## Project and academic records

- Architecture, backend contracts, Docker setup, and development instructions: [backend README](backend/README.md) and [mobile README](mobile/README.md).
- Agile planning deliverables: [docs/week4](docs/week4/).
- Lab 6 source, tests, and reports: [lab6](lab6/); Lab 7 source and tests: [lab7](lab7/).
- Independent QA and test evidence: [QA report](docs/qa/LOCAL_INTEGRATION_QA_2026-12-07.md) and [final testing evidence](docs/P0-final-testing-evidence-2026-12-09.md).
- PR and branch dispositions: [final repository consolidation audit](docs/final-repository-consolidation-audit-2026-12-09.md).
