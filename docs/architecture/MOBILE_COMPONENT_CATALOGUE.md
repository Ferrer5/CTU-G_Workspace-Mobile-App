# Mobile Component Catalogue

> **Phase:** RD-0 · **Date:** 2026-12-06 · **Status:** PROPOSED
> **Approval:** Gate 1 (2026-12-06), D1 = A, D3 = PROPOSED, D2 = UNVERIFIED.
> **Nothing in this file is implemented.** The client today renders exactly one authenticated screen:
> `lib/features/auth/presentation/authenticated_landing_screen.dart`.

## 1. Rule of the catalogue

A downloaded package is **data**, never a program. The client owns rendering; the catalogue owns what may
appear. Anything not in the allowlist in §2 is rejected at install time (not at render time), so a bad
package can never reach a widget.

## 2. Allowlisted component types

| # | `type` | Purpose | Min app version | Max per screen |
|---|---|---|---|---|
| 1 | `screen` | root container: title, ordered children | 0.3.0 | 1 |
| 2 | `section` | titled grouping container | 0.3.0 | 24 |
| 3 | `heading` | display text, levels 1–3 | 0.3.0 | 24 |
| 4 | `text` | body text, no markup, no links | 0.3.0 | 200 |
| 5 | `label` | short key/value label | 0.3.0 | 200 |
| 6 | `keyValue` | read-only label + value pair | 0.3.0 | 100 |
| 7 | `card` | surface containing one child | 0.3.0 | 40 |
| 8 | `list` | vertical list of allowed children | 0.3.0 | 20 |
| 9 | `table` | columns + rows of plain strings | 0.4.0 | 5 |
| 10 | `badge` | status chip (fixed palette tokens) | 0.3.0 | 40 |
| 11 | `notice` | informational / warning / error banner | 0.3.0 | 10 |
| 12 | `divider` | separator | 0.3.0 | 50 |
| 13 | `spacer` | vertical gap, token only | 0.3.0 | 50 |
| 14 | `image` | asset reference inside the package | 0.3.0 | 30 |
| 15 | `icon` | Material icon by allowlisted name | 0.3.0 | 60 |
| 16 | `progress` | determinate bar / spinner, display only | 0.4.0 | 10 |
| 17 | `actionButton` | triggers one allowlisted action (§4) | 0.3.0 | 20 |

Rejected outright: `html`, `webview`, `iframe`, `script`, `form`, `input`, `chart`, `map`, `video`, and any
type carrying a URL, a permission expression or an expression language.

## 3. Property dictionary

| Element | Allowed properties | Limits |
|---|---|---|
| `screen` | `id`, `title`, `children`, `icon_hint` | id matches `^[a-z0-9_]{1,40}$` |
| `section` | `title`, `children`, `emphasis` (`plain`,`muted`) | |
| `heading` | `text`, `level` (1–3) | ≤ 80 chars |
| `text` | `text`, `align` (`start`,`center`), `emphasis` | ≤ 500 chars |
| `label` | `text`, `for` | ≤ 40 chars |
| `keyValue` | `label`, `value` | ≤ 120 chars each |
| `card` | `child`, `tone` (`surface`,`muted`,`warning`) | |
| `list` | `children`, `density` (`compact`,`normal`) | |
| `table` | `columns[]` (`label`,`align`), `rows[][]` (strings) | ≤ 8 columns, ≤ 50 rows |
| `badge` | `text`, `tone` (`ok`,`warn`,`danger`,`info`) | ≤ 24 chars |
| `notice` | `text`, `tone` (`info`,`warn`,`danger`) | ≤ 300 chars |
| `image` | `asset`, `height_token` | path inside package, extension in §5 |
| `icon` | `name`, `size_token` | name in Material icon allowlist shipped by the app |
| `actionButton` | `label`, `action`, `action_arg`, `style` (`primary`,`secondary`,`text`) | one action only |
| `progress` | `value` (0–1) or `indeterminate`, `label` | display only |

Style values are **tokens** resolved by the app theme (`lib/app/theme/app_theme.dart`), never raw colours,
font sizes or pixel values. A package must not be able to break the visual contract of the app.

## 4. Action identifier allowlist

| Action id | Argument | Effect | Server call |
|---|---|---|---|
| `ui.refresh` | none | re-run the current screen's data fetch | allowed (read-only GET) |
| `nav.<route_id>` | none | navigate to an app-owned route id | none |
| `ui.dismiss` | none | close the current notice/card | none |
| `ui.scroll_top` | none | scroll to top | none |
| `auth.sign_out` | none | existing logout flow | `auth/logout/` — **IMPLEMENTED** |

Not permitted as actions: any HTTP method other than GET, any URL, any endpoint path, any deep link,
any file write, any share/export, any use of the WebView, any call to an endpoint that is not already
implemented and permission-checked on the server.

## 5. Assets

| Rule | Value |
|---|---|
| Extensions | `.png`, `.webp`, `.svg` (rasterised by the app), `.ttf` (font, package-private) |
| Max single asset | 512 KB |
| Max package total | 8 MB (soft), 16 MB hard reject |
| Path | relative, no `..`, no absolute, no symlink, case-sensitive match with `checksums.json` |
| Executable content | never — no `.js`, `.dex`, `.so`, `.jar`, `.html`, `.wasm`, `.dart` |

## 6. The 10 lifecycle states

| # | State | Entered when | May render UI? | Exit transitions |
|---|---|---|---|---|
| 1 | `AVAILABLE` | manifest discovered and eligible | no | → `SELECTED`, → `REVOKED` |
| 2 | `SELECTED` | client chose this version for (env, account, role) | no | → `DOWNLOADING`, → `AVAILABLE` |
| 3 | `DOWNLOADING` | bytes arriving into staging | no | → `VERIFYING`, → `QUARANTINED` (cancelled ⇒ `AVAILABLE`) |
| 4 | `VERIFYING` | signature + SHA-256 check running | no | → `INSTALLED`, → `QUARANTINED` |
| 5 | `INSTALLED` | written atomically, pointer not switched | no | → `ACTIVE`, → `REMOVED` |
| 6 | `ACTIVE` | pointer switched; this version renders | **yes** | → `STALE`, → `REVOKED` |
| 7 | `STALE` | offline, or a newer eligible version exists, or TTL expired | yes (with banner) | → `ACTIVE`, → `REVOKED` |
| 8 | `REVOKED` | server no longer authorizes, or role/permission lost, or explicit revocation | **no** | → `REMOVED` only |
| 9 | `QUARANTINED` | hash/signature/schema failure, or install interrupted | no | → `REMOVED` only |
| 10 | `REMOVED` | retention expiry, logout, account switch, or manual clear | no | terminal |

Invariants: at most one `ACTIVE` version per scoped key; `REVOKED` and `QUARANTINED` are absorbing (only
`REMOVED`); a package in any non-`ACTIVE` state must leave the screen non-rendering rather than partially
rendered.

**RD-4 change (2026-12-10):** three edges were added because RD-4 re-verifies every load, so a version that
was trustworthy at install time can fail a later check:

| Added edge | Why |
|---|---|
| `INSTALLED → QUARANTINED` | the post-rename generation re-check can fail, or the staged copy can fail verification |
| `ACTIVE → QUARANTINED` | the injected verifier refuses, a digest disagrees, the RD-2 validator rejects, the manifest expired, the client became incompatible, or the clock is earlier than `installedAt` |
| `STALE → QUARANTINED` | same checks, applied to a version inside its stale window |

No state was added or renamed, and `REVOKED` / `QUARANTINED` remain absorbing with `REMOVED` as their only
exit. RD-4 also fixes the single render rule: a version renders only when it is `ACTIVE`, or `STALE` with the
stale banner, **and** every check performed by the current load passed
(`ResourceLifecycle.canRender`). Loads never refresh authorization; only the server's answer recorded by
`recordAuthorization` moves the 30-day window.

## 7. What a component may never do

| Forbidden | Why |
|---|---|
| Carry an authorization decision (no `if permission…` expressions) | Would turn UI data into an access rule; the server filters screens per role before publishing |
| Call an endpoint that is not implemented and permission-checked | Would display actions that fail or, worse, appear authorized |
| Display data not present in the server's response | Prevents cached UI from impersonating live data |
| Contain student, financial, credential or cookie data | Packages are cached in plain files; they must be non-sensitive |
| Execute code, load remote HTML, open a WebView | The whole delivery model is data-only |
| Trigger mutations (approve, reject, suspend, assign, pay, sign) | Every mutation stays in app code with its own verified flow |
| Bypass the theme, or set raw pixel/colour values | Preserves accessibility and visual contract |
| Persist its own state outside the app's storage layer | Keeps logout/revocation cleanup complete |

## 8. Validation checklist (server-side, at publish time)

1. JSON parses; every object has a `type` present in §2.
2. Every property is in §3; every enum value is allowed; every limit respected.
3. Every `action` is in §4 and its argument resolves to an app-owned route or the current screen.
4. Every `asset` path exists in `checksums.json` and matches §5.
5. `min_app_version` ≤ current app version for the target audience; `api_compat` matches the server's
   supported contract version.
6. `role_scope` names only role ids that exist in the catalogue; role *names* are never selection keys.
7. No string in the package matches the forbidden-content patterns (URLs to non-Workspace hosts, base64
   blobs over 1 KB, e-mail addresses in unexpected fields).
8. Package publishes only if 1–7 pass for **every** role it targets.

## 9. Versioning policy

| Field | Meaning | Rule |
|---|---|---|
| `package.version` | content version | monotonic; never reused |
| `min_app_version` | lowest client that can render | compare against `pubspec.yaml:19` (0.2.3+4 today) |
| `api_compat` | server contract the package assumes | must equal the server's advertised contract version |
| `role_scope` | role ids the package was built for | must be a subset of the account's eligible roles |

An app upgrade that changes the component contract must bump `min_app_version`; the client must refuse a
package whose `min_app_version` exceeds its own version rather than rendering a partial screen.

## 10. Relationship to the current app

| Today | Status |
|---|---|
| One authenticated screen (`/home`) with School ID + role labels + logout | **IMPLEMENTED** |
| Role switcher | **IMPLEMENTED** (RD-1: `role_context` parsed and role switch via `auth/role-context/`; shown only when the server enables it) |
| Component renderer | **IMPLEMENTED** (RD-2, subset of 12 types, LOCAL-ONLY, not wired into the app) |
| Component catalogue validation | **IMPLEMENTED** (RD-2, subset of 12 types, LOCAL-ONLY, not wired into the app) |
| Downloaded packages | **NOT IMPLEMENTED** |

### RD-2 component subset (LOCAL-ONLY)

Implemented in `lib/core/resource_delivery/` — `package_models.dart` (typed model), `package_validator.dart`
(strict validator) and `package_renderer.dart` (draws a validated `ScreenNode` only). Nothing in the app calls
them yet, and there is no download, storage, signature, hashing or role-based selection.

| Status | `type` values |
|---|---|
| Implemented (12) | `screen`, `section`, `heading`, `text`, `label`, `keyValue`, `card`, `list`, `badge`, `notice`, `divider`, `spacer` |
| Rejected with `unsupported_type` (5) | `actionButton`, `table`, `image`, `icon`, `progress` |
| Rejected with `unknown_type` | every other type, including the §2 reject-outright families |

RD-2 limits: max depth 8 (the root `screen` is depth 1), max 500 nodes, max 500 characters per string, max 50
children per `screen`/`section`/`list`, plus the §2 per-screen maxima. No action from §4 is implemented, so
nothing the renderer draws is tappable.

Prerequisite: the client must parse `role_context` and expose the active role before any role-scoped
package can be selected. Until then, only a role-neutral package could ever be ACTIVE.

