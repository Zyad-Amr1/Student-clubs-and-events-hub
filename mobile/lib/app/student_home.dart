import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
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
        onOpenBookings: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const MyEventsScreen(eventsOnlyOnOpen: true),
          ),
        ),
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
    required this.onOpenBookings,
    required this.onOpenProfile,
  });

  final VoidCallback onOpenClubs;
  final VoidCallback onOpenCalendar;
  final VoidCallback onOpenBookings;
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
  List<EventReservation> _reservations = [];
  CampusEvent? _featuredEvent;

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

      // Load clubs list and total
      final clubPage = await session.api.clubs(token, page: 1);
      _clubs = clubPage.clubs;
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

      final now = DateTime.now();
      final hasUpcomingBooking = _reservations.any(
        (reservation) =>
            reservation.status != ReservationStatus.cancelled &&
            reservation.event.startsAt.isAfter(now),
      );
      CampusEvent? featured;

      // Show a public club event only when there are no upcoming bookings.
      if (!hasUpcomingBooking && _clubs.isNotEmpty) {
        try {
          final details = await session.api.clubDetails(token, _clubs.first.id);
          for (final event in details.events) {
            if (event.startsAt.isAfter(now)) {
              featured = event;
              break;
            }
          }
        } catch (_) {
          // Gracefully continue without featured event
        }
      }

      if (!mounted) return;
      setState(() {
        _featuredEvent = featured;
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

  String _formatWeekday(DateTime dt) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return days[dt.toLocal().weekday - 1];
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
                      const SizedBox(width: 20),
                      Expanded(
                        child: _HomeMetric(
                          key: const ValueKey('home-metric-clubs'),
                          icon: Icons.groups_2_outlined,
                          value: '$_totalClubs',
                          label: 'Campus clubs',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('home-open-calendar'),
                          onPressed: widget.onOpenCalendar,
                          icon: const Icon(Icons.calendar_month_outlined),
                          label: const Text('Calendar'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: const ValueKey('home-open-bookings'),
                          onPressed: widget.onOpenBookings,
                          icon: const Icon(Icons.confirmation_num_outlined),
                          label: const Text('My Bookings'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // The summary and reservation states come from the backend.
                  CampusSectionHeader(
                    title: 'Upcoming Events',
                    icon: Icons.calendar_month_outlined,
                    actionLabel: 'My Bookings',
                    onAction: widget.onOpenCalendar,
                  ),
                  const SizedBox(height: 8),
                  if (_reservationError == null &&
                      _upcomingReservations.isEmpty &&
                      _featuredEvent != null) ...[
                    _buildFeaturedCard(context, _featuredEvent!),
                  ] else ...[
                    _buildUpcomingEventsList(context),
                  ],

                  const SizedBox(height: 26),

                  // Explore Clubs Section
                  CampusSectionHeader(
                    title: 'Explore Clubs',
                    icon: Icons.groups_outlined,
                    actionLabel: 'View all',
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
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(22)),
      child: SizedBox(
        height: 188 + topInset,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClubCoverPhoto(category: 'Social Impact', height: 188 + topInset),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xE82C104F), Color(0x8C421878)],
                  begin: Alignment.bottomLeft,
                  end: Alignment.topRight,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, topInset + 6, 14, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: CampusBrandLockup(
                          inverse: true,
                          logoSize: 28,
                          fontSize: 15,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 40,
                        ),
                        tooltip: 'Notifications',
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const ClubLifecycleScreen(studentNotices: true),
                          ),
                        ),
                        icon: const Icon(
                          Icons.notifications_none_rounded,
                          color: Colors.white,
                          size: 23,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 40,
                          height: 40,
                        ),
                        key: const ValueKey('header-open-profile'),
                        tooltip: 'Open profile',
                        onPressed: widget.onOpenProfile,
                        icon: CircleAvatar(
                          radius: 18,
                          backgroundColor: Colors.white,
                          child: ClipOval(
                            child: UploadedImage(
                              user?.picture,
                              size: 36,
                              placeholder: ProfileInitials(
                                user?.fullName ?? 'Student',
                                size: 36,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    'Welcome back, $firstName',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Your campus life, in one place.',
                    style: TextStyle(color: Color(0xFFF4E9FC), fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeaturedCard(BuildContext context, CampusEvent event) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openEvent(event),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 58,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: CampusColors.lavender,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _formatMonthDay(event.startsAt),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: CampusColors.purpleDark,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      event.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_formatTime(event.startsAt)} at ${event.venue}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                color: CampusColors.purple,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUpcomingEventsList(BuildContext context) {
    if (_reservationError case final error?) {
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
    final upcoming = _upcomingReservations;
    if (upcoming.isEmpty) {
      return Card(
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
                          'No upcoming reservations',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: CampusColors.ink,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Explore clubs and reserve your place.',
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
    }

    final displayEvents = upcoming.take(3).toList();
    return Column(
      children: [
        for (final reservation in displayEvents)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              onTap: () => _openEvent(reservation.event),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      width: 58,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: CampusColors.lavender,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _formatWeekday(reservation.event.startsAt),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: CampusColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatMonthDay(reservation.event.startsAt),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: CampusColors.purple,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            reservation.event.title,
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
                            '${_formatTime(reservation.event.startsAt)} at ${reservation.event.venue}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: CampusColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            reservation.event.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: CampusColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          CampusStatus(reservationLabel(reservation)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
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
                              club.category,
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
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: CampusColors.lavender,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: CampusColors.purple),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: CampusColors.inkMuted, height: 1.2),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
