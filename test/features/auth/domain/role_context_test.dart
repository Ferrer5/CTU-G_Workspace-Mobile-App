import 'package:ctug_mobile/features/auth/domain/authenticated_account.dart';
import 'package:ctug_mobile/features/auth/domain/role_context.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _payloadWithoutRoleContext() => {
  'authenticated': true,
  'account': {
    'school_id': '1234567',
    'roles': ['Student'],
  },
  'permissions': ['student.permission'],
};

Map<String, dynamic> _payloadWithRoleContext(Object? value) => {
  ..._payloadWithoutRoleContext(),
  'role_context': value,
};

Map<String, dynamic> _roleContext({
  bool enabled = true,
  Object? activeRoleId = 7,
}) => {
  'enabled': enabled,
  'active_role_id': activeRoleId,
  'choices': [
    {'role_id': 4, 'role_name': 'Instructor'},
    {'role_id': 7, 'role_name': 'Student'},
  ],
};

void main() {
  group('AuthenticatedAccount role context', () {
    test('is null when the server omits role_context', () {
      final account = AuthenticatedAccount.fromResponse(
        _payloadWithoutRoleContext(),
      );

      expect(account.roleContext, isNull);
      expect(account.schoolId, '1234567');
      expect(account.roles, ['Student']);
      expect(account.permissions, ['student.permission']);
    });

    test('parses the enabled shape with an active role', () {
      final account = AuthenticatedAccount.fromResponse(
        _payloadWithRoleContext(_roleContext()),
      );
      final roleContext = account.roleContext!;

      expect(roleContext.enabled, isTrue);
      expect(roleContext.activeRoleId, 7);
      expect(roleContext.choices.length, 2);
      expect(roleContext.choices.first.roleId, 4);
      expect(roleContext.choices.first.roleName, 'Instructor');
      expect(roleContext.activeRole?.roleName, 'Student');
      expect(roleContext.canSwitch, isTrue);
      expect(account.roles, ['Student']);
      expect(account.permissions, ['student.permission']);
    });

    test('accepts a null active_role_id and reports no active role', () {
      final account = AuthenticatedAccount.fromResponse(
        _payloadWithRoleContext(_roleContext(activeRoleId: null)),
      );
      final roleContext = account.roleContext!;

      expect(roleContext.activeRoleId, isNull);
      expect(roleContext.activeRole, isNull);
      expect(roleContext.canSwitch, isTrue);
    });

    test('reports no switch when there is a single choice', () {
      final roleContext = RoleContext.tryParse({
        'enabled': true,
        'active_role_id': 7,
        'choices': [
          {'role_id': 7, 'role_name': 'Student'},
        ],
      })!;

      expect(roleContext.canSwitch, isFalse);
      expect(roleContext.activeRole?.roleName, 'Student');
    });

    test('reports no switch when the server disables the context', () {
      final roleContext = RoleContext.tryParse(_roleContext(enabled: false))!;

      expect(roleContext.enabled, isFalse);
      expect(roleContext.canSwitch, isFalse);
      expect(roleContext.activeRole?.roleName, 'Student');
    });

    test('ignores unknown keys inside role_context', () {
      final roleContext = RoleContext.tryParse({
        ..._roleContext(),
        'extra': {'nested': true},
      })!;

      expect(roleContext.activeRoleId, 7);
      expect(roleContext.choices.length, 2);
    });
  });

  group('malformed role_context never breaks sign-in', () {
    final malformed = <String, Object?>{
      'not an object': 'enabled',
      'a number': 42,
      'a list': <Object?>[],
      'missing enabled': {'active_role_id': 7, 'choices': <Object?>[]},
      'non-boolean enabled': {
        'enabled': 'true',
        'active_role_id': 7,
        'choices': <Object?>[],
      },
      'non-list choices': {
        'enabled': true,
        'active_role_id': 7,
        'choices': 'Student',
      },
      'non-integer active_role_id': {
        'enabled': true,
        'active_role_id': 'seven',
        'choices': <Object?>[],
      },
      'zero active_role_id': {
        'enabled': true,
        'active_role_id': 0,
        'choices': <Object?>[],
      },
      'choice without a name': {
        'enabled': true,
        'active_role_id': null,
        'choices': [
          {'role_id': 4},
        ],
      },
      'choice with a string id': {
        'enabled': true,
        'active_role_id': null,
        'choices': [
          {'role_id': '4', 'role_name': 'Instructor'},
        ],
      },
      'choice with an empty name': {
        'enabled': true,
        'active_role_id': null,
        'choices': [
          {'role_id': 4, 'role_name': ''},
        ],
      },
      'choice with a negative id': {
        'enabled': true,
        'active_role_id': null,
        'choices': [
          {'role_id': -4, 'role_name': 'Instructor'},
        ],
      },
      'choice that is not an object': {
        'enabled': true,
        'active_role_id': null,
        'choices': <Object?>[4],
      },
    };

    for (final entry in malformed.entries) {
      test('returns null for ${entry.key}', () {
        final account = AuthenticatedAccount.fromResponse(
          _payloadWithRoleContext(entry.value),
        );

        expect(account.roleContext, isNull);
        expect(account.schoolId, '1234567');
        expect(account.roles, ['Student']);
        expect(account.permissions, ['student.permission']);
      });
    }
  });
}
