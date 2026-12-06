# Mobile Resource Delivery — Traceability Matrix (PROPOSED)

> **Phase:** RD-0 · **Date:** 2026-12-06 · **Status:** **PROPOSED**
> **Approval:** Gate 1 (2026-12-06), D1 = A, D3 = PROPOSED, D2 = UNVERIFIED.
> **Source of workflow IDs/statuses:** `docs/workflows/CTU-G_Workspace_System_Workflow_Catalogue.md`
> (v0.3.53, 25 Nov 2026).
> **Endpoint rule:** only endpoints actually mounted in `backend/config/urls.py:31-62` are listed. No
> endpoint is invented here.

## 1. How to read this matrix

| Column | Meaning |
|---|---|
| Roles | S = Student, I = Instructor, T = Treasurer, SSG = SSG Advisor, A = Admin, TSA = Technical Super Admin |
| Permission | exact code; `PROPOSED` where no catalogue entry exists |
| Endpoint | verified mount, or `NONE` |
| Gate | `config/dev_features.py` key / `WORKSPACE_*` setting, or `NONE` |
| Screen | mobile route; only `/home` exists today |
| Resource | downloadable package key (PROPOSED; none exist) |
| Live data | does the screen need server data at render time? |
| Approval | workflow Human Approval state from the catalogue |

Verification caveats carried into this matrix:

1. Exact sub-paths under `api/v1/academic/`, `api/v1/finance/` and `api/v1/signatures/` were **not
   enumerated** in RD-0 — only the `include()` mounts are verified. Sub-path detail is required before any
   mobile screen binds to them.
2. WF-06, WF-08, WF-09, WF-10 and WF-13 have **no `urls.py` and no mount** (route-owner test). Their domain
   code may exist (e.g. clearance models used by academic finalization) but there is **no HTTP surface**.
3. Catalogue statuses are quoted, not re-adjudicated.

## 2. Authentication and account management (WF-01, WF-02)

| WF | Catalogue status (quoted) | Roles | Permission | Existing endpoint | Gate | Mobile screen | Resource | Live data | Approval |
|---|---|---|---|---|---|---|---|---|---|
| WF-01.01 | Implemented, locally verified | S | public | `auth/register/` + `auth/register/{verification,verify,resend,cancel}/` | none | `/sign-up`, `/sign-up/verify` **IMPLEMENTED** | n/a | yes | recorded |
| WF-01.02 | OTP implemented, dev-verified | I | public | same, with `requested_role=Instructor` | none | `/sign-up` (Instructor) **IMPLEMENTED** | n/a | yes | recorded |
| WF-01.03 | P-01…P-05 implemented/tested | all 6 | public | `auth/login/`, `auth/session/` | none | `/sign-in` **IMPLEMENTED** | n/a | yes | recorded |
| WF-01.04 | P-01…P-05 implemented/tested | all 6 | session | `auth/logout/` | none | `/home` logout **IMPLEMENTED** | n/a | yes | recorded |
| WF-01.05 | CR-01 implemented, **gate off** | all 6 | public | `auth/forgot-password/`, `auth/forgot-password/verify/`, `auth/reset-password/` | password-reset gate (OFF) | `/forgot-password` **IMPLEMENTED** | n/a | yes | recorded |
| WF-01.06 | implemented, committed 9a56fd9 | all 6 | session | `auth/session/` | none | app-wide **IMPLEMENTED** | n/a | yes | recorded |
| D-113 role switch | implemented server-side, **gated** | any with ≥1 eligible role | session + CSRF | `auth/role-context/` (POST) — **mounted** | `WORKSPACE_ACTIVE_ROLE_CONTEXT_ENABLED` (503 otherwise) | **NOT IMPLEMENTED** (no switcher) | `shell.role_switch` | yes | review OPEN |
| WF-02.01 | local impl; read gate off | A (+TSA inherit) | `accounts.registration_requests.read` | `admin/registration-requests/` (GET) | `wf02.applicant_reviews` (off) | **NOT IMPLEMENTED** | `admin.applicants` | yes | no new approval |
| WF-02.02 | local impl; decisions unmounted | A (+TSA) | `.read` | `admin/registration-requests/<id>/` (GET) | `wf02.applicant_reviews` | **NOT IMPLEMENTED** | `admin.applicant_detail` | yes | no new approval |
| WF-02.03 | local, `-Local` only | A (+TSA) | `accounts.registration_requests.approve` | **NONE** in `config/urls.py` | `wf02.applicant_decisions` (LOCAL) | **NOT IMPLEMENTED** | `admin.approve` | yes | no new approval |
| WF-02.04 | local, `-Local` only | A (+TSA) | `accounts.registration_requests.reject` | **NONE** in `config/urls.py` | `wf02.applicant_decisions` (LOCAL) | **NOT IMPLEMENTED** | `admin.reject` | yes | no new approval |
| WF-02.05 | writes isolated; reads gated | A (+TSA) | `accounts.school_accounts.read` (writes: `.suspend`, `.activate`) | `admin/school-accounts/` GET list/detail/history | `wf02.account_directory` (off) | **NOT IMPLEMENTED** | `admin.accounts` | yes | no new approval |
| WF-02.06 | minimized history read gated | A (+TSA) | `accounts.school_accounts.read` | `admin/school-accounts/<id>/history/` | `wf02.account_directory` | **NOT IMPLEMENTED** | `admin.account_history` | yes | no new approval |

## 3. Access control (WF-03)

| WF | Catalogue status (quoted) | Roles | Permission | Existing endpoint | Gate | Mobile screen | Resource | Live data | Approval |
|---|---|---|---|---|---|---|---|---|---|
| WF-03.01 | staged, default-off, **not mounted** | TSA | `access_control.admin_assignments.manage` | **NONE** in `config/urls.py` (LOCAL only: `admin/role-assignments/`) | `mt03.access_control_management` (LOCAL) | **NOT IMPLEMENTED** | `governance.roles` | yes | pending |
| WF-03.02 | Draft | A / TSA | `PROPOSED` (`access_control.role_permissions.*`) | **NONE** (LOCAL only: `admin/role-permissions/`) | `mt03.access_control_management` | **NOT IMPLEMENTED** | `governance.role_permissions` | yes | pending |
| WF-03.03 | Draft | A / TSA | `PROPOSED` | **NONE** (LOCAL only: `admin/account-grants/`) | `mt03.access_control_management` | **NOT IMPLEMENTED** | `governance.overrides` | yes | pending |
| WF-03.04 | Draft | A / TSA | `PROPOSED` | **NONE** (LOCAL only: `admin/account-restrictions/`) | `mt03.access_control_management` | **NOT IMPLEMENTED** | `governance.overrides` | yes | pending |
| WF-03.05 | Draft | A / TSA | `PROPOSED` | **NONE** (LOCAL only: `admin/access-control/`) | `mt03.access_control_management` | **NOT IMPLEMENTED** | `governance.inspect` | yes | pending |
| WF-03.06 | Draft | A / TSA | `PROPOSED` | **NONE** (LOCAL only: `admin/access-control/`) | `mt03.access_control_management` | **NOT IMPLEMENTED** | `governance.audit` | yes | pending |
| MT-03 catalogue | local activation 3 Dec 2026 | TSA | `access_control.services.activation.manage`, `access_control.governance_grants.manage` | **NONE** in `config/urls.py` | `mt03.*` chain (v2.4→v2.7) | **NOT IMPLEMENTED** | `governance.catalogue` | yes | review OPEN |
| Ordinary roles (D-100/D-111) | enforced only when runtime gate on | T (Student base), SSG (Instructor base) | `account.appointment.decide` (TSA) | **NONE** | `mt03.ordinary_management_v27` (LOCAL) | **NOT IMPLEMENTED** | n/a | yes | pending |

## 4. Profile and academic (WF-04, WF-05)

| WF | Catalogue status (quoted) | Roles | Permission | Existing endpoint | Gate | Mobile screen | Resource | Live data | Approval |
|---|---|---|---|---|---|---|---|---|---|
| WF-04.01 | Draft | all 6 | `PROPOSED` | **NONE** | none | **NOT IMPLEMENTED** | `profile.view` | yes | pending |
| WF-04.02 | Draft | all 6 | `PROPOSED` | **NONE** | none | **NOT IMPLEMENTED** | `profile.edit` | yes | pending |
| WF-04.03 | Draft | all 6 | `PROPOSED` (password change route absent) | **NONE** (`auth/reset-password/` is recovery, not change) | none | **NOT IMPLEMENTED** | `profile.password` | yes | pending |
| WF-04.04 | Draft | all 6 | `accounts.*` (email verification exists, update does not) | `auth/email-verification/{,request,confirm}` — **mounted, mobile unused** | none | **NOT IMPLEMENTED** | `profile.email` | yes | pending |
| WF-04.05 | Draft | all 6 | `PROPOSED` | **NONE** | none | **NOT IMPLEMENTED** | `profile.photo` | yes | pending |
| WF-05.01 | Draft | S, I | `PROPOSED` | **NONE** | none | **NOT IMPLEMENTED** | `academic.view` | yes | pending |
| WF-05.02 | Draft | I | `PROPOSED` | **NONE** | none | **NOT IMPLEMENTED** | `instructor.subjects` | yes | pending |
| WF-05.03 | Draft | I | `PROPOSED` | **NONE** | none | **NOT IMPLEMENTED** | `instructor.students` | yes | pending |
| WF-05.04 | in-person lane implemented in isolation, gate off | A | `academic.enrollment_verifications.record` | `api/v1/academic/*` (sub-path not enumerated) | `wf05.enrollment_verification` (LOCAL) | **NOT IMPLEMENTED** | `academic.verify` | yes | pending |
| WF-05.05 | Steps 1–4 impl in isolation, **not operationally accessible** | S | `PROPOSED` (governance proposal pending) | `api/v1/academic/*` | `wf05.student_onboarding` (LOCAL) | **NOT IMPLEMENTED** | `student.onboarding` | yes | pending |
| WF-05.05 finalization | impl in isolation | S | `PROPOSED` | `api/v1/academic/*` | `wf05.student_onboarding_finalization` (LOCAL) | **NOT IMPLEMENTED** | `student.finalize` | yes | pending |
| WF-05 (class lists) | local, gate off | I | two stored `clearance.*` read bindings | `api/v1/academic/*` | `wf06.instructor_class_lists` (LOCAL) | **NOT IMPLEMENTED** | `instructor.classes` | yes | pending |

## 5. Campus services — no HTTP surface (WF-06, WF-07, WF-08, WF-09, WF-10)

| WF | Catalogue status (quoted) | Roles | Permission | Existing endpoint | Gate | Mobile screen | Resource | Live data | Approval |
|---|---|---|---|---|---|---|---|---|---|
| WF-06.01 | draft; minimum clearance creation impl in isolation | S | `PROPOSED` | **NONE** — no `apps/clearance/urls.py` | none | **NOT IMPLEMENTED** | — | — | pending |
| WF-06.02 | draft; eligibility/gaps impl in isolation | signatories, S | `PROPOSED` | **NONE** | none | **NOT IMPLEMENTED** | — | — | pending |
| WF-06.03 / 06.04 / 06.05 | Draft; **signing not implemented** | signatories, S | `PROPOSED` | **NONE** | none | **NOT IMPLEMENTED** | — | — | pending |
| WF-07.01 | draft; eligibility rules used by onboarding | T, A | `finance.*` (assessment read) | `api/v1/finance/*` (fee config/approval only; sub-paths not enumerated) | `wf11.semester_fee_configuration` / `_approval` (LOCAL) | **NOT IMPLEMENTED** | `finance.fees` | yes | pending |
| WF-07.02 | fee config impl; obligation at finalization | A (config), S (obligation) | `finance.fee_schedule.manage` (Admin only, v2.3) | `api/v1/finance/*` | `wf11.semester_fee_configuration` / `_approval` | **NOT IMPLEMENTED** | `finance.fee_config` | yes | pending |
| WF-07.03 / 07.04 / 07.05 / 07.06 / 07.07 / 07.08 | Draft except 07.08 (draft reconciliation impl) | T, S, A | `PROPOSED` | **NONE** — no payment/receipt/expense route exists | none | **NOT IMPLEMENTED** | — | — | pending |
| WF-08 (all) | **Draft; no WF-08.xx IDs assigned** | S, I | `PROPOSED` | **NONE** — no `apps/group_rating/urls.py` | none | **NOT IMPLEMENTED** | — | — | pending |
| WF-09.01–09.05 | Draft | A, all | `PROPOSED` | **NONE** — no `apps/announcements/urls.py`, no `apps/notifications/urls.py` | none | **NOT IMPLEMENTED** | — | — | pending |
| WF-10.01–10.04 | Draft | all | `PROPOSED` | **NONE** — no `apps/support/urls.py` | none | **NOT IMPLEMENTED** | — | — | pending |

## 6. System operations and reporting (WF-11, WF-12, WF-13)

| WF | Catalogue status (quoted) | Roles | Permission | Existing endpoint | Gate | Mobile screen | Resource | Live data | Approval |
|---|---|---|---|---|---|---|---|---|---|
| WF-11.01 | draft impl in isolation, all switches off | A (+TSA inherit) | `academic.periods.manage` | `api/v1/academic/*` | `wf11.academic_periods`, `_lifecycle`, `_configuration`, `_governed_writes` (LOCAL) | **NOT IMPLEMENTED** | `admin.academic` | yes | pending |
| WF-11.01 catalogue read | impl | A | `academic.catalogue.read` | `api/v1/academic/*` | `wf11.academic_catalogue` (LOCAL) | **NOT IMPLEMENTED** | `admin.period_header` | yes | pending |
| WF-11.02 / 11.03 / 11.04 | Draft | TSA | `PROPOSED` | **NONE** | none | **NOT IMPLEMENTED** | — | — | pending |
| WF-12.01–12.05 | Draft | TSA, auditors | `PROPOSED` | **NONE** (audit rows exist in `AccessAuditLog`; no HTTP route) | none | **NOT IMPLEMENTED** | — | — | pending |
| WF-13.01–13.04 | Draft | A, T | `PROPOSED` | **NONE** — no `apps/reports/urls.py` | none | **NOT IMPLEMENTED** | — | — | pending |

## 7. Coverage summary

| Question | Answer |
|---|---|
| Workflows with any verified HTTP surface | WF-01 (6/6), WF-02 (6, reads only), WF-03 (role switch only), WF-05/WF-11 (gated academic), WF-07 (gated fee config) |
| Workflows with **no** HTTP surface | WF-04, WF-06, WF-08, WF-09, WF-10, WF-12, WF-13 |
| Mobile screens implemented | 6 auth screens + `/home` shell only |
| Downloadable resources implemented | **0** — no package, endpoint, renderer or catalogue validator exists |
| Roles that could use resource delivery on day 1 | none, because no package exists; eligibility logic is specified in the architecture spec §5 |

## 8. Role × resource eligibility (intended end state, all PROPOSED)

| Resource key | S | I | T | SSG | A | TSA | Live data required |
|---|---|---|---|---|---|---|---|
| `shell.role_switch` | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | yes (`auth/role-context/`) |
| `student.onboarding` | ✓ | — | — | — | — | — | yes (gated) |
| `student.profile` | ✓ | — | — | — | — | — | yes (no route) |
| `instructor.classes` | — | ✓ | — | — | — | — | yes (gated) |
| `treasurer.fees` | — | — | ✓ | — | — | — | yes (no route) |
| `ssg.activities` | — | — | — | ✓ | — | — | yes (no route) |
| `admin.applicants` | — | — | — | — | ✓ | ✓ (inherited Admin) | yes (gated) |
| `admin.accounts` | — | — | — | — | ✓ | ✓ (inherited Admin) | yes (gated) |
| `governance.*` | — | — | — | — | — | ✓ | yes (LOCAL only) |

`TSA` inherits Admin resources only while it holds an **active Admin assignment**
(`active_role_context.py:69-84`); there is no role-name shortcut.

## 9. Permission-code spot-check (Gate 2, fix 6)

Five codes were checked against server source; everything else quoted in this matrix is marked honestly.
The files below were found by a recursive search of `backend/apps/access_control/`; the subfolder that holds
them was **not captured**, so the citations are filenames plus line numbers, not full paths.

| Code | Checked? | Evidence | Status |
|---|---|---|---|
| `accounts.registration_requests.read` | yes | `validation_v2_7.py:72`; `init_registration_review_metadata_local_dev.py:33` | **VERIFIED** |
| `accounts.school_accounts.read` | yes | `validation_v2_7.py:75` | **VERIFIED** |
| `academic.periods.manage` | yes | `validation_v2_6.py:67`; `provision_academic_settings_phase1_local_dev.py:43` | **VERIFIED** |
| `finance.fee_schedule.manage` | yes | `validation_v2_6.py:69` | **VERIFIED** |
| `clearance.signatures.self.manage` | yes | `canonical.py:8`; `validation_v2_5.py:44` | **VERIFIED** |
| `academic.courses.manage` | incidental | `validation_v2_6.py:67`; `provision_academic_settings_phase1_local_dev.py:43` | **VERIFIED** (surfaced by the same search) |
| `clearance.teaching_assignments.manage` | incidental | `validation_v2_6.py:69` | **VERIFIED** (surfaced by the same search) |
| `account.appointment.decide` | incidental | `ordinary_role_runtime.py:28` (audit **action** string, not a `Permission` row) | **VERIFIED as action code** |
| `accounts.registration_requests.approve` | no | — | **NOT VERIFIED** |
| `accounts.registration_requests.reject` | no | — | **NOT VERIFIED** |
| `accounts.school_accounts.suspend` / `.activate` | no | — | **NOT VERIFIED** |
| `access_control.admin_assignments.manage` | no | — | **NOT VERIFIED** |
| `academic.catalogue.read` | no | — | **NOT VERIFIED** |
| `academic.enrollment_verifications.record` | no | referenced in a `dev_features.py:213` note only | **NOT VERIFIED** |
| `access_control.services.activation.manage` | no | appears in `docs/architecture/AR-3B2A-permission-catalogue-v2-proposal.md:468` (proposal) | **NOT VERIFIED** |
| `access_control.governance_grants.manage` | no | same proposal, `:469` | **NOT VERIFIED** |

Scope limit: the search was restricted to `backend/apps/access_control/**.py`, per the RD-0 command rules.
The `NOT VERIFIED` rows are not claims that the codes are wrong — only that this audit did not confirm them
in source and no live catalogue or database query was run.


