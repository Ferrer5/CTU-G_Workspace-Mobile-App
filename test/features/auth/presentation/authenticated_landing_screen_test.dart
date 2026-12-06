import 'dart:async';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:ctug_mobile/features/auth/auth_providers.dart';
import 'package:ctug_mobile/features/auth/application/auth_state.dart';
import 'package:ctug_mobile/features/auth/data/auth_api_client.dart';
import 'package:ctug_mobile/features/auth/data/auth_failure.dart';
import 'package:ctug_mobile/features/auth/data/auth_repository.dart';
import 'package:ctug_mobile/features/auth/domain/authenticated_account.dart';
import 'package:ctug_mobile/features/auth/domain/role_context.dart';
import 'package:ctug_mobile/features/auth/presentation/authenticated_landing_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _UnusedApiClient extends AuthApiClient {
  _UnusedApiClient() : super(dio: Dio(), cookieJar: CookieJar());
}

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository(this.account) : super(_UnusedApiClient());

  AuthenticatedAccount? account;
  AuthFailure? switchFailure;
  Completer<AuthenticatedAccount>? pendingSwitch;
  int switchCalls = 0;
  int? lastRoleId;

  @override
  Future<AuthenticatedAccount?> restoreSession() async => account;

  @override
  Future<AuthenticatedAccount> switchRole({required int roleId}) async {
    switchCalls++;
    lastRoleId = roleId;
    final pending = pendingSwitch;
    if (pending != null) {
      return pending.future;
    }
    final failure = switchFailure;
    if (failure != null) {
      throw failure;
    }
    throw StateError('No switch behaviour scripted for this test.');
  }
}

AuthenticatedAccount _account({
  List<RoleChoice> choices = const [],
  int? activeRoleId,
  bool enabled = true,
}) {
  return AuthenticatedAccount(
    schoolId: '1234567',
    roles: choices.map((choice) => choice.roleName).toList(),
    permissions: const [],
    roleContext: choices.isEmpty
        ? null
        : RoleContext(
            enabled: enabled,
            activeRoleId: activeRoleId,
            choices: choices,
          ),
  );
}

const _student = RoleChoice(roleId: 7, roleName: 'Student');
const _instructor = RoleChoice(roleId: 4, roleName: 'Instructor');
const _admin = RoleChoice(roleId: 2, roleName: 'Admin');

Future<ProviderContainer> _pumpLandingScreen(
  WidgetTester tester,
  _FakeAuthRepository repository,
) async {
  final container = ProviderContainer(
    overrides: [authRepositoryProvider.overrideWithValue(repository)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: AuthenticatedLandingScreen()),
    ),
  );
  await container.read(authControllerProvider.notifier).restoreSession();
  await tester.pumpAndSettle();
  return container;
}

Future<void> _selectRole(WidgetTester tester, String roleName) async {
  await tester.tap(find.byKey(const Key('roleSelector')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(roleName).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows no role UI when the server sends no role context', (
    tester,
  ) async {
    await _pumpLandingScreen(tester, _FakeAuthRepository(_account()));

    expect(find.byKey(const Key('accountSchoolId')), findsOneWidget);
    expect(find.byKey(const Key('activeRoleLabel')), findsNothing);
    expect(find.byKey(const Key('roleSelector')), findsNothing);
  });

  testWidgets('shows the active role but no selector with a single choice', (
    tester,
  ) async {
    final repository = _FakeAuthRepository(
      _account(choices: const [_student], activeRoleId: 7),
    );
    await _pumpLandingScreen(tester, repository);

    expect(find.byKey(const Key('activeRoleLabel')), findsOneWidget);
    expect(find.text('Student'), findsWidgets);
    expect(find.byKey(const Key('roleSelector')), findsNothing);
  });

  testWidgets('shows the selector only when there are two or more choices', (
    tester,
  ) async {
    final repository = _FakeAuthRepository(
      _account(choices: const [_student, _instructor], activeRoleId: 7),
    );
    await _pumpLandingScreen(tester, repository);

    expect(find.byKey(const Key('activeRoleLabel')), findsOneWidget);
    expect(find.byKey(const Key('roleSelector')), findsOneWidget);
  });

  testWidgets('hides the selector when the server disables role context', (
    tester,
  ) async {
    final repository = _FakeAuthRepository(
      _account(
        choices: const [_student, _instructor],
        activeRoleId: 7,
        enabled: false,
      ),
    );
    await _pumpLandingScreen(tester, repository);

    expect(find.byKey(const Key('activeRoleLabel')), findsOneWidget);
    expect(find.byKey(const Key('roleSelector')), findsNothing);
  });

  testWidgets('sends the chosen role id and changes the UI only after 200', (
    tester,
  ) async {
    final repository = _FakeAuthRepository(
      _account(choices: const [_student, _instructor], activeRoleId: 7),
    );
    repository.pendingSwitch = Completer<AuthenticatedAccount>();
    await _pumpLandingScreen(tester, repository);

    await _selectRole(tester, 'Instructor');

    expect(repository.switchCalls, 1);
    expect(repository.lastRoleId, 4);
    expect(
      tester.widget<Text>(find.byKey(const Key('activeRoleLabel'))).data,
      'Student',
    );

    repository.pendingSwitch!.complete(
      _account(choices: const [_student, _instructor], activeRoleId: 4),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('activeRoleLabel'))).data,
      'Instructor',
    );
  });

  testWidgets('disables the selector while the switch is in flight', (
    tester,
  ) async {
    final repository = _FakeAuthRepository(
      _account(choices: const [_student, _instructor], activeRoleId: 7),
    );
    repository.pendingSwitch = Completer<AuthenticatedAccount>();
    await _pumpLandingScreen(tester, repository);

    await _selectRole(tester, 'Instructor');
    await tester.pump();

    expect(
      tester
          .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
          .onChanged,
      isNull,
    );

    repository.pendingSwitch!.complete(
      _account(choices: const [_student, _instructor], activeRoleId: 4),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<DropdownButton<int>>(find.byType(DropdownButton<int>))
          .onChanged,
      isNotNull,
    );
  });

  testWidgets('shows a message when role switching is not available', (
    tester,
  ) async {
    final repository = _FakeAuthRepository(
      _account(choices: const [_student, _instructor], activeRoleId: 7),
    );
    repository.switchFailure = const BackendAuthFailure(
      statusCode: 503,
      code: 'role_context_unavailable',
      message: 'Role switching is not activated.',
    );
    await _pumpLandingScreen(tester, repository);

    await _selectRole(tester, 'Instructor');

    expect(find.text('Role switching is not available yet.'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('activeRoleLabel'))).data,
      'Student',
    );
  });

  testWidgets('shows a message when the server refuses the role', (
    tester,
  ) async {
    final repository = _FakeAuthRepository(
      _account(choices: const [_student, _admin], activeRoleId: 7),
    );
    repository.switchFailure = const BackendAuthFailure(
      statusCode: 403,
      code: 'permission_denied',
      message: 'That role is not available.',
    );
    await _pumpLandingScreen(tester, repository);

    await _selectRole(tester, 'Admin');

    expect(find.text('That role is not available.'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('activeRoleLabel'))).data,
      'Student',
    );
  });

  testWidgets('treats a 401 as an expired session and leaves the screen', (
    tester,
  ) async {
    final repository = _FakeAuthRepository(
      _account(choices: const [_student, _instructor], activeRoleId: 7),
    );
    repository.switchFailure = const BackendAuthFailure(
      statusCode: 401,
      code: 'authentication_required',
      message: 'Sign in to continue.',
    );
    final container = await _pumpLandingScreen(tester, repository);

    // No pumpAndSettle here: once the state becomes unauthenticated the screen
    // shows a progress indicator, which never settles.
    await tester.tap(find.byKey(const Key('roleSelector')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Instructor').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(
      container.read(authControllerProvider).status,
      AuthStatus.unauthenticated,
    );
    expect(find.byKey(const Key('authFeedback')), findsNothing);
    expect(find.byKey(const Key('activeRoleLabel')), findsNothing);
  });
}
