import 'dart:convert';

import 'package:campusconnect/features/auth/presentation/account_screens.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';
import 'interview_lifecycle_test.dart' show launch;

void main() {
  testWidgets('password change validates input before submitting', (
    tester,
  ) async {
    var submissions = 0;
    final transport = FakeApiTransport((call) {
      switch ((call.method, call.uri.path)) {
        case ('GET', '/api/v1/auth/me'):
          return ok(profileJson);
        case ('POST', '/api/v1/auth/me/password'):
          submissions++;
          expect(jsonDecode(call.body!), {
            'current_password': 'old-password',
            'new_password': 'NewPass#987',
            'confirm_password': 'NewPass#987',
          });
          return ok({'status': 'ok'});
        default:
          fail('Unexpected request: ${call.method} ${call.uri.path}');
      }
    });

    await launch(tester, const AccountSettingsScreen(), transport);
    await tester.tap(find.text('Change password').first);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Current password'),
      'old-password',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'New password'),
      'short',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Confirm new password'),
      'different',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Change password'));
    await tester.pumpAndSettle();
    expect(find.textContaining('matching new passwords'), findsOneWidget);
    expect(submissions, 0);

    await tester.enterText(
      find.widgetWithText(TextField, 'New password'),
      'NewPass#987',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Confirm new password'),
      'NewPass#987',
    );
    await tester.tap(find.text('Change password').first);
    await tester.pumpAndSettle();
    expect(submissions, 1);
    expect(find.text('Password changed.'), findsOneWidget);
  });

  testWidgets(
    'password change surfaces an API failure without clearing input',
    (tester) async {
      final transport = FakeApiTransport((call) {
        if (call.uri.path == '/api/v1/auth/me') return ok(profileJson);
        if (call.uri.path == '/api/v1/auth/me/password') {
          return const ApiReply(
            400,
            '{"detail":"Current password is incorrect."}',
          );
        }
        fail('Unexpected request: ${call.method} ${call.uri.path}');
      });

      await launch(tester, const AccountSettingsScreen(), transport);
      await tester.tap(find.text('Change password').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'old-password');
      await tester.enterText(find.byType(TextField).at(1), 'NewPass#987');
      await tester.enterText(find.byType(TextField).at(2), 'NewPass#987');
      await tester.tap(find.widgetWithText(FilledButton, 'Change password'));
      await tester.pumpAndSettle();
      expect(find.text('Current password is incorrect.'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text,
        'old-password',
      );
    },
  );
}
