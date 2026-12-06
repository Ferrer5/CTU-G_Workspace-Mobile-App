import 'package:flutter/foundation.dart';

/// One role the server offers for the active role context.
///
/// These are UI hints from the server. They never authorize anything.
class RoleChoice {
  const RoleChoice({required this.roleId, required this.roleName});

  final int roleId;
  final String roleName;
}

/// The server's Active Role Context, echoed from `/auth/login/` and
/// `/auth/session/` when the server enables it.
///
/// The app only reflects the server's decision: it never picks a role on its
/// own, and it never treats a role name or a permission code as authorization.
class RoleContext {
  const RoleContext({
    required this.enabled,
    required this.activeRoleId,
    required this.choices,
  });

  final bool enabled;

  /// May be null when the server has not selected a role yet.
  final int? activeRoleId;

  final List<RoleChoice> choices;

  /// The choice matching [activeRoleId], or null when there is none.
  RoleChoice? get activeRole {
    for (final choice in choices) {
      if (choice.roleId == activeRoleId) {
        return choice;
      }
    }
    return null;
  }

  /// True only when switching is possible: enabled and more than one choice.
  bool get canSwitch => enabled && choices.length > 1;

  /// Parses the optional `role_context` object.
  ///
  /// Returns null when the key is absent, or when the object is malformed.
  /// A bad role context must never break sign-in, so every shape error is
  /// swallowed; only debug builds log the reason.
  static RoleContext? tryParse(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is! Map<String, dynamic>) {
      return _ignored('role context is not an object');
    }
    final enabled = value['enabled'];
    if (enabled is! bool) {
      return _ignored('enabled is not a boolean');
    }
    final activeRoleId = value['active_role_id'];
    if (activeRoleId != null) {
      if (activeRoleId is! int || activeRoleId <= 0) {
        return _ignored('active_role_id is not a positive integer');
      }
    }
    final rawChoices = value['choices'];
    if (rawChoices is! List) {
      return _ignored('choices is not a list');
    }
    final choices = <RoleChoice>[];
    for (final rawChoice in rawChoices) {
      final choice = _parseChoice(rawChoice);
      if (choice == null) {
        return _ignored('a role choice is malformed');
      }
      choices.add(choice);
    }
    return RoleContext(
      enabled: enabled,
      activeRoleId: activeRoleId as int?,
      choices: List.unmodifiable(choices),
    );
  }

  static RoleChoice? _parseChoice(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final roleId = value['role_id'];
    final roleName = value['role_name'];
    if (roleId is! int || roleId <= 0) {
      return null;
    }
    if (roleName is! String || roleName.isEmpty) {
      return null;
    }
    return RoleChoice(roleId: roleId, roleName: roleName);
  }

  static RoleContext? _ignored(String reason) {
    if (kDebugMode) {
      debugPrint('Ignoring malformed role context: $reason.');
    }
    return null;
  }
}
