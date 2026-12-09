import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/routes.dart';
import 'package:campusconnect/app/welcome_screen.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/auth/presentation/auth_placeholder_screen.dart';
import 'package:campusconnect/features/clubs/presentation/clubs_placeholder_screen.dart';
import 'package:campusconnect/main.dart' as application;
import 'package:campusconnect/shared/widgets/feature_placeholder_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'api_client_test.dart';

void main() {
  testWidgets('application entrypoint launches the authenticated app shell', (
    tester,
  ) async {
    application.main();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(CampusConnectApp), findsOneWidget);
    expect(find.byKey(const ValueKey('auth-email')), findsOneWidget);
  });

  testWidgets('welcome actions navigate to sign-in and registration', (
    tester,
  ) async {
    final session = StudentSession(
      api: campusConnectTestApi(FakeApiTransport((_) => ok({}))),
      store: MemoryTokenStore(),
    );
    addTearDown(session.dispose);
    await session.restore();
    await tester.pumpWidget(
      StudentSessionScope(
        session: session,
        child: MaterialApp(
          home: const WelcomeScreen(),
          routes: {
            AppRoutes.authentication: (_) => const AuthPlaceholderScreen(),
            AppRoutes.registration: (_) => const AuthPlaceholderScreen(),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Discover Clubs,\nJoin Events,\nGet Involved'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('open-auth')));
    await tester.pumpAndSettle();
    expect(find.text('Authentication'), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-registration')));
    await tester.pumpAndSettle();
    expect(find.text('Authentication'), findsWidgets);
  });

  testWidgets('placeholder screens show the relevant feature context', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AuthPlaceholderScreen()));
    expect(
      find.text(
        'Sign-in and registration will be added in the next milestone.',
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const MaterialApp(home: ClubsPlaceholderScreen()));
    expect(find.text('Club discovery'), findsWidgets);
    expect(
      find.text('Club listings will appear here after API integration.'),
      findsOneWidget,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: FeaturePlaceholderScreen(
          title: 'Membership',
          message: 'Applications are not available in this build.',
          icon: Icons.groups_outlined,
        ),
      ),
    );
    expect(find.text('Membership'), findsWidgets);
    expect(
      find.text('Applications are not available in this build.'),
      findsOneWidget,
    );
  });
}
