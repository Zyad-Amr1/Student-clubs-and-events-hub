import 'dart:async';
import 'dart:convert';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/routes.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/portal_role.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/auth/presentation/auth_screen.dart';
import 'package:campusconnect/features/auth/presentation/saved_accounts_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class VaultStore implements TokenStore, SavedAccountStore {
  String? legacyToken;
  String? accountVault;
  bool failWrites = false;

  @override
  Future<String?> read() async => legacyToken;
  @override
  Future<void> write(String token) async => legacyToken = token;
  @override
  Future<void> clear() async => legacyToken = null;
  @override
  Future<String?> readAccounts() async => accountVault;
  @override
  Future<void> writeAccounts(String data) async {
    if (failWrites) throw StateError('Storage unavailable');
    accountVault = data;
    legacyToken = null;
  }
}

class AccountApi extends CampusApi {
  AccountApi({String endpoint = 'http://10.0.2.2:8000'})
    : super(baseUri: Uri.parse(endpoint));

  final sessions = <String, StudentProfile>{};
  final revoked = <String>[];
  final checked = <String>[];
  final affairsVerified = <String>[];

  @override
  Future<String> login(String email, String password) async {
    final username = email.split('@').first;
    final token = 'session-${sessions.length}-$username';
    sessions[token] = StudentProfile(
      id: username,
      email: email,
      fullName: username,
      universityId: 'test-id',
      accountType: username == 'affairs' ? 'student_affairs' : 'student',
    );
    return token;
  }

  @override
  Future<StudentProfile> profile(String token) async {
    checked.add(token);
    if (!sessions.containsKey(token) || revoked.contains(token)) {
      throw const ApiFailure('Please sign in again.', statusCode: 401);
    }
    return sessions[token]!;
  }

  @override
  Future<void> verifyStudentAffairs(String token) async {
    affairsVerified.add(token);
    if ((await profile(token)).accountType != 'student_affairs') {
      throw const ApiFailure('Access denied.', statusCode: 403);
    }
  }

  @override
  Future<List<ManagedClub>> managedClubs(String token) async =>
      throw const ApiFailure(
        'No club administrator assignment found.',
        statusCode: 403,
      );

  @override
  Future<void> logout(String token) async => revoked.add(token);
}

void main() {
  const student = 'student@example.edu';
  const affairs = 'affairs@example.edu';
  const password = 'NeverStored!123';

  late VaultStore store;
  late AccountApi api;
  late StudentSession session;

  setUp(() {
    store = VaultStore();
    api = AccountApi();
    session = StudentSession(api: api, store: store);
    addTearDown(session.dispose);
  });

  test(
    'remembering is the default but can be opted out, and is API scoped',
    () async {
      await session.signIn(student, password, rememberAccount: false);
      expect(session.signedIn, isTrue);
      expect(session.savedAccounts, isEmpty);
      expect(store.accountVault, isNot(contains('session-0-student')));

      await session.signIn(student, password, rememberAccount: true);
      expect(session.savedAccounts.single.email, student);
      expect(store.accountVault, isNot(contains(password)));

      final otherApi = AccountApi(endpoint: 'http://10.0.2.2:9000');
      final other = StudentSession(api: otherApi, store: store);
      addTearDown(other.dispose);
      await other.restore();
      expect(other.signedIn, isFalse);
      expect(other.savedAccounts, isEmpty);
      expect(otherApi.checked, isEmpty);
    },
  );

  testWidgets('remember this account is enabled by default', (tester) async {
    await tester.pumpWidget(
      StudentSessionScope(
        session: session,
        child: const MaterialApp(home: AuthScreen()),
      ),
    );
    final remember = tester.widget<CheckboxListTile>(
      find.byKey(const ValueKey('remember-account')),
    );
    expect(remember.value, isTrue);
  });

  test(
    'verified saved accounts can switch and restore without login',
    () async {
      await session.signIn(student, password, rememberAccount: true);
      await session.signIn(affairs, password, rememberAccount: true);
      expect(session.portal, PortalRole.studentAffairs);
      expect(session.savedAccounts, hasLength(2));

      expect(await session.switchAccount('student'), isTrue);
      expect(session.profile?.email, student);
      expect(session.portal, PortalRole.student);
      expect(await session.switchAccount('affairs'), isTrue);
      expect(api.affairsVerified, hasLength(2));

      final restarted = StudentSession(api: api, store: store);
      addTearDown(restarted.dispose);
      await restarted.restore();
      expect(restarted.portal, PortalRole.studentAffairs);
      expect(restarted.profile?.email, affairs);
      expect(api.sessions, hasLength(2));
      expect(api.affairsVerified, hasLength(3));
    },
  );

  test(
    'a permission response does not erase a valid remembered session',
    () async {
      await session.signIn(student, password, rememberAccount: true);

      await expectLater(
        session.authenticated((_) async {
          throw const ApiFailure('Access denied.', statusCode: 403);
        }),
        throwsA(isA<ApiFailure>()),
      );

      expect(session.signedIn, isTrue);
      expect(session.profile?.email, student);
      expect(session.savedAccounts.single.hasSession, isTrue);
      expect(api.revoked, isEmpty);
    },
  );

  test(
    'stale Club Admin access preserves independent saved sessions',
    () async {
      await session.signIn(student, password, rememberAccount: true);
      await session.signIn(affairs, password, rememberAccount: true);

      final vault = jsonDecode(store.accountVault!) as Map<String, dynamic>;
      final accounts = (vault['accounts'] as List).cast<Map<String, dynamic>>();
      accounts.firstWhere((account) => account['id'] == 'student')['portal'] =
          PortalRole.clubAdmin.name;
      store.accountVault = jsonEncode(vault);

      final restarted = StudentSession(api: api, store: store);
      addTearDown(restarted.dispose);
      await restarted.restore();
      expect(restarted.portal, PortalRole.studentAffairs);

      expect(await restarted.switchAccount('student'), isTrue);
      expect(restarted.signedIn, isTrue);
      expect(restarted.portal, PortalRole.student);
      expect(restarted.savedAccounts.first.hasSession, isTrue);
      expect(api.revoked, isEmpty);

      expect(await restarted.switchAccount('affairs'), isTrue);
      expect(restarted.profile?.email, affairs);
      expect(api.revoked, isEmpty);
    },
  );

  test(
    'saved pictures are fetched for the matching identity, not stored',
    () async {
      await session.signIn(student, password, rememberAccount: true);
      await session.signIn(affairs, password, rememberAccount: true);
      api.sessions['session-0-student'] = StudentProfile(
        id: 'student',
        email: student,
        fullName: 'Student User',
        universityId: 'test-id',
        accountType: 'student',
        picture: 'data:image/jpeg;base64,AA==',
      );

      expect(
        await session.savedAccountPicture('student'),
        'data:image/jpeg;base64,AA==',
      );
      expect(await session.savedAccountPicture('unknown'), isNull);
      expect(store.accountVault, isNot(contains('data:image/jpeg;base64')));
    },
  );

  test(
    'a revoked saved account prompts login and preserves current identity',
    () async {
      await session.signIn(student, password, rememberAccount: true);
      await session.signIn(affairs, password, rememberAccount: true);
      api.revoked.add('session-0-student');

      expect(await session.switchAccount('student'), isFalse);
      expect(session.profile?.email, affairs);
      expect(session.savedAccounts.first.hasSession, isFalse);
      expect(store.accountVault, isNot(contains('session-0-student')));
    },
  );

  test(
    'sign-out revokes only the active token and removal revokes dormant tokens',
    () async {
      await session.signIn(student, password, rememberAccount: true);
      await session.signIn(affairs, password, rememberAccount: true);

      await session.logout();
      expect(session.signedIn, isFalse);
      expect(api.revoked, ['session-1-affairs']);
      expect(session.savedAccounts.last.hasSession, isFalse);
      expect((jsonDecode(store.accountVault!) as Map)['active'], isNull);
      expect(await session.switchAccount('affairs'), isFalse);

      await session.removeSavedAccount('student');
      expect(api.revoked, ['session-1-affairs', 'session-0-student']);
      expect(session.savedAccounts.single.email, affairs);
      expect(store.accountVault, isNot(contains(student)));
    },
  );

  test(
    'logout revokes the token even when the account vault cannot write',
    () async {
      await session.signIn(student, password, rememberAccount: true);
      store.failWrites = true;
      await expectLater(
        session.logout(),
        throwsA(
          isA<ApiFailure>().having(
            (error) => error.message,
            'message',
            contains('Secure sign-out'),
          ),
        ),
      );
      expect(api.revoked, ['session-0-student']);
      expect(session.signedIn, isFalse);
    },
  );

  test(
    'a delayed unauthorized response cannot sign out the new account',
    () async {
      await session.signIn(student, password, rememberAccount: true);
      await session.signIn(affairs, password, rememberAccount: true);
      final operation = Completer<void>();
      final earlierRequest = session.authenticated((_) => operation.future);
      final observed = expectLater(earlierRequest, throwsA(isA<ApiFailure>()));
      expect(await session.switchAccount('student'), isTrue);
      operation.completeError(
        const ApiFailure('Unauthorized', statusCode: 401),
      );
      await observed;
      expect(session.profile?.email, student);
    },
  );

  testWidgets(
    'chooser switches accounts and opens reauthentication when needed',
    (tester) async {
      final widgetSession = StudentSession(api: api, store: store);
      addTearDown(widgetSession.dispose);
      await widgetSession.signIn(student, password, rememberAccount: true);
      await widgetSession.signIn(affairs, password, rememberAccount: true);

      await tester.pumpWidget(
        StudentSessionScope(
          session: widgetSession,
          child: MaterialApp(
            home: const Scaffold(body: SavedAccountsButton()),
            routes: {
              AppRoutes.savedAccounts: (context) => const SavedAccountsScreen(),
              AppRoutes.authentication: (context) => const AuthScreen(),
            },
          ),
        ),
      );
      await tester.tap(find.text('Switch account'));
      await tester.pumpAndSettle();
      expect(find.text('Add another account'), findsOneWidget);
      expect(find.byTooltip('Remove saved account'), findsNWidgets(2));

      await tester.tap(find.byKey(const ValueKey('saved-account-student')));
      await tester.pumpAndSettle();
      expect(widgetSession.profile?.email, student);

      api.revoked.add('session-1-affairs');
      await tester.tap(find.text('Switch account'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('saved-account-affairs')));
      await tester.pumpAndSettle();
      final form = find.descendant(
        of: find.byKey(const ValueKey('auth-email')),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(form).controller.text, affairs);
      expect(
        find.textContaining('session expired or was revoked'),
        findsOneWidget,
      );
      expect(widgetSession.profile?.email, student);
    },
  );

  testWidgets('startup opens saved-account chooser when no session is active', (
    tester,
  ) async {
    store.accountVault = jsonEncode({
      'backend': api.baseUri.toString(),
      'active': null,
      'accounts': [
        {
          'id': 'student-1',
          'email': student,
          'name': 'Zyad Demo',
          'portal': 'student',
          'token': null,
        },
        {
          'id': 'affairs-1',
          'email': affairs,
          'name': 'Affairs Demo',
          'portal': 'studentAffairs',
          'token': null,
        },
      ],
    });

    await tester.pumpWidget(CampusConnectApp(api: api, tokenStore: store));
    await tester.pumpAndSettle();

    expect(find.text('Choose an account'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('startup-chooser-header')),
      findsOneWidget,
    );
    expect(find.text('Zyad Demo'), findsOneWidget);
    expect(find.textContaining(student), findsOneWidget);
    expect(
      find.byKey(const ValueKey('saved-account-role-student-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('saved-account-role-affairs-1')),
      findsOneWidget,
    );
    expect(find.text('Use another account'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('saved-account-student-1')));
    await tester.pumpAndSettle();
    final emailField = find.descendant(
      of: find.byKey(const ValueKey('auth-email')),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(emailField).controller.text, student);
  });
}
