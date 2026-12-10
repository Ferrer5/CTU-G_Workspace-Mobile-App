# Mobile Resource Storage Specification

> **Phase:** RD-0 · **Date:** 2026-12-06 · **Status:** PROPOSED (nothing implemented)
> **Approval:** Gate 1 (2026-12-06). D1 = A, D3 = PROPOSED, D2 = UNVERIFIED.
> **Scope:** where downloaded packages live, how they are verified, replaced and destroyed on the device.

## 1. Storage location

| Rule | Value |
|---|---|
| Root | app-private application-support directory (via `path_provider`, PROPOSED dependency) |
| Android path shape | `…/files/resources/<env_key>/<account_key>/<role_key>/` |
| Outside app-private storage | never — no `getExternalStorageDirectory`, no shared MediaStore, no cache dir for installed packages |
| Cache vs install | install dir is durable; the download staging area is a sibling `staging/` removed on failure |
| File permissions | inherited from the app sandbox; no world-readable files, no `MODE_WORLD_*` |

Android facts that constrain this design (verified in `android/app/src/main/AndroidManifest.xml`): the main
manifest declares `INTERNET` only; it declares **no** `android:allowBackup`, `android:fullBackupContent` or
`android:dataExtractionRules`. Android therefore defaults to `allowBackup=true`, so anything in the app
sandbox may be included in cloud backup. Adding exclusion rules is a **PROPOSED** manifest change and is
**not** made in RD-0.

## 2. Isolation key

Every stored artifact is keyed by three server-derived values, so one environment or one account can never
read another's package:

| Component | Source | Example shape |
|---|---|---|
| `env_key` | API base host + port, same derivation as cookies (`secure_cookie_storage.dart:12-13`) | `ctug.auth.cookies`-style digest |
| `account_key` | HMAC-SHA-256 of `school_id` under a **per-install random salt** kept in `flutter_secure_storage` | `hex(HMAC-SHA256(key = salt_install, msg = "school_id:" + id))` |
| `role_key` | `role_context.active_role_id` | `role_7` |

The salt is generated once per install (32 random bytes), stored in `flutter_secure_storage` beside the
cookie keys, never leaves the device and is discarded on uninstall. Consequences: the same `school_id`
produces a different directory on a reinstalled device, and a restored backup cannot reuse the previous
device's directory mapping.

Consequences: a switched role looks up a *different* directory; a different server address cannot see the
previous environment's packages; logout destroys the `account_key` subtree for the current environment only.

Raw `school_id` must not appear in a path or a filename (it is a personal identifier and would leak via
backup, logs or crash reports).

## 3. On-disk layout and versioning

```text
<env>/<account>/<role>/
  active.json                  # {version, package_key, installed_at, expires_at}
  versions/<version>/          # immutable install directories
    package.json, screens/, components/, assets/, checksums.json, MANIFEST.sig
  staging/                     # in-flight, always removed on boot
  state.json                   # lifecycle state machine record
```

Rules: install directories are immutable — a "change" is a new version; `active.json` is the only pointer
and is replaced atomically (write temp + rename); the previous version is retained for rollback until the
retention window in §7 expires.

## 4. Integrity: hashes and signature

| Step | Check | On failure |
|---|---|---|
| 1 | `MANIFEST.sig` verifies over `checksums.json` with the app's pinned key | `QUARANTINED` |
| 2 | `checksums.json` lists every file, and every listed path exists | `QUARANTINED` |
| 3 | Each file's SHA-256 equals the recorded hex | `QUARANTINED` |
| 4 | No path escapes the install dir (`..`, absolute, symlink) | `QUARANTINED` |
| 5 | Schema/component validation per `MOBILE_COMPONENT_CATALOGUE.md` §8 | `QUARANTINED` |
| 6 | `min_app_version` ≤ installed app version; `api_compat` matches | reject as incompatible |

SHA-256 alone proves integrity, not authenticity: an attacker who controls the transport or a cached file
can supply a consistent hash. The signature is what binds a package to the Workspace project.

**Signature scheme — OPEN DECISION, deliberately not chosen here.** Candidates:

| Option | Notes |
|---|---|
| Ed25519 detached signature over `checksums.json` | Small keys/signatures; needs a modern crypto dependency (Dart `crypto` does not provide Ed25519) |
| RSA-3072 / ECDSA P-256 via platform keystore | Uses Android platform primitives; more code and platform channels |
| Offline-signed manifest pinned at build time | No runtime key distribution; every publish requires a rebuild |

**Key distribution — OPEN DECISION.** Candidates: pinned public key compiled into the app (rotation needs a
release); key fetched over TLS and pinned by fingerprint (weaker); per-environment keys (more operational
work, better isolation between dev and production). RD-0 records these options and picks none.

## 5. Atomic install, cleanup, disk space

| Concern | Rule |
|---|---|
| Atomicity | Download to `staging/<version>.part`, verify, rename into `versions/<version>/`, then swap `active.json` |
| Boot recovery | Any `staging/` content is deleted at startup; a version directory without a valid `checksums.json` is deleted |
| Disk check | Require `2 × package_size + 5 MB` free before download; refuse with a user-visible message otherwise |
| Quota | Cap total resource storage at 128 MB; LRU-remove non-`ACTIVE` versions when exceeded |
| Retry | Up to 3 attempts with backoff (2 s, 8 s, 30 s); resumable via HTTP `Range` (Dio supports it — `dio: ^5.11.1`) |
| Cancel | User cancel deletes `staging/` and returns the package to `AVAILABLE`; no partial install survives |
| Concurrency | One download per (env, account, role) at a time; a second request joins the first |

## 6. Lifecycle events the storage layer must honour

| Event | Required storage behaviour | Maximum delay |
|---|---|---|
| Logout | Delete `<env>/<account>` entirely (all roles, all versions, staging) | immediate |
| Account switch | Treat as logout of the previous account, then install for the new one | immediate |
| Role switch (`POST auth/role-context/`) | Deactivate current `active.json`; select/install under the new `role_key` | immediate |
| Permission revoked while ACTIVE | Server refuses the next authorization check ⇒ mark `REVOKED`, delete the version, render shell | next resume or next call |
| Package version superseded | Keep old ACTIVE while downloading the new one; swap only after verification | on next sync |
| Granted permission | Existing package may become ACTIVE again without re-download (already verified bytes) | on next sync |
| **App upgrade** (`versionCode` changes) | Re-verify signature and hashes; delete any version whose `min_app_version` is now unmet; never migrate a package across a contract change | on first launch after upgrade |
| Server environment change | Do not migrate; the new `env_key` starts empty | immediate |
| Device restore / different device | Treat every package as unverified: re-verify, else delete | on first launch |
| OS storage pressure | Non-ACTIVE versions are removed before anything ACTIVE | immediate |

## 7. Retention policy (PROPOSED — needs owner approval)

| Artifact | Retention | Rationale |
|---|---|---|
| `ACTIVE` version | until superseded, revoked, logged out, or 30 days without a successful authorization check | Interface must survive short outages; 30 days bounds staleness |
| Previous version (rollback) | 7 days after a successful swap | Bounded rollback window |
| `QUARANTINED` version | 24 hours, then deleted (metadata only kept for diagnostics) | Enough to report, not enough to linger |
| `REVOKED` version | deleted immediately after the state is recorded | Revocation must be physical, not logical |
| `staging/` | deleted at boot and on failure | Prevents partial installs |
| Diagnostics metadata (no content) | 30 days | Mirrors the server's restricted logs |

Open question: whether a 30-day offline interface window is acceptable for Student data views. RD-0
recommends **no** Student data in packages at all (only labels and static assets), which makes the window
a presentation-staleness question rather than a data-protection question.

## 8. Offline rules

| Capability | Offline | Notes |
|---|---|---|
| Render the last ACTIVE interface | **allowed**, marked `STALE` with a visible banner | Interface only |
| Show any cached business data (grades, fees, clearance, balances) | **never** | Not stored; packages contain no data |
| Perform any business operation | **never** | All operations are server-dependent and permission-checked per request |
| Log out | allowed (local session clear) — but the server call may fail | Existing behaviour: failure keeps the user signed in (`authenticated_landing_screen.dart:105-148`) |
| Switch role | **never** — requires `POST auth/role-context/` | No optimistic local switching |
| Install or update a package | **never** | No background offline fetch |

Guiding sentence for the UI copy: "works offline for navigation and labels; nothing that touches your
records works offline."

## 9. Interaction with the existing cookie store

| Aspect | Cookie store (implemented) | Resource store (proposed) |
|---|---|---|
| Backing store | `flutter_secure_storage` (`SecureCookieStorage`) | app-private files |
| Keying | `ctug.auth.cookies.<host>:<port>.` | `<env>/<account>/<role>/` |
| Sensitivity | session + CSRF cookies (secret) | non-sensitive presentation data |
| Cleanup trigger | `clearCookies()` on logout (`auth_api_client.dart:217-222`) | full `<env>/<account>` delete on logout |
| Consistency | both must use the same `env_key` derivation, or a logout on one server leaves the other's data | |

A note that matters at review time: cookies are already isolated per host:port. Resource storage must not
introduce a weaker scheme, otherwise changing the debug Server settings address would expose the previous
environment's packages.

## 10. Verification plan for later phases (no work in RD-0)

| Test | Expectation |
|---|---|
| Hash mismatch injection | package never becomes ACTIVE; old version still renders |
| Signature failure | `QUARANTINED`; no file from that package is read |
| Power loss during install | boot cleanup leaves either the old ACTIVE version or nothing |
| Logout isolation | no file remains under `<env>/<account>` |
| Role switch | the other role's directory is untouched; the new role has no stale ACTIVE |
| Disk full | download refused before any write with `2 × size + 5 MB` headroom |
| App upgrade with new contract | incompatible package deleted, not rendered |
| Restored device backup | packages re-verified or deleted |

## 11. Open decisions

| Item | Status |
|---|---|
| Signature scheme | **OPEN** (§4) |
| Key distribution + rotation | **OPEN** (§4) |
| Retention seconds for `ACTIVE` | **OPEN**, proposal 30 days (§7) |
| Total storage quota | **OPEN**, proposal 128 MB (§5) |
| Whether to add backup-exclusion rules to the main manifest | **OPEN** — a manifest change requiring separate approval |

### 11.1 RD-4 implementation notes (2026-12-10, LOCAL-ONLY)

RD-4 implements the storage layer in `lib/core/resource_delivery/` (`resource_store_keys.dart`,
`install_salt.dart`, `resource_lifecycle.dart`, `resource_store_policy.dart`, `resource_store.dart`,
`file_resource_store.dart` and its parts). Nothing in the app calls it yet; wiring is RD-5.

Decisions taken, and the limits that come with them:

| Item | Implemented as | Limit |
|---|---|---|
| Layout | `<env>/<account>/<role>/<package_key>/` with `active.json`, `state.json`, `staging/`, `versions/<n>/{content.json,manifest.json}` | §3's `checksums.json` / `MANIFEST.sig` / asset folders are not used: the pilot package is one JSON body |
| `env_key` | `Uri.encodeComponent('host:port')`, the value the cookie prefix embeds | HTTP vs HTTPS and the base path are **not** distinguished |
| `account_key` | hex HMAC-SHA-256 of `school_id:` + id under a 32-byte per-install salt from `flutter_secure_storage` | **Pseudonymity, not encryption**: the device can recompute it; a missing/ill-sized salt fails closed (no install, no load) and a regenerated salt simply makes a new directory tree |
| Lifecycle | the 10 states of `MOBILE_COMPONENT_CATALOGUE.md` §6 plus three RD-4 edges; `canRender` renders `ACTIVE`, or `STALE` with a banner, only when every load check passed | `STALE` presentation needs RD-5 |
| Retention / quota | 7 days previous, 24 h quarantined, 30 days `ACTIVE` without `recordAuthorization`, 128 MiB global, `2 × size + 5 MiB` free | All values are **PROPOSED** (`resource_store_policy.dart`); the version age is read from `content.json`'s mtime because `state.json` holds one record per scope |
| Locking | one store-wide lock for every mutation; loads take none | The per-scope generation check after the rename is **defence in depth**: with one lock nothing can change the generation mid-install |
| Atomicity | temp file + rename for the pointer, rename into `versions/<n>` | **Logical** atomicity only: no power-loss durability is claimed |
| Deletion | generation bump → tombstone → delete (`revoke`, `deleteRole`, `deleteAccount`) | Logical deletion is **not forensic erasure**: flash blocks are not overwritten |
| Recovery | `recover` deletes staging and unusable versions, never activates an orphan, rebuilds `state.json` from `active.json` | It checks structure and hashes only; the verifier runs on every load, not in `recover` |

Release blockers / residual risks (RD-4 does **not** close these):

1. **Backup exclusion is not implemented.** The main manifest declares no `allowBackup` /
   `dataExtractionRules`, so Android may back these packages up. Packages are *not* "empty of
   information": they carry privileged interface definitions, labels and structure.
2. **Device disk space is not measured.** `DiskSpaceProvider` has no platform implementation and
   `path_provider` is still absent from `pubspec.yaml` (an **RD-5 precondition**); RD-4 only proves
   the rule with an injected fake.
3. **Signature scheme and key distribution** stay OPEN (§4): release builds reject every package with
   `signature_required`.
4. **Authorization refresh and lifecycle wiring** (logout, account switch, role switch, the 30-day
   refresh call) are RD-5; no such integration exists.

