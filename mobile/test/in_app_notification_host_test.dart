import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/shared/widgets/in_app_notification_host.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';

void main() {
  testWidgets('unread reservation notification opens calendar and is read', (
    tester,
  ) async {
    const id = 'notification-one';
    final calls = <RecordedCall>[];
    final transport = FakeApiTransport((call) {
      calls.add(call);
      if (call.uri.path == '/api/v1/auth/me') return ok(profileJson);
      if (call.uri.path == '/api/v1/me/notifications') {
        return ok({
          'notifications': [
            {
              'id': id,
              'kind': 'reservation_confirmed',
              'message': 'Your reservation is confirmed.',
              'entity_type': 'reservation',
              'entity_id': 'reservation-one',
              'target': {'event_id': 'event-one'},
              'created_at': '2026-12-06T10:00:00Z',
            },
          ],
        });
      }
      if (call.uri.path == '/api/v1/me/notifications/$id/read') {
        return const ApiReply(204, '');
      }
      if (call.uri.path == '/api/v1/me/reservations') {
        return ok({'reservations': []});
      }
      if (call.uri.path == '/api/v1/me/interview-appointments') {
        return ok({'appointments': []});
      }
      fail('Unexpected request: ${call.method} ${call.uri.path}');
    });
    final session = StudentSession(
      api: CampusApi(
        transport: transport,
        baseUri: Uri.parse('http://10.0.2.2:8000'),
      ),
      store: MemoryTokenStore()..token = 'student-test-token',
    );
    addTearDown(session.dispose);
    await session.restore();

    final navigatorKey = GlobalKey<NavigatorState>();
    final messengerKey = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: messengerKey,
        builder: (context, child) => StudentSessionScope(
          session: session,
          child: InAppNotificationHost(
            session: session,
            navigatorKey: navigatorKey,
            messengerKey: messengerKey,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
        home: const Scaffold(body: Text('Home')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Your reservation is confirmed.'), findsOneWidget);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('My Events Calendar'), findsOneWidget);
    expect(
      calls.where(
        (call) => call.uri.path == '/api/v1/me/notifications/$id/read',
      ),
      hasLength(1),
    );
  });
}
