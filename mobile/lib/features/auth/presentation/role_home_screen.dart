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
import 'package:campusconnect/shared/widgets/club_cover_photo.dart';
import 'package:campusconnect/shared/widgets/club_logo.dart';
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
  final Map<String, CampusClub> _managedClubProfiles = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.portal == PortalRole.studentAffairs) _refreshSummary();
      if (widget.portal == PortalRole.clubAdmin) _loadManagedClubProfiles();
    });
  }

  Future<void> _loadManagedClubProfiles() async {
    final session = StudentSessionScope.of(context);
    final activeClubs = session.managedClubs
        .where((club) => club.isActive)
        .toList();
    if (activeClubs.isEmpty) return;
    final profiles = <String, CampusClub>{};
    try {
      await session.authenticated((token) async {
        for (final club in activeClubs) {
          try {
            profiles[club.id] = await session.api.managedClubProfile(
              token,
              club.id,
            );
          } on Object {
            // Keep the authorized club card available if its profile is offline.
          }
        }
      });
    } on Object {
      return;
    }
    if (mounted) setState(() => _managedClubProfiles.addAll(profiles));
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
            CampusPhotoBanner(
              imageAsset: 'assets/images/campus/campus-header-reference.jpg',
              imageDescription: 'Illustrative campus portal banner',
              height: 126,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    admin ? 'Club Admin' : 'Student Affairs',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Welcome, ${session.profile!.fullName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    admin
                        ? '${session.managedClubs.where((club) => club.isActive).length} active clubs · Manage events and member applications.'
                        : 'Review club and event requests across campus.',
                    maxLines: 2,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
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
                      SizedBox(
                        height: 80,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClubCoverPhoto(
                              category:
                                  _managedClubProfiles[club.id]?.category ??
                                  'Club',
                              clubName: club.name,
                              height: 80,
                            ),
                            Positioned(
                              left: 14,
                              bottom: 10,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                                child: ClubLogo(
                                  name: club.name,
                                  source:
                                      _managedClubProfiles[club.id]?.logoUrl,
                                  size: 40,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ListTile(
                        key: ValueKey('managed-club-${club.id}'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                        ),
                        title: Text(club.name),
                        subtitle: Text(
                          club.isActive
                              ? _managedClubProfiles[club.id]?.category ??
                                    'Active club'
                              : 'Archived: ${club.archiveReason ?? 'No reason recorded'}',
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
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CampusSectionHeader(title: 'Review summary'),
                    LayoutBuilder(
                      builder: (context, constraints) => Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final item in const {
                            'active_clubs': (
                              'Active clubs',
                              Icons.groups_2_outlined,
                            ),
                            'pending_events': (
                              'Pending events',
                              Icons.event_note_outlined,
                            ),
                            'club_requests': (
                              'Club requests',
                              Icons.assignment_outlined,
                            ),
                            'head_requests': (
                              'Club Head requests',
                              Icons.badge_outlined,
                            ),
                          }.entries)
                            SizedBox(
                              width: (constraints.maxWidth - 10) / 2,
                              child: _PortalMetric(
                                label: item.value.$1,
                                value: summary[item.key] is num
                                    ? (summary[item.key] as num).toInt()
                                    : 0,
                                icon: item.value.$2,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              const CampusSectionHeader(title: 'Club management'),
              _PortalAction(
                'Manage Clubs',
                Icons.groups_outlined,
                (_) => const ClubLifecycleScreen(),
                description: 'Browse active and archived clubs',
                onReturn: _refreshSummary,
              ),
              const CampusSectionHeader(title: 'Review queue'),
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

class _PortalMetric extends StatelessWidget {
  const _PortalMetric({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final int value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: CampusColors.lavender,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 18, color: CampusColors.purple),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: CampusColors.ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: CampusColors.inkMuted, height: 1.1),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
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
