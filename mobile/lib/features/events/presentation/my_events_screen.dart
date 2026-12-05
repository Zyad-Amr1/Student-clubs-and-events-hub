import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/features/clubs/presentation/interview_screens.dart';
import 'package:campusconnect/features/events/presentation/student_event_details_screen.dart';
import 'package:material_ui/material_ui.dart';

enum _CalendarKind { event, interview }

class _FetchResult<T> {
  const _FetchResult({this.value, this.error});

  final T? value;
  final String? error;
}

class _CalendarItem {
  const _CalendarItem({
    required this.kind,
    required this.startsAt,
    required this.title,
    required this.subtitle,
    this.reservation,
    this.interview,
  });

  final _CalendarKind kind;
  final DateTime startsAt;
  final String title;
  final String subtitle;
  final EventReservation? reservation;
  final JsonObject? interview;
}

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime _appointmentDate(JsonObject appointment) {
  if (appointment['starts_at'] case final String startsAt) {
    return DateTime.parse(startsAt).toLocal();
  }
  if (appointment['display_starts_at'] case final String displayStartsAt) {
    return DateTime.parse(displayStartsAt).toLocal();
  }
  return DateTime.parse(appointment['day'] as String);
}

String _interviewStatus(Object? status) => switch (status) {
  'confirmed' => 'Confirmed interview',
  'attended' => 'Attended',
  'no_show' => 'No-show',
  'cancelled' => 'Cancelled',
  'expired' => 'Expired',
  _ => 'Interview appointment',
};

class MyEventsScreen extends StatefulWidget {
  const MyEventsScreen({this.eventsOnlyOnOpen = false, super.key});

  final bool eventsOnlyOnOpen;

  @override
  State<MyEventsScreen> createState() => _MyEventsScreenState();
}

class _MyEventsScreenState extends State<MyEventsScreen> {
  bool _loading = true;
  String? _eventsError;
  String? _interviewsError;
  List<EventReservation> _reservations = [];
  List<JsonObject> _interviews = [];
  DateTime _displayedMonth = DateTime(
    DateTime.now().year,
    DateTime.now().month,
  );
  DateTime _selectedDay = DateUtils.dateOnly(DateTime.now());
  bool _showEvents = true;
  bool _showInterviews = true;

  @override
  void initState() {
    super.initState();
    _showInterviews = !widget.eventsOnlyOnOpen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<_FetchResult<T>> _fetchPart<T>(
    Future<T> Function() request,
    String fallback,
  ) async {
    try {
      return _FetchResult(value: await request());
    } on ApiFailure catch (error) {
      if (error.statusCode == 401) rethrow;
      return _FetchResult(error: error.message);
    } catch (_) {
      return _FetchResult(error: fallback);
    }
  }

  Future<void> _load() async {
    final session = StudentSessionScope.of(context);
    setState(() {
      _loading = true;
      _eventsError = null;
      _interviewsError = null;
    });
    try {
      final results = await session.authenticated((token) async {
        final events = _fetchPart(
          () => session.api.myReservations(token),
          'Could not load event reservations. Please retry.',
        );
        final interviews = _fetchPart(
          () => session.api.interviewAppointments(token),
          'Could not load interview appointments. Please retry.',
        );
        return (events: await events, interviews: await interviews);
      });
      if (!mounted) return;
      _reservations = results.events.value ?? [];
      _eventsError = results.events.error;
      final response = results.interviews.value;
      final appointments = response?['appointments'];
      if (response == null) {
        _interviews = [];
        _interviewsError = results.interviews.error;
      } else if (appointments is List &&
          appointments.every((item) => item is JsonObject)) {
        _interviews = appointments.cast<JsonObject>();
        _interviewsError = null;
      } else {
        _interviews = [];
        _interviewsError =
            'Interview appointments returned an unexpected response.';
      }
    } on ApiFailure catch (error) {
      if (!mounted) return;
      _eventsError = error.message;
      _interviewsError = error.statusCode == 401 ? null : error.message;
    } catch (_) {
      if (!mounted) return;
      _eventsError = 'Could not load your calendar. Please retry.';
      _interviewsError = _eventsError;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<DateTime, Set<_CalendarKind>> _markers() {
    final result = <DateTime, Set<_CalendarKind>>{};
    if (_showEvents) {
      for (final reservation in _reservations) {
        final day = DateUtils.dateOnly(reservation.event.startsAt.toLocal());
        (result[day] ??= {}).add(_CalendarKind.event);
      }
    }
    if (_showInterviews) {
      for (final appointment in _interviews) {
        final day = DateUtils.dateOnly(_appointmentDate(appointment));
        (result[day] ??= {}).add(_CalendarKind.interview);
      }
    }
    return result;
  }

  List<_CalendarItem> _itemsForSelectedDay(BuildContext context) {
    final labels = MaterialLocalizations.of(context);
    final items = <_CalendarItem>[];
    if (_showEvents) {
      for (final reservation in _reservations) {
        final event = reservation.event;
        final local = event.startsAt.toLocal();
        if (!DateUtils.isSameDay(local, _selectedDay)) continue;
        items.add(
          _CalendarItem(
            kind: _CalendarKind.event,
            startsAt: local,
            title: event.title,
            subtitle:
                '${labels.formatTimeOfDay(TimeOfDay.fromDateTime(local))} · '
                '${reservationLabel(reservation)}',
            reservation: reservation,
          ),
        );
      }
    }
    if (_showInterviews) {
      for (final appointment in _interviews) {
        final date = _appointmentDate(appointment);
        if (!DateUtils.isSameDay(date, _selectedDay)) continue;
        final startsAt = switch (appointment['starts_at']) {
          final String value => DateTime.parse(value).toLocal(),
          _ => date,
        };
        final details = <String>[
          _interviewStatus(appointment['status']),
          if (appointment['starts_at'] == null)
            labels.formatFullDate(date)
          else
            labels.formatTimeOfDay(TimeOfDay.fromDateTime(startsAt)),
          if (appointment['cancellation_reason'] case final String reason)
            reason,
        ];
        items.add(
          _CalendarItem(
            kind: _CalendarKind.interview,
            startsAt: startsAt,
            title: appointment['club_name'] as String,
            subtitle: details.join('\n'),
            interview: appointment,
          ),
        );
      }
    }
    items.sort((a, b) => a.startsAt.compareTo(b.startsAt));
    return items;
  }

  void _changeMonth(int difference) {
    setState(() {
      final next = DateTime(
        _displayedMonth.year,
        _displayedMonth.month + difference,
      );
      final lastDay = DateTime(next.year, next.month + 1, 0).day;
      final day = _selectedDay.day > lastDay ? lastDay : _selectedDay.day;
      _displayedMonth = next;
      _selectedDay = DateTime(next.year, next.month, day);
    });
  }

  void _showToday() {
    final today = DateUtils.dateOnly(DateTime.now());
    setState(() {
      _displayedMonth = DateTime(today.year, today.month);
      _selectedDay = today;
    });
  }

  Future<void> _open(_CalendarItem item) async {
    if (item.reservation case final reservation?) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StudentEventDetailsScreen(event: reservation.event),
        ),
      );
    } else if (item.interview case final appointment?) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StudentInterviewScreen.forApplication(
            appointment['application_id'] as String,
            appointment['club_name'] as String,
          ),
        ),
      );
    }
    if (mounted && StudentSessionScope.of(context).signedIn) await _load();
  }

  Widget _monthCard(
    BuildContext context,
    Map<DateTime, Set<_CalendarKind>> markers,
  ) {
    final labels = MaterialLocalizations.of(context);
    final first = DateTime(_displayedMonth.year, _displayedMonth.month, 1);
    final offset = (first.weekday % 7 - labels.firstDayOfWeekIndex + 7) % 7;
    final weekdays = labels.narrowWeekdays;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: () => _changeMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      labels.formatMonthYear(_displayedMonth),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: () => _changeMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                TextButton(onPressed: _showToday, child: const Text('Today')),
              ],
            ),
            Row(
              children: [
                for (var day = 0; day < 7; day++)
                  Expanded(
                    child: Center(
                      child: Text(
                        weekdays[(labels.firstDayOfWeekIndex + day) % 7],
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: CampusColors.inkMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 42,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisExtent: 46,
              ),
              itemBuilder: (context, index) {
                final date = first.add(Duration(days: index - offset));
                final isCurrentMonth = date.month == _displayedMonth.month;
                final isSelected = DateUtils.isSameDay(date, _selectedDay);
                final isToday = DateUtils.isSameDay(date, DateTime.now());
                final kinds = markers[DateUtils.dateOnly(date)] ?? const {};
                final markerText = [
                  if (kinds.contains(_CalendarKind.event)) 'event',
                  if (kinds.contains(_CalendarKind.interview)) 'interview',
                ].join(' and ');
                return Semantics(
                  button: true,
                  selected: isSelected,
                  label:
                      '${labels.formatFullDate(date)}'
                      '${markerText.isEmpty ? '' : ', $markerText'}',
                  child: InkResponse(
                    key: ValueKey('calendar-day-${_dateKey(date)}'),
                    onTap: () => setState(() {
                      _selectedDay = DateUtils.dateOnly(date);
                      if (!isCurrentMonth) {
                        _displayedMonth = DateTime(date.year, date.month);
                      }
                    }),
                    radius: 24,
                    child: SizedBox(
                      height: 46,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? CampusColors.lavenderActive
                                  : null,
                              shape: BoxShape.circle,
                              border: isToday && !isSelected
                                  ? Border.all(color: CampusColors.purple)
                                  : null,
                            ),
                            child: Text(
                              '${date.day}',
                              style: TextStyle(
                                color: !isCurrentMonth
                                    ? CampusColors.inkMuted.withValues(
                                        alpha: 0.55,
                                      )
                                    : isSelected
                                    ? CampusColors.purpleDark
                                    : CampusColors.ink,
                                fontWeight: isSelected || isToday
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          SizedBox(
                            height: 5,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (kinds.contains(_CalendarKind.event))
                                  const _MarkerDot(color: CampusColors.purple),
                                if (kinds.contains(_CalendarKind.interview))
                                  const _MarkerDot(color: CampusColors.greenFg),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: [
                FilterChip(
                  label: const Text('Events'),
                  selected: _showEvents,
                  onSelected: (selected) =>
                      setState(() => _showEvents = selected),
                  selectedColor: CampusColors.purple,
                  backgroundColor: Colors.white,
                  checkmarkColor: Colors.white,
                  showCheckmark: true,
                  side: BorderSide(
                    color: _showEvents
                        ? CampusColors.purple
                        : CampusColors.line,
                  ),
                  labelStyle: TextStyle(
                    color: _showEvents ? Colors.white : CampusColors.purple,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                FilterChip(
                  label: const Text('Interviews'),
                  selected: _showInterviews,
                  onSelected: (selected) =>
                      setState(() => _showInterviews = selected),
                  selectedColor: CampusColors.purple,
                  backgroundColor: Colors.white,
                  checkmarkColor: Colors.white,
                  showCheckmark: true,
                  side: BorderSide(
                    color: _showInterviews
                        ? CampusColors.purple
                        : CampusColors.line,
                  ),
                  labelStyle: TextStyle(
                    color: _showInterviews ? Colors.white : CampusColors.purple,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!StudentSessionScope.of(context).signedIn) {
      return const ReservationSignInScreen();
    }
    final selectedItems = _itemsForSelectedDay(context);
    final markers = _markers();
    final labels = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Events Calendar'),
        actions: [
          IconButton(
            tooltip: 'Interview appointments',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const InterviewAppointmentsScreen(),
              ),
            ),
            icon: const Icon(Icons.list_alt_outlined),
          ),
          IconButton(
            tooltip: 'Refresh calendar',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: CampusSpacing.pagePadding,
            children: [
              CampusPhotoBanner(
                imageAsset: 'assets/images/campus/campus-header-reference.jpg',
                imageDescription: 'Illustrative campus calendar banner',
                height: 126,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Your campus calendar',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Events and interview appointments, together.',
                      style: TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (_loading) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              const SizedBox(height: 12),
              _monthCard(context, markers),
              if (_eventsError case final error?) ...[
                const SizedBox(height: 8),
                CampusFeedback(
                  'Event reservations: $error',
                  icon: Icons.error_outline,
                  retry: _loading ? null : _load,
                ),
              ],
              if (_interviewsError case final error?) ...[
                const SizedBox(height: 8),
                CampusFeedback(
                  'Interview appointments: $error',
                  icon: Icons.error_outline,
                  retry: _loading ? null : _load,
                ),
              ],
              const SizedBox(height: 4),
              CampusSectionHeader(title: labels.formatFullDate(_selectedDay)),
              if (_loading && selectedItems.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (selectedItems.isEmpty &&
                  _eventsError == null &&
                  _interviewsError == null)
                const CampusFeedback(
                  'No events or interviews on this day.',
                  icon: Icons.event_busy_outlined,
                )
              else if (selectedItems.isEmpty)
                const CampusFeedback(
                  'No calendar items are available for this day.',
                  icon: Icons.event_busy_outlined,
                ),
              for (final item in selectedItems)
                Card(
                  key: ValueKey(
                    item.kind == _CalendarKind.event
                        ? 'calendar-event-${item.reservation!.event.id}'
                        : 'calendar-interview-${item.interview!['application_id']}',
                  ),
                  child: ListTile(
                    leading: CampusIconTile(
                      item.kind == _CalendarKind.event
                          ? Icons.event_outlined
                          : Icons.badge_outlined,
                    ),
                    title: Text(item.title),
                    subtitle: Text(item.subtitle),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(item),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MarkerDot extends StatelessWidget {
  const _MarkerDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 1),
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: const SizedBox(width: 5, height: 5),
    ),
  );
}
