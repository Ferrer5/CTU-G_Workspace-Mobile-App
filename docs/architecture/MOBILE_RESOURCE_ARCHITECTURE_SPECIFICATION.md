# Mobile Resource Delivery — Architecture Specification

> **Phase:** RD-0 (Resource Delivery, Phase 0) · **Date:** 2026-12-06
> **Status:** PROPOSED. No code, endpoint, dependency or configuration exists.
> **Approval:** Gate 1 approved by the project owner on 2026-12-06 with D1 = A, D3 = PROPOSED, D5 accepted,
> D2 = UNVERIFIED. Local-development approval is separate from production approval.
> **SRS note:** the SRS does not authorize Flutter deployment. Everything here is a scope extension
> proposal in the Phase 5 pattern, and needs owner + instructor approval before implementation.

Status labels used throughout: **IMPLEMENTED**, **DOCUMENTED**, **PROPOSED**, **APPROVED**, **LOCAL-ONLY**,
**GATED**, **NOT IMPLEMENTED**.

## 1. Purpose

Define how the Android client obtains *presentation resources* (screens, components, labels, static assets)
from the CTU-G Workspace server without shipping executable code, and without ever letting a downloaded
resource grant access. This document decides the delivery strategy only. Storage, components, API and
threats have their own RD-0 documents.

## 2. Responsibility split

| Concern | Server (Django) | Flutter client |
|---|---|---|
| Identity, session, CSRF | **IMPLEMENTED** — `apps/accounts/session_auth.py:75-127` | Sends cookies + `X-CSRFToken` + `Origin` — **IMPLEMENTED** (`auth_api_client.dart:230-242`) |
| Authorization (HDAC, Explicit Deny, services, role context) | **IMPLEMENTED** — `apps/access_control/services.get_effective_permissions`, `apps/accounts/active_role_context.py` | Never evaluates authorization. May only *hide* UI as a hint. |
| Active role selection | **IMPLEMENTED + GATED** — `active_role_context_api.py:10-41` | **NOT IMPLEMENTED** — no `role_context` parsing, no switcher |
| Which screens exist | Decides package eligibility + publishes manifests | Renders only allowlisted component types |
| Business operations | **IMPLEMENTED** for auth/WF-01 only; everything else gated or absent | Calls existing endpoints only; never mutates from a package |
| Package bytes | Serves signed, checksummed, immutable versions | Verifies SHA-256, installs atomically, enforces expiry |
| Revocation | Advises change on the next authorization check | Must drop cached UI that is no longer authorized |

Non-negotiable: the `permissions` array in `/auth/session/` and `/auth/login/` is a **UI hint, not
authorization** — stated in source at `session_auth.py:177-178` ("Point-in-time UI hints, NEVER
authorization or session-stored grants"). A package must never be treated as a capability token.

## 3. Delivery strategy comparison

| Criterion | (1) Full ZIP each time | (2) Manifest + individual files | (3) Hybrid versioned package + cacheable assets |
|---|---|---|---|
| Download size (first) | Highest — re-sends everything | Lowest — fetch only what changed | Low — manifest + changed components + shared assets |
| Download size (update) | Highest — full re-download | Lowest | Low (asset cache survives version bumps) |
| Reliability | One atomic unit, but any failure loses all | Many requests, partial-render risk | Atomic install per package, per-asset retry |
| Update latency | Whole-app-like cadence | Immediate per file | Per package version, server-pinned |
| Integrity | One hash over the zip | Hash per file, no atomic boundary | `checksums.json` per file + one manifest hash + signature |
| Rollback | Re-download the old zip | Impossible — no version boundary | Previous version stays installed; switch pointer |
| Storage cost | Highest (two full zips) | Lowest | Medium (old version + asset cache) |
| Complexity (mobile) | Lowest | Medium | Highest |
| Offline interface | Yes | Partial | Yes (interface only; operations server-dependent) |

**Recommendation: (3) hybrid versioned package with cacheable assets.** Reasons:

1. Integrity and rollback are only achievable with an explicit version boundary and a `checksums.json`;
   (2) cannot roll back because there is no "version" to return to.
2. Assets (icons, images, fonts) are shared across screens; a per-file model re-downloads them on every
   change window, which is the worst property on a campus LAN or mobile data.
3. Atomic install plus verified hashes gives the revocation guarantee in `MOBILE_RESOURCE_SECURITY_REVIEW.md`
   a single, auditable place to act.
4. Its only cost — client complexity — is contained in one new feature module, not spread across screens.

Rejected alternative for the record: (1) full ZIP, because it makes every label change a full transfer and
gives no cheap update path.

## 4. Package format (validated, with one revision)

Proposed package contents — JSON only, plus static binaries:

```text
package.json          # key, version, min_app_version, api_compat, locale, role_scope, screens[]
screens/*.json        # screen definitions: ordered component list
components/*.json     # reusable component instances (optional, referenced by id)
checksums.json        # {relative_path: sha256_hex} for every file above and every asset
assets/*              # images/fonts only, allowlisted extensions
MANIFEST.sig          # detached signature over checksums.json (PROPOSED)
```

Revision to the draft format: `checksums.json` must cover **itself indirectly** by being the signed
payload, and the client must verify in this order — signature → `checksums.json` → each file. The draft
that hashed files but signed nothing is rejected: SHA-256 alone detects corruption, not substitution.

**RD-3 as built (client side only, nothing user-facing).** The pilot package is a single JSON document,
`{"key": ..., "version": ..., "screens": [1..20 screen objects]}`, served by the byte-oriented
`resources/packages/{key}/archive/` route so a later ZIP needs no new route; the manifest's `files[]` has
exactly one entry whose `bytes` and `sha256` must equal the body length and digest **and** whose digest must
also equal `archive_sha256`, so a manifest cannot describe one body in two different ways. `files[].path` is
relative: a leading `/`, any `\`, and any `..` segment are rejected at parse time (security review T17), and
the body is fetched with `maxBytes = min(sum of manifest file bytes, 16 MB)` so the declared bound and the
hard cap both apply. The client verifies before it parses, then validates every screen with the RD-2
validator (one bad screen rejects the whole package), and it keeps the result in memory only: RD-3 writes
nothing to disk (storage is RD-4). Signature verification is still not implemented, so release builds inject
`RejectAllVerifier` (fail closed, `signature_required`) and debug builds may inject `DevUnsignedVerifier`,
which proves integrity only, never authenticity, and refuses to be constructed outside a debug build.

Never permitted inside a package: executable code, scripts, HTML applications, WebViews, credentials,
cookies, tokens, student data, financial data, permission lists, endpoint URLs to non-Workspace hosts.

## 5. Package selection (never by role name)

A package is eligible only if **all** of these hold. Any single failure means the package is not offered,
and an already-installed copy becomes inactive:

| # | Input | Source of truth | Notes |
|---|---|---|---|
| 1 | Account identity | `/auth/session/` `account.school_id` — **IMPLEMENTED** | |
| 2 | Active role context | `role_context.active_role_id` — **IMPLEMENTED** server-side, **NOT PARSED** by mobile | Absent ⇒ no role-scoped package |
| 3 | Effective permissions for that role | `permissions[]` computed inside the bound scope — **IMPLEMENTED** (`session_auth.py:161-174`) | Hint only; server re-checks on every operation |
| 4 | Explicit Deny precedence | `AccountPermission` Deny — enforced server-side | A Deny always removes eligibility |
| 5 | Service state | HDAC service activation — **IMPLEMENTED** server-side | |
| 6 | Ordinary-role appointment validity | `ordinary_role_runtime.verified_ordinary_roles_for` — **IMPLEMENTED**, only when `WORKSPACE_ORDINARY_APPOINTMENT_RUNTIME_ENFORCEMENT_ENABLED` | Treasurer / SSG Advisor disappear when unverified |
| 7 | Feature gate | `config/dev_features.py` registry + `WORKSPACE_*` env gates | Gated feature ⇒ package GATED, not offered |
| 8 | App version / API compatibility | `min_app_version` and `api_compat` in the package | Prevents rendering a component the app cannot draw |
| 9 | Package status | `revoked` / `superseded` / `expired` | Revocation is terminal for that version |

Explicitly forbidden selection keys: role *name* alone, the `requested_role` field, any value supplied by
the client, and "the last package that worked".

## 6. Runtime pipeline (client)

| Stage | State | Failure behaviour |
|---|---|---|
| Discover manifests | `AVAILABLE` | Offline ⇒ serve last active interface, mark STALE |
| Select by eligibility | `SELECTED` | None eligible ⇒ generic shell, no cached feature screens |
| Download to staging | `DOWNLOADING` | Retry with backoff; user can cancel; no partial install |
| Verify signature + hashes | `VERIFYING` | Any mismatch ⇒ discard staging, keep ACTIVE, log `QUARANTINED` |
| Atomic install | `INSTALLED` | Old version retained for rollback |
| Activate | `ACTIVE` | Only one ACTIVE version per (env, account, role) |
| Re-check on resume | `STALE` → refetch | Permission revoked ⇒ `REVOKED`, drop ACTIVE |
| Remove | `REMOVED` | On logout, account switch, or retention expiry |

The 10 lifecycle states are enumerated in `MOBILE_COMPONENT_CATALOGUE.md` §6.

## 7. Where this lands in the real repository layout

Verified layout: `lib/app`, `lib/core/config`, `lib/features/auth` (30 files, `git ls-files lib`).
The folder trees named earlier — `core/resource_delivery`, `shared/components`, `features/role_context`,
`features/resource_manager`, `features/workspace` — **do not exist**. PROPOSED additions, consistent with
the existing feature-first convention (`features/<name>/{application,data,domain,presentation}`):

```text
lib/core/resource_delivery/        # framework: package model, verification, installer, cache
lib/features/role_context/         # role_context parsing + switcher (prerequisite, see audit)
lib/features/resource_manager/     # download, version list, storage controls
lib/features/workspace/            # dashboard shell that consumes packages
lib/shared/components/             # the renderer for allowlisted component types
```

Nothing above may be created in RD-0. This is documentation only.

## 8. Dependencies this design would add (PROPOSED — do not add now)

| Need | Package | Why the current set cannot do it |
|---|---|---|
| ZIP extraction | `archive` | No archive support in `pubspec.yaml:37-42` |
| SHA-256 | `crypto` | No hashing dependency present |
| App-private directory | `path_provider` | No filesystem-path dependency present |
| App version for `min_app_version` | `package_info_plus` (or a compile-time constant) | Version is only in `pubspec.yaml:19` |

Present and reusable: `dio: ^5.11.1` (Range requests, download progress), `dio_cookie_manager` +
`cookie_jar` (session reuse), `flutter_secure_storage` (key/pointer storage), `flutter_riverpod`, `go_router`.

## 9. Constraints inherited from the current client

1. `createAuthApiClient` forces `responseType: ResponseType.plain` and rejects non-JSON bodies
   (`auth_api_client.dart:355-381`). A binary download must therefore use a **separate** Dio instance,
   not this client.
2. The auth client sets `Origin` explicitly (`:239`) — any new endpoint must accept that or document why not.
3. Cookies are namespaced per `host:port` (`secure_cookie_storage.dart:12-13`), so package caches must be
   namespaced per server environment identically.
4. Cleartext HTTP is enabled **only** in the debug overlay (`android/app/src/debug/.../network_security_config.xml`);
   release builds are HTTPS-only, so resource delivery must assume TLS in release.
5. There is no `android:allowBackup` / backup rule in the main manifest: cached packages must be treated as
   device-bound and re-verified after any restore.

## 10. Open decisions carried forward

| Item | Status |
|---|---|
| Signature scheme (Ed25519 vs RSA-3072 vs offline-signed manifest) | OPEN — see storage spec §6 |
| Public-key distribution / rotation | OPEN |
| Endpoint count (5 vs consolidated 4) | OPEN — see API contract §9 |
| Retention window for installed packages | OPEN — see security review §7 |
| Master plan §11 inventory | NOT AVAILABLE in either repository; threat model enumerates the surface instead |

