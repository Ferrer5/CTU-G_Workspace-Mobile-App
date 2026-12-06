# Mobile Resource Delivery — Security Review (PROPOSED)

> **Phase:** RD-0 · **Date:** 2026-12-06 · **Status:** **PROPOSED — nothing implemented, nothing tested**
> **Approval:** Gate 1 (2026-12-06). D1 = A (mobile repo), D3 = PROPOSED (SRS does not authorize Flutter
> deployment), D2 = UNVERIFIED (role-context gate state in the owner runtime unknown).
> **Scope note:** the "master plan §11" item inventory is **not present in either repository**, so this
> review enumerates the resource-delivery surface from the verified code and the proposed contract. Any
> master-plan item that is missing must be appended before approval.

## 1. Assets being protected

| Asset | Where | Why it matters |
|---|---|---|
| Session + CSRF cookies | `flutter_secure_storage` | Full account takeover if extracted |
| Effective permissions / active role | server-side, per request | Authorization decisions |
| Downloaded package bytes | app-private files | Could impersonate the UI if subverted |
| Screen contents | packages | Could be used to phish or mislead a Student |
| Package signing key | server/offline (OPEN) | Root of trust for every package |
| Audit trail | `AccessAuditLog` | Accountability for downloads and revocations |

## 2. Threat model

| ID | Threat | Vector | Mitigation | Residual risk | Owner |
|---|---|---|---|---|---|
| T1 | Forged package injected in transit | MITM, hostile proxy | Signature over `checksums.json` + SHA-256 per file; TLS-only in release (cleartext exists only in the debug overlay) | Compromised signing key defeats it; key custody is OPEN | Server owner + Security reviewer |
| T2 | Backdoored package from a trusted server | Compromised publish pipeline | Schema validation at publish (`MOBILE_COMPONENT_CATALOGUE.md` §8), allowlisted types, no executable content, review before publish | A valid signer can still ship misleading *content* (labels) | Project owner |
| T3 | Downgrade / replay to an older package | Old cached version served | Monotonic `version`, `expires_at`, client refuses a lower version unless the server explicitly authorizes it | Offline STALE window (30 days proposed) | Mobile owner |
| T4 | On-device tampering with installed files | Rooted device, backup restore | Signature re-verified on activation and after app upgrade; `REVOKED`/`QUARANTINED` are absorbing; no backup exclusion today | Rooted devices can read package content — accepted, packages are non-sensitive | Mobile owner |
| T5 | Executable content smuggled in a package | `.js`, HTML, WebView, `intent://` | Allowlist + extension deny-list + no WebView in the client at all | None known if validation is complete | Mobile owner |
| T6 | Credentials or record data exfiltrated via packages | Package carrying data | Hard rule: no credentials, cookies, student or financial data; validation rejects base64 blobs > 1 KB and unexpected e-mail addresses | A malicious *ingester* could encode data in innocuous labels | Security reviewer |
| T7 | Enumeration of other roles' screens | Probing package keys | `404` for both missing and non-eligible; no key list beyond own eligibility | Timing differences possible | Server owner |
| T8 | Storage / bandwidth abuse | Repeated large downloads | 16 MB hard cap, per-IP throttle, `Content-Length`, 128 MB client quota | Legitimate large packages could be throttled | Server owner |
| T9 | **Stale authorization** — a downloaded component keeps granting access after revocation | Offline device never learns of revocation | Server re-checks every request; R5 re-check on resume; storage §6 forces `REVOKED` ⇒ delete; 30-day TTL | Within the offline window a stale *interface* exists but can perform no operation | Mobile owner |
| T10 | Role-switch confusion (Student screen under an Admin context) | Cached ACTIVE from the previous role | Storage keyed by `role_key`; role switch deactivates ACTIVE; server narrows `permissions` (`session_auth.py:161-174`) | Two devices with two sessions are independent | Mobile owner |
| T11 | Device theft / cloud backup extraction | Backup of app-private files | Cookies are keystore-backed; packages non-sensitive by rule; backup-exclusion rules are PROPOSED and unapproved | Main manifest has no `allowBackup` attribute today, so Android default `true` applies | Mobile owner + Project owner |
| T12 | Supply-chain compromise of a new dependency | `archive`, `crypto`, `path_provider`, `package_info_plus` | Pin versions, review licences and maintainers, no post-install scripts | Standard ecosystem risk | Mobile owner |
| T13 | Leakage via logs or crash reports | Logging package content or paths | Log key + version + hash only; never contents; no `school_id` in paths (storage spec §2) | Debug builds are verbose by design | Mobile owner |
| T14 | Cross-environment mixing | Debug Server settings pointed at another host | `env_key` derived exactly like the cookie prefix (`secure_cookie_storage.dart:12-13`) | Owner typing a wrong address remains possible | Mobile owner |
| T15 | Cleartext interception in a debug build | Debug overlay permits cleartext | Release builds have no cleartext config; packages are signed, so tampering is detectable | Debug builds on shared Wi-Fi remain risky | Project owner |
| T16 | Phishing via misleading package copy | A signer publishes deceptive text | Content review before publish; no URLs, external links or password-entry patterns allowed by validation | Human review can miss social-engineering copy | Project owner |
| T17 | **ZIP path traversal** ("zip slip") — an entry writes outside the install directory | Crafted archive with `../`, absolute paths, drive letters or symlinks | Every entry's normalised path must resolve inside `versions/<version>/`; reject absolute paths, `..` segments, symlinks and hardlinks; allowlisted extensions only; reject on the first violation, before extraction completes | None known if the check runs before writing each entry | Mobile owner |
| T18 | **ZIP bomb** — tiny archive expands to fill storage/CPU | Highly compressible payload, nested archives, thousands of entries | Streaming extraction with hard caps: decompressed total ≤ 16 MB, ≤ 200 files, per-entry ≤ 512 KB, compression ratio ≤ 100:1, cumulative abort as soon as a cap is hit (never after full extraction) | Caps may reject a legitimate large package — accepted | Mobile owner |
| T19 | **Revoked or suspended account** keeps using the app | Account suspended after download; device stays offline | Server re-checks eligibility on every request (`_workspace_account` requires active, Approved, ≥1 active role, `session_auth.py:129-145`); `authenticated:false` ⇒ client clears `<env>/<account>` and renders the sign-in screen | Offline copy persists until the next successful call; it can perform no operation | Server owner + Mobile owner |
| T20 | **Session expiration** (idle or absolute) | `SessionTimeoutMiddleware` ends the session mid-use | Next API call returns `authentication_required`; client drops ACTIVE packages for that account and returns to sign-in; no silent re-authentication using cached data | A cached interface may still be visible until the failure is observed | Mobile owner |
| T21 | **API action manipulation** — client invents action ids, params, or replays a package action | Tampered package or modified client | Server never accepts a package claim as authorization: every endpoint re-authorises from session + role context; action ids are an app-side allowlist that resolves only to app-owned routes; no endpoint takes a package key, version or component id as an authorization input | A modified client can always call endpoints — mitigated by server authorization, not by the package | Server owner |
| T22 | **Explicit-Deny bypass** — a package or service re-grants a denied permission | Package targeting a role whose account has a Deny | `AccountPermission` Deny keeps precedence server-side and the package is not offered; `permissions[]` hints are never consulted for eligibility by the server; client hides UI only | A client that ignores hints still gets `403` from every operation | Server owner |

## 3. HDAC integration

| HDAC element | Interaction with resource delivery | Enforced where |
|---|---|---|
| Exact effective permission | Gate for `workspace.resources.*` (PROPOSED) and for each package's `required_permissions` | Server, per request |
| Active role context | Decides which packages exist for the account (`role_context.active_role_id`) | Server; client only reads the result |
| Explicit Deny | Removes a package even when the role would allow it | Server (`AccountPermission` Deny precedence) |
| Service state | A package whose service is inactive is not offered | Server |
| Ordinary roles (Treasurer, SSG Advisor) | Eligible only while `verified_ordinary_roles_for` returns the role; the package disappears when unverified | Server (`ordinary_role_runtime.py:58-109`) |
| Feature gate | Gated feature ⇒ package GATED, `503`/`404`, never cached as authorized | Server (`config/dev_features.py`) |
| Permission hints in `/auth/session/` | UI hint only (`session_auth.py:177-178`) — never the reason a package renders | Protocol rule |

Two HDAC behaviours deserve emphasis because they shape the client:

1. When role context is **on**, `permissions` is computed inside the selected role's scope only
   (`session_auth.py:161-174`). A multi-role Admin who selects Instructor therefore loses Admin hints —
   and with them any Admin package. That is correct behaviour, not a bug.
2. When the ordinary-role runtime gate is **off** (`WORKSPACE_ORDINARY_APPOINTMENT_RUNTIME_ENFORCEMENT_ENABLED`
   unset, `ordinary_role_runtime.py:31-32`), Treasurer/SSG Advisor labels are not filtered, so an
   unverified appointment could appear as an active role. Resource delivery must not treat that label as
   eligibility; the server-side check is the only authority.

## 4. The revocation rule (normative)

> **A downloaded component must never keep granting access after the server revokes the permission.**

| Layer | Mechanism | Bound |
|---|---|---|
| Request | Every business operation is re-authorized server-side on its own request; the package is never consulted | Immediate |
| Re-check | R5 `resources/authorization/check/` on app resume, role switch and every sync | Next resume |
| Storage | `status: revoked` ⇒ package `REVOKED` ⇒ version deleted, shell rendered | Same cycle as the re-check |
| Expiry | `expires_at` on every manifest; an expired ACTIVE becomes `STALE`, then unusable | TTL (30 days proposed) |
| Role change | `role_key` changes ⇒ previous ACTIVE deactivated | Immediate on switch |
| Logout | Whole `<env>/<account>` subtree deleted | Immediate |

Failure modes that must be handled explicitly: server unreachable (stay STALE, allow interface only, never
operations); re-check returns 503 (treat as "unknown", keep interface, block operations, retry with backoff);
clock skew (use server `checked_at`, never device time, for expiry decisions); re-check partially fails (any
package not present in `results` is treated as revoked).

## 5. What this review does **not** cover

| Not covered | Reason |
|---|---|
| Server-side publishing authorization | The publisher is a server/admin concern; the endpoint is not exposed to mobile |
| Django Admin (`SA-01`) operations | Independent authority, documented in `docs/security/ACCESS_CONTROL_GATES.md:19-22` |
| Business-workflow authorization (fees, clearance, signatures) | Each keeps its own permission, gate and approval |
| Production deployment, TLS termination, hosting | Separate deployment decision (Phase 5 §3 pattern) |
| Penetration testing | Required before production; no test was run in RD-0 |

## 6. Review checklist for the reviewer

1. Every package is signature-verified before any file is read — not only before it is rendered.
2. No package can name an endpoint, a URL or a permission expression.
3. Role-switch and logout delete or deactivate everything scoped to the previous role/account.
4. The re-check endpoint is CSRF-protected, audited and throttled.
5. `404` is used for ineligible packages (no enumeration).
6. No `school_id`, cookie or session value can reach a stored path, log line or package.
7. The client refuses packages whose `min_app_version` exceeds its own version.
8. Backup-exclusion of the resource directory is either implemented or explicitly accepted in writing.
9. Signing-key custody and rotation are documented before the first production package.
10. The AI Development Skill rules (D4 — file not located) are applied if the file is supplied.

## 7. Open decisions and residual sign-off

| Item | Status | Needed before |
|---|---|---|
| Signature scheme | OPEN | Any implementation |
| Key distribution / rotation | OPEN | First production package |
| Backup-exclusion manifest change | OPEN (needs separate approval) | First release with packages |
| Retention window | OPEN, proposal 30 days | First release with packages |
| Master plan §11 inventory | NOT AVAILABLE | Re-review completeness |
| AI Development Skill file (D4) | NOT FOUND — nothing cited | Re-review completeness |

Sign-off table (all **PENDING**):

| Role title | Decision | Note |
|---|---|---|
| Project owner (mobile) | PENDING | |
| Server owner (Django) | PENDING | |
| Security reviewer | PENDING | |
| Instructor / course reviewer | PENDING | SRS scope extension |

