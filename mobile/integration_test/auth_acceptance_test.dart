import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/student_home.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/auth/presentation/role_home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const affairsEmail = String.fromEnvironment('ACCEPTANCE_AFFAIRS_EMAIL');
const affairsPassword = String.fromEnvironment('ACCEPTANCE_AFFAIRS_PASSWORD');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'real backend registration, session restoration, roles and logout',
    (tester) async {
      expect(affairsEmail, isNotEmpty, reason: 'Set ACCEPTANCE_AFFAIRS_EMAIL.');
      expect(
        affairsPassword,
        isNotEmpty,
        reason: 'Set ACCEPTANCE_AFFAIRS_PASSWORD.',
      );
      final api = CampusApi();
      final suffix = DateTime.now().microsecondsSinceEpoch;
      final email = 'acceptance-$suffix@example.edu';
      final universityId = 'ACCEPT-$suffix';
      const password = 'Acceptance-Student#2026';
      final store = const AndroidKeystoreTokenStore();
      await store.clear();
      final submit = find.byKey(const ValueKey('auth-submit'));
      final remember = find.byKey(const ValueKey('remember-account'));

      Future<String> activeToken(Finder home) =>
          StudentSessionScope.of(tester.element(home))
              .authenticated((token) async => token);

      Future<void> submitForm({bool rememberAccount = false}) async {
        if (rememberAccount) {
          await tester.ensureVisible(remember);
          await tester.tap(remember);
        }
        await tester.ensureVisible(submit);
        await tester.tap(submit);
        await tester.pumpAndSettle();
      }

      Future<void> openSignIn() async {
        final button = find.byKey(const ValueKey('open-auth')).hitTestable();
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (button.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(button, findsOneWidget);
        await tester.tap(button);
      }

      await tester.pumpWidget(CampusConnectApp(api: api));
      await tester.pumpAndSettle();
      await openSignIn();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('auth-toggle')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('register-name')),
        'Acceptance Student',
      );
      await tester.enterText(find.byKey(const ValueKey('auth-email')), email);
      await tester.enterText(
        find.byKey(const ValueKey('register-university-id')),
        universityId,
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-password')),
        password,
      );
      await tester.enterText(
        find.byKey(const ValueKey('register-confirm-password')),
        password,
      );
      await submitForm(rememberAccount: true);
      expect(find.byType(StudentHome), findsOneWidget);
      final token = await activeToken(find.byType(StudentHome));
      final student = await api.profile(token);
      expect(student.accountType, 'student');

      await expectLater(
        api.register(
          fullName: 'Duplicate Student',
          email: email,
          universityId: universityId,
          password: password,
          confirmPassword: password,
        ),
        throwsA(
          isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 409),
        ),
      );

      await expectLater(
        api.register(
          fullName: 'Duplicate Identifier',
          email: 'other-$suffix@example.edu',
          universityId: universityId,
          password: password,
          confirmPassword: password,
        ),
        throwsA(
          isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 409),
        ),
      );
      // Rebuilds the app in the same Android process and restores its saved token.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(CampusConnectApp(api: api));
      await tester.pumpAndSettle();
      expect(find.byType(StudentHome), findsOneWidget);
      expect(await activeToken(find.byType(StudentHome)) == token, isTrue);

      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('header-open-profile')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-name')), findsOneWidget);
      await tester.tap(find.byTooltip('My Account'));
      await tester.pumpAndSettle();
      final profileLogout = find.byKey(const ValueKey('role-logout'));
      await tester.scrollUntilVisible(profileLogout, 160);
      await tester.pumpAndSettle();
      expect(profileLogout.hitTestable(), findsOneWidget);
      await tester.tap(profileLogout);
      await tester.pumpAndSettle();
      expect(await store.read(), isNull);
      await expectLater(
        api.profile(token),
        throwsA(
          isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );

      await openSignIn();
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('auth-email')), email);
      await tester.enterText(
        find.byKey(const ValueKey('auth-password')),
        'wrong-password',
      );
      await submitForm();
      expect(find.byKey(const ValueKey('auth-error')), findsOneWidget);
      expect(await store.read(), isNull);
      await tester.enterText(find.byKey(const ValueKey('auth-email')), email);
      await tester.enterText(
        find.byKey(const ValueKey('auth-password')),
        password,
      );
      await submitForm(rememberAccount: true);
      expect(find.byType(StudentHome), findsOneWidget);
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('header-open-profile')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('profile-name')), findsOneWidget);
      final switchAccount = find.text('Switch account');
      await tester.scrollUntilVisible(switchAccount, 160);
      await tester.pumpAndSettle();
      await tester.tap(switchAccount.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add another account').hitTestable());
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('auth-email')),
        affairsEmail,
      );
      await tester.enterText(
        find.byKey(const ValueKey('auth-password')),
        affairsPassword,
      );
      await submitForm(rememberAccount: true);
      expect(find.byType(RoleHomeScreen), findsOneWidget);
      final affairsToken = await activeToken(find.byType(RoleHomeScreen));
      final affairs = await api.profile(affairsToken);
      expect(affairs.accountType, 'student_affairs');

      await tester.scrollUntilVisible(switchAccount, 180);
      await tester.pumpAndSettle();
      await tester.tap(switchAccount.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('saved-account-${student.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(StudentHome), findsOneWidget);
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('header-open-profile')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(switchAccount, 160);
      await tester.pumpAndSettle();
      await tester.tap(switchAccount.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('saved-account-${affairs.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(RoleHomeScreen), findsOneWidget);
      final roleLogout = find.byKey(const ValueKey('role-logout'));
      await tester.scrollUntilVisible(roleLogout, 180);
      await tester.pumpAndSettle();
      expect(roleLogout.hitTestable(), findsOneWidget);
      await tester.tap(roleLogout);
      await tester.pumpAndSettle();
      expect(await store.read(), isNull);
      await expectLater(
        api.profile(affairsToken),
        throwsA(
          isA<ApiFailure>().having((e) => e.statusCode, 'statusCode', 401),
        ),
      );
    },
  );
}
