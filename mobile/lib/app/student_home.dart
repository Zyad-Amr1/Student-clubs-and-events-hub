import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/club_categories.dart';
import 'package:campusconnect/features/auth/presentation/profile_screen.dart';
import 'package:campusconnect/features/clubs/presentation/club_details_screen.dart';
import 'package:campusconnect/features/clubs/presentation/club_lifecycle_screen.dart';
import 'package:campusconnect/features/clubs/presentation/clubs_screen.dart';
import 'package:campusconnect/features/events/presentation/my_events_screen.dart';
import 'package:campusconnect/features/events/presentation/student_event_details_screen.dart';
import 'package:campusconnect/shared/widgets/club_cover_photo.dart';
import 'package:campusconnect/shared/widgets/club_logo.dart';
import 'package:campusconnect/shared/widgets/pick_image.dart';
import 'package:material_ui/material_ui.dart';

class StudentHome extends StatefulWidget {
  const StudentHome({this.initialTab = 1, super.key});

  final int initialTab;

  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> {
  late int _tab = widget.initialTab;

  void _setTab(int index) {
    setState(() => _tab = index);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: CampusColors.canvas,
    body: switch (_tab) {
      0 => _StudentDashboardView(
        onOpenClubs: () => _setTab(1),
        onOpenCalendar: () => _setTab(2),
        onOpenProfile: () => _setTab(3),
      ),
      1 => const ClubsScreen(),
      2 => const MyEventsScreen(),
      _ => const ProfileScreen(),
    },
    bottomNavigationBar: CampusBottomNavigation(index: _tab, onSelect: _setTab),
  );
}

class _StudentDashboardView extends StatefulWidget {
  const _StudentDashboardView({
    required this.onOpenClubs,
    required this.onOpenCalendar,
    required this.onOpenProfile,
  });

  final VoidCallback onOpenClubs;
  final VoidCallback onOpenCalendar;
  final VoidCallback onOpenProfile;

  @override
  State<_StudentDashboardView> createState() => _StudentDashboardViewState();
}

class _StudentDashboardViewState extends State<_StudentDashboardView> {
  bool _loading = true;
  String? _error;
  String? _reservationError;
  List<CampusClub> _clubs = [];
  int _totalClubs = 0;
  int? _pendingApplications;
  List<EventReservation> _reservations = [];
  List<_ClubUpcomingEvent> _publicUpcomingEvents = [];
  String? _eventDiscoveryError;

  List<EventReservation> get _upcomingReservations => _reservations
      .where(
        (reservation) =>
            reservation.status != ReservationStatus.cancelled &&
            reservation.event.startsAt.isAfter(DateTime.now()),
      )
      .toList();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    final session = StudentSessionScope.of(context);
    if (!session.signedIn) return;
    setState(() {
      _loading = true;
      _error = null;
      _reservationError = null;
    });

    try {
      final token = await session.authenticated((t) async => t);

      // Load all visible clubs so discovery is not restricted to page one.
      final clubPage = await session.api.clubs(token, page: 1);
      _clubs = [...clubPage.clubs];
      for (var page = 2; _clubs.length < clubPage.total; page++) {
        final nextPage = await session.api.clubs(token, page: page);
        if (nextPage.clubs.isEmpty) break;
        _clubs.addAll(nextPage.clubs);
      }
      _totalClubs = clubPage.total;

      // Load active reservations
      try {
        final res = await session.api.myReservations(token);
        _reservations = res
          ..sort((a, b) => a.event.startsAt.compareTo(b.event.startsAt));
      } catch (_) {
        _reservations = [];
        _reservationError = 'Could not load your reservations. Please retry.';
      }

      try {
        var page = 1;
        var pending = 0;
        var hasMore = true;
        while (hasMore) {
          final result = await session.api.applications(token, page: page);
          pending += result.items
              .where(
                (application) =>
                    application.status == 'pending' ||
                    application.status == 'interview_required',
              )
              .length;
          hasMore = result.more;
          page++;
        }
        _pendingApplications = pending;
      } catch (_) {
        _pendingApplications = null;
      }

      // Club details expose only approved, published upcoming events for
      // approved active clubs. This discovery list is independent of bookings.
      final publicEvents = <_ClubUpcomingEvent>[];
      var successfulClubQueries = 0;
      for (final club in _clubs) {
        try {
          var details = await session.api.clubDetails(token, club.id);
          successfulClubQueries++;
          final clubEvents = [...details.events];
          for (var page = 2; clubEvents.length < details.total; page++) {
            details = await session.api.clubDetails(token, club.id, page: page);
            if (details.events.isEmpty) break;
            clubEvents.addAll(details.events);
          }
          publicEvents.addAll(
            clubEvents.map((event) => _ClubUpcomingEvent(club, event)),
          );
        } catch (_) {
          // Keep the home screen useful when one club's event request fails.
        }
      }
      final now = DateTime.now();
      final uniqueEvents = <String, _ClubUpcomingEvent>{};
      for (final item in publicEvents) {
        if (item.event.startsAt.isAfter(now)) {
          uniqueEvents.putIfAbsent(item.event.id, () => item);
        }
      }
      final sortedPublicEvents = uniqueEvents.values.toList()
        ..sort((a, b) => a.event.startsAt.compareTo(b.event.startsAt));

      if (!mounted) return;
      setState(() {
        _publicUpcomingEvents = sortedPublicEvents;
        _eventDiscoveryError = _clubs.isNotEmpty && successfulClubQueries == 0
            ? 'Could not load upcoming events. Please retry.'
            : null;
        _loading = false;
      });
    } on ApiFailure catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load campus data. Please retry.';
        _loading = false;
      });
    }
  }

  void _openEvent(CampusEvent event) {
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => StudentEventDetailsScreen(event: event),
          ),
        )
        .then((_) {
          if (mounted) _load();
        });
  }

  void _openClub(CampusClub club) {
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => ClubDetailsScreen(club: club),
          ),
        )
        .then((_) {
          if (mounted) _load();
        });
  }

  String _formatMonthDay(DateTime dt) {
    final local = dt.toLocal();
    final l10n = MaterialLocalizations.of(context);
    return '${l10n.formatMonthYear(local).split(' ').first.substring(0, 3)} ${local.day}';
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final l10n = MaterialLocalizations.of(context);
    return l10n.formatTimeOfDay(TimeOfDay.fromDateTime(local));
  }

  @override
  Widget build(BuildContext context) {
    final session = StudentSessionScope.of(context);
    final user = session.profile;

    return SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: _load,
        color: CampusColors.purple,
        child: ListView(
          padding: EdgeInsets.zero,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            _buildHeader(context, user),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 14),

                  Row(
                    children: [
                      Expanded(
                        child: _HomeMetric(
                          key: const ValueKey('home-metric-bookings'),
                          icon: Icons.event_available_outlined,
                          value: _reservationError == null
                              ? '${_upcomingReservations.length}'
                              : '—',
                          label: 'Upcoming bookings',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HomeMetric(
                          key: const ValueKey('home-metric-clubs'),
                          icon: Icons.groups_2_outlined,
                          value: '$_totalClubs',
                          label: 'Campus clubs',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HomeMetric(
                          key: const ValueKey('home-metric-applications'),
                          icon: Icons.pending_actions_outlined,
                          value: _pendingApplications?.toString() ?? '—',
                          label: 'Pending applications',
                        ),
                      ),
                    ],
                  ),
                  // Public event discovery is distinct from personal bookings.
                  CampusSectionHeader(
                    title: 'Upcoming Events',
                    actionLabel: 'View all',
                    onAction: widget.onOpenCalendar,
                  ),
                  const SizedBox(height: 8),
                  _buildUpcomingEventsList(context),

                  const SizedBox(height: 26),

                  // Explore Clubs Section
                  CampusSectionHeader(
                    title: 'Explore Clubs',
                    actionLabel: 'View all clubs',
                    onAction: widget.onOpenClubs,
                  ),
                  const SizedBox(height: 8),
                  _buildExploreClubsRow(context),

                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, StudentProfile? user) {
    final firstName = user?.fullName.split(' ').first ?? 'Student';
    final topInset = MediaQuery.of(context).padding.top;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(18, topInset + 6, 12, 10),
          child: CampusBrandTopBar(
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Notifications',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const ClubLifecycleScreen(studentNotices: true),
                    ),
                  ),
                  icon: const Icon(Icons.notifications_none_rounded),
                ),
                IconButton(
                  key: const ValueKey('header-open-profile'),
                  tooltip: 'Open profile',
                  onPressed: widget.onOpenProfile,
                  icon: CircleAvatar(
                    radius: 19,
                    backgroundColor: CampusColors.lavender,
                    child: ClipOval(
                      child: UploadedImage(
                        user?.picture,
                        size: 38,
                        placeholder: ProfileInitials(
                          user?.fullName ?? 'Student',
                          size: 38,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: CampusGradientBanner(
            height: 158,
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Welcome back, $firstName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 7),
                const Text(
                  'Your campus life, all in one place.\nDiscover clubs, events and your next opportunity.',
                  maxLines: 2,
                  style: TextStyle(
                    color: Color(0xFFF8F2FC),
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildUpcomingEventsList(BuildContext context) {
    if (_eventDiscoveryError case final error?) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.error_outline, color: CampusColors.redFg),
              const SizedBox(width: 12),
              Expanded(child: Text(error)),
              TextButton(
                onPressed: _loading ? null : _load,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    if (_publicUpcomingEvents.isEmpty) {
      final emptyState = Card(
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: CampusColors.lavender,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.event_available_outlined,
                      color: CampusColors.purple,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'No upcoming events',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: CampusColors.ink,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Check back soon for new campus activities.',
                          style: TextStyle(
                            fontSize: 12,
                            color: CampusColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: widget.onOpenClubs,
                  child: const Text('Explore clubs'),
                ),
              ),
            ],
          ),
        ),
      );
      return _reservationError == null
          ? emptyState
          : Column(
              children: [
                emptyState,
                const SizedBox(height: 8),
                CampusFeedback(
                  'Could not load your reservations. Please retry.',
                  icon: Icons.error_outline,
                  retry: _loading ? null : _load,
                  retryLabel: 'Retry booking status',
                ),
              ],
            );
    }

    final displayEvents = _publicUpcomingEvents.take(3).toList();
    return Column(
      children: [
        for (final listing in displayEvents)
          Card(
            key: ValueKey('home-event-${listing.event.id}'),
            margin: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              onTap: () => _openEvent(listing.event),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 74,
                        height: 74,
                        child: _eventArtwork(listing),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            listing.event.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: CampusColors.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_formatMonthDay(listing.event.startsAt)} · ${_formatTime(listing.event.startsAt)} · ${listing.event.venue}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: CampusColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            listing.event.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: CampusColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            listing.club.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: CampusColors.purple,
                            ),
                          ),
                          if (_reservationFor(listing.event.id)
                              case final reservation?) ...[
                            const SizedBox(height: 6),
                            CampusStatus(reservationLabel(reservation)),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_reservationError != null) ...[
          const SizedBox(height: 4),
          CampusFeedback(
            'Could not load your reservations. Please retry.',
            icon: Icons.error_outline,
            retry: _loading ? null : _load,
            retryLabel: 'Retry booking status',
          ),
        ],
      ],
    );
  }

  EventReservation? _reservationFor(String eventId) {
    for (final reservation in _reservations) {
      if (reservation.event.id == eventId) return reservation;
    }
    return null;
  }

  Widget _buildExploreClubsRow(BuildContext context) {
    if (_loading && _clubs.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: CircularProgressIndicator(color: CampusColors.purple),
        ),
      );
    }

    if (_error != null && _clubs.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              FilledButton(
                key: const ValueKey('retry-clubs'),
                onPressed: _load,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_clubs.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: Text(
              'No approved active clubs are available yet.',
              style: TextStyle(color: Colors.grey.shade700),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 198,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: _clubs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final club = _clubs[index];
          return SizedBox(
            width: 184,
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                key: ValueKey('club-${club.id}'),
                onTap: () => _openClub(club),
                borderRadius: BorderRadius.circular(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 74,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: ClubCoverPhoto(
                              category: club.category,
                              clubName: club.name,
                              height: 74,
                            ),
                          ),
                          Positioned(
                            left: 10,
                            bottom: -16,
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: ClubLogo(
                                name: club.name,
                                source: club.logoUrl,
                                size: 38,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 21, 10, 9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              club.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: CampusColors.ink,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              displayClubCategory(club.category),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: CampusColors.purple,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Expanded(
                              child: Text(
                                club.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  height: 1.2,
                                  color: CampusColors.inkMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ClubUpcomingEvent {
  const _ClubUpcomingEvent(this.club, this.event);

  final CampusClub club;
  final CampusEvent event;
}

Widget _eventArtwork(_ClubUpcomingEvent listing) {
  final title = listing.event.title.toLowerCase();
  final category = listing.club.category.toLowerCase();
  final path = title.contains('hackathon')
      ? 'assets/images/events/hackathon-reference.jpg'
      : title.contains('robotics') || title.contains('prototype')
      ? 'assets/images/gallery/robotics-prototype.jpg'
      : title.contains('workshop')
      ? 'assets/images/gallery/collaborative-workshop.jpg'
      : category.contains('sport') || category.contains('athletic')
      ? 'assets/images/gallery/sports.jpg'
      : category.contains('art') || category.contains('music')
      ? 'assets/images/gallery/arts.jpg'
      : category.contains('social') || category.contains('community')
      ? 'assets/images/gallery/social-impact.jpg'
      : category.contains('entrepreneur') || category.contains('leadership')
      ? 'assets/images/gallery/entrepreneurship.jpg'
      : category.contains('engineering')
      ? 'assets/images/gallery/engineering.jpg'
      : category.contains('techn') || category.contains('comput')
      ? 'assets/images/gallery/technology.jpg'
      : 'assets/images/campus/campus-header-reference.jpg';
  return Image.asset(
    path,
    fit: BoxFit.cover,
    semanticLabel: '${listing.club.category} event artwork',
    errorBuilder: (_, _, _) => const ColoredBox(
      color: CampusColors.lavender,
      child: Icon(Icons.event_rounded, color: CampusColors.purple),
    ),
  );
}

class _HomeMetric extends StatelessWidget {
  const _HomeMetric({
    required this.icon,
    required this.value,
    required this.label,
    super.key,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 19, color: CampusColors.purple),
          const SizedBox(height: 3),
          Text(
            value,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: CampusColors.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            label,
            maxLines: 2,
            softWrap: true,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: CampusColors.inkMuted,
              height: 1.15,
              fontSize: 10,
            ),
          ),
        ],
      ),
    ),
  );
}
