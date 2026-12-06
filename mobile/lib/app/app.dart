import 'package:campusconnect/app/routes.dart';
import 'package:campusconnect/app/student_home.dart';
import 'package:campusconnect/app/theme.dart';
import 'package:campusconnect/app/welcome_screen.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/core/portal_role.dart';
import 'package:campusconnect/features/auth/presentation/auth_screen.dart';
import 'package:campusconnect/features/auth/presentation/profile_screen.dart';
import 'package:campusconnect/features/auth/presentation/saved_accounts_screen.dart';
import 'package:campusconnect/features/clubs/presentation/clubs_screen.dart';
import 'package:campusconnect/features/auth/presentation/role_home_screen.dart';
import 'package:campusconnect/shared/widgets/in_app_notification_host.dart';
import 'package:material_ui/material_ui.dart';

class StudentSessionScope extends InheritedNotifier<StudentSession> {
  const StudentSessionScope({
    required StudentSession session,
    required super.child,
    super.key,
  }) : super(notifier: session);

  static StudentSession of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<StudentSessionScope>();
    assert(scope != null, 'Missing StudentSessionScope');
    return scope!.notifier!;
  }
}

class CampusConnectApp extends StatefulWidget {
  const CampusConnectApp({super.key, this.api, this.tokenStore});

  final CampusApi? api;
  final TokenStore? tokenStore;

  @override
  State<CampusConnectApp> createState() => _CampusConnectAppState();
}

class _CampusConnectAppState extends State<CampusConnectApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  late final StudentSession _session;

  @override
  void initState() {
    super.initState();
    _session = StudentSession(
      api: widget.api ?? CampusApi(),
      store: widget.tokenStore ?? const AndroidKeystoreTokenStore(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _session.restore();
    });
  }

  @override
  void dispose() {
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CampusConnect',
    debugShowCheckedModeBanner: false,
    navigatorKey: _navigatorKey,
    scaffoldMessengerKey: _messengerKey,
    theme: CampusConnectTheme.light,
    builder: (context, child) => StudentSessionScope(
      session: _session,
      child: InAppNotificationHost(
        session: _session,
        navigatorKey: _navigatorKey,
        messengerKey: _messengerKey,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
    initialRoute: AppRoutes.home,
    routes: {
      AppRoutes.home: (context) => const _HomeGate(),
      AppRoutes.authentication: (context) => const AuthScreen(),
      AppRoutes.registration: (context) =>
          const AuthScreen(initialRegistration: true),
      AppRoutes.savedAccounts: (context) => const SavedAccountsScreen(),
      AppRoutes.clubs: (context) => const ClubsScreen(),
      AppRoutes.profile: (context) => const ProfileScreen(),
    },
  );
}

class _HomeGate extends StatelessWidget {
  const _HomeGate();

  @override
  Widget build(BuildContext context) {
    final session = StudentSessionScope.of(context);
    if (!session.ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!session.signedIn &&
        session.supportsSavedAccounts &&
        session.savedAccounts.isNotEmpty) {
      return const SavedAccountsScreen(startupChooser: true);
    }
    if (session.restoreError != null && !session.signedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('CampusConnect')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(session.restoreError!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: session.restore,
                  child: const Text('Retry session'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (!session.signedIn) return const WelcomeScreen();
    return KeyedSubtree(
      key: ValueKey(session.profile!.id),
      child: switch (session.portal) {
        PortalRole.student => const StudentHome(),
        PortalRole.clubAdmin => const RoleHomeScreen(
          portal: PortalRole.clubAdmin,
        ),
        PortalRole.studentAffairs => const RoleHomeScreen(
          portal: PortalRole.studentAffairs,
        ),
      },
    );
  }
}
