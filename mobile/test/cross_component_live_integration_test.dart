import 'dart:io';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/portal_role.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/events/presentation/my_events_screen.dart';
import 'package:campusconnect/features/events/presentation/student_event_details_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _liveBackendUrl = String.fromEnvironment(
  'CAMPUSCONNECT_LIVE_BACKEND_URL',
);
const _bridgeHost = String.fromEnvironment(
  'CAMPUSCONNECT_LIVE_BRIDGE_HOST',
  defaultValue: '127.0.0.1',
);
const _bridgePort = int.fromEnvironment(
  'CAMPUSCONNECT_LIVE_BRIDGE_PORT',
  defaultValue: 8000,
);
const _affairsEmail = String.fromEnvironment('ACCEPTANCE_AFFAIRS_EMAIL');
const _affairsPassword = String.fromEnvironment('ACCEPTANCE_AFFAIRS_PASSWORD');

class _DirectIoHttpOverrides extends HttpOverrides {}

/// Bridges the emulator host guard (`10.0.2.2`) to localhost in headless CI.
class _LocalBridgeTransport implements ApiTransport {
  _LocalBridgeTransport(this._inner);

  final IoApiTransport _inner;

  @override
  Future<ApiReply> send(
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
  }) {
    final target = uri.host == '10.0.2.2'
        ? uri.replace(host: _bridgeHost, port: _bridgePort)
        : uri;
    return _inner.send(method, target, headers: headers, body: body);
  }
}

class _InMemorySessionStore implements TokenStore, PortalPreferenceStore {
  String? _token;
  String? _portal;

  @override
  Future<String?> read() async => _token;

  @override
  Future<String?> readPortal() async => _portal;

  @override
  Future<void> write(String token) async {
    _token = token;
  }

  @override
  Future<void> writePortal(String portal) async {
    _portal = portal;
  }

  @override
  Future<void> clear() async {
    _token = null;
    _portal = null;
  }
}

CampusApi _liveApi() => CampusApi(
  transport: _LocalBridgeTransport(IoApiTransport()),
  baseUri: Uri.parse(_liveBackendUrl),
);

Future<({String email, String password, StudentSession session})>
_registerStudentSession(CampusApi api, String label) async {
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final email = 'live-$label-$stamp@example.edu';
  final password = 'LiveCross#$stamp!';
  final store = _InMemorySessionStore();
  final session = StudentSession(api: api, store: store);
  await session.registerAndSignIn(
    fullName: 'Live $label',
    email: email,
    universityId: 'LIVE-${label.toUpperCase()}-$stamp',
    password: password,
    confirmPassword: password,
  );
  return (email: email, password: password, session: session);
}

void main() {
  test('live Flutter CampusApi and StudentSession execute all 5 workflows '
      'against FastAPI and PostgreSQL', () async {
    expect(_affairsEmail, isNotEmpty, reason: 'Set ACCEPTANCE_AFFAIRS_EMAIL.');
    expect(
      _affairsPassword,
      isNotEmpty,
      reason: 'Set ACCEPTANCE_AFFAIRS_PASSWORD.',
    );

    await HttpOverrides.runWithHttpOverrides(() async {
      final api = _liveApi();

      // 1. Registration, authentication, profile catalog, password update, logout.
      final creator = await _registerStudentSession(api, 'creator');
      final studentB = await _registerStudentSession(api, 'student-b');
      final studentC = await _registerStudentSession(api, 'student-c');
      final studentD = await _registerStudentSession(api, 'student-d');
      addTearDown(() {
        creator.session.dispose();
        studentB.session.dispose();
        studentC.session.dispose();
        studentD.session.dispose();
      });

      await expectLater(
        api.register(
          fullName: 'Duplicate User',
          email: creator.email,
          universityId: 'DUP-${DateTime.now().microsecondsSinceEpoch}',
          password: creator.password,
          confirmPassword: creator.password,
        ),
        throwsA(
          isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 409),
        ),
      );

      final catalog = await creator.session.authenticated(api.academicCatalog);
      expect(catalog['faculties'], isA<Map<String, dynamic>>());
      await creator.session.updateProfile({
        'full_name': 'Live Creator Updated',
        'faculty': 'Engineering',
        'department': 'Computer Engineering',
        'academic_year': 3,
      });
      expect(creator.session.profile?.department, 'Computer Engineering');

      final rotatedPassword = '${creator.password}Next';
      await creator.session.authenticated(
        (token) => api.changePassword(token, {
          'current_password': creator.password,
          'new_password': rotatedPassword,
          'confirm_password': rotatedPassword,
        }),
      );
      await creator.session.logout();
      expect(creator.session.signedIn, isFalse);
      await creator.session.signIn(creator.email, rotatedPassword);
      expect(creator.session.signedIn, isTrue);

      // Student cannot sign into Student Affairs portal.
      final wrongPortalSession = StudentSession(
        api: api,
        store: _InMemorySessionStore(),
      );
      addTearDown(wrongPortalSession.dispose);
      await expectLater(
        wrongPortalSession.signIn(
          studentB.email,
          studentB.password,
          portal: PortalRole.studentAffairs,
        ),
        throwsA(
          isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 403),
        ),
      );

      // Provisioned Student Affairs sign-in.
      final affairsSession = StudentSession(
        api: api,
        store: _InMemorySessionStore(),
      );
      addTearDown(affairsSession.dispose);
      await affairsSession.signIn(
        _affairsEmail,
        _affairsPassword,
        portal: PortalRole.studentAffairs,
      );
      expect(affairsSession.portal, PortalRole.studentAffairs);

      // 2. Club creation and Student Affairs approval.
      final clubName = 'Live E2E Hub ${DateTime.now().microsecondsSinceEpoch}';
      await creator.session.authenticated(
        (token) => api.saveClubRequest(token, {
          'name': clubName,
          'description': 'End-to-end live integration test club',
          'category': 'Tech',
        }),
      );
      final pendingClubs = await affairsSession.authenticated(
        (token) => api.clubRequests(token, review: true, page: 1),
      );
      final request = pendingClubs.requests.singleWhere(
        (item) => item.name == clubName && item.pending,
      );
      final similar = await affairsSession.authenticated(
        (token) => api.similarClubs(token, request.id),
      );
      expect(similar, isA<List<CampusClub>>());
      await affairsSession.authenticated(
        (token) => api.decideClubRequest(token, request.id, 'approve'),
      );

      await creator.session.switchStudentMode(PortalRole.clubAdmin);
      expect(creator.session.portal, PortalRole.clubAdmin);
      final managedClub = creator.session.managedClubs.singleWhere(
        (club) => club.name == clubName,
      );
      await creator.session.authenticated(
        (token) => api.updateManagedClub(token, managedClub.id, {
          'description': 'Updated through live Flutter CampusApi',
          'category': 'Tech',
        }),
      );

      // 3. Event creation, submission, Student Affairs approval & reservation.
      final draft = await creator.session.authenticated(
        (token) => api.createDraftEvent(
          token: token,
          clubId: managedClub.id,
          title: 'Live 1-Seat Workshop',
          description: 'Live Flutter to PostgreSQL workshop',
          venue: 'Main Lab',
          startsAt: DateTime.now().toUtc().add(const Duration(days: 6)),
          seatCapacity: 1,
        ),
      );
      final submitted = await creator.session.authenticated(
        (token) => api.submitDraftEvent(token, managedClub.id, draft.id),
      );
      expect(submitted.approvalStatus, 'pending');

      final pendingEvents = await affairsSession.authenticated(
        (token) => api.pendingEventReviews(token),
      );
      expect(pendingEvents.events.map((e) => e.id), contains(draft.id));
      final approved = await affairsSession.authenticated(
        (token) => api.reviewEvent(token, draft.id, decision: 'approve'),
      );
      expect(approved.isPublished, isTrue);

      final discovered = await studentB.session.authenticated(
        (token) => api.clubs(token, search: clubName, category: 'Tech'),
      );
      expect(discovered.clubs.single.id, managedClub.id);
      final details = await studentB.session.authenticated(
        (token) => api.clubDetails(token, managedClub.id),
      );
      expect(details.events.single.id, draft.id);

      // 4. Waiting-list promotion (chained positions).
      final resB = await studentB.session.authenticated(
        (token) => api.reserveEvent(token, draft.id),
      );
      final resC = await studentC.session.authenticated(
        (token) => api.reserveEvent(token, draft.id),
      );
      final resD = await studentD.session.authenticated(
        (token) => api.reserveEvent(token, draft.id),
      );
      expect(resB.status, ReservationStatus.confirmed);
      expect(resC.status, ReservationStatus.waitlisted);
      expect(resC.waitlistPosition, 1);
      expect(resD.status, ReservationStatus.waitlisted);
      expect(resD.waitlistPosition, 2);

      await studentB.session.authenticated(
        (token) => api.cancelReservation(token, draft.id),
      );
      final cAfter = (await studentC.session.authenticated(api.myReservations))
          .singleWhere((item) => item.event.id == draft.id);
      final dAfter = (await studentD.session.authenticated(api.myReservations))
          .singleWhere((item) => item.event.id == draft.id);
      expect(cAfter.status, ReservationStatus.confirmed);
      expect(cAfter.waitlistPosition, isNull);
      expect(dAfter.status, ReservationStatus.waitlisted);
      expect(dAfter.waitlistPosition, 1);

      // 5. Membership application and interview scheduling lifecycle.
      await studentB.session.authenticated(
        (token) => api.applyToClub(token, managedClub.id),
      );
      final clubApps = await creator.session.authenticated(
        (token) => api.applications(token, clubId: managedClub.id, page: 1),
      );
      final bApp = clubApps.items.single;
      expect(bApp.status, 'pending');

      await creator.session.authenticated(
        (token) => api.reviewApplication(
          token,
          managedClub.id,
          bApp.id,
          'interview_required',
        ),
      );

      final dayDate = DateTime.now()
          .toUtc()
          .add(const Duration(days: 4))
          .toIso8601String()
          .substring(0, 10);
      final createdDay = await creator.session.authenticated(
        (token) => api.saveInterviewDay(token, managedClub.id, dayDate, {
          'capacity': 2,
          'duration_minutes': 20,
          'periods': [
            {'start_minute': 540, 'end_minute': 580},
          ],
        }),
      );
      final dayId = createdDay['id'] as String;

      final studentViewBefore = await studentB.session.authenticated(
        (token) => api.studentInterview(token, bApp.id),
      );
      expect(
        (studentViewBefore['days'] as List).map((d) => (d as JsonObject)['id']),
        contains(dayId),
      );
      final availableDay = (studentViewBefore['days'] as List)
          .cast<JsonObject>()
          .singleWhere((day) => day['id'] == dayId);
      final selectedSlot = (availableDay['slots'] as List)
          .cast<JsonObject>()
          .singleWhere((slot) => slot['status'] == 'available');
      await studentB.session.authenticated(
        (token) => api.bookInterviewSlot(
          token,
          bApp.id,
          dayId,
          selectedSlot['starts_at'] as String,
        ),
      );

      final schedule = await creator.session.authenticated(
        (token) => api.interviewSchedule(token, managedClub.id, dayId),
      );
      final slot = (schedule['slots'] as List).single as JsonObject;
      expect(slot['status'], 'confirmed');
      expect(
        DateTime.parse(
          slot['starts_at'] as String,
        ).isAtSameMomentAs(DateTime.parse(selectedSlot['starts_at'] as String)),
        isTrue,
      );
      final appts = await studentB.session.authenticated(
        api.interviewAppointments,
      );
      final booked = (appts['appointments'] as List).single as JsonObject;
      expect(booked['status'], 'confirmed');
      final notices = await studentB.session.authenticated(
        api.interviewNotices,
      );
      expect((notices['notices'] as List), isNotEmpty);

      // Cancel interview appointment with preview snapshot and reason.
      final target = <String, dynamic>{
        'scope': 'appointment',
        'selection_id': slot['selection_id'],
      };
      final preview = await creator.session.authenticated(
        (token) => api.previewInterviewCancellation(
          token,
          managedClub.id,
          dayId,
          target,
        ),
      );
      await creator.session.authenticated(
        (token) => api.cancelInterview(
          token,
          managedClub.id,
          dayId,
          target,
          preview['preview_token'] as String,
          'Live E2E reschedule',
        ),
      );
      final apptsAfterCancel = await studentB.session.authenticated(
        api.interviewAppointments,
      );
      final cancelled =
          (apptsAfterCancel['appointments'] as List).single as JsonObject;
      expect(cancelled['status'], 'cancelled');
      expect(cancelled['cancellation_reason'], 'Live E2E reschedule');
    }, _DirectIoHttpOverrides());
  }, skip: _liveBackendUrl.isEmpty);

  testWidgets(
    'live MyEventsScreen and StudentEventDetailsScreen display real promoted '
    'reservation from FastAPI + PostgreSQL',
    (tester) async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final api = _liveApi();
        late StudentSession affairsSession;
        late StudentSession creatorSession;
        late StudentSession studentASession;
        late StudentSession studentBSession;
        late String eventTitle;
        late DateTime eventStartsAt;

        await tester.runAsync(() async {
          affairsSession = StudentSession(
            api: api,
            store: _InMemorySessionStore(),
          );
          await affairsSession.signIn(
            _affairsEmail,
            _affairsPassword,
            portal: PortalRole.studentAffairs,
          );
          creatorSession = (await _registerStudentSession(
            api,
            'ui-creator',
          )).session;
          studentASession = (await _registerStudentSession(
            api,
            'ui-a',
          )).session;
          studentBSession = (await _registerStudentSession(
            api,
            'ui-b',
          )).session;

          final stamp = DateTime.now().microsecondsSinceEpoch;
          final clubName = 'UI Live Club $stamp';
          await creatorSession.authenticated(
            (token) => api.saveClubRequest(token, {
              'name': clubName,
              'description': 'UI live widget test club',
              'category': 'Arts',
            }),
          );
          final queue = await affairsSession.authenticated(
            (token) => api.clubRequests(token, review: true, page: 1),
          );
          final req = queue.requests.singleWhere((r) => r.name == clubName);
          await affairsSession.authenticated(
            (token) => api.decideClubRequest(token, req.id, 'approve'),
          );
          final managed = await creatorSession.authenticated(api.managedClubs);
          final clubId = managed.singleWhere((c) => c.name == clubName).id;

          eventTitle = 'UI Live Promotion $stamp';
          eventStartsAt = DateTime.now().toUtc().add(const Duration(days: 8));
          final draft = await creatorSession.authenticated(
            (token) => api.createDraftEvent(
              token: token,
              clubId: clubId,
              title: eventTitle,
              description: 'Live UI promotion verification',
              venue: 'Gallery 1',
              startsAt: eventStartsAt,
              seatCapacity: 1,
            ),
          );
          await creatorSession.authenticated(
            (token) => api.submitDraftEvent(token, clubId, draft.id),
          );
          await affairsSession.authenticated(
            (token) => api.reviewEvent(token, draft.id, decision: 'approve'),
          );

          await studentASession.authenticated(
            (token) => api.reserveEvent(token, draft.id),
          );
          await studentBSession.authenticated(
            (token) => api.reserveEvent(token, draft.id),
          );
          // Promote Student B before rendering Student B's MyEventsScreen.
          await studentASession.authenticated(
            (token) => api.cancelReservation(token, draft.id),
          );
          final reservations = await studentBSession.authenticated(
            api.myReservations,
          );
          expect(
            reservations
                .singleWhere((item) => item.event.title == eventTitle)
                .status,
            ReservationStatus.confirmed,
          );
        });

        addTearDown(() {
          affairsSession.dispose();
          creatorSession.dispose();
          studentASession.dispose();
          studentBSession.dispose();
        });

        await tester.pumpWidget(
          StudentSessionScope(
            session: studentBSession,
            child: const MaterialApp(home: MyEventsScreen()),
          ),
        );
        await tester.pump(const Duration(seconds: 13));
        await tester.pump();

        final refresh = tester
            .widgetList<IconButton>(find.byType(IconButton))
            .singleWhere((button) => button.tooltip == 'Refresh calendar');
        expect(refresh.onPressed, isNotNull);
        await tester.runAsync(() async {
          refresh.onPressed!.call();
          await Future<void>.delayed(const Duration(milliseconds: 500));
        });
        await tester.pump();

        final eventDate = eventStartsAt.toLocal();
        final today = DateTime.now();
        if (eventDate.year != today.year || eventDate.month != today.month) {
          await tester.tap(find.byTooltip('Next month'));
          await tester.pump();
        }
        final eventDateKey =
            'calendar-day-${eventDate.year.toString().padLeft(4, '0')}-'
            '${eventDate.month.toString().padLeft(2, '0')}-'
            '${eventDate.day.toString().padLeft(2, '0')}';
        final eventDateCell = find.byKey(ValueKey(eventDateKey));
        await tester.ensureVisible(eventDateCell);
        await tester.tap(eventDateCell);
        await tester.pump();
        final dateLabel = MaterialLocalizations.of(
          tester.element(find.byType(MyEventsScreen)),
        ).formatFullDate(eventDate);
        expect(find.text(dateLabel), findsOneWidget);

        expect(find.text(eventTitle), findsOneWidget);
        expect(find.textContaining('Confirmed'), findsOneWidget);

        await tester.tap(find.text(eventTitle));
        await tester.pump();
        await tester.pump(const Duration(seconds: 13));
        await tester.pump();
        final detailRefresh = tester
            .widgetList<IconButton>(find.byType(IconButton))
            .singleWhere((button) => button.tooltip == 'Refresh reservation');
        expect(detailRefresh.onPressed, isNotNull);
        await tester.runAsync(() async {
          detailRefresh.onPressed!.call();
          await Future<void>.delayed(const Duration(milliseconds: 500));
        });
        await tester.pump();
        expect(find.byType(StudentEventDetailsScreen), findsOneWidget);
        expect(find.text('Confirmed'), findsOneWidget);
        expect(find.text('Cancel reservation'), findsOneWidget);
      }, _DirectIoHttpOverrides());
    },
    skip: _liveBackendUrl.isEmpty,
  );
}
