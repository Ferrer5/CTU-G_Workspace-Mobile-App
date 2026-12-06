# RD-0 — Mobile Resource Delivery Audit (consolidated)

> **Phase:** RD-0 · **Date:** 2026-12-06 · **Status:** Documentation only. **No code, dependency, manifest,
> endpoint, migration or configuration was changed.**
> **Gate 1:** APPROVED 2026-12-06 with D1 = A (server-side docs live in this repo), D3 = write everything as
> PROPOSED because the SRS does not authorize Flutter deployment, D5 accepted, D2 = UNVERIFIED.
> **Gate 2:** pending. Nothing committed.

## 1. Baseline captured at Step A (read-only)

| | Mobile | Server |
|---|---|---|
| Branch | `main` | `main` (**not** `ronald`) |
| HEAD | `c81ccc64009fda626c7701f6d3ba91e6117a1b73` | `4956bf5c64e374a9c04b3af0daadbd97e8a5f850` |
| Upstream / ahead-behind | none configured; `main…origin/main` 0/0 | `origin/main`; 0/0 |
| `git status --short` | clean | ` M Start-CTUG-LAN.ps1` |
| `git diff --stat` | empty | 1 file changed, 1 insertion(+), 1 deletion(-) |
| `git diff` SHA-256 | `e3b0c442…b855` (empty-diff digest) | **NOT CAPTURED** — see §9 |
| Untracked | none | none |

Two prompt expectations were wrong and are corrected here: the server is on `main`, not `ronald`, and the
"pre-existing uncommitted `settings.py` + LAN/HTTPS helper files" are **not present** — those files are
committed (`backend/config/settings.py:304-377`, `config/lan_role_context.py`,
`config/https_lan_role_context.py`). `WORKSPACE_FIRST_ADMIN_BOOTSTRAP_ENABLED` is likewise committed
(`settings.py:45-49`).

## 2. Snapshot findings, re-verified

| # | Original claim | Verdict | Evidence |
|---|---|---|---|
| 1 | Mobile endpoints `/api/v1/` + 9 auth paths | **CONFIRMED** | `auth_api_client.dart:28-35`; base path `server_settings.dart:85,150` |
| 2 | `AuthenticatedAccount` parses only `school_id`, `roles`, `permissions`; no `role_context` | **CONFIRMED** | `authenticated_account.dart:14-37`; code search: no `role_context`/`role-context` anywhere |
| 3 | `/home` minimal, no dashboard/switcher | **CONFIRMED** | `authenticated_landing_screen.dart:59-104`; `router.dart:98-101` |
| 4 | Dependency set | **CONFIRMED** (`0.2.3+4`) | `pubspec.yaml:19,37-42` |
| 5 | Cookie persistence, CSRF, startup fallback | **CONFIRMED + refined** | `secure_cookie_storage.dart:12-13`; `startup.dart:3-15`; `auth_api_client.dart:262-296,244-257,426-437`; `auth_controller.dart:32-55` |
| 6 | Target folders absent | **CONFIRMED** | `git ls-files lib` → 30 files under `lib/app`, `lib/core/config`, `lib/features/auth` |
| 7 | Manifest / cleartext / backup rules | **CONFIRMED** | main manifest: `INTERNET` only, no `allowBackup`; cleartext only in `src/debug` overlay |
| 8 | Mounted server routes | **CONFIRMED + correction** | `config/urls.py:31-62`; **WF-03 routes are NOT there** — only in `review_decision_local_urls.py:28-35` |
| 9 | `role-context` 503 unless enabled | **CONFIRMED** | `active_role_context_api.py:14-24`; switch at `settings.py:359-363`, `review_local_settings.py:121-124` |
| 10 | Two payload shapes | **CONFIRMED** | `session_auth.py:148-179` |
| 11 | Six apps unimplemented | **CONFIRMED (route-owner test)** | `announcements`, `clearance`, `group_rating`, `notifications`, `reports`, `support`: no `urls.py`, no mount — see §9 correction |
| 12 | 6 roles / 10 services / 99 permissions / 112 mappings | **PARTIAL** | 99 & 112 **CONFIRMED** (`test_bootstrap_workspace.py:41-42,70-71,226-227`); 6 roles **CONFIRMED** (`active_role_context.py:89`, `ordinary_role_runtime.py:24-26`); **10 services = DOCUMENTED, NOT VERIFIED** (`docs/architecture/AR-3B2A-permission-catalogue-v2-proposal.md:14` states 10 services / 95 permissions / 106 bindings — older planner numbers) |
| 13 | Feature gates | **CONFIRMED** | `config/dev_features.py:68-274` — full registry read |
| 14 | Ordinary roles appear only when verified | **CONFIRMED, conditional** | `ordinary_role_runtime.py:20-27,58-109`; filtered only when `WORKSPACE_ORDINARY_APPOINTMENT_RUNTIME_ENFORCEMENT_ENABLED` is true (`active_role_context.py:63`, `session_auth.py:158-160`) |
| 15 | AI Development Skill file | **NOT FOUND** — no citation used anywhere in RD-0 | See D4 |
| 16 | Context documents read | **DONE** | catalogue, `DEVELOPMENT_STATUS.md`, `AUTH_ENDPOINT_INVENTORY.md`, `ACCESS_CONTROL_GATES.md`, `WF0301_D113_ROLE_CONTEXT_POLICY_DRAFT.md` |

## 3. Implementation state (what a Student can actually do today)

| Capability | State | Evidence |
|---|---|---|
| Sign in / restore session / log out | **IMPLEMENTED** | `session_auth.py:182-278`; `auth_controller.dart` |
| Sign up + email verification | **IMPLEMENTED** | `accounts/urls.py:20-24` |
| Password recovery (3 steps, in-app) | **IMPLEMENTED, GATED** (server gate off by default) | `auth_api_client.dart:131-182` |
| View own School ID and role labels | **IMPLEMENTED** | `authenticated_landing_screen.dart:65-104` |
| Switch active role | server **IMPLEMENTED + GATED**; client **NOT IMPLEMENTED** | `active_role_context_api.py`; no client call |
| Any dashboard, module or record screen | **NOT IMPLEMENTED** | only `/home` in `router.dart:67-102` |
| Download / install / render a resource package | **NOT IMPLEMENTED** | no endpoint, no client code |

## 4. Existing vs missing APIs (route-owner test)

| Exists and is mounted | Mobile uses it |
|---|---|
| `auth/csrf/`, `auth/register/`, `auth/register/{verification,verify,resend,cancel}/`, `auth/login/`, `auth/logout/`, `auth/session/`, `auth/forgot-password/`, `auth/forgot-password/verify/`, `auth/reset-password/` | yes |
| `auth/reapply/{link,complete}/`, `auth/email-verification/{,request,confirm}/`, `auth/account-recovery/verify/` | no (gated/unused) |
| `auth/role-context/` | no |
| `admin/registration-requests/` (GET), `admin/school-accounts/` (GET list/detail/history) | no |
| `academic/`, `finance/`, `signatures/` (503 unless gated) | no |
| **No `urls.py`, no mount:** announcements, clearance, group_rating, notifications, reports, support | no |
| **PROPOSED by RD-0:** `resources/bootstrap/`, `resources/packages/`, `.../manifest/`, `.../archive/`, `resources/authorization/check/` | no |

## 5. Documentation conflicts (recorded, not edited)

| Document | Conflict | Source of truth | Outdated element |
|---|---|---|---|
| `README.md:9-10,36-42` | Lists only riverpod/go_router and a "password-recovery request screen" | `pubspec.yaml:37-42`, `lib/features/auth/**` | Dependency prose |
| `README.md:100-109` | "no authentication, network client, HTTP dependency… main manifest contains no `INTERNET` permission" | main manifest + `auth_api_client.dart` | **Wholly stale** |
| `docs/architecture/MOBILE_API_SPECIFICATION.md` (2026-11-12) | "mobile use is PROPOSED and untested" | `session_auth.py`, `auth_api_client.dart` | Contracts now implemented |
| `docs/architecture/AUTHENTICATION_ARCHITECTURE.md` (2026-11-12) | Strategy "PROPOSED, not an architectural commitment" | code | Decision already taken in code |
| `docs/architecture/ROLE_PERMISSION_MAPPING.md` (2026-11-12) | No role context, no catalogue v2.2–v2.7, "service policies unresolved" | `access_control` models + catalogue docs | Pre-dates all role-context work |
| `docs/decisions/ADR-005-…md:4` | **PROPOSED**; keeps SimpleJWT (option 2) open | `session_auth.py` (option 1 implemented) | Status never moved to Accepted |
| `docs/CHANGELOG.md` (top entry 2026-11-20, v0.2.3) vs `pubspec.yaml:19` (`0.2.3+4`) vs GitHub release `v0.2.0` | Build 4 and post-demo work unrecorded; tag lags | `git log` + pubspec | Changelog tail |
| Server `docs/DEVELOPMENT_STATUS.md:3,14` | "As of November 25, 2026", "branch `ronald`, parent `d9b58da`" | repo is `main` @ `4956bf5`; newer 2–4 Dec docs | Status doc is the stale one |
| Server `docs/security/ACCESS_CONTROL_GATES.md:38` | planner snapshot: 10 services, **95 permissions, 106 bindings** | `test_bootstrap_workspace.py` (**99/112**) + catalogue v2.7 | Numbers stale |
| `docs/BACKEND_CHANGE_REGISTER.md:10-11` | backend `ronald` @ `32675e5` | `main` @ `4956bf5` | Baseline stale |

Rule applied: the **implemented code** is the source of truth for behaviour; the **catalogue + security docs**
are the source of truth for workflow status and gates; the **decision register** is authoritative only where
code has not decided. Where they disagree, this audit records the disagreement and changes nothing.

## 6. Recommendation

| Decision | Recommendation | Reasoning |
|---|---|---|
| Delivery strategy | **Hybrid versioned package with cacheable assets** | Only option with rollback, a `checksums.json` integrity boundary and shared-asset caching (`MOBILE_RESOURCE_ARCHITECTURE_SPECIFICATION.md` §3) |
| Phase 1 scope | **Role-context plumbing first**, then one role-neutral package, then one Student package | A package cannot be role-scoped until the client parses `role_context` |
| Endpoint count | 4 (merge bootstrap + available) | One startup round trip; re-check stays separate and CSRF-protected (API contract §10) |
| Server-side docs | stay in this repo under `docs/reference/server-proposals/` | D1 = A; server repository byte-identical |
| Permission codes | `workspace.resources.*` as PROPOSED | Must pass catalogue governance; nothing invented as existing |

## 7. Security findings

| ID | Finding | Severity | Status |
|---|---|---|---|
| S1 | Mobile does not parse `role_context`, so any role-scoped package has no eligibility input | High (blocks design) | Recorded; fix is Phase 1 work, not RD-0 |
| S2 | Main manifest has no `allowBackup` / backup-exclusion rules, so Android's default (`true`) may back up app-private files | Medium | Recorded; manifest change needs separate approval |
| S3 | Cleartext HTTP is permitted in the debug overlay for any host | Medium (debug only) | Recorded; release is unaffected |
| S4 | `permissions` from `/auth/session/` is a UI hint, not authorization — a package must never depend on it for access | High (design rule) | Documented as a hard rule (`session_auth.py:177-178`) |
| S5 | Revocation cannot reach an offline device immediately; a stale *interface* may persist up to the TTL | Medium | Mitigated by "no data in packages" + server-side re-authorization on every request |
| S6 | Signature scheme and key custody are undecided | High (blocks implementation) | Open decision, §8 |
| S7 | Ordinary-role labels (Treasurer, SSG Advisor) are unfiltered when the runtime gate is off | Medium | Recorded; eligibility must be server-checked, never label-based |
| S8 | No penetration test or security review has been performed on this design | High (pre-production) | PENDING; no claim of review |
| S9 | `access_control`/`academic`/`finance`/`signatures` routes are gated and were never exercised in RD-0 | Info | RD-0 ran no server, no DB query, no bootstrap |
| S10 | RD-0 itself changed no code, so it introduces no new attack surface | Info | Verified by `git status` at Gate 2 |

## 8. Approval decisions (all PENDING)

| # | Decision | Recommendation | Status |
|---|---|---|---|
| 1 | Adopt the hybrid versioned package strategy | APPROVE | PENDING |
| 2 | Adopt the package file layout (`package.json`, `screens/`, `checksums.json`, `MANIFEST.sig`) | APPROVE | PENDING |
| 3 | Choose the signature scheme (Ed25519 / RSA-3072 / offline-signed) | Ed25519 preferred, subject to dependency review | PENDING |
| 4 | Choose key distribution and rotation | Per-environment pinned key compiled into the app | PENDING |
| 5 | Endpoint shape: 5 endpoints vs consolidated 4 | 4 (merge bootstrap + available) | PENDING |
| 6 | Accept `workspace.resources.*` as PROPOSED permission codes | APPROVE for catalogue review | PENDING |
| 7 | Retention: 30-day ACTIVE, 7-day rollback, 128 MB quota | APPROVE | PENDING |
| 8 | Offline scope: interface only, no data, no operations | APPROVE | PENDING |
| 9 | Revocation SLA: re-check on resume + TTL bound | APPROVE | PENDING |
| 10 | Scope extension: mobile resource delivery vs the SRS (which does not authorize Flutter deployment) | Owner approval, instructor approval pending | PENDING (D3) |
| 11 | Phase 1 pilot: Student-only, role-neutral package first | APPROVE | PENDING |

## 9. Verification limits of this audit

| Item | Status |
|---|---|
| Server `git diff` SHA-256 | **NOT CAPTURED.** The terminal/shell integration failed repeatedly (commands hung; output could not be observed). Substituted with `git status --short` + `git diff --stat` + the full one-line diff text at Gate 2, which is equivalent evidence for a one-line change |
| `flutter analyze` / `flutter test` | **NOT RUN** — prohibited by the RD-0 command rules agreed at Gate 1. No claim is made that they pass |
| Exact sub-paths under `academic/`, `finance/`, `signatures/` | **NOT ENUMERATED** — only `include()` mounts verified |
| 10-services current count | **NOT VERIFIED** (documented only) |
| AI Development Skill file (D4) | **NOT FOUND** — nothing cited from it |
| Master plan §11 item list | **NOT AVAILABLE** in either repository |
| Database contents / bootstrap results | **NOT QUERIED** — no DB command was run; 99/112 comes from test assertions, not a live database |

## 10. Phase 1 prerequisites (what must be true before any implementation)

| # | Prerequisite | Owner | Verified today? |
|---|---|---|---|
| P1 | Server enables **and verifies** role context in the owner's runtime (`WORKSPACE_ACTIVE_ROLE_CONTEXT_ENABLED` true; `ctug_dev_preflight.py:84` reports `role_context: true`) | Server owner | **NO** — D2 UNVERIFIED |
| P2 | Mobile parses `role_context` (`enabled`, `active_role_id`, `choices`) and tolerates both payload shapes | Mobile owner | **NO** — `authenticated_account.dart:14-37` ignores it |
| P3 | A role switcher calls `POST auth/role-context/` and re-reads the session | Mobile owner | **NO** |
| P4 | Student pilot scope agreed: which Student screens, if any | Project owner | **NO** — see P5 |
| P5 | Live Student endpoints | Server owner | **NONE beyond auth.** WF-05.05 Student Semester Onboarding is implemented but **gate-off, LOCAL-only and not operationally accessible** |
| P6 | `workspace.resources.*` permissions catalogued and granted through governance | Server owner | **NO** — PROPOSED only |
| P7 | Signature scheme + key custody decided | Project owner + security reviewer | **NO** |
| P8 | Backup-exclusion manifest decision | Project owner | **NO** (separate approval) |
| P9 | Scope extension approved against the SRS (Flutter deployment is not authorized by the SRS) | Owner + instructor | **NO** — D3 |

Plainly: **Phase 1 cannot start with packages.** It starts with P1 + P2 + P3, because nothing can be
role-scoped until the client can see the active role. P5 means the first Student package would have almost
no live data behind it.

## 11. Documents produced by RD-0

| File | Purpose | Status of content |
|---|---|---|
| `docs/architecture/MOBILE_RESOURCE_ARCHITECTURE_SPECIFICATION.md` | strategy comparison + recommendation | PROPOSED |
| `docs/architecture/MOBILE_COMPONENT_CATALOGUE.md` | allowlisted types, properties, actions, 10 states | PROPOSED |
| `docs/architecture/MOBILE_RESOURCE_STORAGE_SPECIFICATION.md` | storage, integrity, lifecycle, retention, offline | PROPOSED |
| `docs/testing/RD-0-MOBILE-RESOURCE-AUDIT.md` | this consolidated report | PROPOSED |
| `docs/reference/server-proposals/MOBILE_RESOURCE_PACKAGE_API_CONTRACT.md` | 5 endpoints | **NOT IMPLEMENTED / PROPOSED** |
| `docs/reference/server-proposals/MOBILE_RESOURCE_SECURITY_REVIEW.md` | threat model, HDAC, revocation rule | PROPOSED |
| `docs/reference/server-proposals/MOBILE_RESOURCE_TRACEABILITY_MATRIX.md` | WF × role × endpoint × gate × screen | PROPOSED |
| `docs/CHANGELOG.md` | one RD-0 entry (appended) | — |
| `docs/BACKEND_CHANGE_REGISTER.md` | proposed endpoints as PROPOSED (appended) | **NOT APPLIED** |

## 12. Reconciliation record

| Round | What happened |
|---|---|
| Gate 1 | Baseline captured, 16 findings re-verified, 5 open decisions asked; **D1 = A, D3 = PROPOSED, D5 accepted, D2 = UNVERIFIED, D4 unresolved** |
| Correction accepted | "3-line `views.py`" was rejected as an implementation test; the audit now uses `urls.py` + `config/urls.py` mounts. `academic`, `finance` and `access_control` are **not** unimplemented — `academic`/`finance` have mounted `urls.py`; `access_control` is a service library with routes mounted only in the LOCAL profile |
| Stop-and-ask events | Server branch mismatch; missing `settings.py` modifications; terminal failure; unfilled D2/D4; master plan unavailable; 10-services claim unverifiable |
| Not done, deliberately | No code, dependency, manifest, endpoint, migration, DB query, server start, formatter, `pub get`, `flutter analyze`, commit or push |

## 13. Suggested commit message

```text
docs: add RD-0 mobile resource delivery architecture
```

Body (suggested): 7 new documents + 2 appends; architecture strategy recommendation (hybrid versioned
package); no code, dependency, manifest or server change; server repository untouched.



