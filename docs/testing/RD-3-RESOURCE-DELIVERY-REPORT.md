# RD-3 — Resource delivery client report

> **Phase:** RD-3 (Resource Delivery, Phase 3 — fetch, verify, validate) · **Date:** 2026-12-09
> **Status:** LOCAL-ONLY. Nothing user-facing, nothing stored, nothing called by the app.
> **Gate B:** pending — the project owner runs `flutter analyze`, `flutter test` and `git status`.

## 1. Scope

RD-3 adds the client half of the pilot package contract
(`docs/reference/server-proposals/MOBILE_RESOURCE_PACKAGE_API_CONTRACT.md`): fetch the bootstrap, fetch the
pinned manifest, fetch the content bytes under a hard cap, verify integrity, validate every screen with the
RD-2 validator, and return screens that exist in memory only.

Out of scope, on purpose: storage and caching (RD-4), signature verification and key distribution (RD-0
decisions 3 and 4 stay OPEN), install/activate/rollback, retry, resume, `Range` requests, role-based
selection, routes, screens, and any change to `lib/app`, `lib/features/auth`, `android/`, `env/` or the
server.

## 2. Files added

| File | Purpose |
|---|---|
| `lib/core/resource_delivery/resource_failure.dart` | Sealed `ResourceFailure` set, independent of `features/auth`. |
| `lib/core/resource_delivery/package_manifest.dart` | Strict parsers for R1 bootstrap, R3 manifest and R5 check; null instead of throwing. |
| `lib/core/resource_delivery/package_integrity.dart` | `sha256Hex`, `ManifestVerifier`, `RejectAllVerifier`, `DevUnsignedVerifier`. |
| `lib/core/resource_delivery/package_content.dart` | Verified bytes → validated `ScreenNode`s through the RD-2 validator. |
| `lib/core/resource_delivery/resource_api_client.dart` | R1/R3/R4/R5 over Dio, shared cookie jar, separate byte transport for the archive. |
| `lib/core/resource_delivery/resource_delivery_service.dart` | bootstrap → select → manifest → content → verify → parse. |

## 3. Failure mapping (client side)

| Answer | Failure |
|---|---|
| `200` valid body | parsed model |
| `503 resources_unavailable` on bootstrap, or `enabled: false` | `ResourceBootstrap.disabled()` — not an error |
| `401` | `ResourceBackendFailure` (the caller returns to sign-in) |
| `403`, `429`, `503`, other statuses with an error envelope | `ResourceBackendFailure` (`429` carries `retryAfterSeconds`) |
| `404` on manifest or content | `ResourceNotFoundFailure` |
| `410` on manifest or content | `ResourceRevokedFailure` (server reason preserved) |
| `409` | `ResourceIncompatibleClientFailure` |
| `304`, `206`, unexpected status without an envelope, non-JSON, malformed JSON, broken field | `ResourceInvalidResponseFailure` |
| Body over the cap | `ResourceTooLargeFailure` (`declaredBytes` when the server declared one) |
| Digest or length mismatch, unsigned in a release build | `ResourceIntegrityFailure` |
| Validator rejection | `ResourceRejectedContentFailure` (paths rewritten to `$.screens[n]…`) |

`304` is a failure, not a cache hit: RD-3 sends no conditional headers, so a `304` answers a request this
client never made.

## 4. Tests added

All under `test/core/resource_delivery/`. The largest file is 397 lines; the harnesses are
`resource_test_support.dart` (scripted Dio adapter, cookie jar, JSON builders) and `service_test_support.dart`
(three-endpoint scripted server, `ScriptedPackage`).

| File | Covers |
|---|---|
| `resource_failure_test.dart` | exhaustive switch, messages, unmodifiable error list |
| `package_manifest_test.dart` | `BootstrapPackage` / `ResourceBootstrap` accept + reject tables, disabled state |
| `package_manifest_files_test.dart` | `files[].path` rules (T17), `PackageManifest` accept + reject tables |
| `package_authorization_test.dart` | status tokens, `isAuthorized`/`statusOf`, absent result ⇒ not authorized |
| `package_integrity_test.dart` | SHA-256 vector, verifier modes, length/hash mismatches, both digests must match |
| `package_content_test.dart` | UTF-8/JSON/root/key/version guards, 1–20 screens, one bad screen rejects all |
| `resource_api_client_test.dart` | bootstrap + manifest, every status mapping, 304, non-JSON, retry-after |
| `resource_api_client_authorization_test.dart` | exact POST body, CSRF + `Origin`, missing cookie, 1–20 limits |
| `resource_api_client_content_test.dart` | stream success, declared cap, mid-stream abort, 304, 404/410/401 |
| `resource_delivery_service_test.dart` | end-to-end load, disabled/absent package, contract, expiry, `min_app_version` |
| `resource_delivery_service_failure_test.dart` | manifest/bootstrap hash disagreement, oversize, verifier refusal, invalid body, delegation |

## 5. VERIFIED

- `dart analyze lib/core/resource_delivery test/core/resource_delivery`: **No issues found**.
- `dart format` was run on the RD-3 files only; no pre-existing file was reformatted.
- No `flutter` command was run during RD-3, so this report claims no test result.
- `pubspec.yaml` and `pubspec.lock` were not edited by RD-3. The owner added `crypto: ^3.0.8` before RD-3
  began; no other dependency was added.
- No server file, no `android/` file, no `lib/app` file and no auth file was touched.

## 6. UNVERIFIED

- `flutter analyze` and `flutter test` on the full tree (Gate B, owner).
- The test count against a baseline: the baseline line supplied at Gate A arrived as an unpasted
  placeholder, so no before/after comparison is claimed.
- Any behaviour against a real server: no endpoint in the contract exists yet.
- Whether the RD-2 validator's limits fit real packages (still a design assumption).

## 7. ASSUMED

- The server, when it exists, honours the contract's error envelope and always sends `Content-Length` for the
  archive; the client does not depend on either, but the tests exercise both shapes.
- `min_app_version` is compared against an injected `x.y.z` value, because `package_info_plus` is still
  PROPOSED and no version constant exists in `lib/`.
- A pilot package keeps exactly one file entry; a manifest with zero or two entries is rejected as
  `unsupported_manifest` rather than guessed at.

## 8. Conclusion

RD-3 is complete on the client side and fails closed everywhere it cannot prove a package is intact. It
cannot be exercised end to end until the server endpoints exist and a signature scheme is chosen; until then
release builds reject every package with `signature_required`, and debug builds can only prove integrity,
never authenticity.
