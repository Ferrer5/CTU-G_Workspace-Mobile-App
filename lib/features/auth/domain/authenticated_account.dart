import '../data/auth_failure.dart';
import 'role_context.dart';

class AuthenticatedAccount {
  const AuthenticatedAccount({
    required this.schoolId,
    required this.roles,
    required this.permissions,
    this.roleContext,
  });

  final String schoolId;
  final List<String> roles;
  final List<String> permissions;

  /// Null when the server sends no `role_context` (role context disabled), or
  /// when the object is malformed. Sign-in never fails because of it.
  final RoleContext? roleContext;

  factory AuthenticatedAccount.fromResponse(Map<String, dynamic> response) {
    final account = response['account'];
    final schoolId = account is Map<String, dynamic>
        ? account['school_id']
        : null;
    final roles = account is Map<String, dynamic> ? account['roles'] : null;
    final permissions = response['permissions'];

    if (schoolId is! String ||
        schoolId.isEmpty ||
        roles is! List ||
        roles.isEmpty ||
        roles.any((role) => role is! String || role.isEmpty) ||
        permissions is! List ||
        permissions.any((permission) => permission is! String)) {
      throw const InvalidApiResponseFailure();
    }

    return AuthenticatedAccount(
      schoolId: schoolId,
      roles: List.unmodifiable(roles.cast<String>()),
      permissions: List.unmodifiable(permissions.cast<String>()),
      roleContext: RoleContext.tryParse(response['role_context']),
    );
  }
}
