import 'package:campusconnect/features/clubs/presentation/club_head_screen.dart';
import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/app/routes.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/portal_role.dart';
import 'package:campusconnect/features/auth/presentation/account_screens.dart';
import 'package:campusconnect/features/clubs/presentation/club_gallery.dart';
import 'package:campusconnect/features/clubs/presentation/club_management_form.dart';
import 'package:campusconnect/features/clubs/presentation/club_requests_screen.dart';
import 'package:campusconnect/features/clubs/presentation/membership_screen.dart';
import 'package:campusconnect/features/clubs/presentation/interview_screens.dart';
import 'package:campusconnect/features/clubs/presentation/club_lifecycle_screen.dart';
import 'package:campusconnect/features/events/presentation/create_event_screen.dart';
import 'package:campusconnect/features/events/presentation/manage_club_events_screen.dart';
import 'package:campusconnect/features/events/presentation/review_events_screen.dart';
import 'package:material_ui/material_ui.dart';

class RoleHomeScreen extends StatefulWidget {
  const RoleHomeScreen({required this.portal, super.key});

  final PortalRole portal;

  @override
  State<RoleHomeScreen> createState() => _RoleHomeScreenState();
}

class _RoleHomeScreenState extends State<RoleHomeScreen> {
  bool _checking = false;
  String? _error;

  JsonObject? _summary;
  bool _summaryLoading = false;
  String? _summaryError;

  @override
  void initState() {
    super.initState();
    if (widget.portal == PortalRole.studentAffairs) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshSummary();
      });
    }
  }

  Future<void> _refreshSummary() async {
    final session = StudentSessionScope.of(context);
    if (_summaryLoading ||
        session.portal != PortalRole.studentAffairs ||
        !session.signedIn) {
      return;
    }
    setState(() {
      _summaryLoading = true;
      _summaryError = null;
    });
    try {
      final summary = await session.authenticated(session.api.affairsSummary);
      if (mounted) setState(() => _summary = summary);
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _summaryError = error.message);
    } on Object {
      if (mounted) {
        setState(() => _summaryError = 'Could not load the dashboard.');
      }
    } finally {
      if (mounted) setState(() => _summaryLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = StudentSessionScope.of(context);
    if (!session.signedIn ||
        session.portal != widget.portal ||
        widget.portal == PortalRole.student) {
      return Scaffold(
        appBar: AppBar(title: const Text('Access denied')),
        body: Center(
          child: FilledButton(
            onPressed: () =>
                Navigator.of(context)
                    .pushNamedAndRemoveUntil(AppRoutes.home, (route) => false),
            child: const Text('Return to portal selection'),
          ),
        ),
      );
    }

    final admin = widget.portal == PortalRole.clubAdmin;
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.portal.label} portal'),
        actions: [
          IconButton(
            tooltip: 'My Account',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AccountSettingsScreen(),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: CampusSpacing.pagePadding,
          children: [
            Text(
              session.profile!.fullName,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: CampusSpacing.field),
            if (admin) ...[
              OutlinedButton.icon(
                onPressed: _checking
                    ? null
                    : () async {
                        setState(() => _checking = true);
                        try {
                          await session.switchStudentMode(PortalRole.student);
                          if (context.mounted) {
                            Navigator.of(context).pushNamedAndRemoveUntil(
                              AppRoutes.home,
                              (_) => false,
                            );
                          }
                        } catch (_) {
                          if (mounted) {
                            setState(
                              () =>
                                  _error = 'Could not switch to Student Mode.',
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _checking = false);
                        }
                      },
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Switch to Student Mode'),
              ),
              const CampusSectionHeader(title: 'Clubs you administer'),
              if (session.managedClubs.isEmpty)
                const CampusFeedback('No clubs are assigned to this account.'),
              for (final club in session.managedClubs)
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        key: ValueKey('managed-club-${club.id}'),
                        leading: const CampusIconTile(Icons.groups_outlined),
                        title: Text(club.name),
                        subtitle: club.isActive
                            ? null
                            : Text(
                                'Archived: ${club.archiveReason ?? 'No reason recorded'}',
                              ),
                      ),
                      if (club.isActive) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              key: ValueKey('create-event-${club.id}'),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => CreateEventScreen(club: club),
                                ),
                              ),
                              icon: const Icon(Icons.add),
                              label: const Text('Create Event'),
                            ),
                          ),
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                        _PortalAction(
                          'Manage Events',
                          Icons.event_note_outlined,
                          (_) => ManageClubEventsScreen(club: club),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Members and interviews',
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ),
                        ),
                        _PortalAction(
                          'Membership Applications',
                          Icons.assignment_outlined,
                          (_) => MembershipScreen(club: club),
                        ),
                        _PortalAction(
                          'Manage Interviews',
                          Icons.event_available_outlined,
                          (_) => AdminInterviewDaysScreen(club),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Club information',
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ),
                        ),
                        _PortalAction(
                          'Edit Club Profile',
                          Icons.edit_outlined,
                          (_) => ManagedClubProfileScreen(club.id),
                        ),
                        _PortalAction(
                          'Club Gallery',
                          Icons.photo_library_outlined,
                          (_) => ClubGalleryScreen(clubId: club.id),
                        ),
                      ],
                    ],
                  ),
                ),
            ] else ...[
              if (_summaryLoading) const LinearProgressIndicator(),
              if (_summaryError case final error?)
                CampusFeedback(
                  error,
                  icon: Icons.error_outline,
                  retry: _refreshSummary,
                ),
              if (_summary case final summary?)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(CampusSpacing.field),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        return Wrap(
                          spacing: CampusSpacing.field,
                          runSpacing: CampusSpacing.field,
                          children: [
                            for (final item in const {
                              'active_clubs': 'Active clubs',
                              'pending_events': 'Pending events',
                              'club_requests': 'Club requests',
                              'head_requests': 'Club Head requests',
                            }.entries)
                              SizedBox(
                                width:
                                    (constraints.maxWidth -
                                        CampusSpacing.field) /
                                    2,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${summary[item.key]}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                    ),
                                    Text(item.value),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              const CampusSectionHeader(title: 'Review and manage'),
              Card(
                child: Column(
                  children: [
                    _PortalAction(
                      'Event Approvals',
                      Icons.fact_check_outlined,
                      (_) => const ReviewEventsScreen(),
                      description: 'Review events submitted for publication',
                      onReturn: _refreshSummary,
                      key: const ValueKey('open-pending-review'),
                    ),
                    _PortalAction(
                      'Club Requests',
                      Icons.assignment_outlined,
                      (_) => const ClubRequestsScreen(review: true),
                      description: 'Review proposals for new clubs',
                      onReturn: _refreshSummary,
                    ),
                    _PortalAction(
                      'Club Head Requests',
                      Icons.badge_outlined,
                      (_) => const ClubHeadScreen(review: true),
                      description: 'Review applications to lead a club',
                      onReturn: _refreshSummary,
                    ),
                    _PortalAction(
                      'Manage Clubs',
                      Icons.groups_outlined,
                      (_) => const ClubLifecycleScreen(),
                      description: 'Browse active and archived clubs',
                      onReturn: _refreshSummary,
                    ),
                  ],
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              CampusFeedback(_error!, icon: Icons.error_outline),
            ],
          ],
        ),
      ),
    );
  }
}

class _PortalAction extends StatelessWidget {
  const _PortalAction(
    this.label,
    this.icon,
    this.destination, {
    this.description,
    this.onReturn,
    super.key,
  });

  final String label;
  final IconData icon;
  final WidgetBuilder destination;
  final String? description;
  final VoidCallback? onReturn;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: CampusIconTile(icon),
    title: Text(label),
    subtitle: description == null ? null : Text(description!),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: () async {
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: destination));
      if (context.mounted) onReturn?.call();
    },
  );
}
