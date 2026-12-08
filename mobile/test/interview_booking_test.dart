import 'dart:convert';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/clubs/presentation/interview_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';

void main() {
  testWidgets('student confirms a slot immediately and sees the booking', (
    tester,
  ) async {
    _phoneViewport(tester);
    const date = '2031-02-02';
    const path = '/api/v1/me/applications/application-1/interview';
    var booked = false;
    Map<String, dynamic> availability() => {
      'club_name': 'Robotics Club',
      'application_status': 'interview_required',
      'days': [
        {
          'id': 'day-1',
          'day': date,
          'seats_available': booked ? 1 : 2,
          'can_select': true,
          'slots': [
            {
              'starts_at': '${date}T10:00:00Z',
              'ends_at': '${date}T10:15:00Z',
              'available': !booked,
              'status': booked ? 'booked' : 'available',
            },
            {
              'starts_at': '${date}T10:20:00Z',
              'ends_at': '${date}T10:35:00Z',
              'available': true,
              'status': 'available',
            },
          ],
        },
      ],
      'booking': booked
          ? {
              'day_id': 'day-1',
              'day': date,
              'status': 'confirmed',
              'starts_at': '${date}T10:00:00Z',
              'ends_at': '${date}T10:15:00Z',
            }
          : null,
    };

    final transport = FakeApiTransport((request) {
      switch ((request.method, request.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', path):
          return ok(availability());
        case ('PUT', path):
          expect(jsonDecode(request.body!), {
            'day_id': 'day-1',
            'starts_at': '${date}T10:00:00Z',
          });
          booked = true;
          return ok({'status': 'confirmed'});
        default:
          fail(
            'Unexpected interview call ${request.method} ${request.uri.path}',
          );
      }
    });
    final session = await _launch(
      tester,
      const StudentInterviewScreen.forApplication(
        applicationId: 'application-1',
        clubName: 'Robotics Club',
      ),
      transport,
    );

    expect(find.text('Available'), findsNWidgets(2));
    final bookButton = find.widgetWithText(FilledButton, 'Book').first;
    await tester.ensureVisible(bookButton);
    await tester.tap(bookButton);
    await tester.pumpAndSettle();
    expect(find.text('Selected'), findsOneWidget);
    expect(
      find.textContaining(_localTimeLabel(tester, '${date}T10:00:00Z')),
      findsWidgets,
    );
    await tester.tap(find.text('Confirm booking'));
    await tester.pumpAndSettle();

    expect(booked, isTrue);
    expect(find.text('Confirmed'), findsWidgets);
    expect(find.textContaining('your confirmed interview'), findsWidgets);
    expect(transport.calls.where((call) => call.method == 'PUT'), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();

    final restarted = await _launch(
      tester,
      const StudentInterviewScreen.forApplication(
        applicationId: 'application-1',
        clubName: 'Robotics Club',
      ),
      transport,
    );
    expect(find.text('Confirmed'), findsWidgets);
    expect(find.text('Booked'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
    restarted.dispose();
  });

  testWidgets(
    'slot conflict refreshes availability and keeps another slot bookable',
    (tester) async {
      _phoneViewport(tester);
      const date = '2031-02-02';
      const path = '/api/v1/me/applications/application-2/interview';
      var raced = false;
      final transport = FakeApiTransport((request) {
        switch ((request.method, request.uri.path)) {
          case ('GET', '/api/v1/auth/me'):
            return ok(profileJson);
          case ('GET', path):
            return ok({
              'club_name': 'Robotics Club',
              'application_status': 'interview_required',
              'booking': null,
              'days': [
                {
                  'id': 'day-1',
                  'day': date,
                  'seats_available': raced ? 1 : 2,
                  'can_select': true,
                  'slots': [
                    {
                      'starts_at': '${date}T10:00:00Z',
                      'ends_at': '${date}T10:15:00Z',
                      'available': !raced,
                      'status': raced ? 'booked' : 'available',
                    },
                    {
                      'starts_at': '${date}T10:20:00Z',
                      'ends_at': '${date}T10:35:00Z',
                      'available': true,
                      'status': 'available',
                    },
                  ],
                },
              ],
            });
          case ('PUT', path):
            raced = true;
            return const ApiReply(
              409,
              '{"detail":"That interview slot was just booked by another student. Refresh availability."}',
            );
          default:
            fail(
              'Unexpected interview call ${request.method} ${request.uri.path}',
            );
        }
      });
      final session = await _launch(
        tester,
        const StudentInterviewScreen.forApplication(
          applicationId: 'application-2',
          clubName: 'Robotics Club',
        ),
        transport,
      );

      final bookButton = find.widgetWithText(FilledButton, 'Book').first;
      await tester.ensureVisible(bookButton);
      await tester.tap(bookButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('just booked by another student'),
        findsOneWidget,
      );
      expect(find.text('Booked'), findsNWidgets(2));
      expect(find.text('Available'), findsOneWidget);
      expect(
        transport.calls.where(
          (call) => call.method == 'GET' && call.uri.path == path,
        ),
        hasLength(2),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets(
    'admin schedule shows counts and chronological history; applicants stay compact',
    (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dayDate = DateTime.now().toUtc().add(const Duration(days: 4));
      final date =
          '${dayDate.year.toString().padLeft(4, '0')}-${dayDate.month.toString().padLeft(2, '0')}-${dayDate.day.toString().padLeft(2, '0')}';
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
                  'day': date,
                  'selected': 1,
                  'capacity': 3,
                  'available': 2,
                  'duration_minutes': 15,
                  'break_minutes': 5,
                  'periods': [],
                  'cancelled': false,
                },
              ],
            });
          case ('GET', schedule):
            return ok({
              'cancelled': false,
              'periods': [],
              'cancellations': [],
              'slots': [
                {
                  'selection_id': 'first',
                  'applicant_name': 'First Student',
                  'status': 'confirmed',
                  'starts_at': '${date}T10:00:00Z',
                  'ends_at': '${date}T10:15:00Z',
                },
              ],
            });
          case ('GET', applications):
            return ok({
              'applications': [
                {
                  'id': 'application-1',
                  'club_id': clubId,
                  'club_name': 'Robotics Club',
                  'applicant_name': 'First Student',
                  'status': 'interview_required',
                  'submitted_at': '2030-01-01T10:00:00Z',
                  'interview_booking': {
                    'day_id': 'day-1',
                    'day': date,
                    'status': 'confirmed',
                    'starts_at': '${date}T10:00:00Z',
                    'ends_at': '${date}T10:15:00Z',
                  },
                },
              ],
              'has_more': false,
            });
          default:
            fail(
              'Unexpected admin interview call ${call.method} ${call.uri.path}',
            );
        }
      });
      final session = await _launch(
        tester,
        const AdminInterviewDaysScreen(
          ManagedClub(id: clubId, name: 'Robotics Club'),
        ),
        transport,
      );

      expect(find.text('First Student'), findsOneWidget);
      expect(find.text('Total slots'), findsOneWidget);
      expect(find.text('Booked'), findsOneWidget);
      expect(find.text('Available'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      await tester.tap(find.text('Applicants'));
      await tester.pumpAndSettle();
      expect(find.text('First Student'), findsOneWidget);
      expect(find.text('Interview Required'), findsOneWidget);
      expect(
        find.textContaining(_localTimeLabel(tester, '${date}T10:00:00Z')),
        findsWidgets,
      );
      expect(find.text('Load more applicants'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );

  testWidgets(
    'admin publishes one availability window with generated capacity and slots',
    (tester) async {
      _phoneViewport(tester);
      const days = '/api/v1/club-admin/clubs/$clubId/interview-days';
      String? savedDate;
      JsonObject? savedSetup;
      final localDate = DateTime.now();
      final localStart = DateTime(
        localDate.year,
        localDate.month,
        localDate.day,
        9,
      );
      final localEnd = DateTime(
        localDate.year,
        localDate.month,
        localDate.day,
        11,
      );
      final utcStart = localStart.toUtc();
      final utcEnd = localEnd.toUtc();
      final utcDay = DateTime.utc(utcStart.year, utcStart.month, utcStart.day);
      final expectedStartMinute = utcStart.difference(utcDay).inMinutes;
      final expectedEndMinute = utcEnd.difference(utcDay).inMinutes;
      JsonObject dayData(String date) => {
        'id': 'new-day',
        'day': date,
        'capacity': 6,
        'selected': 0,
        'available': 6,
        'duration_minutes': 15,
        'break_minutes': 5,
        'periods': [
          {
            'start_minute': expectedStartMinute,
            'end_minute': expectedEndMinute,
          },
        ],
        'cancelled': false,
        'display_starts_at': utcStart.toIso8601String(),
      };
      final transport = FakeApiTransport((call) {
        switch ((call.method, call.uri.path)) {
          case ('GET', '/api/v1/auth/me'):
            return ok(profileJson);
          case ('GET', days):
            return ok({
              'days': savedDate == null ? [] : [dayData(savedDate!)],
            });
          case ('PUT', final path) when path.startsWith('$days/by-date/'):
            savedDate = path.substring('$days/by-date/'.length);
            savedSetup = jsonDecode(call.body!) as JsonObject;
            return ok(dayData(savedDate!));
          case ('GET', '$days/new-day/schedule'):
            return ok({'periods': [], 'cancellations': [], 'slots': []});
          default:
            fail('Unexpected request: ${call.method} ${call.uri.path}');
        }
      });
      final session = await _launch(
        tester,
        const AdminInterviewDaysScreen(
          ManagedClub(id: clubId, name: 'Robotics Club'),
        ),
        transport,
      );

      await tester.tap(find.text('Add interview day'));
      await tester.pumpAndSettle();
      expect(find.text('Choose interview date'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.calendar_today_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Start time'), findsOneWidget);
      expect(find.textContaining('End time'), findsOneWidget);
      expect(find.text('Set availability hours'), findsNothing);
      expect(find.text('Remove period'), findsNothing);

      await tester.tap(find.byType(DropdownButtonFormField<int>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('15 minutes').last);
      await tester.pumpAndSettle();
      expect(find.text('Capacity · 6 applicants'), findsOneWidget);
      expect(find.textContaining('9:00 AM – 9:15 AM'), findsOneWidget);
      expect(find.textContaining('10:40 AM – 10:55 AM'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Create and publish availability'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Create and publish availability'));
      await tester.pumpAndSettle();

      expect(savedDate, isNotNull);
      expect(savedSetup, {
        'start_minute': expectedStartMinute,
        'end_minute': expectedEndMinute,
        'duration_minutes': 15,
        'break_minutes': 5,
      });
      expect(find.text('Total slots'), findsOneWidget);
      expect(find.text('6'), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox.shrink());
      session.dispose();
    },
  );
}

void _phoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

String _localTimeLabel(WidgetTester tester, String raw) {
  final context = tester.element(find.byType(Scaffold).first);
  final local = DateTime.parse(raw).toLocal();
  return MaterialLocalizations.of(context)
      .formatTimeOfDay(TimeOfDay.fromDateTime(local));
}

Future<StudentSession> _launch(
  WidgetTester tester,
  Widget home,
  FakeApiTransport transport,
) async {
  final session = StudentSession(
    api: CampusApi(transport: transport),
    store: MemoryTokenStore()..token = 'interview-token',
  );
  await session.restore();
  await tester.pumpWidget(
    StudentSessionScope(
      session: session,
      child: MaterialApp(home: home),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}
