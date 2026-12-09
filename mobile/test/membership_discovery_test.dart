import 'dart:convert';

import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/features/clubs/presentation/club_details_screen.dart';
import 'package:campusconnect/features/clubs/presentation/membership_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'api_client_test.dart';
import 'interview_lifecycle_test.dart' show launch;

Map<String, Object> _application(String status, String id) => {
  'id': id,
  'club_id': clubId,
  'club_name': clubJson['name']! as String,
  'applicant_name': id == 'first' ? 'First Student' : 'Second Student',
  'status': status,
  'submitted_at': '2026-11-25T10:00:00Z',
};

void main() {
  testWidgets('A student applies from details and opens application history', (
    tester,
  ) async {
    var applied = false;
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', '/api/v1/clubs/$clubId'):
          return ok({'club': clubJson, 'events': [], 'total': 0});
        case ('GET', '/api/v1/clubs/$clubId/gallery'):
          return ok({'photos': []});
        case ('POST', '/api/v1/clubs/$clubId/applications'):
          applied = true;
          return ok(_application('pending', 'first'), 201);
        case ('GET', '/api/v1/me/applications'):
          if (call.uri.queryParameters.containsKey('club_id')) {
            return ok({'applications': [], 'has_more': false});
          }
          expect(applied, isTrue);
          return ok({
            'applications': [_application('interview_required', 'first')],
            'has_more': false,
          });
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });
    await launch(
      tester,
      ClubDetailsScreen(club: CampusClub.fromJson(clubJson)),
      transport,
    );
    final detailsScrollable = find.descendant(
      of: find.byKey(const ValueKey('club-details')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Apply to join'),
      280,
      scrollable: detailsScrollable,
    );
    await tester.tap(find.text('Apply to join'));
    await tester.pumpAndSettle();
    expect(find.text('Application on file'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('My Applications'),
      280,
      scrollable: detailsScrollable,
    );
    await tester.tap(find.text('My Applications'));
    await tester.pumpAndSettle();
    expect(find.text('Interview Required'), findsOneWidget);
    expect(find.text('Book Interview'), findsOneWidget);
  });

  testWidgets('Admin reviews applications and can open interview management', (
    tester,
  ) async {
    const base = '/api/v1/club-admin/clubs/$clubId';
    var first = 'pending';
    var second = 'pending';
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', '$base/applications'):
          return ok({
            'applications': [
              _application(first, 'first'),
              _application(second, 'second'),
            ],
            'has_more': false,
          });
        case ('POST', '$base/applications/first/decision'):
          expect(jsonDecode(call.body!), {'decision': 'interview_required'});
          first = 'interview_required';
          return ok(_application(first, 'first'));
        case ('POST', '$base/applications/second/decision'):
          expect(jsonDecode(call.body!), {'decision': 'accepted'});
          second = 'accepted';
          return ok(_application(second, 'second'));
        case ('GET', '$base/interview-days'):
          return ok({'days': []});
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });
    await launch(
      tester,
      const MembershipScreen(
        club: ManagedClub(id: clubId, name: 'Robotics Club'),
      ),
      transport,
    );
    await tester.tap(find.text('Require interview').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Interview Required'), findsOneWidget);
    final accept = find.text('Accept membership');
    final listScroll = find
        .descendant(
          of: find.byType(ListView).last,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    await tester.drag(listScroll, const Offset(0, -160));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(accept).bottom,
      lessThanOrEqualTo(tester.view.physicalSize.height),
    );
    await tester.tap(accept);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Accepted'), findsOneWidget);
    final manage = find.text('Manage Interviews');
    await tester.ensureVisible(manage);
    await tester.tap(manage);
    await tester.pumpAndSettle();
    expect(find.text('Interview management'), findsOneWidget);
    expect(find.text('Add interview day'), findsOneWidget);
    expect(find.text('Generate Schedule'), findsNothing);
    expect(find.text('Publish Schedule'), findsNothing);
  });

  testWidgets(
    'a committed membership decision survives a forbidden list refresh',
    (tester) async {
      const path = '/api/v1/club-admin/clubs/$clubId/applications';
      var committed = false;
      var listReads = 0;
      final transport = FakeApiTransport((call) {
        switch ((call.method, call.uri.path)) {
          case ('GET', '/api/v1/auth/me'):
            return ok(profileJson);
          case ('GET', path):
            listReads++;
            if (listReads > 1) {
              return ApiReply(
                403,
                jsonEncode({'detail': 'Club administrator access required.'}),
              );
            }
            return ok({
              'applications': [_application('pending', 'first')],
              'has_more': false,
            });
          case ('POST', '$path/first/decision'):
            committed = true;
            expect(jsonDecode(call.body!), {'decision': 'accepted'});
            return ok(_application('accepted', 'first'));
          default:
            fail('Unexpected request: ${call.method} ${call.uri.path}');
        }
      });
      final session = await launch(
        tester,
        const MembershipScreen(
          club: ManagedClub(id: clubId, name: 'Robotics Club'),
        ),
        transport,
      );

      await tester.tap(find.text('Accept membership'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(committed, isTrue);
      expect(session.signedIn, isTrue);
      expect(find.text('Sign in again to see applications.'), findsNothing);
      expect(find.text('Accepted'), findsOneWidget);
      expect(
        find.textContaining('administrator access required'),
        findsOneWidget,
      );
    },
  );

  testWidgets('cancelled interview history is never labelled confirmed', (
    tester,
  ) async {
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', '/api/v1/me/applications'):
          return ok({
            'applications': [
              {
                ..._application('interview_required', 'first'),
                'interview_booking': {
                  'status': 'cancelled',
                  'day': '2031-02-02',
                  'starts_at': '2031-02-02T09:00:00Z',
                  'ends_at': '2031-02-02T09:10:00Z',
                  'cancellation_reason': 'Campus closure',
                },
              },
            ],
            'has_more': false,
          });
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });
    await launch(tester, const MembershipScreen(), transport);
    expect(find.text('Interview Cancelled'), findsOneWidget);
    expect(find.textContaining('Confirmed'), findsNothing);
    expect(
      find.text(
        'Review the cancellation details and choose another day if available.',
      ),
      findsOneWidget,
    );
  });
}
