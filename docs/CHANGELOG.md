# Changelog

## 2026-12-09 — RD-3 resource package client: fetch, verify, validate (LOCAL-ONLY)

- **Scope:** owner-approved for RD-3 only (local, nothing user-facing). The SRS does not
  authorize Flutter deployment, so **teacher approval is still pending**. RD-0 decisions 3,
  4 and 10 (signature scheme, key distribution, SRS scope extension) stay OPEN.
- **Not implemented, on purpose:** no package storage or cache, no install/activate/rollback,
  no signature verification, no retry, no resume, no `Range` request, no role-based package
  selection, no route, no screen, and nothing in the app calls the new code. RD-3 writes no
  file anywhere.
- Added `lib/core/resource_delivery/`:
  - `resource_failure.dart` — a sealed `ResourceFailure` set, deliberately independent of
    `features/auth`. `401` is a `ResourceBackendFailure` (the caller returns to sign-in);
    `403`/`429`/`503` are backend failures too, `404` → `ResourceNotFoundFailure`,
    `410` → `ResourceRevokedFailure`, `409` → `ResourceIncompatibleClientFailure`.
  - `package_manifest.dart` — strict `tryParse` parsers for the bootstrap (R1, which also
    carries the package list), the manifest (R3) and the authorization check (R5). Every
    parser returns null instead of throwing; unknown extra keys are ignored.
  - `package_integrity.dart` — `sha256Hex`, the `ManifestVerifier` seam,
    `RejectAllVerifier` (release default: fail closed with `signature_required`) and
    `DevUnsignedVerifier` (debug only; refuses construction outside a debug build).
  - `package_content.dart` — turns verified bytes into validated `ScreenNode`s through the
    RD-2 validator; one rejected screen rejects the whole package.
  - `resource_api_client.dart` — the four R1/R3/R4/R5 calls over Dio, reusing the auth
    client's conventions and the shared cookie jar, with a separate byte transport for the
    archive body.
  - `resource_delivery_service.dart` — bootstrap → select → manifest → content → verify →
    parse, with the app version injected (no `package_info_plus`).
- **Decisions implemented:** content is fetched with
  `maxBytes = min(sum of manifest file bytes, 16 MB)`; a declared `Content-Length` over the
  cap fails before anything is read and the stream aborts on the first chunk over the cap;
  `files[].path` rejects a leading `/`, any `\` and any `..` segment; `DevUnsignedVerifier`
  requires the body digest to equal **both** `files[].sha256` and `archive_sha256`.
- **Gate A addition (1):** an unexpected `304` on the manifest or the content is
  `ResourceInvalidResponseFailure`, because RD-3 sends no conditional headers. An
  unexpected `206` is treated the same way. Both cases have tests.
- **Gate A addition (2):** every new test file stays under ~400 lines; the largest is 397.
- **VERIFIED (assistant ran):** `dart analyze lib/core/resource_delivery
  test/core/resource_delivery`: No issues found. `dart format` was run on the RD-3 files
  only. No `flutter` command was run, so nothing here claims a passing test run.
- **VERIFIED:** `pubspec.yaml` and `pubspec.lock` were not edited by this work. The owner
  added `crypto: ^3.0.8` with `flutter pub add crypto` before RD-3 started, and RD-3 uses it
  for SHA-256; no other dependency was added.
- **UNVERIFIED (owner, Gate B):** `flutter analyze` and `flutter test`. The baseline line
  from the owner's pre-RD-3 run arrived as an unpasted placeholder, so the RD-3 test count is
  **not** compared against a recorded baseline in this entry.
- **New tests:** `test/core/resource_delivery/` — `resource_failure_test.dart`,
  `package_manifest_test.dart`, `package_manifest_files_test.dart`,
  `package_authorization_test.dart`, `package_integrity_test.dart`,
  `package_content_test.dart`, `resource_api_client_test.dart`,
  `resource_api_client_authorization_test.dart`,
  `resource_api_client_content_test.dart`, `resource_delivery_service_test.dart`,
  `resource_delivery_service_failure_test.dart`, plus the shared
  `resource_test_support.dart` and `service_test_support.dart` harnesses (no `flutter_test`
  widget pump is involved: these are unit tests over parsers, hashes and a scripted Dio
  adapter).
- Updated `docs/architecture/MOBILE_RESOURCE_ARCHITECTURE_SPECIFICATION.md` §4 with one
  paragraph describing the as-built pilot format, and added
  `docs/testing/RD-3-RESOURCE-DELIVERY-REPORT.md`.

## 2026-12-06 — RD-2 local package validator and component renderer (LOCAL-ONLY)

- **Scope:** owner-approved for RD-2 only (local, nothing user-facing). The SRS does
  not authorize Flutter deployment, so **teacher approval is still pending**. RD-0
  decisions 3, 4 and 10 (signature scheme, key distribution, SRS scope extension)
  stay OPEN.
- **Not implemented, on purpose:** no download, no HTTP call, no ZIP/archive handling,
  no signature or hashing, no local package storage, no role-based package selection,
  no new route or screen, and nothing in the app calls the new code.
- Added `lib/core/resource_delivery/`: a typed immutable model
  (`package_models.dart`), a strict validator (`package_validator.dart`) and a renderer
  (`package_renderer.dart`, which accepts a validated `ScreenNode` only and maps tones
  to theme colours — never to raw colours, sizes or pixels from package data).
- **Implemented types (12):** `screen`, `section`, `heading`, `text`, `label`,
  `keyValue`, `card`, `list`, `badge`, `notice`, `divider`, `spacer`.
- **Rejected with `unsupported_type` (5):** `actionButton`, `table`, `image`, `icon`,
  `progress`. Unknown types are `unknown_type`; unknown properties, wrong value types,
  unknown enum tokens and malformed shapes are errors, never ignored, and the validator
  never throws on bad input.
- **RD-2 limits chosen here:** max depth 8 (the root `screen` is depth 1), max 500
  nodes, max 500 characters per string, max 50 children per `screen`/`section`/`list`,
  plus the §2 limits (`screen.id` matches `^[a-z0-9_]{1,40}$`, `heading` ≤ 80, `text`
  ≤ 500, `label` ≤ 40, `keyValue` ≤ 120 each, `badge` ≤ 24, `notice` ≤ 300) and the §2
  per-screen maxima per type.
- **Forbidden content:** any string containing `://`, `javascript:` or `<` followed by
  a letter is rejected. `data:` is rejected only as a data URI (`data:` plus optional
  spaces and a MIME type, `;base64` or a comma), so `Student data: see below` and
  `Metadata: total 5` pass while `data:text/html;base64,AAAA` does not. Known
  false positives: `javascript:` inside ordinary prose (for example `see javascript:`),
  a `<` immediately followed by a letter (for example `a<b`), and any legitimate text
  containing `://`.
- **VERIFIED:** no new dependency; no `pubspec.*`, `lib/app/*`, auth, router, `android/`,
  `env/` or server change, and `pubspec.lock` is untouched.
- **VERIFIED (owner ran):** `flutter analyze`: No issues found; `flutter test`: 294 passed,
  0 failed (152 baseline + 142 new). New files:
  `test/core/resource_delivery/package_validator_test.dart` and
  `test/core/resource_delivery/package_renderer_test.dart`.
- Updated `docs/architecture/MOBILE_COMPONENT_CATALOGUE.md` §10 only: the renderer and
  catalogue-validation rows, plus the implemented / `unsupported_type` table.

## 2026-12-06 — RD-1 active role context (role-context plumbing)

- **VERIFIED (baseline):** the owner ran `flutter test` on the clean tree `f9dd9f6`
  before this change: **116 passed, 0 failed** (`01:21 +116: All tests passed!`),
  with `pubspec.lock` unchanged.
- **VERIFIED (owner ran):** `flutter analyze`: No issues found; `flutter test`:
  152 passed, 0 failed (116 baseline + 36 new). Manual test against the real
  server: **UNVERIFIED (pending)**.
- **Scope:** owner-approved extension (RD-0 prerequisites P2 and P3). The SRS does
  not authorize Flutter deployment, so **teacher approval is still pending**.
- Added `RoleContext`/`RoleChoice` parsing for the server's optional
  `role_context` object. Absent or malformed becomes `null` and never breaks
  sign-in; only debug builds log the reason.
- The signed-in screen shows the active role. A selector appears only when the
  server enables role context and offers more than one choice, and it is disabled
  while a request is in flight.
- Role switching posts `{role_id}` to `auth/role-context/` and changes the UI only
  after the server's 200. A 503/403 keeps the previous role and shows a short
  message; a 401 means the session expired, so the app returns to the
  unauthenticated state and the router sends the user to sign-in.
- No new dependency; no `pubspec.*`, `android/`, `env/`, router, sign-in, sign-up,
  recovery, logout or server change. `docs/architecture/AUTHENTICATION.md` gained
  an "Active role context" section.

## 2026-12-06 — RD-0 mobile resource delivery (documentation only)

- **VERIFIED:** No application code, dependency, Android manifest, endpoint, migration or server file was
  changed. `pubspec.yaml` still reads `0.2.3+4`; `lib/` and `test/` are untouched. `flutter analyze` and
  `flutter test` were not run because RD-0 prohibited those commands.
- **VERIFIED:** Server repository left on branch `main` at `4956bf5c64e374a9c04b3af0daadbd97e8a5f850` with
  its single pre-existing `Start-CTUG-LAN.ps1` modification.
- **VERIFIED (read-only inspection):** the six apps without routes (`announcements`, `clearance`,
  `group_rating`, `notifications`, `reports`, `support`) have no `urls.py` and are not mounted in
  `backend/config/urls.py`; the mount test — not `views.py` size — is the implementation test.
- **REPORTED:** role context is implemented and gated server-side but the client never parses
  `role_context` and never calls `auth/role-context/`; `/home` remains the only authenticated screen.
- **PROPOSED, NOT IMPLEMENTED:** hybrid versioned resource packages, an allowlisted component catalogue, the
  storage/verification model, five (recommended: four) resource endpoints, and the threat model. All status
  labels are PROPOSED; the SRS does not authorize Flutter deployment.
- **UNVERIFIED:** whether role context is enabled in the owner's runtime (D2); the current permission/service
  catalogue counts beyond the 99/112 test assertions; the "10 services" claim; the AI Development Skill file.
- Added `docs/architecture/MOBILE_RESOURCE_ARCHITECTURE_SPECIFICATION.md`,
  `docs/architecture/MOBILE_COMPONENT_CATALOGUE.md`,
  `docs/architecture/MOBILE_RESOURCE_STORAGE_SPECIFICATION.md`,
  `docs/testing/RD-0-MOBILE-RESOURCE-AUDIT.md`, and three proposals under
  `docs/reference/server-proposals/`.

## 2026-11-20 — v0.2.3 demo release

- **VERIFIED:** Since v0.2.0, added in-app code-based password recovery
  (`9ef33d1`), staged Student sign-up verification with HTTP 202 status/resend
  handling (`cadb37f`, `1f08dd4`), the School Information note and updated
  sign-up label (`7eb70d9`, `e3b9163`), keyboard-fixed auth background and
  header (`dfedea0`), and debug-only startup error logging (`490a4c2`).
- **VERIFIED:** DEBUG arm64-v8a split APK for trusted networks and test accounts
  only. It requires a backend supporting code-based password recovery and
  Student registration verification.
- **UNVERIFIED:** A delivered email code and completed recovery or sign-up flow
  against the real backend.
- **UNVERIFIED:** SHA-256: `[pending build]`; owner-test result:
  `[pending owner test]`.

## 2026-11-20 — UI fixes and local testing

- **VERIFIED:** `dfedea0` keeps the auth background fixed when the keyboard
  opens and lets the header title ellipsize; the 411×891 header geometry test
  matches the baseline within 0.1 px.
- **VERIFIED:** `490a4c2` logs startup exception type, message, and stack only
  in debug builds; release logging behavior is unchanged.
- **REPORTED:** The earlier 39 px overflow occurred in widget tests at 360 px
  with the wide test font and debug-only gear; other measured layouts did not
  show it. The local 0.2.1 release APK built without compile-time config showed
  the fallback screen on a phone and was not released.
- **VERIFIED:** `AppConfig.fromEnvironment()` requires compiled `APP_ENV` and
  `API_BASE_URL`; `pubspec.yaml` still reads `0.2.0+1`.
- **REPORTED:** v0.2.2 has not been released. The intended demo command is
  `flutter build apk --debug --split-per-abi --dart-define-from-file=env\demo.example.json`.
- **VERIFIED:** Connection diagnostics for CSRF-cookie retention and clearer
  transport messages are not implemented.
- **UNVERIFIED:** Real-phone layout, complete real-backend sign-up and recovery
  with delivered codes, a real HTTPS certificate test, and the v0.2.2 demo
  build and release remain open.

## 2026-11-19 — Sign-up and email verification

- **VERIFIED:** Added the Student-only, display-only School Information note
  (`7eb70d9`). It adds no form inputs and does not change the nine-field
  registration request.
- **VERIFIED:** Changed the sign-up button label to `Proceed Email
  Verification` (`e3b9163`); the “Already registered? Sign In” row was
  unchanged.
- **VERIFIED:** Corrected the registration response contract
  (`1f08dd4`): registration/status/resend expect HTTP 202 with
  endpoint-appropriate body statuses; verification and cancellation expect
  HTTP 200.
- **REPORTED:** Runtime observation: registration returned HTTP 202 and the
  status request returned HTTP 202. A successful resend returning HTTP 202 is
  confirmed by backend source, not runtime; the only resend response observed
  at runtime was HTTP 503 `delivery_failed`.
- **REPORTED:** A focused text-scale 2.0 test reported an existing password
  field overflow, also with the old button label. The current test suite does
  not cover text scale 2.0.
- **UNVERIFIED:** The complete real-backend flow with a delivered email, the
  appearance on a real phone, and Instructor registration.
- Validation: **VERIFIED** — `flutter analyze --no-pub` printed
  `No issues found! (ran in 38.2s)`; `flutter test --no-pub` printed
  `00:20 +116: All tests passed!`.

## 2026-11-17 — Password recovery matches the server

- The old School ID and reset-link screen no longer matched the server; it was
  replaced by the in-app email, code, and new-password flow. No backend,
  package, or Android changes were made.
- Validation: `flutter analyze` and `flutter test` passed.

## 2026-11-15 — Phase 5 password-recovery request

- Added the public forgot-password request screen, CSRF-protected API request,
  neutral response handling, and mocked API, validation, and route tests.
- Recovery links continue in the browser; no in-app reset, deep link, backend,
  package, or Android changes were made.
- Validation: `flutter analyze` passed; `flutter test` passed all 76 tests.

## 2026-11-16 — Debug Server settings and startup hardening

- Server settings stages 1–3 added persisted debug URL selection, connection
  testing, and debug-only any-host cleartext (`252b881`, `beb05e2`, `84993ab`).
- Documented/approved settings (`61cd16f`, `1dd72fe`, `b580613`); release APK
  inspection found `INTERNET` but no network security config; cleartext is blocked.
- Startup hardening in `cd6a941` bounds secure-storage waits and falls back
  safely. Set version `0.2.0+1` (`052719c`) and added `env/demo.example.json`
  (`a5701cd`).

## 2026-11-17 — Flutter CI

- Added pinned GitHub Actions workflow for Flutter analysis and tests on pushes
  to `main` and pull requests; no build or secrets.

## 2026-11-16 — GitHub mobile release

- Tag `v0.2.0` (title: `CTU-G Mobile v0.2.0-demo`); marked as a pre-release on 2026-11-16.
- DEBUG, `arm64-v8a` only: `app-arm64-v8a-debug.apk`; SHA-256
  `1289d9f08d99fb391bd55bbc89c0114c763486b5e37940f266ff1154a0d39da3`
  (matches the split-ABI build of `a5701cd`).
- Owner-tested on a real phone: starts, Server settings connects, and sign in works.
  Debug/demo only: plain HTTP, any typed address; trusted networks and test accounts only.

## 2026-11-15 — Debug cleartext and version 0.1.0

- Added debug cleartext for hotspot and current LAN demo addresses
  (`9896b3c`, `4794b0d`); set version `0.1.0+1` (`2cce8c2`).

## 2026-11-14 — Branding

- Moved and styled the web-like brand header/logo (`72942ae`) and added and
  refined the CTU-G launcher icon (`dad1a7d`, `080648b`).

## 2026-11-14 — Phase 4 authentication wrap-up

- Added the short mobile authentication reference and verified release APK
  permissions/network configuration; analysis and all 57 Flutter tests passed.
- Added an explicit pending-account generic-message widget test. Real-server
  Sign Up, pending-account, and rate-limit checks remain unverified.

## 2026-11-14 — Phase 4A reference snapshot and approval-scoping docs

- Copied the approved backend reference set verbatim into `docs/reference/backend/` and verified SHA-256 matches for each file.
- Added `docs/reference/backend/README.md` documenting the original repository, source commit, copy date, allowed usage, and the requirement to re-verify backend contracts before implementation.
- Added the Phase 4A feasibility, decision, backend requirements, and spike test-plan documents under `docs/testing/` and `docs/architecture/`.
- Added the mobile SRS addendum proposal to support explicit approval before any mobile auth implementation or isolated backend test is authorized.
- Documentation only; no backend change, dependency change, Android manifest change, or Flutter implementation was made.

## 2026-11-12 — Phase 3 inspection documentation

- Added backend API, authentication, role/permission, mobile API contract,
  backend proposal, proposed ADR-005, and Phase 3 evidence documentation.
- Recorded verified source facts separately from proposals and unresolved
  decisions. Documentation only; no application code, dependency, manifest
  or backend change; not pushed.
- Mobile authentication remains a proposal conditional on SRS approval and a
  separately approved, not-yet-designed isolated spike.

## 2026-11-12 — Phase 2 network audit

- Added emulator/device development network examples and a test that validates
  every tracked environment example through `AppConfig.fromValues`, including
  rejection of the production placeholder.
- Documented the live backend integration audit, development network
  architecture, runbook, and ADR-004. No backend, network-client, manifest,
  firewall, or authentication changes were made.
- Stage A: T1, T2, T3, and T5 passed. T6 through `adb reverse` is recorded as
  failed/inconclusive with cause undetermined and method-limited; the
  temporary reverse mapping was removed. T4/T7 were blocked because the active
  Wi-Fi profile was Public; T8 was not tested because no physical phone was
  available.
- The user reported accidentally starting an additional loopback Django
  `StatReloader` instance after T1; both processes were stopped before
  approved Stage A checks. That unapproved instance may have written ignored
  `__pycache__` files in the protected repository; their presence was not
  verified. The final protected-repository check did not inspect ignored files.
- The user also reports viewing Django admin pages in their own browser
  outside the test plan at about 14:49–14:50. Only GETs were observed and the
  user reports making no admin changes; possible session/audit-log side effects
  were not verified. These requests are not Phase 2 test evidence.
- Django `DEBUG=True` produced a detailed invalid-Host error page; this
  reinforces keeping the development server loopback-only.
- The built release manifest permission status remains unverified.

## 2026-11-12 — Phase 1 runtime verification

- Verified a debug build, installation, and launch on the existing
  `Medium_Phone` emulator with the development configuration. The app process
  remained stable for 30 seconds, and the captured logcat contained none of
  the checked crash/configuration markers. The user had previously confirmed
  the startup screen text; the agent did not visually inspect it.
- Documented the user's resolution for the emulator initially appearing
  offline in ADB. See [Development Environment](setup/DEVELOPMENT_ENVIRONMENT.md)
  and [Phase 1 Test Report](testing/PHASE-1-TEST-REPORT.md) for attribution and
  evidence.
- The local DevTools options ignore rule was committed separately as
  `23360a8` (`Ignore local DevTools options file`).
- Android Studio UI integration and the built release manifest permission
  status remain unverified.

## 2026-11-12 — Phase 1 follow-up corrections

- Initial foundation commit: `c288b12`.
- Corrected the stale foundation changelog entry and recorded this follow-up.
- Ignored `.vscode/` because local editor configuration is machine-specific;
  shared launch configurations can be committed deliberately later with an
  explicit `!` exception.
- Updated the package description to `CTU-G Workspace mobile client for
  Android.`; no dependency or version changed.
- At the time of this follow-up, runtime verification was still pending because
  the existing `emulator-5554` was last observed offline. The later runtime
  verification is recorded above. Android Studio UI integration remains
  unverified.

## 2026-11-12 — Phase 1 foundation

- Created an independent Android Flutter project `ctug_mobile` with
  applicationId/namespace `com.ctug.ctug_mobile`.
- Added compile-time environment validation, Riverpod configuration provider,
  GoRouter startup route, Material 3 theme, and the CTU-G initialized screen.
- Added three environment examples and 17 configuration/widget/router tests.
- Added Git ignore and line-ending rules; set repository-local Git author.
- Changed only the main Android manifest label to `CTU-G`.
- Documented that untouched Flutter-generated debug/profile manifests contain
  the template `INTERNET` permission (approved Phase 1 exception); no networking
  code or HTTP package dependency exists. Release manifest permission status
  was not verified.
- Added architecture, backend snapshot baseline, setup, ADR, and test-report
  documentation.
- Checks at that point: dependency resolution, dependency graph, format,
  analyzer, all tests, and debug APK build passed. Runtime had not yet been
  verified because ADB reported the existing emulator offline.
- `.vscode` was an allowed-but-optional entry; the folder was empty before
  creation, and no files were deleted.
- Backend changes: none.
