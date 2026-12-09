import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';
import 'event_workflow_test.dart' show eventId;

const secondEventId = '44444444-4444-4444-8444-444444444444';

Future<void> scrollCalendarTo(WidgetTester tester, Finder target) async {
  final currentList = find.byType(ListView).last;
  final scrollable = find
      .descendant(
        of: currentList,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      )
      .first;
  await tester.scrollUntilVisible(target, 160, scrollable: scrollable);
}

void main() {
  testWidgets(
    'club RSVP appears on calendar and can be cancelled from details',
    (tester) async {
      final eventDay = DateTime.now().add(const Duration(days: 3));
      final eventStart = DateTime(
        eventDay.year,
        eventDay.month,
        eventDay.day,
        11,
      );
      final event = {
        'id': eventId,
        'club_id': clubId,
        'title': 'Robotics Workshop',
        'description': 'Build a robot',
        'venue': 'Engineering Hall',
        'starts_at': eventStart.toUtc().toIso8601String(),
        'ends_at': null,
        'seat_capacity': 1,
      };
      var reserved = false;
      var promoted = false;
      final booking = {
        'event_id': eventId,
        'status': 'waitlisted',
        'waitlist_position': 2,
        'event': event,
      };
      final transport = FakeApiTransport((call) {
        expect(call.headers['Authorization'], 'Bearer student-test-token');
        switch ((call.method, call.uri.path)) {
          case ('GET', '/api/v1/auth/me'):
            return ok(profileJson);
          case ('GET', '/api/v1/clubs'):
            return ok({
              'clubs': [clubJson],
              'page': 1,
              'page_size': 20,
              'total': 1,
            });
          case ('GET', '/api/v1/clubs/$clubId'):
            return ok({
              'club': clubJson,
              'events': [event],
              'total': 1,
            });
          case ('GET', '/api/v1/me/applications'):
            return ok({'applications': [], 'has_more': false});
          case ('GET', '/api/v1/me/reservations'):
            return ok({
              'reservations': [
                if (reserved)
                  if (promoted)
                    {
                      ...booking,
                      'status': 'confirmed',
                      'waitlist_position': null,
                    }
                  else
                    booking,
              ],
            });
          case ('GET', '/api/v1/me/interview-appointments'):
            return ok({'appointments': []});
          case ('POST', '/api/v1/events/$eventId/reservations'):
            expect(call.body, isNull);
            reserved = true;
            return ok(booking, 201);
          case ('DELETE', '/api/v1/events/$eventId/reservations'):
            expect(call.body, isNull);
            reserved = false;
            return const ApiReply(204, '');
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
      await tester.tap(find.byKey(const ValueKey('club-$clubId')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('event-$eventId')),
        120,
      );
      final clubEvent = find.byKey(const ValueKey('event-$eventId')).last;
      await tester.ensureVisible(clubEvent);
      await tester.pumpAndSettle();
      await tester.tap(clubEvent);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reserve a place'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Waitlisted · position 2'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open-calendar')));
      await tester.pumpAndSettle();
      final requestPaths = transport.calls
          .map((call) => call.uri.path)
          .toList();
      expect(requestPaths, contains('/api/v1/me/reservations'));
      expect(find.textContaining('Event reservations:'), findsNothing);
      expect(find.textContaining('Interview appointments:'), findsNothing);
      final dateKey =
          '${eventStart.year.toString().padLeft(4, '0')}-'
          '${eventStart.month.toString().padLeft(2, '0')}-'
          '${eventStart.day.toString().padLeft(2, '0')}';
      await tester.tap(find.byKey(ValueKey('calendar-day-$dateKey')));
      await tester.pumpAndSettle();
      final calendarContext = tester.element(find.text('My Events Calendar'));
      final dateLabel = MaterialLocalizations.of(calendarContext)
          .formatFullDate(eventStart);
      await scrollCalendarTo(tester, find.text(dateLabel));
      expect(find.text(dateLabel), findsOneWidget);
      await scrollCalendarTo(
        tester,
        find.textContaining('Waitlisted · position 2'),
      );
      expect(find.textContaining('Waitlisted · position 2'), findsOneWidget);

      promoted = true;
      await tester.tap(find.byTooltip('Refresh calendar'));
      await tester.pumpAndSettle();
      await scrollCalendarTo(tester, find.text('Robotics Workshop'));
      expect(find.textContaining('Confirmed'), findsOneWidget);
      await tester.tap(find.text('Robotics Workshop'));
      await tester.pumpAndSettle();
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Build a robot'), findsOneWidget);
      await tester.tap(find.text('Cancel reservation'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel reservation').last);
      await tester.pumpAndSettle();
      expect(find.text('Reserve a place'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await scrollCalendarTo(
        tester,
        find.text('No events or interviews on this day.'),
      );
      expect(find.text('No events or interviews on this day.'), findsOneWidget);
    },
  );

  testWidgets('monthly calendar combines event reservations and interviews', (
    tester,
  ) async {
    final eventDay = DateTime.now().add(const Duration(days: 4));
    final eventStart = DateTime(
      eventDay.year,
      eventDay.month,
      eventDay.day,
      11,
    );
    final interviewStart = eventStart.add(const Duration(hours: 2));
    final event = {
      'id': eventId,
      'club_id': clubId,
      'title': 'Robotics Workshop',
      'description': 'Build a robot',
      'venue': 'Engineering Hall',
      'starts_at': eventStart.toUtc().toIso8601String(),
      'ends_at': null,
      'seat_capacity': 20,
    };
    const applicationId = 'application-calendar';
    final interview = {
      'id': 'selection-calendar',
      'application_id': applicationId,
      'club_name': 'Robotics Club',
      'status': 'confirmed',
      'day':
          '${eventDay.year.toString().padLeft(4, '0')}-'
          '${eventDay.month.toString().padLeft(2, '0')}-'
          '${eventDay.day.toString().padLeft(2, '0')}',
      'display_starts_at': eventStart.toUtc().toIso8601String(),
      'starts_at': interviewStart.toUtc().toIso8601String(),
      'ends_at': interviewStart
          .add(const Duration(minutes: 20))
          .toUtc()
          .toIso8601String(),
      'cancellation_reason': null,
    };
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('GET', '/api/v1/clubs'):
          return ok({
            'clubs': [clubJson],
            'page': 1,
            'page_size': 20,
            'total': 1,
          });
        case ('GET', '/api/v1/clubs/$clubId'):
          return ok({
            'club': clubJson,
            'events': [event],
            'total': 1,
          });
        case ('GET', '/api/v1/me/applications'):
          return ok({'applications': [], 'has_more': false});
        case ('GET', '/api/v1/me/reservations'):
          return ok({
            'reservations': [
              {
                'event_id': eventId,
                'status': 'confirmed',
                'waitlist_position': null,
                'event': event,
              },
            ],
          });
        case ('GET', '/api/v1/me/interview-appointments'):
          return ok({
            'appointments': [interview],
          });
        case ('GET', '/api/v1/me/applications/$applicationId/interview'):
          return ok({
            'days': [],
            'booking': {
              'status': 'confirmed',
              'day': interview['day'],
              'starts_at': interview['starts_at'],
              'ends_at': interview['ends_at'],
            },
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
    await tester.tap(find.byKey(const ValueKey('open-calendar')));
    await tester.pumpAndSettle();

    final dateKey =
        '${eventDay.year.toString().padLeft(4, '0')}-'
        '${eventDay.month.toString().padLeft(2, '0')}-'
        '${eventDay.day.toString().padLeft(2, '0')}';
    await tester.tap(find.byKey(ValueKey('calendar-day-$dateKey')));
    await tester.pumpAndSettle();
    expect(
      transport.calls.map((call) => call.uri.path),
      contains('/api/v1/me/reservations'),
    );
    expect(find.textContaining('Event reservations:'), findsNothing);
    expect(find.textContaining('Interview appointments:'), findsNothing);
    await scrollCalendarTo(tester, find.text('Robotics Workshop'));
    expect(find.text('Robotics Workshop'), findsOneWidget);
    expect(find.text('Robotics Club'), findsOneWidget);
    expect(find.text('Events'), findsOneWidget);
    expect(find.text('Interviews'), findsOneWidget);

    final eventChipFinder = find.widgetWithText(FilterChip, 'Events');
    final selectedEventChip = tester.widget<FilterChip>(eventChipFinder);
    expect(selectedEventChip.selected, isTrue);
    expect(selectedEventChip.selectedColor, CampusColors.purple);
    expect(selectedEventChip.checkmarkColor, Colors.white);
    expect(selectedEventChip.showCheckmark, isTrue);
    await tester.tap(eventChipFinder);
    await tester.pumpAndSettle();
    final unselectedEventChip = tester.widget<FilterChip>(eventChipFinder);
    expect(unselectedEventChip.selected, isFalse);
    expect(unselectedEventChip.backgroundColor, Colors.white);
    expect(unselectedEventChip.side, BorderSide(color: CampusColors.line));
    expect(find.byKey(ValueKey('calendar-event-$eventId')), findsNothing);
    await tester.tap(eventChipFinder);
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('calendar-event-$eventId')), findsOneWidget);

    await scrollCalendarTo(
      tester,
      find.byKey(ValueKey('calendar-event-$eventId')),
    );
    await tester.tap(find.byKey(ValueKey('calendar-event-$eventId')));
    await tester.pumpAndSettle();
    expect(find.text('Build a robot'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await scrollCalendarTo(
      tester,
      find.byKey(ValueKey('calendar-interview-$applicationId')),
    );
    await tester.tap(find.byKey(ValueKey('calendar-interview-$applicationId')));
    await tester.pumpAndSettle();
    expect(find.text('Confirmed'), findsWidgets);
  });

  testWidgets(
    'dashboard_reservation_failure_shows_unavailable_and_retry_recovers',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final event = {
        'id': eventId,
        'club_id': clubId,
        'title': 'Recovered Robotics Workshop',
        'description': 'Build a robot',
        'venue': 'Engineering Hall',
        'starts_at': '2099-11-26T10:00:00Z',
        'ends_at': null,
        'seat_capacity': 1,
      };
      var failReservations = true;
      var reservationRequests = 0;
      final transport = FakeApiTransport((call) {
        expect(call.headers['Authorization'], 'Bearer student-test-token');
        switch ((call.method, call.uri.path)) {
          case ('GET', '/api/v1/auth/me'):
            return ok(profileJson);
          case ('GET', '/api/v1/clubs'):
            return ok({
              'clubs': [clubJson],
              'page': 1,
              'page_size': 20,
              'total': 1,
            });
          case ('GET', '/api/v1/clubs/$clubId'):
            return ok({
              'club': clubJson,
              'events': [event],
              'total': 1,
            });
          case ('GET', '/api/v1/me/reservations'):
            reservationRequests++;
            if (failReservations) {
              return ok({'detail': 'Reservations unavailable'}, 503);
            }
            return ok({
              'reservations': [
                {
                  'event_id': eventId,
                  'status': 'confirmed',
                  'waitlist_position': null,
                  'event': event,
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
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();

      String metric(String key) => tester
          .widget<Text>(
            find
                .descendant(
                  of: find.byKey(ValueKey(key)),
                  matching: find.byType(Text),
                )
                .first,
          )
          .data!;

      final error = find.text(
        'Could not load your reservations. Please retry.',
      );
      expect(reservationRequests, 1);
      expect(metric('home-metric-bookings'), '—');
      expect(metric('home-metric-clubs'), '1');
      expect(find.byType(CampusQuickAction), findsNothing);
      expect(error, findsOneWidget);
      expect(find.text('No upcoming reservations'), findsNothing);
      expect(find.byKey(ValueKey('home-event-$eventId')), findsOneWidget);
      final retry = find.widgetWithText(TextButton, 'Retry booking status');
      expect(retry, findsOneWidget);

      failReservations = false;
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(reservationRequests, 2);
      expect(metric('home-metric-bookings'), '1');
      expect(error, findsNothing);
      expect(retry, findsNothing);
      expect(find.text('Recovered Robotics Workshop'), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
    },
  );

  testWidgets(
    'a student with no bookings can discover public upcoming events',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final eventTime = DateTime.now().add(const Duration(days: 10));
      final event = {
        'id': eventId,
        'club_id': clubId,
        'title': 'Open Campus Robotics Demo',
        'description': 'Try the club robots.',
        'venue': 'Engineering Hall',
        'starts_at': eventTime.toUtc().toIso8601String(),
        'ends_at': null,
        'seat_capacity': 20,
      };
      final secondEvent = {
        ...event,
        'id': secondEventId,
        'title': 'Open Campus Workshop',
      };
      var reservationRequests = 0;
      final transport = FakeApiTransport((call) {
        switch ((call.method, call.uri.path)) {
          case ('GET', '/api/v1/auth/me'):
            return ok(profileJson);
          case ('GET', '/api/v1/clubs'):
            return ok({
              'clubs': [clubJson],
              'page': 1,
              'page_size': 20,
              'total': 1,
            });
          case ('GET', '/api/v1/clubs/$clubId'):
            return ok({
              'club': clubJson,
              'events': [event, secondEvent],
              'total': 2,
            });
          case ('GET', '/api/v1/me/reservations'):
            reservationRequests++;
            return ok({'reservations': []});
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
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();

      expect(reservationRequests, 1);
      expect(find.text('Open Campus Robotics Demo'), findsOneWidget);
      expect(find.byKey(ValueKey('home-event-$eventId')), findsOneWidget);
      expect(find.text('No upcoming events'), findsNothing);
      expect(find.text('No upcoming reservations'), findsNothing);
      expect(find.text('Confirmed'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is AssetImage &&
              (widget.image as AssetImage).assetName ==
                  'assets/images/gallery/robotics-prototype.jpg',
        ),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is AssetImage &&
              (widget.image as AssetImage).assetName ==
                  'assets/images/gallery/collaborative-workshop.jpg',
        ),
        findsOneWidget,
      );
    },
  );
}
