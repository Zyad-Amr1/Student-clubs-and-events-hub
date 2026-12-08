# Release provenance — final UAT candidate

## Source and build

- Implementation commit: `b18e7ebf98eb6fe8ba747030b77f3453b8c6f730` on `feat/uat-final-improvements`; parent `92121ae1418dc52e667b7021401d27db6b36b4bd`.
- Backend source archive: `backend-source.zip`, Git archive of the commit above; SHA-256 `810B2787519F7B77413F80B4E0AF627D069A4CC132764B756D42E0F5032D08A5`.
- Flutter: stable `3.50.1`, framework revision `ae9b586f34a8443573f82ef57c3bf914a908cbf7`, engine revision `4d35714800b9266b6693a58e1225ecd7e9e45ed7`, Dart `3.14.0`.
- Actual build invocation: `[local path omitted] --packages=[local path omitted] [local path omitted] build apk --debug --no-pub --dart-define=API_BASE_URL=http://10.0.2.2:55692`.
- Build environment: `ANDROID_HOME=[local path omitted]; `JAVA_HOME=[local path omitted] Files\Android\Android Studio\jbr`; `GRADLE_OPTS=-Dorg.gradle.jvmargs=-Xmx3G -Dorg.gradle.workers.max=2 -Dkotlin.compiler.execution.strategy=in-process`.
- APK: `campusconnect-final-debug.apk`, 191,314,361 bytes; package `com.example.campusconnect`; version code `1`; version name `0.1.0`; launcher activity `com.example.campusconnect.MainActivity`.
- APK SHA-256: `CD65D6D131290E086098D1F276E8A1840EF9D092E56B0195B3F91F1A3A9D4FA9`.
- Signer certificate SHA-256: `88aca0cfd2d22e1f577529df5011c9deee591c20aba2cf67fe48c0ba9ffdc071`; matches the previous candidate signer.
- `apksigner verify` and `zipalign -c -v 4` passed. These static checks do not confirm installation or runtime behavior.

## Regression and personal data

- Backend: 264 passed in the final sequential run on disposable PostgreSQL 18, port 55492. One `PytestCacheWarning` reports sandbox denial writing `.pytest_cache`; no test failed.
- Flutter: 93 passed in the full sequential suite.
- Analyzer: no issues found. Formatter: 57 files checked; zero changes.
- Private database details omitted from this publication.
- Private database details omitted from this publication.
- The current local API process state is PID 29512, port 55692, previous implementation `92121ae1418dc52e667b7021401d27db6b36b4bd`. The launcher recognizes this exact prior process identity before replacing it with the packaged backend on the next manual start. The process has not been stopped or restarted for this package delivery.
- Database row counts and image markers are in `UAT-Acceptance-2026-12-07.md`.

## Android, launcher and rollback

- Candidate is not installed or run on Android; no screenshots for this candidate exist. Product Owner acceptance remains pending.
- ADB had no attached device. The 2 GiB AVD remains stopped because a prior boot used about 4.2 GiB of host RAM and current available RAM is lower than that demand. The launcher resource gate is unchanged.
- Current launcher path: `[local path omitted]; existing desktop shortcut: `[local path omitted]
- The immediately previous launcher is preserved at `[local path omitted] Earlier rollback directory `[local path omitted] and the bundled V6/V7 rollback files remain preserved.
- The final per-Story matrix records 25 PASS with automated acceptance evidence and 13 BLOCKED pending targeted manual/runtime evidence; no Story received Android runtime acceptance. All 11 deferred Stories remain deferred. Jira and GitHub were not accessed or modified.