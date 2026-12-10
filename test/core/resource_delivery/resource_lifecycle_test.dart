import 'package:ctug_mobile/core/resource_delivery/resource_lifecycle.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Edge = (ResourceLifecycleState from, ResourceLifecycleState to);

void main() {
  group('ResourceLifecycle states', () {
    test('is exactly the ten catalogue states', () {
      expect(ResourceLifecycleState.values, hasLength(10));
      expect(
        ResourceLifecycle.transitions.keys.toSet(),
        ResourceLifecycleState.values.toSet(),
      );
    });

    test('has no self transition', () {
      for (final state in ResourceLifecycleState.values) {
        expect(ResourceLifecycle.canTransition(state, state), isFalse);
      }
    });
  });

  group('ResourceLifecycle edges', () {
    const legal = <_Edge>[
      (ResourceLifecycleState.available, ResourceLifecycleState.selected),
      (ResourceLifecycleState.available, ResourceLifecycleState.revoked),
      (ResourceLifecycleState.selected, ResourceLifecycleState.downloading),
      (ResourceLifecycleState.selected, ResourceLifecycleState.available),
      (ResourceLifecycleState.downloading, ResourceLifecycleState.verifying),
      (ResourceLifecycleState.downloading, ResourceLifecycleState.quarantined),
      (ResourceLifecycleState.downloading, ResourceLifecycleState.available),
      (ResourceLifecycleState.verifying, ResourceLifecycleState.installed),
      (ResourceLifecycleState.verifying, ResourceLifecycleState.quarantined),
      (ResourceLifecycleState.installed, ResourceLifecycleState.active),
      (ResourceLifecycleState.installed, ResourceLifecycleState.removed),
      // The three RD-4 edges.
      (ResourceLifecycleState.installed, ResourceLifecycleState.quarantined),
      (ResourceLifecycleState.active, ResourceLifecycleState.quarantined),
      (ResourceLifecycleState.stale, ResourceLifecycleState.quarantined),
      (ResourceLifecycleState.active, ResourceLifecycleState.stale),
      (ResourceLifecycleState.active, ResourceLifecycleState.revoked),
      (ResourceLifecycleState.stale, ResourceLifecycleState.active),
      (ResourceLifecycleState.stale, ResourceLifecycleState.revoked),
      (ResourceLifecycleState.revoked, ResourceLifecycleState.removed),
      (ResourceLifecycleState.quarantined, ResourceLifecycleState.removed),
    ];

    const illegal = <_Edge>[
      (ResourceLifecycleState.available, ResourceLifecycleState.active),
      (ResourceLifecycleState.available, ResourceLifecycleState.downloading),
      (ResourceLifecycleState.selected, ResourceLifecycleState.active),
      (ResourceLifecycleState.downloading, ResourceLifecycleState.active),
      (ResourceLifecycleState.verifying, ResourceLifecycleState.active),
      (ResourceLifecycleState.installed, ResourceLifecycleState.stale),
      (ResourceLifecycleState.active, ResourceLifecycleState.installed),
      (ResourceLifecycleState.active, ResourceLifecycleState.downloading),
      (ResourceLifecycleState.stale, ResourceLifecycleState.installed),
      (ResourceLifecycleState.quarantined, ResourceLifecycleState.active),
      (ResourceLifecycleState.quarantined, ResourceLifecycleState.stale),
      (ResourceLifecycleState.revoked, ResourceLifecycleState.active),
      (ResourceLifecycleState.removed, ResourceLifecycleState.active),
      (ResourceLifecycleState.removed, ResourceLifecycleState.available),
    ];

    test('are all allowed', () {
      for (final edge in legal) {
        expect(
          ResourceLifecycle.canTransition(edge.$1, edge.$2),
          isTrue,
          reason: '${edge.$1.name} -> ${edge.$2.name} must be legal',
        );
      }
    });

    test('are all refused', () {
      for (final edge in illegal) {
        expect(
          ResourceLifecycle.canTransition(edge.$1, edge.$2),
          isFalse,
          reason: '${edge.$1.name} -> ${edge.$2.name} must be refused',
        );
      }
    });
  });

  group('ResourceLifecycle absorbing states', () {
    test('revoked and quarantined may only be removed', () {
      for (final state in <ResourceLifecycleState>[
        ResourceLifecycleState.revoked,
        ResourceLifecycleState.quarantined,
      ]) {
        expect(ResourceLifecycle.transitions[state], <ResourceLifecycleState>{
          ResourceLifecycleState.removed,
        });
      }
    });

    test('removed is terminal', () {
      expect(
        ResourceLifecycle.transitions[ResourceLifecycleState.removed],
        isEmpty,
      );
    });
  });

  group('ResourceLifecycle.canRender', () {
    test('renders ACTIVE and STALE only when every check passed', () {
      for (final state in ResourceLifecycleState.values) {
        final renderable =
            state == ResourceLifecycleState.active ||
            state == ResourceLifecycleState.stale;
        expect(
          ResourceLifecycle.canRender(state: state, loadChecksPassed: true),
          renderable,
          reason: '${state.name} with all checks passed',
        );
        expect(
          ResourceLifecycle.canRender(state: state, loadChecksPassed: false),
          isFalse,
          reason: '${state.name} must not render after a failed check',
        );
      }
    });

    test('only STALE needs the banner', () {
      for (final state in ResourceLifecycleState.values) {
        expect(
          ResourceLifecycle.requiresStaleBanner(state),
          state == ResourceLifecycleState.stale,
          reason: '${state.name} banner',
        );
      }
    });
  });
}
