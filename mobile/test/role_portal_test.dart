import 'dart:convert';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/portal_role.dart';
import 'package:campusconnect/core/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class PortalMemoryStore implements TokenStore, PortalPreferenceStore {
  String? token;
  String? portal;
  int clears = 0;
  bool failClear = false;

  @override
  Future<String?> read() async => token;

  @override
  Future<String?> readPortal() async => portal;

  @override
  Future<void> write(String value) async {
    token = value;
  }

  @override
  Future<void> writePortal(String value) async {
    portal = value;
  }

  @override
  Future<void> clear() async {
    if (failClear) throw StateError('Simulated secure storage failure');
    token = null;
    portal = null;
    clears++;
  }
}

class PortalTransport implements ApiTransport {
  PortalTransport({this.accountType = 'student'});

  String accountType;
  bool allowClub = true;
  bool allowAffairs = true;
  bool failLogout = false;
  bool sessionRevoked = false;
  bool clubArchived = false;
  final List<String> paths = [];

  @override
  Future<ApiReply> send(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
  }) async {
    paths.add(uri.path);
    if (uri.path == '/api/v1/auth/login') {
      return const ApiReply(
        200,
        '{"access_token":"test-portal-jwt","token_type":"bearer","expires_in":3600}',
      );
    }
    if (uri.path == '/api/v1/auth/me') {
      if (sessionRevoked) {
        return const ApiReply(401, '{"detail":"Invalid or expired session"}');
      }
      return ApiReply(
        200,
        jsonEncode({
          'id': '11111111-1111-4111-8111-111111111111',
          'full_name': 'Verified Campus User',
          'email': 'portal@example.edu',
          'university_id': 'P-001',
          'account_type': accountType,
          'is_active': true,
          'created_at': '2026-11-25T08:00:00Z',
        }),
      );
    }
    if (uri.path == '/api/v1/auth/club-admin/clubs' ||
        uri.path == '/api/v1/auth/me/managed-clubs') {
      return allowClub
          ? const ApiReply(
              200,
              '{"clubs":[{"id":"22222222-2222-4222-8222-222222222222","name":"Verified Robotics Club"}]}',
            )
          : const ApiReply(403, '{"detail":"Insufficient permissions"}');
    }
    if (uri.path == '/api/v1/auth/student-affairs') {
      return allowAffairs
          ? const ApiReply(200, '{"account_type":"student_affairs"}')
          : const ApiReply(403, '{"detail":"Insufficient permissions"}');
    }
    if (uri.path == '/api/v1/student-affairs/summary' && method == 'GET') {
      return ApiReply(
        200,
        jsonEncode({
          'active_clubs': clubArchived ? 0 : 1,
          'pending_events': 3,
          'club_requests': 2,
          'head_requests': 0,
        }),
      );
    }
    if (uri.path == '/api/v1/student-affairs/clubs' && method == 'GET') {
      return ApiReply(
        200,
        jsonEncode({
          'clubs': [
            {
              'id': '22222222-2222-4222-8222-222222222222',
              'name': 'Verified Robotics Club',
              'is_active': !clubArchived,
              'archive_reason': clubArchived ? 'Campus closure' : null,
            },
          ],
        }),
      );
    }
    if (uri.path.endsWith('/archive-preview') && method == 'POST') {
      return const ApiReply(
        200,
        '{"preview_token":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","events":[{"title":"Lab Day","starts_at":"2027-02-01T10:00:00Z"}],"interview_days":[],"affected_students":["Student Example"]}',
      );
    }
    if (uri.path.endsWith('/archive') && method == 'POST') {
      final request = jsonDecode(body!) as Map<String, dynamic>;
      if (request['reason'] != 'Campus closure') {
        return const ApiReply(422, '{"detail":"Reason required"}');
      }
      clubArchived = true;
      return const ApiReply(
        200,
        '{"status":"archived","archive_reason":"Campus closure"}',
      );
    }
    if (uri.path == '/api/v1/clubs') {
      return const ApiReply(
        200,
        '{"clubs":[],"page":1,"page_size":20,"total":0}',
      );
    }
    if (uri.path == '/api/v1/auth/logout') {
      if (failLogout) {
        return const ApiReply(503, '{"detail":"Unavailable"}');
      }
      sessionRevoked = true;
      return const ApiReply(204, '');
    }
    return const ApiReply(404, '{"detail":"Not found"}');
  }
}

CampusApi portalApi(PortalTransport backend) =>
    CampusApi(transport: backend, baseUri: Uri.parse('http://10.0.2.2:8000'));

void main() {
  test(
    'Student sign-in reuses existing identity check without admin API',
    () async {
      final backend = PortalTransport();
      final store = PortalMemoryStore();
      final session = StudentSession(api: portalApi(backend), store: store);
      await session.signIn('student@example.edu', 'password');
      expect(session.portal, PortalRole.student);
      expect(session.signedIn, true);
      expect(store.token, 'test-portal-jwt');
      expect(backend.paths, isNot(contains('/api/v1/auth/club-admin/clubs')));
      session.dispose();
    },
  );

  test(
    'Club Admin needs a Student account and verified assigned club',
    () async {
      final backend = PortalTransport();
      final store = PortalMemoryStore();
      final session = StudentSession(api: portalApi(backend), store: store);
      await session.signIn(
        'admin@example.edu',
        'password',
        portal: PortalRole.clubAdmin,
      );
      expect(session.portal, PortalRole.clubAdmin);
      expect(session.managedClubs.single.name, 'Verified Robotics Club');
      expect(store.portal, 'clubAdmin');
      expect(backend.paths, contains('/api/v1/auth/club-admin/clubs'));
      session.dispose();
    },
  );

  test('Student cannot enter Club Admin portal without membership', () async {
    final backend = PortalTransport()..allowClub = false;
    final store = PortalMemoryStore();
    final session = StudentSession(api: portalApi(backend), store: store);
    await expectLater(
      session.signIn(
        'student@example.edu',
        'password',
        portal: PortalRole.clubAdmin,
      ),
      throwsA(isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 403)),
    );
    expect(session.signedIn, false);
    expect(store.token, isNull);
    expect(backend.paths.last, '/api/v1/auth/logout');
    session.dispose();
  });

  test(
    'Student Affairs portal requires provisioned account and backend check',
    () async {
      final backend = PortalTransport(accountType: 'student_affairs');
      final store = PortalMemoryStore();
      final session = StudentSession(api: portalApi(backend), store: store);
      await session.signIn(
        'affairs@example.edu',
        'password',
        portal: PortalRole.studentAffairs,
      );
      expect(session.portal, PortalRole.studentAffairs);
      expect(session.managedClubs, isEmpty);
      expect(backend.paths, contains('/api/v1/auth/student-affairs'));
      session.dispose();
    },
  );

  test('Student cannot gain Student Affairs by selecting its login', () async {
    final backend = PortalTransport();
    final store = PortalMemoryStore();
    final session = StudentSession(api: portalApi(backend), store: store);
    await expectLater(
      session.signIn(
        'student@example.edu',
        'password',
        portal: PortalRole.studentAffairs,
      ),
      throwsA(isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 403)),
    );
    expect(store.token, isNull);
    expect(session.signedIn, false);
    session.dispose();
  });

  test(
    'Revoked club assignment restores as a signed-in student account',
    () async {
      final backend = PortalTransport()..allowClub = false;
      final store = PortalMemoryStore()
        ..token = 'saved-jwt'
        ..portal = 'clubAdmin';
      final session = StudentSession(api: portalApi(backend), store: store);
      await session.restore();
      expect(session.ready, true);
      expect(session.signedIn, true);
      expect(session.portal, PortalRole.student);
      expect(store.token, 'saved-jwt');
      expect(store.portal, PortalRole.student.name);
      expect(store.clears, 0);
      session.dispose();
    },
  );

  test(
    'Revoked club assignment downgrades portal without revoking session',
    () async {
      final backend = PortalTransport();
      final store = PortalMemoryStore();
      final session = StudentSession(api: portalApi(backend), store: store);
      await session.signIn(
        'admin@example.edu',
        'password',
        portal: PortalRole.clubAdmin,
      );
      backend.allowClub = false;
      await session.refreshPortalAccess();
      expect(session.signedIn, true);
      expect(session.portal, PortalRole.student);
      expect(session.managedClubs, isEmpty);
      expect(store.token, 'test-portal-jwt');
      expect(store.portal, PortalRole.student.name);
      session.dispose();
    },
  );

  testWidgets('Welcome offers shared sign-in and student registration', (
    tester,
  ) async {
    await tester.pumpWidget(
      CampusConnectApp(
        api: portalApi(PortalTransport()),
        tokenStore: PortalMemoryStore(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('open-club-admin-auth')), findsNothing);
    expect(
      find.byKey(const ValueKey('open-student-affairs-auth')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('open-auth')));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-registration')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('register-name')), findsOneWidget);
  });

  testWidgets(
    'Club Head switches from the shared login to verified club management',
    (tester) async {
      final backend = PortalTransport();
      final store = PortalMemoryStore();
      await tester.pumpWidget(
        CampusConnectApp(api: portalApi(backend), tokenStore: store),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open-auth')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('auth-email')),
        'admin@example.edu',
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-password')),
        'password',
      );
      await tester.tap(find.byKey(const ValueKey('auth-submit')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manage My Club'));
      await tester.pumpAndSettle();
      expect(find.text('Club Admin portal'), findsOneWidget);
      expect(find.text('Verified Robotics Club'), findsOneWidget);
      expect(store.portal, 'clubAdmin');
      await tester.tap(find.byTooltip('My Account'));
      await tester.pumpAndSettle();
      final logout = find.byKey(const ValueKey('role-logout'));
      await tester.scrollUntilVisible(logout, 180);
      await tester.pumpAndSettle();
      await tester.tap(logout);
      await tester.pumpAndSettle();
      expect(store.token, isNull);
      expect(find.text('Your campus community starts here.'), findsOneWidget);
    },
  );

  testWidgets('Student Affairs portal needs server authorization', (
    tester,
  ) async {
    final backend = PortalTransport(accountType: 'student_affairs');
    await tester.pumpWidget(
      CampusConnectApp(
        api: portalApi(backend),
        tokenStore: PortalMemoryStore(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-auth')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('auth-email')),
      'affairs@example.edu',
    );
    await tester.enterText(
      find.byKey(const ValueKey('auth-password')),
      'password',
    );
    await tester.tap(find.byKey(const ValueKey('auth-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Student Affairs portal'), findsOneWidget);
    expect(find.text('Pending events'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Recheck permissions'), findsNothing);
    expect(find.text('Verified Robotics Club'), findsNothing);
  });

  testWidgets('Student Affairs previews and archives a club with a reason', (
    tester,
  ) async {
    final backend = PortalTransport(accountType: 'student_affairs');
    await tester.pumpWidget(
      CampusConnectApp(
        api: portalApi(backend),
        tokenStore: PortalMemoryStore(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-auth')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('auth-email')),
      'affairs@example.edu',
    );
    await tester.enterText(
      find.byKey(const ValueKey('auth-password')),
      'password',
    );
    await tester.tap(find.byKey(const ValueKey('auth-submit')));
    await tester.pumpAndSettle();
    final manage = find.text('Manage Clubs');
    await tester.ensureVisible(manage);
    await tester.tap(manage);
    await tester.pumpAndSettle();
    expect(find.text('Verified Robotics Club'), findsOneWidget);
    await tester.tap(find.byTooltip('Manage Verified Robotics Club'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive club'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Lab Day'), findsOneWidget);
    expect(find.textContaining('Student Example'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Campus closure',
    );
    await tester.tap(find.text('Confirm archive'));
    await tester.pumpAndSettle();
    expect(find.text('Archived'), findsWidgets);
    expect(backend.clubArchived, isTrue);
  });
  test(
    'Normal logout clears storage, in-memory identity and revokes JWT',
    () async {
      final backend = PortalTransport();
      final store = PortalMemoryStore();
      final session = StudentSession(api: portalApi(backend), store: store);
      await session.signIn('student@example.edu', 'password');
      await session.logout();
      expect(session.signedIn, false);
      expect(store.token, isNull);
      expect(store.clears, 1);
      expect(backend.sessionRevoked, true);
      expect(backend.paths.last, '/api/v1/auth/logout');
      session.dispose();
    },
  );

  test('Secure-storage failure still revokes server token and invalidates memory', () async {
    final backend = PortalTransport();
    final store = PortalMemoryStore();
    final session = StudentSession(api: portalApi(backend), store: store);
    await session.signIn(
      'admin@example.edu',
      'password',
      portal: PortalRole.clubAdmin,
    );
    store.failClear = true;
    await expectLater(
      session.logout(),
      throwsA(
        isA<ApiFailure>().having(
          (e) => e.message,
          'message',
          contains('saved credentials'),
        ),
      ),
    );
    expect(session.signedIn, false);
    expect(backend.paths.last, '/api/v1/auth/logout');
    expect(backend.sessionRevoked, true);
    expect(
      store.token,
      isNotNull,
    ); // Failure remains visible; never claim clear.
    // The persisted token cannot restore privilege after successful revocation.
    store.failClear = false;
    final restarted = StudentSession(api: portalApi(backend), store: store);
    await restarted.restore();
    expect(restarted.signedIn, false);
    expect(store.token, isNull);
    restarted.dispose();
    session.dispose();
  });

  test(
    'Backend failure cannot preserve an authenticated in-memory session',
    () async {
      final backend = PortalTransport()..failLogout = true;
      final store = PortalMemoryStore();
      final session = StudentSession(api: portalApi(backend), store: store);
      await session.signIn('student@example.edu', 'password');
      await expectLater(
        session.logout(),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.message,
            'message',
            contains('server revocation'),
          ),
        ),
      );
      expect(session.signedIn, false);
      expect(store.token, isNull);
      expect(store.clears, 1);
      expect(backend.paths.last, '/api/v1/auth/logout');
      session.dispose();
    },
  );

  test(
    'Storage and backend failures are both handled without token exposure',
    () async {
      final backend = PortalTransport()..failLogout = true;
      final store = PortalMemoryStore();
      final session = StudentSession(api: portalApi(backend), store: store);
      await session.signIn('student@example.edu', 'password');
      store.failClear = true;
      await expectLater(
        session.logout(),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.message,
            'message',
            contains('Secure sign-out is incomplete'),
          ),
        ),
      );
      expect(session.signedIn, false);
      expect(backend.paths.last, '/api/v1/auth/logout');
      session.dispose();
    },
  );
}
