import 'dart:convert';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/clubs/presentation/interview_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';

Future<StudentSession> launch(
  WidgetTester tester,
  Widget screen,
  FakeApiTransport transport,
) async {
  final session = StudentSession(
    api: CampusApi(transport: transport),
    store: MemoryTokenStore()..token = 'lifecycle-token',
  );
  await session.restore();
  await tester.pumpWidget(
    StudentSessionScope(
      session: session,
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

void main() {
  testWidgets(
    'calendar notification opens current cancellation and reselection state',
    (tester) async {
      const message =
          'Robotics Club cancelled your interview selection: Campus closure';
      final transport = FakeApiTransport((call) {
        switch ((call.method, call.uri.path)) {
          case ('GET', '/api/v1/auth/me'):
            return ok(profileJson);
          case ('GET', '/api/v1/me/interview-appointments'):
            return ok({
              'appointments': [
                {
                  'application_id': 'app-1',
                  'club_name': 'Robotics Club',
                  'status': 'cancelled',
                  'day': '2031-02-02',
                  'starts_at': null,
                  'ends_at': null,
                  'cancellation_reason': 'Campus closure',
                },
              ],
            });
          case ('GET', '/api/v1/me/interview-notices'):
            return ok({
              'notices': [
                {
                  'application_id': 'app-1',
                  'club_name': 'Robotics Club',
                  'message': message,
                  'created_at': '2031-02-01T10:00:00Z',
                },
              ],
            });
          case ('GET', '/api/v1/me/applications/app-1/interview'):
            return ok({
              'days': [],
              'booking': {
                'status': 'cancelled',
                'day': '2031-02-02',
                'day_id': 'old',
                'cancellation_reason': 'Campus closure',
              },
            });
          default:
            fail('Unexpected call ${call.uri}');
        }
      });
      final session = await launch(
        tester,
        const InterviewAppointmentsScreen(),
        transport,
      );
      expect(find.textContaining('Campus closure'), findsOneWidget);
      await tester.tap(find.text('Interview notifications'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(message));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No published interview days are available'),
        findsOneWidget,
      );
      expect(find.textContaining('Campus closure'), findsOneWidget);
      expect(find.text('Confirmed interview'), findsNothing);
      expect(find.text('Withdraw day selection'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets('expired day prompts reselection and never displays No-show', (
    tester,
  ) async {
    const path = '/api/v1/me/applications/expired-app/interview';
    var selected = false;
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', path):
          return ok({
            'club_name': 'Robotics Club',
            'application_status': 'interview_required',
            'days': [
              {
                'id': 'new-day',
                'day': '2031-02-03',
                'seats_available': 1,
                'can_select': true,
              },
            ],
            'booking': selected
                ? {
                    'status': 'unscheduled',
                    'day': '2031-02-03',
                    'day_id': 'new-day',
                  }
                : {
                    'status': 'expired',
                    'day': '2031-02-02',
                    'day_id': 'old-day',
                  },
          });
        case ('PUT', path):
          expect(jsonDecode(call.body!), {'day_id': 'new-day'});
          selected = true;
          return ok({'status': 'unscheduled'});
        default:
          fail('Unexpected call ${call.uri}');
      }
    });
    final session = await launch(
      tester,
      const StudentInterviewScreen.forApplication(
        applicationId: 'expired-app',
        clubName: 'Robotics Club',
      ),
      transport,
    );
    expect(
      find.textContaining('ended without a published appointment'),
      findsOneWidget,
    );
    final chooseDay = find.text('Choose Interview Day');
    await tester.ensureVisible(chooseDay);
    await tester.pumpAndSettle();
    await tester.tap(chooseDay);
    await tester.pumpAndSettle();
    expect(find.text('Awaiting Schedule'), findsWidgets);
    expect(find.textContaining('No-show'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets('ended availability is explained and cannot be selected', (
    tester,
  ) async {
    const path = '/api/v1/me/applications/ended-app/interview';
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', path):
          return ok({
            'club_name': 'Robotics Club',
            'application_status': 'interview_required',
            'days': [
              {
                'id': 'ended-day',
                'day': '2031-02-03',
                'seats_available': 2,
                'can_select': false,
                'availability_message': "Today's interview availability has ended. Choose another day.",
              },
            ],
            'booking': null,
          });
        default:
          fail('Unexpected call ${call.uri}');
      }
    });
    final session = await launch(
      tester,
      const StudentInterviewScreen.forApplication(
        applicationId: 'ended-app',
        clubName: 'Robotics Club',
      ),
      transport,
    );
    expect(find.textContaining('availability has ended'), findsOneWidget);
    final choose = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Choose Interview Day'),
    );
    expect(choose.onPressed, isNull);
    expect(transport.calls.where((call) => call.method == 'PUT'), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets('admin tabs separate applicants, drafts and published slots', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final date = DateTime.now().toUtc().add(const Duration(days: 4));
    final dayDate =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    const days = '/api/v1/club-admin/clubs/$clubId/interview-days';
    const applications = '/api/v1/club-admin/clubs/$clubId/applications';
    const schedule = '$days/day-1/schedule';
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', days):
          return ok({
            'days': [
              {
                'id': 'day-1',
                'day': dayDate,
                'selected': 2,
                'capacity': 3,
                'duration_minutes': 10,
                'break_minutes': 5,
                'periods': [],
                'cancelled': false,
              },
            ],
          });
        case ('GET', applications):
          return ok({
            'applications': [
              {
                'id': 'awaiting-app',
                'club_id': clubId,
                'club_name': 'Robotics Club',
                'applicant_name': 'Awaiting Student',
                'status': 'interview_required',
                'submitted_at': '2030-01-01T10:00:00Z',
              },
              {
                'id': 'published-app',
                'club_id': clubId,
                'club_name': 'Robotics Club',
                'applicant_name': 'Published Student',
                'status': 'interview_required',
                'submitted_at': '2030-01-02T10:00:00Z',
                'interview_booking': {
                  'day_id': 'day-1',
                  'day': dayDate,
                  'status': 'confirmed',
                  'starts_at': '${dayDate}T10:15:00Z',
                  'ends_at': '${dayDate}T10:25:00Z',
                },
              },
            ],
            'has_more': false,
          });
        case ('GET', schedule):
          return ok({
            'cancelled': false,
            'periods': [],
            'cancellations': [],
            'applicants_requiring_interview': [],
            'applicants_without_day': [],
            'slots': [
              {
                'selection_id': 'draft-slot',
                'applicant_name': 'Draft Student',
                'status': 'proposed',
                'starts_at': '${dayDate}T10:00:00Z',
                'ends_at': '${dayDate}T10:10:00Z',
              },
              {
                'selection_id': 'published-slot',
                'applicant_name': 'Published Student',
                'status': 'confirmed',
                'starts_at': '${dayDate}T10:15:00Z',
                'ends_at': '${dayDate}T10:25:00Z',
              },
            ],
          });
        default:
          fail('Unexpected call ${call.uri}');
      }
    });
    final session = await launch(
      tester,
      const AdminInterviewDaysScreen(
        ManagedClub(id: clubId, name: 'Robotics Club'),
      ),
      transport,
    );
    expect(find.text('Awaiting Student'), findsOneWidget);
    expect(find.text('Published Student'), findsOneWidget);
    await tester.tap(find.text('Awaiting day · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Awaiting Student'), findsOneWidget);
    expect(find.text('Published Student'), findsNothing);

    await tester.tap(find.text('Schedule'));
    await tester.pumpAndSettle();
    expect(find.text('Draft Student'), findsOneWidget);
    expect(find.text('Published Student'), findsOneWidget);
    expect(find.textContaining('Break · 5 min'), findsOneWidget);
    await tester.tap(find.text('Drafts · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Draft Student'), findsOneWidget);
    expect(find.text('Published Student'), findsNothing);
    expect(find.textContaining('Publish schedule · 1'), findsOneWidget);

    await tester.tap(find.text('Published · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Published Student'), findsOneWidget);
    expect(find.text('Draft Student'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets(
    'admin previews cancellation, supplies a reason and records finished attendance',
    (tester) async {
      const days = '/api/v1/club-admin/clubs/$clubId/interview-days';
      const day = '$days/day-1';
      var cancelled = false;
      var attendance = 'confirmed';
      final transport = FakeApiTransport((call) {
        switch ((call.method, call.uri.path)) {
          case ('GET', '/api/v1/auth/me'):
            return ok(profileJson);
          case ('GET', days):
            return ok({
              'days': [
                {
                  'id': 'day-1',
                  'day': '2031-02-02',
                  'selected': 2,
                  'capacity': 2,
                  'duration_minutes': 20,
                  'break_minutes': 5,
                  'periods': [],
                },
              ],
            });
          case ('GET', '/api/v1/club-admin/clubs/$clubId/applications'):
            return ok({'applications': [], 'has_more': false});
          case ('GET', '$day/schedule'):
            return ok({
              'periods': [],
              'cancellations': [],
              'applicants_requiring_interview': [],
              'applicants_without_day': [],
              'slots': [
                {
                  'selection_id': 'first',
                  'applicant_name': 'First Student',
                  'status': cancelled ? 'cancelled' : 'confirmed',
                },
                {
                  'selection_id': 'finished',
                  'applicant_name': 'Finished Student',
                  'status': attendance,
                  'starts_at': '2020-02-02T09:00:00Z',
                  'ends_at': '2020-02-02T09:20:00Z',
                },
              ],
            });
          case ('POST', '$day/cancellation-preview'):
            expect(jsonDecode(call.body!), {
              'scope': 'appointment',
              'selection_id': 'first',
            });
            return ok({
              'preview_token': 'snapshot-token',
              'affected': [
                {'applicant_name': 'First Student', 'status': 'confirmed'},
              ],
            });
          case ('POST', '$day/cancel'):
            expect(jsonDecode(call.body!), {
              'target': {'scope': 'appointment', 'selection_id': 'first'},
              'preview_token': 'snapshot-token',
              'reason': 'Campus closure',
            });
            cancelled = true;
            return ok({'cancelled_count': 1});
          case ('PUT', '$day/appointments/finished/attendance'):
            expect(jsonDecode(call.body!), {'status': 'attended'});
            attendance = 'attended';
            return const ApiReply(204, '');
          default:
            fail('Unexpected call ${call.uri}');
        }
      });
      final session = await launch(
        tester,
        const AdminInterviewDaysScreen(
          ManagedClub(id: clubId, name: 'Robotics Club'),
        ),
        transport,
      );
      await tester.tap(find.text('Schedule'));
      await tester.pumpAndSettle();
      expect(find.text('Interview management'), findsOneWidget);
      expect(
        transport.calls.map((call) => call.uri.path),
        contains('$day/schedule'),
      );
      await tester.scrollUntilVisible(
        find.text('First Student'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      final firstApplicantActions = find.descendant(
        of: find.ancestor(
          of: find.text('First Student'),
          matching: find.byType(ListTile),
        ),
        matching: find.byTooltip('Appointment actions'),
      );
      await tester.ensureVisible(firstApplicantActions);
      await tester.pumpAndSettle();
      await tester.tap(firstApplicantActions);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel appointment'));
      await tester.pumpAndSettle();
      expect(find.text('1 affected students'), findsOneWidget);
      await tester.tap(find.text('Confirm cancellation'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a reason the affected students can see.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'Campus closure');
      await tester.tap(find.text('Confirm cancellation'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsWidgets);

      await tester.scrollUntilVisible(
        find.text('Finished Student'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      final finishedApplicantActions = find.descendant(
        of: find.ancestor(
          of: find.text('Finished Student'),
          matching: find.byType(ListTile),
        ),
        matching: find.byTooltip('Appointment actions'),
      );
      await tester.ensureVisible(finishedApplicantActions);
      await tester.pumpAndSettle();
      await tester.tap(finishedApplicantActions);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record attended'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Attended'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );
}
