import 'dart:convert';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/features/clubs/presentation/club_requests_screen.dart';
import 'package:campusconnect/features/clubs/presentation/club_management_form.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';
import 'interview_lifecycle_test.dart' show launch;

Map<String, dynamic> _request({String status = 'pending'}) => {
  'id': 'request-1',
  'name': 'Astronomy Society',
  'description': 'Night sky observations',
  'category': 'Academic',
  'logo_url': null,
  'status': status,
  'rejection_reason': null,
  'created_at': '2026-11-25T09:00:00Z',
};

void main() {
  testWidgets('Student Affairs review requires a rejection reason', (
    tester,
  ) async {
    var status = 'pending';
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', '/api/v1/student-affairs/club-requests'):
          return ok({
            'requests': [_request(status: status)],
            'has_more': false,
          });
        case ('GET', '/api/v1/student-affairs/club-requests/request-1/similar'):
          return ok({
            'clubs': [clubJson],
          });
        case (
          'POST',
          '/api/v1/student-affairs/club-requests/request-1/decision',
        ):
          final body = jsonDecode(call.body!) as Map<String, dynamic>;
          expect(body, {'decision': 'reject', 'reason': 'Duplicate club'});
          status = 'rejected';
          return ok({'status': status});
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });

    await launch(tester, const ClubRequestsScreen(review: true), transport);
    expect(find.text('Astronomy Society'), findsOneWidget);
    await tester.tap(find.text('Review request'));
    await tester.pumpAndSettle();
    expect(find.text('Backend Robotics Society'), findsOneWidget);

    await tester.tap(find.text('Reject request'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a rejection reason the student can see.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'Duplicate club');
    await tester.tap(find.text('Reject request'));
    await tester.pumpAndSettle();
    expect(find.text('Astronomy Society'), findsOneWidget);
    expect(
      transport.calls.last.uri.path,
      '/api/v1/student-affairs/club-requests',
    );
  });

  testWidgets('Student can keep or confirm withdrawal of a pending request', (
    tester,
  ) async {
    var status = 'pending';
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', '/api/v1/me/club-requests'):
          return ok({
            'requests': [_request(status: status)],
            'has_more': false,
          });
        case ('POST', '/api/v1/me/club-requests/request-1/withdraw'):
          status = 'withdrawn';
          return ok({'status': status});
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });

    await launch(tester, const ClubRequestsScreen(), transport);
    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep request'));
    await tester.pumpAndSettle();
    expect(status, 'pending');
    expect(find.text('Withdraw'), findsOneWidget);

    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Withdraw').last);
    await tester.pumpAndSettle();
    expect(status, 'withdrawn');
    expect(find.text('Withdrawn · Academic'), findsOneWidget);
  });

  testWidgets('Student sees club cancellation and archive reasons in notices', (
    tester,
  ) async {
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', '/api/v1/clubs'):
          return ok({'clubs': [], 'page': 1, 'page_size': 20, 'total': 0});
        case ('GET', '/api/v1/auth/me/managed-clubs'):
          return ok({'clubs': []});
        case ('GET', '/api/v1/me/club-lifecycle-notices'):
          return ok({
            'notices': [
              {
                'id': 'notice-1',
                'club_id': 'club-1',
                'club_name': 'Robotics',
                'kind': 'activity_cancelled',
                'message': 'Robotics cancelled Lab Day: Campus closure',
                'created_at': '2026-11-25T09:00:00Z',
              },
            ],
          });
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });

    await tester.pumpWidget(
      CampusConnectApp(
        api: campusConnectTestApi(transport),
        tokenStore: MemoryTokenStore()..token = 'student-test-token',
      ),
    );
    await signInCampusConnect(tester);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Club Notifications'));
    await tester.pumpAndSettle();
    expect(
      find.text('Robotics cancelled Lab Day: Campus closure'),
      findsOneWidget,
    );
  });

  testWidgets('Student Profile submits a club request and shows its history', (
    tester,
  ) async {
    final requests = <Map<String, dynamic>>[];
    final transport = FakeApiTransport((call) {
      expect(call.headers['Authorization'], 'Bearer student-test-token');
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', '/api/v1/clubs'):
          return ok({'clubs': [], 'page': 1, 'page_size': 20, 'total': 0});
        case ('GET', '/api/v1/auth/me/managed-clubs'):
          return ok({'clubs': []});
        case ('GET', '/api/v1/me/club-requests'):
          return ok({'requests': requests, 'has_more': false});
        case ('POST', '/api/v1/me/club-requests'):
          final fields = jsonDecode(call.body!) as Map<String, dynamic>;
          expect(fields, {
            'name': 'Space Club',
            'description': 'Stargazing',
            'category': 'Tech',
          });
          requests.add({
            ...fields,
            'id': 'request-1',
            'status': 'pending',
            'created_at': '2026-11-25T09:00:00Z',
            'rejection_reason': null,
            'logo_url': null,
          });
          return ok(requests.single, 201);
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });

    await tester.pumpWidget(
      CampusConnectApp(
        api: campusConnectTestApi(transport),
        tokenStore: MemoryTokenStore()..token = 'student-test-token',
      ),
    );
    await signInCampusConnect(tester);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Manage My Club'), findsNothing);
    final myRequests = find.text('My Club Requests');
    await tester.ensureVisible(myRequests);
    await tester.pumpAndSettle();
    await tester.tap(myRequests);
    await tester.pumpAndSettle();
    expect(find.text('You have no club requests yet.'), findsOneWidget);
    await tester.tap(find.text('Request a New Club'));
    await tester.pumpAndSettle();
    for (final entry in {
      'Club name': 'Space Club',
      'Description': 'Stargazing',
    }.entries) {
      await tester.enterText(
        find.widgetWithText(TextFormField, entry.key),
        entry.value,
      );
    }
    final dropdown = find.byKey(const ValueKey('club-category-choice'));
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tech').last);
    await tester.pumpAndSettle();
    final submit = find.text('Submit request');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Space Club'), findsOneWidget);
    expect(find.text('Pending · Tech'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Withdraw'), findsOneWidget);
  });

  testWidgets('Explore Clubs keeps new club requests out of discovery', (
    tester,
  ) async {
    final transport = FakeApiTransport((call) {
      switch (call.uri.path) {
        case '/api/v1/auth/me':
          return ok(profileJson);
        case '/api/v1/clubs':
          return ok({'clubs': [], 'page': 1, 'page_size': 20, 'total': 0});
        case '/api/v1/auth/me/managed-clubs':
          return ok({'clubs': []});
        case '/api/v1/me/club-requests':
          return ok({'requests': [], 'has_more': false});
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });
    await tester.pumpWidget(
      CampusConnectApp(
        api: campusConnectTestApi(transport),
        tokenStore: MemoryTokenStore()..token = 'student-test-token',
      ),
    );
    await signInCampusConnect(tester);
    await tester.tap(find.text('Clubs'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clubs-request-new-club')), findsNothing);
  });

  testWidgets('Editing a profile preserves its legacy category as entered', (
    tester,
  ) async {
    final transport = FakeApiTransport((call) {
      if (call.uri.path == '/api/v1/auth/me') return ok(profileJson);
      expect(call.method, 'PUT');
      expect(call.uri.path, '/api/v1/club-admin/clubs/$clubId/profile');
      expect(jsonDecode(call.body!), {
        'description': 'Built by student makers',
        'category': 'Legacy Science',
        'public_head_contact_phone': null,
      });
      return ok(clubJson);
    });
    await launch(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<bool>(
                builder: (_) => ClubManagementForm(
                  club: CampusClub.fromJson({
                    ...clubJson,
                    'category': 'Legacy Science',
                  }),
                ),
              ),
            ),
            child: const Text('Open club editor'),
          ),
        ),
      ),
      transport,
    );
    await tester.tap(find.text('Open club editor'));
    await tester.pumpAndSettle();
    expect(find.text('Legacy Science'), findsOneWidget);
    final save = find.text('Save changes');
    await tester.scrollUntilVisible(
      save,
      160,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(transport.calls.where((call) => call.method == 'PUT'), hasLength(1));
  });
}
