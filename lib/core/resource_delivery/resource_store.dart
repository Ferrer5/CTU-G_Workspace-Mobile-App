import 'package_content.dart';
import 'resource_lifecycle.dart';

/// The (environment, account, role) a store call applies to.
///
/// [schoolId] is a raw identifier and stays in memory only: it is never placed
/// in a path or a log line, and [describe] exists so a caller can log a scope
/// without it. The directory names are derived from it in
/// `resource_store_keys.dart`.
final class ResourceStoreScope {
  const ResourceStoreScope({
    required this.environment,
    required this.schoolId,
    required this.roleId,
  });

  /// The API base URL whose `host:port` becomes `env_key`.
  final Uri environment;

  /// The signed-in account identifier. HMAC input only.
  final String schoolId;

  /// The active role id; becomes `role_<n>`.
  final int roleId;

  /// A log-safe label. Deliberately contains no school id.
  String describe() => '${environment.host}:${environment.port}/role_$roleId';
}

/// Why a store call refused to do something.
///
/// RD-4 reports refusals as values instead of throwing, because these are
/// expected answers (a package for another role, an expired manifest, a full
/// disk) and a caller has to handle all of them anyway. No member carries a
/// path, a raw identifier or package content.
enum ResourceStoreRefusal {
  /// A key failed its allowlist: bad environment, role, school id or package
  /// key, or a version that is not a positive integer.
  unsafeIdentifier,

  /// The install salt is absent or unreadable, so `account_key` cannot be
  /// derived. Fail closed: no install, no load.
  missingSalt,

  /// The manifest's `role_scope` is empty, invalid, or does not contain the
  /// active role.
  scopeMismatch,

  /// The manifest has expired.
  expired,

  /// The manifest needs a newer app or another contract version.
  incompatibleClient,

  /// The verifier refused the body, or a digest/length disagreed.
  integrity,

  /// The RD-2 validator rejected the content.
  contentRejected,

  /// `versions/<n>` already exists with different content. Versions are
  /// immutable.
  versionCollision,

  /// The global quota cannot be honoured even after eviction.
  quotaExceeded,

  /// Free space is below `2 × size + 5 MiB`, or could not be measured.
  insufficientDisk,

  /// The scope was deleted, revoked or changed while the install was running.
  aborted,

  /// There is no active version for this scope: missing or malformed
  /// `active.json`, or a pointer to a version that is not there.
  unavailable,

  /// The scope carries a tombstone: it was revoked or deleted.
  tombstoned,

  /// The device clock is earlier than `installedAt`. Fail closed.
  clockRollback,

  /// The file system refused a read or a write.
  ioFailure,
}

/// The outcome of [ResourceStore.install].
final class ResourceInstallResult {
  const ResourceInstallResult._({this.version, this.state, this.refusal});

  /// The version was written, the pointer now names it, and [state] is what the
  /// scope reports afterwards.
  const ResourceInstallResult.installed({
    required int version,
    required ResourceLifecycleState state,
  }) : this._(version: version, state: state);

  /// Nothing was installed, and any previous version is untouched.
  const ResourceInstallResult.refused(ResourceStoreRefusal refusal)
    : this._(refusal: refusal);

  /// The installed version, or null when refused.
  final int? version;

  /// The lifecycle state after the call, or null when refused.
  final ResourceLifecycleState? state;

  /// Why the install was refused, or null when it succeeded.
  final ResourceStoreRefusal? refusal;

  /// True only when the install succeeded.
  bool get isInstalled => refusal == null;
}

/// The outcome of [ResourceStore.load].
///
/// [package] is non-null only when the version is renderable, so a caller cannot
/// accidentally draw a version that failed a check. A refusal may still carry a
/// [state], because a failed re-verification is what moves a version to
/// `QUARANTINED`.
final class ResourceLoadResult {
  const ResourceLoadResult._({this.package, this.state, this.refusal});

  /// Every load check passed; [package] may be drawn.
  const ResourceLoadResult.renderable({
    required ResourcePackage package,
    required ResourceLifecycleState state,
  }) : this._(package: package, state: state);

  /// Nothing renderable. [state] is the scope's state after the attempt, when it
  /// is known.
  const ResourceLoadResult.refused(
    ResourceStoreRefusal refusal, {
    ResourceLifecycleState? state,
  }) : this._(refusal: refusal, state: state);

  /// The verified, validated package, or null when nothing may be drawn.
  final ResourcePackage? package;

  /// The lifecycle state of the addressed version, when known.
  final ResourceLifecycleState? state;

  /// Why nothing may be drawn, or null when [package] is present.
  final ResourceStoreRefusal? refusal;

  /// True only when [package] is present.
  bool get isRenderable => package != null && refusal == null;

  /// True when the caller must draw the stale banner over [package].
  bool get requiresStaleBanner =>
      package != null && ResourceLifecycle.requiresStaleBanner(state!);
}

/// A point in the install sequence where an injected hook runs.
///
/// The hook exists so tests can prove what happens when the process stops or a
/// write fails between two steps: it can throw, or it can wait, without the
/// production path growing a test-only branch.
enum ResourceStoreStage {
  /// The verified bytes are in `staging/`; the version rename has not happened.
  afterStaging,

  /// `versions/<n>/` exists; `active.json` still names the previous version.
  afterVersionRename,

  /// `active.json` has been swapped; `state.json` has not been written yet.
  afterPointerSwap,
}

/// A failure-injection / pause seam for [ResourceStoreStage].
typedef ResourceStoreHook = Future<void> Function(
  ResourceStoreStage stage,
  ResourceStoreScope scope,
);

/// Device-local storage for verified resource packages.
///
/// Deliberately narrow: exactly what RD-4 needs and nothing for features that do
/// not exist yet (no ZIP, no resume, no background sync, no query by state, no
/// listing API). Every method fails closed: a refusal is a value, and nothing is
/// ever drawn from a package that has not just been re-verified.
///
/// `load` performs **no network access** and never refreshes authorization:
/// only [recordAuthorization] moves `lastAuthorizedAt`.
abstract interface class ResourceStore {
  /// Stores [package] for [scope] and makes it the active version.
  Future<ResourceInstallResult> install({
    required ResourceStoreScope scope,
    required ResourcePackage package,
  });

  /// Re-verifies and returns the active version for [scope] and [packageKey].
  ///
  /// Runs the injected verifier, the digest and length checks, the RD-2
  /// validation, expiry, client compatibility, the tombstone check and the clock
  /// rollback check. Any failure quarantines the version and returns a refusal.
  Future<ResourceLoadResult> load({
    required ResourceStoreScope scope,
    required String packageKey,
  });

  /// The recorded lifecycle state, or null when the scope has no record.
  Future<ResourceLifecycleState?> statusOf({
    required ResourceStoreScope scope,
    required String packageKey,
  });

  /// Records that the server just authorized this version, moving
  /// `lastAuthorizedAt` to now.
  Future<void> recordAuthorization({
    required ResourceStoreScope scope,
    required String packageKey,
  });

  /// Revokes one package key: bumps the scope generation, tombstones, deletes.
  Future<void> revoke({
    required ResourceStoreScope scope,
    required String packageKey,
  });

  /// Deletes one role subtree for [scope]'s account.
  Future<void> deleteRole({required ResourceStoreScope scope});

  /// Deletes one account subtree in [environment], for every role.
  Future<void> deleteAccount({
    required Uri environment,
    required String schoolId,
  });

  /// Repairs the account subtree: removes staging and unusable versions, and
  /// rebuilds `state.json` from `active.json` when they disagree.
  ///
  /// Deterministic and idempotent; it never activates an orphan version.
  Future<void> recover({required Uri environment, required String schoolId});
}
