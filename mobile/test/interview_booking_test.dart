import 'dart:convert';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/clubs/presentation/interview_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';

void main() {
  testWidgets('editing a day preserves its two availability periods', (
    tester,
  ) async {
    const day = '2031-02-02';
    const path = '/api/v1/club-admin/clubs/$clubId/interview-days';
    const periods = [
      {'start_minute': 540, 'end_minute': 600},
      {'start_minute': 660, 'end_minute': 720},
    ];
    final existing = {
      'id': 'day-1',
      'day': day,
      'capacity': 8,
      'selected': 2,
      'duration_minutes': 20,
      'break_minutes': 5,
      'periods': periods,
      'cancelled': false,
    };
    var saved = false;
    final transport = FakeApiTransport((request) {
      switch ((request.method, request.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', path):
          return ok({
            'days': [existing],
          });
        case ('GET', '/api/v1/club-admin/clubs/$clubId/applications'):
          return ok({'applications': [], 'has_more': false});
        case ('PUT', '$path/by-date/$day'):
          expect(jsonDecode(request.body!), {
            'capacity': 8,
            'duration_minutes': 20,
            'break_minutes': 5,
            'periods': periods,
          });
          saved = true;
          return ok(existing);
        default:
          fail(
            'Unexpected interview call ${request.method} ${request.uri.path}',
          );
      }
    });
    final session = StudentSession(
      api: CampusApi(transport: transport),
      store: MemoryTokenStore()..token = 'interview-token',
    );
    addTearDown(session.dispose);
    await session.restore();
    await tester.pumpWidget(
      StudentSessionScope(
        session: session,
        child: MaterialApp(
          home: AdminInterviewDaysScreen(
            ManagedClub(id: clubId, name: 'Robotics Club'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Interview day actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit availability'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Starts'), findsWidgets);
    final save = find.text('Save availability changes');
    await tester.scrollUntilVisible(
      save,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    expect(
      find.text('Maximum from these periods: 4 appointments'),
      findsOneWidget,
    );
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved, isTrue);
  });

  testWidgets('student selects a day and sees a time only after publication', (
    tester,
  ) async {
    const date = '2031-02-02';
    const path = '/api/v1/me/applications/application-1/interview';
    final application = MembershipApplication.fromJson({
      'id': 'application-1',
      'club_id': clubId,
      'club_name': 'Robotics Club',
      'applicant_name': 'Student',
      'status': 'interview_required',
      'submitted_at': '2030-12-20T10:00:00Z',
    });
    var selected = false;
    var published = false;
    final transport = FakeApiTransport((request) {
      expect(request.headers['Authorization'], 'Bearer interview-token');
      switch ((request.method, request.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', path):
          return ok({
            'club_name': 'Robotics Club',
            'application_status': 'interview_required',
            'days': [
              {
                'id': 'day-1',
                'day': date,
                'seats_available': selected ? 1 : 2,
                'can_select': true,
              },
            ],
            'booking': selected
                ? {
                    'day_id': 'day-1',
                    'day': date,
                    'status': published ? 'confirmed' : 'unscheduled',
                    'starts_at': published ? '${date}T09:00:00Z' : null,
                    'ends_at': published ? '${date}T09:20:00Z' : null,
                  }
                : null,
          });
        case ('PUT', path):
          expect(jsonDecode(request.body!), {'day_id': 'day-1'});
          selected = true;
          return ok({'status': 'unscheduled'});
        default:
          fail(
            'Unexpected interview call ${request.method} ${request.uri.path}',
          );
      }
    });
    final session = StudentSession(
      api: CampusApi(transport: transport),
      store: MemoryTokenStore()..token = 'interview-token',
    );
    await session.restore();
    await tester.pumpWidget(
      StudentSessionScope(
        session: session,
        child: MaterialApp(home: StudentInterviewScreen(application)),
      ),
    );
    await tester.pumpAndSettle();
    final labels = MaterialLocalizations.of(
      tester.element(find.byType(StudentInterviewScreen)),
    );
    final displayDate = labels.formatFullDate(DateTime.parse(date));
    final choose = find.text('Choose Interview Day');
    await tester.ensureVisible(choose);
    await tester.pumpAndSettle();
    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect(find.text('Selected day · $displayDate'), findsOneWidget);
    expect(find.text('Appointment time · Not assigned yet'), findsOneWidget);

    published = true;
    await tester.tap(find.byTooltip('Refresh interviews'));
    await tester.pumpAndSettle();
    expect(find.text('Confirmed'), findsWidgets);
    expect(
      find.textContaining(
        labels.formatTimeOfDay(
          TimeOfDay.fromDateTime(DateTime.parse('${date}T09:00:00Z').toLocal()),
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Withdraw day selection'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });
}
