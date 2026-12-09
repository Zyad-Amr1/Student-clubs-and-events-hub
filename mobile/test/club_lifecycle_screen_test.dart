import 'dart:convert';

import 'package:campusconnect/features/clubs/presentation/club_lifecycle_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';
import 'interview_lifecycle_test.dart' show launch;

Map<String, dynamic> _club({
  required String id,
  required String name,
  required bool active,
}) => {
  'id': id,
  'name': name,
  'description': '$name description',
  'category': 'Engineering',
  'logo_url': null,
  'is_active': active,
  'administrator_name': 'Club Admin',
  'archive_reason': active ? null : 'Maintenance',
};

final _affairsProfile = {...profileJson, 'account_type': 'student_affairs'};

void main() {
  testWidgets('Student Affairs can inspect history and reactivate a club', (
    tester,
  ) async {
    var roboticsActive = true;
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(_affairsProfile);
        case ('GET', '/api/v1/auth/student-affairs'):
          return ok({'account_type': 'student_affairs'});
        case ('GET', '/api/v1/student-affairs/clubs'):
          return ok({
            'clubs': [
              _club(id: 'robotics', name: 'Robotics', active: roboticsActive),
              _club(id: 'arts', name: 'Arts', active: false),
            ],
          });
        case (
          'GET',
          '/api/v1/student-affairs/clubs/robotics/lifecycle-history',
        ):
          return ok({
            'history': [
              {
                'action': 'archived',
                'reason': 'Maintenance',
                'created_at': '2026-11-20T10:00:00Z',
              },
            ],
          });
        case ('POST', '/api/v1/student-affairs/clubs/arts/reactivate'):
          expect(jsonDecode(call.body!), {'reason': 'Facilities reopened'});
          roboticsActive = true;
          return ok({'is_active': true});
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });

    await launch(tester, const ClubLifecycleScreen(), transport);
    await tester.tap(find.text('Robotics'));
    await tester.pumpAndSettle();
    expect(find.text('Club Head: Club Admin'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Manage Robotics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity history'));
    await tester.pumpAndSettle();
    expect(find.text('Robotics history'), findsOneWidget);
    expect(find.text('Maintenance · 2026-11-20T10:00:00Z'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Manage Arts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reactivate club'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Facilities reopened');
    await tester.tap(find.text('Reactivate'));
    await tester.pumpAndSettle();
    expect(transport.calls.last.uri.path, '/api/v1/student-affairs/clubs');
    expect(find.text('Archived'), findsOneWidget);
    expect(find.text('Active'), findsWidgets);
  });

  testWidgets('Archive preview requires a reason and confirms its cascade', (
    tester,
  ) async {
    var archived = false;
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(_affairsProfile);
        case ('GET', '/api/v1/auth/student-affairs'):
          return ok({'account_type': 'student_affairs'});
        case ('GET', '/api/v1/student-affairs/clubs'):
          return ok({
            'clubs': [
              _club(id: 'robotics', name: 'Robotics', active: !archived),
            ],
          });
        case ('POST', '/api/v1/student-affairs/clubs/robotics/archive-preview'):
          return ok({
            'preview_token': 'preview-1',
            'events': [
              {'title': 'Lab Day', 'starts_at': '2026-12-15T10:00:00Z'},
            ],
            'interview_days': [
              {'day': '2026-12-16'},
            ],
            'affected_students': ['Student Example'],
          });
        case ('POST', '/api/v1/student-affairs/clubs/robotics/archive'):
          expect(jsonDecode(call.body!), {
            'reason': 'Room maintenance',
            'preview_token': 'preview-1',
          });
          archived = true;
          return ok({'is_active': false});
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });

    await launch(tester, const ClubLifecycleScreen(), transport);
    await tester.tap(find.byTooltip('Manage Robotics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive club'));
    await tester.pumpAndSettle();
    expect(
      find.text('1 future events and 1 interview days will be cancelled.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Affected students: Student Example'),
      findsOneWidget,
    );

    await tester.tap(find.text('Confirm archive'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a reason.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Room maintenance');
    await tester.tap(find.text('Confirm archive'));
    await tester.pumpAndSettle();
    expect(archived, isTrue);
    expect(transport.calls.last.uri.path, '/api/v1/student-affairs/clubs');
  });

  testWidgets('lifecycle filtering and search show useful empty states', (
    tester,
  ) async {
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(_affairsProfile);
        case ('GET', '/api/v1/auth/student-affairs'):
          return ok({'account_type': 'student_affairs'});
        case ('GET', '/api/v1/student-affairs/clubs'):
          return ok({
            'clubs': [
              _club(id: 'robotics', name: 'Robotics', active: true),
              _club(id: 'arts', name: 'Arts', active: false),
            ],
          });
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });

    await launch(tester, const ClubLifecycleScreen(), transport);
    await tester.tap(find.text('Archived'));
    await tester.pumpAndSettle();
    expect(find.text('Arts'), findsOneWidget);
    expect(find.text('Robotics'), findsNothing);
    await tester.enterText(find.byType(TextField), 'missing');
    await tester.pumpAndSettle();
    expect(find.text('No clubs match your search.'), findsOneWidget);
  });
}
