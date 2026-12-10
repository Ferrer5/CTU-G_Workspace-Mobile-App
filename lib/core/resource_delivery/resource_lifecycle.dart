/// The ten lifecycle states of one installed package version, the legal
/// transitions between them, and the single rule that decides whether a version
/// may be drawn.
///
/// The states are `MOBILE_COMPONENT_CATALOGUE.md` §6 verbatim: RD-4 adds no
/// state. It adds three edges — `INSTALLED → QUARANTINED`,
/// `ACTIVE → QUARANTINED` and `STALE → QUARANTINED` — because RD-4 re-verifies
/// every load, so a version that was trustworthy at install time can fail a
/// later check (tampering, a keystore-backed verifier that now refuses, a
/// truncated file). `QUARANTINED` stays absorbing: its only exit is `REMOVED`.
library;

/// One of the ten catalogue states.
enum ResourceLifecycleState {
  /// Manifest discovered and eligible.
  available,

  /// The client chose this version for (env, account, role).
  selected,

  /// Bytes are arriving into staging.
  downloading,

  /// Signature, hash and schema checks are running.
  verifying,

  /// Written atomically; the pointer has not been switched.
  installed,

  /// The pointer is switched, so this version is the one that renders.
  active,

  /// Offline, superseded, past the authorization window, or past its TTL.
  /// Renders only with a visible banner.
  stale,

  /// The server no longer authorizes it, or the role/permission was lost.
  revoked,

  /// A check failed, or the install was interrupted.
  quarantined,

  /// Retention expiry, logout, account switch or manual clear. Terminal.
  removed,
}

/// The transition table and the render rule.
abstract final class ResourceLifecycle {
  /// The legal edges, keyed by source state.
  ///
  /// `REVOKED` and `QUARANTINED` are absorbing: each may only go to `REMOVED`,
  /// and `REMOVED` is terminal.
  static const Map<ResourceLifecycleState, Set<ResourceLifecycleState>>
  transitions = <ResourceLifecycleState, Set<ResourceLifecycleState>>{
    ResourceLifecycleState.available: <ResourceLifecycleState>{
      ResourceLifecycleState.selected,
      ResourceLifecycleState.revoked,
    },
    ResourceLifecycleState.selected: <ResourceLifecycleState>{
      ResourceLifecycleState.downloading,
      ResourceLifecycleState.available,
    },
    ResourceLifecycleState.downloading: <ResourceLifecycleState>{
      ResourceLifecycleState.verifying,
      ResourceLifecycleState.quarantined,
      // A cancelled download returns the version to the catalogue.
      ResourceLifecycleState.available,
    },
    ResourceLifecycleState.verifying: <ResourceLifecycleState>{
      ResourceLifecycleState.installed,
      ResourceLifecycleState.quarantined,
    },
    ResourceLifecycleState.installed: <ResourceLifecycleState>{
      ResourceLifecycleState.active,
      ResourceLifecycleState.removed,
      // RD-4: the post-rename generation re-check can fail.
      ResourceLifecycleState.quarantined,
    },
    ResourceLifecycleState.active: <ResourceLifecycleState>{
      ResourceLifecycleState.stale,
      ResourceLifecycleState.revoked,
      // RD-4: a load-time re-verification can fail on an already-active copy.
      ResourceLifecycleState.quarantined,
    },
    ResourceLifecycleState.stale: <ResourceLifecycleState>{
      ResourceLifecycleState.active,
      ResourceLifecycleState.revoked,
      // RD-4: a load-time re-verification can fail on a stale copy too.
      ResourceLifecycleState.quarantined,
    },
    ResourceLifecycleState.revoked: <ResourceLifecycleState>{
      ResourceLifecycleState.removed,
    },
    ResourceLifecycleState.quarantined: <ResourceLifecycleState>{
      ResourceLifecycleState.removed,
    },
    ResourceLifecycleState.removed: <ResourceLifecycleState>{},
  };

  /// True when [from] may become [to].
  static bool canTransition(
    ResourceLifecycleState from,
    ResourceLifecycleState to,
  ) => transitions[from]?.contains(to) ?? false;

  /// The single rule for drawing a package: `ACTIVE`, or `STALE` with a banner,
  /// and in both cases only when every check performed by the current load
  /// passed.
  ///
  /// There is deliberately no second rule: a caller cannot ask "is it probably
  /// fine" and get a different answer, and no state other than these two can
  /// ever render.
  static bool canRender({
    required ResourceLifecycleState state,
    required bool loadChecksPassed,
  }) {
    if (!loadChecksPassed) {
      return false;
    }
    return state == ResourceLifecycleState.active ||
        state == ResourceLifecycleState.stale;
  }

  /// True when a renderable version must be drawn with the stale banner: the
  /// interface is still a valid interface, but its authorization is old.
  static bool requiresStaleBanner(ResourceLifecycleState state) =>
      state == ResourceLifecycleState.stale;
}
