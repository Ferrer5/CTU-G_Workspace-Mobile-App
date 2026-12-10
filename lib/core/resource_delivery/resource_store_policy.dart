/// Retention, quota, disk-space and eviction policy of the resource store.
///
/// **Every number here is PROPOSED** (`MOBILE_RESOURCE_STORAGE_SPECIFICATION.md`
/// §5 and §7 are still owner-approval items, and §11 lists them as OPEN). RD-4
/// implements them so the behaviour is testable; the values are not approved
/// product policy.
///
/// One MiB is 1024 × 1024 bytes throughout, so a "128 MiB" quota is
/// 134 217 728 bytes and means the same on every platform this app ships to.
library;

/// Bytes in one mebibyte.
const int resourceStoreMebibyte = 1024 * 1024;

/// How long a superseded version is kept for rollback, counted from the swap.
const Duration resourceStorePreviousRetention = Duration(days: 7);

/// How long a quarantined version is kept before deletion. Long enough to
/// report, short enough not to linger.
const Duration resourceStoreQuarantinedRetention = Duration(hours: 24);

/// How long an `ACTIVE` version survives without a successful
/// `recordAuthorization`. Manifest expiry always wins over this window.
const Duration resourceStoreActiveAuthorizationWindow = Duration(days: 30);

/// Total size cap for everything this store keeps: staging, quarantined
/// versions and retained previous versions included.
const int resourceStoreQuotaBytes = 128 * resourceStoreMebibyte;

/// Free space that must remain after an install, on top of the copy the install
/// itself needs.
const int resourceStoreDiskHeadroomBytes = 5 * resourceStoreMebibyte;

/// Free space an install of [packageBytes] requires: the version copy, the
/// staging copy written next to it, and the headroom.
int requiredFreeBytesFor(int packageBytes) =>
    packageBytes * 2 + resourceStoreDiskHeadroomBytes;

/// Measures free space on the volume that holds the store.
///
/// RD-4 injects this and ships **no** platform implementation: a real
/// measurement needs a plugin the project has not approved, so measuring the
/// device is a **deferred release blocker** (nothing in the app constructs a
/// store yet). Tests inject a fake, which means the quota/headroom rule is
/// proven but real-device free space is not.
abstract interface class DiskSpaceProvider {
  /// Free bytes available under [directoryPath].
  ///
  /// Returning a negative number is treated as "cannot measure", which refuses
  /// the install rather than assuming there is room.
  Future<int> freeBytesIn(String directoryPath);
}

/// The class an evictable artifact belongs to, most urgent first.
enum ResourceEvictionClass {
  /// A quarantined version past [resourceStoreQuarantinedRetention].
  expiredQuarantined,

  /// A superseded version past [resourceStorePreviousRetention].
  expiredPrevious,

  /// A superseded version inside its retention window, oldest first.
  oldestPrevious,
}

/// Eviction order used when an install needs room: expired quarantined
/// versions, then expired previous versions, then the oldest previous versions.
///
/// An `ACTIVE` version is never in this list. Evicting the version that is
/// currently rendering in order to fit an update would turn a failed update
/// into an empty screen, so the install is refused instead.
const List<ResourceEvictionClass> resourceStoreEvictionOrder =
    <ResourceEvictionClass>[
      ResourceEvictionClass.expiredQuarantined,
      ResourceEvictionClass.expiredPrevious,
      ResourceEvictionClass.oldestPrevious,
    ];
