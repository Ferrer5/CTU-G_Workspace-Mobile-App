# Mobile Resource Package — API Contract (PROPOSED)

> **Phase:** RD-0 · **Date:** 2026-12-06 · **Status:** **PROPOSED — NOT IMPLEMENTED**
> **Location:** mobile repo (`docs/reference/server-proposals/`) per decision **D1 = A**. The server
> repository is untouched. When approved, this becomes a `BACKEND_CHANGE_REGISTER.md` entry and a Django
> change in the server repository.
> **No endpoint in this document exists.** Verified server routing is `backend/config/urls.py:31-62`.

## 1. What exists today (baseline for this proposal)

| Fact | Evidence |
|---|---|
| Mounted API surface | `auth/`, `auth/role-context/`, `admin/registration-requests/`, `admin/school-accounts/`, `academic/`, `finance/`, `signatures/` (`config/urls.py:31-62`) |
| Session + CSRF auth | `apps/accounts/session_auth.py:75-127` |
| Role context (gated) | `apps/accounts/active_role_context_api.py:10-41`, 503 unless enabled |
| Error shape | `{"error": {"code": "...", "message": "..."}}` (`session_auth.py:114-126`) |
| Response hygiene | `X-Request-ID` + `Cache-Control: no-store` on every auth/session response (`session_auth.py:94-102`) |
| Throttling convention | `SimpleRateThrottle` on `REMOTE_ADDR`, never `X-Forwarded-For` (`session_auth.py:34-46`) |
| 503-when-gated convention | e.g. `role_context_unavailable` (`active_role_context_api.py:14-16`) |

## 2. Conventions this contract must inherit

| Convention | Rule |
|---|---|
| Authentication | Django session cookie; the view revalidates account eligibility on every request |
| CSRF | Required on every unsafe method via explicit `CSRFCheck` before body parsing; `Origin` accepted |
| Authorization | Exact effective permission + active role context + service state, re-evaluated per request |
| Response cache | `Cache-Control: no-store` for anything derived from a session; only archive bytes and assets may be cacheable, and then only with `private` |
| Errors | `{"error": {"code", "message"}}` — never a bare string, never a stack trace |
| Gating | Default-off `WORKSPACE_*` setting; when off, **503** with a stable code, not 404 |
| Throttling | Per-IP via `REMOTE_ADDR`; identity budgets keyed by a digest if an identity dimension is added |
| Audit | Every download and every authorization decision is recorded with a request id |

## 3. Proposed permission codes (PROPOSED, not in the catalogue)

Exactly three codes exist in this proposal. No other `workspace.resources.*` code is defined anywhere.

| Code | Purpose | Used by | Note |
|---|---|---|---|
| `workspace.resources.read` | list packages, fetch manifest and archive | R1, R2, R3, R4 | **PROPOSED** — not in catalogue v2.7 |
| `workspace.resources.authorization.check` | call the authorization re-check | R5 | **PROPOSED** — not in catalogue v2.7 |
| `workspace.resources.publish` | server-side publishing; **never** exposed to mobile | none (server-side only) | **PROPOSED** — not in catalogue v2.7 |

Cataloguing these requires the permission-catalogue governance path already used for v2.2–v2.7
(`backend/config/dev_features.py` `mt03.*` chain). This proposal does not add them.

## 4. Proposed feature gate

| Setting | Default | Purpose |
|---|---|---|
| `WORKSPACE_RESOURCE_DELIVERY_ENABLED` | `0` (off) | Mounts and serves all endpoints below |
| `WORKSPACE_RESOURCE_DELIVERY_LOCAL_ACK` | unset | Explicit local-development acknowledgement (same pattern as `CTUG_ROLE_CONTEXT_LOCAL_ACK`) |

Effective condition to serve anything: `WORKSPACE_RESOURCE_DELIVERY_ENABLED=1` **and**
`WORKSPACE_ACTIVE_ROLE_CONTEXT_ENABLED is True` **and** the account has an active role context. Otherwise
every endpoint answers `503 resources_unavailable`.

## 5. Endpoint R1 — bootstrap

```text
GET /api/v1/resources/bootstrap/
Auth: session cookie (no CSRF on GET)
Permission: workspace.resources.read + active role context
```

Response `200`:

```json
{
  "enabled": true,
  "contract_version": "1",
  "server_time": "2026-12-06T08:00:00Z",
  "active_role_id": 7,
  "role_choices": [{"role_id": 7, "role_name": "Student"}],
  "packages": [
    {"key": "student.home", "version": 3, "min_app_version": "0.3.0",
     "size_bytes": 182734, "sha256": "<hex>", "kid": "<key-id>", "expires_at": "2027-01-05T00:00:00Z"}
  ],
  "cache": {"ttl_seconds": 300, "etag": "\"bootstrap-7-v3\""}
}
```

Errors: `401 authentication_required`, `403 role_context_required`, `503 resources_unavailable`.

## 6. Endpoint R2 — available packages

```text
GET /api/v1/resources/packages/
Auth: session cookie · Permission: workspace.resources.read + active role context
```

Response `200`: `{"packages": [...]}` with the same package objects as R1, plus `etag`. Supports
`If-None-Match` ⇒ `304`. Rationale for a separate endpoint: bootstrap embeds session state (never cacheable),
while the package list can carry a validator and be revalidated cheaply.

## 7. Endpoint R3 — package manifest

```text
GET /api/v1/resources/packages/{key}/manifest/?version=<int>
Auth: session cookie · Permission: workspace.resources.read + active role context
```

Response `200`:

```json
{
  "key": "student.home", "version": 3, "min_app_version": "0.3.0", "api_compat": "1",
  "role_scope": [7], "files": [{"path": "screens/home.json", "sha256": "<hex>", "bytes": 812}],
  "archive_sha256": "<hex>", "kid": "<key-id>", "signature": "<base64>",
  "expires_at": "2027-01-05T00:00:00Z"
}
```

Codes: `200`, `304`, `401`, `403` (`permission_denied` / `role_context_required`), `404 package_not_found`
(also returned when the package is not eligible — no enumeration), `410 package_revoked`,
`409 incompatible_client`, `429 too_many_attempts`, `503 resources_unavailable`.

## 8. Endpoint R4 — package archive

```text
GET /api/v1/resources/packages/{key}/archive/?version=<int>
Auth: session cookie · Permission: workspace.resources.read + active role context
Response: application/zip (binary), Content-Length, ETag, X-Checksum-SHA256, Cache-Control: private, max-age=86400
Supports: Range (resumable), If-None-Match ⇒ 304
```

The archive is the only binary response in the system, and the only resource response that may be cached
(`Cache-Control: private, max-age=86400`). Every other resource endpoint stays `Cache-Control: no-store`.
It must be served with `Content-Encoding: identity` (no second compression), and it must not travel through
the auth client's JSON-only path (`auth_api_client.dart:365-381` rejects non-JSON bodies).

Codes: `200`, `206 partial_content`, `304`, `401`, `403`, `404`, `410 package_revoked`,
`409 incompatible_client`, `429`, `503`.

### 8.1 Pilot format (RD-3) — client side implemented, server side still PROPOSED

No endpoint in this section exists yet. What follows is the format the RD-3 client is written against, so the
server implementation has a single, unambiguous target.

- **Four endpoints, not five.** The client calls R1 bootstrap, R3 manifest, R4 archive (the content) and R5
  authorization check. R2 is never called: the bootstrap carries the package list (consolidation option B),
  and the client picks its package by `key` from that list, preferring the highest `version` if the server
  ever lists more than one for the same key.
- **The pilot "archive" is one JSON document**, not a ZIP:

  ```json
  {"key": "student.home", "version": 3, "screens": [ /* 1 to 20 screen objects */ ]}
  ```

  The body is strict UTF-8, must parse to a JSON object, and must repeat the manifest's `key` and `version`.
  It is served by the existing `.../archive/?version=<int>` route, which stays byte-oriented so a later ZIP
  needs no new endpoint.
- **`Content-Type: application/json`** for the content response in the pilot (the route's documented
  `application/zip` applies once the archive is a real ZIP).
- **`archive_sha256` is the SHA-256 of the exact response body bytes.** `files` has exactly one entry, and
  its `bytes` and `sha256` describe that same body. A client that computes two different digests for the
  manifest and the body rejects the package instead of choosing one.
- **`files[0].path` is relative**: a leading `/`, any `\` and any `..` segment are invalid (T17).
- **Unsigned packages are accepted only in debug builds.** Signature verification is not implemented, so a
  release build accepts nothing (`signature_required`), and a debug build may accept a package only when the
  body matches the manifest digests. Matching digests prove integrity, never authenticity.
- **Pilot status codes on the content route:** `200` only. A client that sends no conditional or `Range`
  headers treats `304` and `206` as errors, and refuses a body larger than
  `min(manifest file bytes, 16 MB)`.

## 9. Endpoint R5 — authorization re-check

```text
POST /api/v1/resources/authorization/check/
Auth: session cookie + CSRF · Permission: workspace.resources.authorization.check + active role context
Body: {"packages": [{"key": "student.home", "version": 3}]}   (max 20 items)
```

Response `200`:

```json
{
  "checked_at": "2026-12-06T08:00:00Z",
  "active_role_id": 7,
  "results": [
    {"key": "student.home", "version": 3, "status": "authorized"},
    {"key": "treasurer.fees", "version": 1, "status": "revoked", "reason": "permission_revoked"}
  ]
}
```

`status` ∈ `authorized`, `revoked`, `superseded`, `incompatible`. This endpoint is the mechanism that makes
the revocation rule enforceable: a device holding a downloaded component must learn that the server no
longer authorizes it, and the client must then drop it (see storage spec §6).

Codes: `200`, `400` (malformed / >20 items), `401`, `403`, `409`, `429`, `503`.

## 10. Consolidation decision

| Option | Endpoints | Assessment |
|---|---|---|
| A. Keep five (R1–R5) | 5 | Clear separation; bootstrap never cached, list cacheable |
| B. Merge R1 + R2 | 4 | **Recommended** — one round trip at startup; the cacheable part is separated only if measured to matter |
| C. Merge R1 + R2 + R5 | 3 | Rejected: the re-check must be callable repeatedly while the app is running, without re-sending session state |

Recommendation: **B**, and if a startup measurement later shows the package list is large, split R2 back out.
The re-check (R5) must never be merged into a GET because it is CSRF-protected and audited.

### 10.1 Mapping from the master-plan endpoint names

| Master plan | Revised endpoint | Change | Reason |
|---|---|---|---|
| `mobile/bootstrap` | `GET /api/v1/resources/bootstrap/` (R1) | kept; moved under `/api/v1/resources/` | Every Workspace route lives under `/api/v1/` (`config/urls.py:31-62`); a top-level `mobile/` prefix would sit outside the existing session/CSRF/throttle conventions |
| `mobile/resource-packs/available` | merged into R1 (or R2 if split) | merged | Same payload, same authorization, same moment in the app lifecycle; one round trip at startup |
| `mobile/resource-packs/{id}/manifest` | `GET /api/v1/resources/packages/{key}/manifest/?version=<int>` | `{id}` → `{key}` + explicit `version` | A key alone cannot identify which version the client holds; an unpinned manifest makes rollback and cache validation impossible |
| `mobile/resource-packs/{id}/download` | `GET /api/v1/resources/packages/{key}/archive/?version=<int>` | renamed to `archive/`; version pinned | "download" is also an audit action name; `archive/` names the representation (ZIP) and keeps the audited action distinct from the route |
| `mobile/resource-packs/current` | **dropped** — covered by R1 `active_role_id` + package list + the client's `active.json`, plus new R5 | dropped, replaced by a new endpoint | The server cannot know what a device has installed; only the client can report its ACTIVE pointer, and only the server can say whether it is still authorized — that is R5's job |
| *(none)* | `POST /api/v1/resources/authorization/check/` (R5) | **new** | Enforces the revocation rule; the master plan had no equivalent |

## 11. Cross-cutting requirements

| Concern | Requirement |
|---|---|
| Throttle | bootstrap/list `60/min` per IP; archive `10/min` per IP; re-check `30/min` per IP (PROPOSED values) |
| Cache | bootstrap/re-check `no_store`; list `private, max-age=60`; archive `private, max-age=86400` |
| Audit | one `AccessAuditLog` row per archive download and per `revoked` result: action codes `resources.package.download` / `resources.authorization.revoked` (PROPOSED; the pattern matches `account.appointment.decide` in `ordinary_role_runtime.py:28`) |
| Request correlation | `X-Request-ID` echoed, as the existing auth views do |
| Exposure risk: enumeration | `404` for both "missing" and "not eligible", so a Student cannot probe Treasurer packages |
| Exposure risk: size abuse | server-side hard caps (16 MB) and `Content-Length` always present |
| Exposure risk: role leakage | `role_choices` in R1 mirrors what `/auth/session/` already returns when role context is on (`session_auth.py:171-173`) — no new leakage |
| Exposure risk: stale cache | ETag is per (role, package set, contract version); a role switch must change the validator |
| Compatibility | `contract_version` compared against the client's supported value; mismatch ⇒ `409` |

## 12. Why this cannot be built on the current server as-is

| Blocker | Detail |
|---|---|
| No role context in the client | The server sends `role_context`, the client ignores it (`authenticated_account.dart:14-37`) — R1 would be unusable |
| Role context is gated and **UNVERIFIED** in the owner runtime | D2 recorded as UNVERIFIED; if the gate is off, every endpoint above must 503 |
| No permission codes | `workspace.resources.*` must pass catalogue governance |
| No package storage/publishing model | Requires a new Django app, model and publish command — separate approval |
| No signature key | Signature scheme + key distribution are OPEN (storage spec §4) |

### 12.1 Django-side structure evaluation (documentation only — **no app was created**)

| Concern | Where it belongs | Reuses existing | Notes |
|---|---|---|---|
| Catalogue of packages | new model in a future `apps/resources` | no | key, version, min_app_version, api_compat, role_scope, status, publish time |
| Manifest generation | service function + a `manage.py` command | no | deterministic JSON; hashes computed at build, not at request time |
| Package generation | offline/CI script; server only stores the artifact | no | must not run inside a request; output signed before upload |
| Storage of package bytes | filesystem path outside `MEDIA_ROOT` or a private object store | partial (`MEDIA_ROOT` exists) | never served by Django's static handler; no public URL |
| Download authorization | a view that reuses `get_effective_permissions` + active role scope | **yes** (`apps/access_control/services.py`, `apps/accounts/active_role_context.py`) | must not add its own permission logic |
| Version management | model fields + state transitions; supersede/revoke | no | revocation is a DB flag plus cache purge, never a delete-through of history |
| Audit events | existing `AccessAuditLog` | **yes** | new action codes only; no new audit table |
| Route mounting | one `include()` in `config/urls.py` | **yes** | fail-closed gate in `config/dev_features.py` |

Rationale for a single new app rather than spreading code: the other apps own domain data; resources own
delivery artifacts, and mixing them would put package bytes inside `accounts` or `academic`.

## 13. Suggested commit boundary when approved

One server commit containing: the new gate in `config/dev_features.py`, the new app's `urls.py` mounted in
`config/urls.py`, views, permission definitions, tests, and a `BACKEND_CHANGE_REGISTER` entry in the server
repo. Nothing in RD-0 proposes applying it.

