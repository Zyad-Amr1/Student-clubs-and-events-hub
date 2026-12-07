import 'package:campusconnect/core/input_text.dart';
import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:material_ui/material_ui.dart';

List<JsonObject> _items(JsonObject data, String key) =>
    (data[key] as List).cast<JsonObject>();

String _statusLabel(Object? status) => switch (status) {
  'confirmed' => 'Confirmed',
  'unscheduled' => 'Awaiting Schedule',
  'withdrawn' => 'Withdrawn',
  'attended' => 'Attended',
  'no_show' => 'No-show',
  'cancelled' => 'Cancelled',
  'expired' => 'Expired',
  _ => 'Unscheduled',
};

String _scheduleStatus(Object? status) => switch (status) {
  'proposed' => 'Draft',
  'confirmed' => 'Published',
  'attended' => 'Attended',
  'no_show' => 'No-show',
  'cancelled' => 'Cancelled',
  'expired' => 'Expired',
  _ => 'Unscheduled',
};

String _localTime(BuildContext context, String raw) {
  final local = DateTime.parse(raw).toLocal();
  final labels = MaterialLocalizations.of(context);
  return '${labels.formatMediumDate(local)} · ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

DateTime _dayInstant(String day, int minute) =>
    DateTime.parse('${day}T00:00:00Z').add(Duration(minutes: minute));

String _displayDay(BuildContext context, JsonObject day) {
  final anchor = day['display_starts_at'] as String?;
  final date = anchor == null
      ? DateTime.parse(day['day'] as String)
      : DateTime.parse(anchor).toLocal();
  return MaterialLocalizations.of(context).formatFullDate(date);
}

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

class _InterviewPage extends StatefulWidget {
  const _InterviewPage({
    required this.title,
    required this.load,
    required this.children,
  });

  final String title;
  final Future<JsonObject> Function(CampusApi, String) load;
  final List<Widget> Function(
    BuildContext,
    JsonObject,
    bool,
    Future<void> Function(Future<void> Function(CampusApi, String)),
  )
  children;

  @override
  State<_InterviewPage> createState() => _InterviewPageState();
}

class _InterviewPageState extends State<_InterviewPage> {
  JsonObject? _data;
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run();
    });
  }

  Future<void> _run([Future<void> Function(CampusApi, String)? action]) async {
    final session = StudentSessionScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (action != null) {
        await session.authenticated((token) => action(session.api, token));
      }
      final data = await session.authenticated(
        (token) => widget.load(session.api, token),
      );
      if (mounted) _data = data;
    } on ApiFailure catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'Could not load the interview information.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = StudentSessionScope.of(context).signedIn;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Refresh interviews',
            onPressed: _busy || !signedIn ? null : () => _run(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!signedIn)
              const Text('Sign in again to view interviews.')
            else ...[
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                CampusFeedback(
                  _error!,
                  icon: Icons.error_outline,
                  retry: _busy ? null : () => _run(),
                  retryLabel: 'Refresh and retry',
                ),
              if (_data case final data?)
                ...widget.children(
                  context,
                  data,
                  _busy,
                  (action) => _run(action),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class StudentInterviewScreen extends StatelessWidget {
  StudentInterviewScreen(MembershipApplication application, {super.key})
    : applicationId = application.id,
      clubName = application.clubName;

  const StudentInterviewScreen.forApplication({
    required this.applicationId,
    required this.clubName,
    super.key,
  });
  final String applicationId;
  final String clubName;

  @override
  Widget build(BuildContext context) => _InterviewPage(
    title: 'Interview Details',
    load: (api, token) => api.studentInterview(token, applicationId),
    children: (context, data, busy, change) {
      final booking = data['booking'] as JsonObject?;
      final status = booking?['status'];
      final hasAppointment = {
        'confirmed',
        'attended',
        'no_show',
      }.contains(status);
      final waiting = status == 'unscheduled';
      final days = _items(data, 'days');
      final applicationStatus = data['application_status'] as String?;
      final applicationLabel = switch (applicationStatus) {
        'interview_required' => 'Interview Required',
        'accepted' => 'Accepted',
        'rejected' => 'Application Rejected',
        _ => 'Application Pending',
      };
      return [
        CampusHeader(
          data['club_name'] as String? ?? clubName,
          'Your membership application and interview status are shown here.',
          icon: Icons.event_available_outlined,
        ),
        const SizedBox(height: CampusSpacing.field),
        CampusSectionHeader(title: 'Membership application'),
        CampusStatus(applicationLabel),
        const SizedBox(height: CampusSpacing.field),
        CampusSectionHeader(title: 'Interview appointment'),
        if (booking == null)
          const CampusFeedback(
            'No interview day is selected. Choose an available day to continue.',
            icon: Icons.event_available_outlined,
          )
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CampusStatus(_statusLabel(status)),
                  if (booking['day'] is String) ...[
                    const SizedBox(height: 10),
                    Text('Selected day · ${_displayDay(context, booking)}'),
                  ],
                  if (hasAppointment && booking['starts_at'] is String) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Start · ${_localTime(context, booking['starts_at'] as String)}',
                    ),
                    if (booking['ends_at'] is String)
                      Text(
                        'End · ${_localTime(context, booking['ends_at'] as String)}',
                      ),
                  ] else if (waiting) ...[
                    const SizedBox(height: 8),
                    const Text('Appointment time · Not assigned yet'),
                    const SizedBox(height: 4),
                    const Text(
                      'The Club Admin must publish the schedule before an appointment time is confirmed.',
                    ),
                  ],
                  if (status == 'cancelled') ...[
                    const SizedBox(height: 8),
                    const Text('This appointment is cancelled.'),
                    if (booking['starts_at'] case final String startsAt)
                      Text(
                        'Cancelled appointment · ${_localTime(context, startsAt)}',
                      ),
                    if (booking['cancellation_reason'] case final String reason)
                      Text('Reason · $reason'),
                  ],
                  if (status == 'expired') ...[
                    const SizedBox(height: 8),
                    const Text(
                      'This day ended without a published appointment. Choose another day.',
                    ),
                  ],
                  if (status == 'withdrawn') ...[
                    const SizedBox(height: 8),
                    const Text('Your previous day selection was withdrawn.'),
                  ],
                  if (status == 'attended' || status == 'no_show') ...[
                    const SizedBox(height: 8),
                    Text('Interview outcome · ${_statusLabel(status)}'),
                  ],
                  if (waiting) ...[
                    const SizedBox(height: CampusSpacing.field),
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: const Text('Withdraw day selection?'),
                                  content: const Text(
                                    'You will lose this interview day selection and will need to choose a day again.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(context, false),
                                      child: const Text('Keep Selection'),
                                    ),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(context, true),
                                      child: const Text('Withdraw Selection'),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed == true && context.mounted) {
                                await change(
                                  (api, token) => api.withdrawInterviewDay(
                                    token,
                                    applicationId,
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.person_remove_outlined),
                      label: const Text('Withdraw Selection'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        if (days.isNotEmpty) ...[
          const SizedBox(height: CampusSpacing.section),
          CampusSectionHeader(title: 'Available interview days'),
          for (final day in days)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _displayDay(context, day),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (booking?['day_id'] == day['id'])
                      CampusStatus(_statusLabel(status))
                    else if (day['can_select'] == false)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              day['availability_message'] as String? ??
                                  'This day is unavailable.',
                            ),
                          ),
                        ],
                      )
                    else
                      Text('${day['seats_available']} places available'),
                    if (booking?['day_id'] != day['id']) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: busy || day['can_select'] == false
                              ? null
                              : () => change(
                                  (api, token) => api.selectInterviewDay(
                                    token,
                                    applicationId,
                                    day['id'] as String,
                                  ),
                                ),
                          icon: const Icon(Icons.event_available_outlined),
                          label: const Text('Choose Interview Day'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ] else if (booking == null ||
            status == 'expired' ||
            status == 'cancelled') ...[
          const SizedBox(height: CampusSpacing.field),
          const CampusFeedback(
            'No published interview days are available. Check again later or contact the club.',
            icon: Icons.event_busy_outlined,
          ),
        ],
      ];
    },
  );
}

enum _InterviewTab { applicants, schedule }

enum _ApplicantFilter { all, awaitingDay, unscheduled, scheduled }

enum _AppointmentFilter { all, drafts, published, needsTime, history }

class AdminInterviewDaysScreen extends StatefulWidget {
  const AdminInterviewDaysScreen(this.club, {super.key});
  final ManagedClub club;

  @override
  State<AdminInterviewDaysScreen> createState() =>
      _AdminInterviewDaysScreenState();
}

class _AdminInterviewDaysScreenState extends State<AdminInterviewDaysScreen> {
  List<JsonObject> _days = const [];
  List<MembershipApplication> _applications = const [];
  JsonObject? _schedule;
  String? _selectedDayId;
  _InterviewTab _tab = _InterviewTab.applicants;
  _ApplicantFilter _applicantFilter = _ApplicantFilter.all;
  _AppointmentFilter _appointmentFilter = _AppointmentFilter.all;
  final Set<String> _uncheckedDrafts = {};
  bool _busy = true;
  bool _scheduleBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  String get _todayUtc =>
      DateTime.now().toUtc().toIso8601String().substring(0, 10);

  JsonObject? get _selectedDay {
    for (final day in _days) {
      if (day['id'] == _selectedDayId) return day;
    }
    return null;
  }

  bool _isUpcoming(JsonObject day) =>
      day['cancelled'] != true &&
      (day['day'] as String).compareTo(_todayUtc) >= 0;

  List<JsonObject> get _upcomingDays => _days.where(_isUpcoming).toList();

  Future<({List<JsonObject> days, List<MembershipApplication> applications})>
  _fetchOverview() async {
    final session = StudentSessionScope.of(context);
    return session.authenticated((token) async {
      final daysResponse = await session.api.interviewDays(
        token,
        widget.club.id,
      );
      final days = _items(daysResponse, 'days');
      final applications = <MembershipApplication>[];
      var page = 1;
      bool more;
      do {
        final result = await session.api.applications(
          token,
          clubId: widget.club.id,
          page: page,
        );
        applications.addAll(result.items);
        more = result.more;
        page++;
      } while (more);
      return (days: days, applications: applications);
    });
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final overview = await _fetchOverview();
      var selected = _selectedDayId;
      if (!overview.days.any((day) => day['id'] == selected)) {
        selected = overview.days.isEmpty
            ? null
            : overview.days.where(_isUpcoming).firstOrNull?['id'] as String? ??
                  overview.days.last['id'] as String;
      }
      if (!mounted) return;
      setState(() {
        _days = overview.days;
        _applications = overview.applications;
        _selectedDayId = selected;
      });
      if (_tab == _InterviewTab.schedule && selected != null) {
        await _refreshSchedule();
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not load interview management.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshSchedule() async {
    final day = _selectedDay;
    if (day == null) {
      setState(() => _schedule = null);
      return;
    }
    setState(() {
      _scheduleBusy = true;
      _error = null;
    });
    try {
      final session = StudentSessionScope.of(context);
      final data = await session.authenticated(
        (token) => session.api.interviewSchedule(
          token,
          widget.club.id,
          day['id'] as String,
        ),
      );
      if (mounted) setState(() => _schedule = data);
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load this schedule.');
    } finally {
      if (mounted) setState(() => _scheduleBusy = false);
    }
  }

  Future<void> _runAction(
    Future<void> Function(CampusApi api, String token) action,
  ) async {
    final session = StudentSessionScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await session.authenticated((token) => action(session.api, token));
      await _refresh();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'The interview change could not be saved.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editDay([JsonObject? day]) async {
    final setup = await Navigator.of(context)
        .push<({String date, JsonObject data})>(
          MaterialPageRoute(builder: (_) => _DayForm(day)),
        );
    if (setup == null || !mounted) return;
    await _runAction(
      (api, token) => api
          .saveInterviewDay(token, widget.club.id, setup.date, setup.data)
          .then((_) {}),
    );
  }

  Future<void> _cancel(JsonObject target) async {
    final day = _selectedDay;
    if (day == null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            _CancelInterviewScreen(widget.club.id, day['id'] as String, target),
      ),
    );
    if (changed == true && mounted) {
      setState(() => _appointmentFilter = _AppointmentFilter.all);
      await _refresh();
    }
  }

  int get _awaitingDayCount => _applications.where((application) {
    final booking = application.interviewBooking;
    return application.status == 'interview_required' &&
        (booking == null || booking['day_id'] == null);
  }).length;

  int get _unscheduledCount => _applications.where((application) {
    final booking = application.interviewBooking;
    return application.status == 'interview_required' &&
        booking != null &&
        {'unscheduled', 'expired', 'cancelled'}.contains(booking['status']);
  }).length;

  int get _scheduledCount => _applications.where((application) {
    final booking = application.interviewBooking;
    return application.status == 'interview_required' &&
        booking != null &&
        {'confirmed', 'attended', 'no_show'}.contains(booking['status']);
  }).length;

  bool _matchesApplicant(MembershipApplication application) {
    final booking = application.interviewBooking;
    return switch (_applicantFilter) {
      _ApplicantFilter.all => true,
      _ApplicantFilter.awaitingDay =>
        application.status == 'interview_required' &&
            (booking == null || booking['day_id'] == null),
      _ApplicantFilter.unscheduled =>
        application.status == 'interview_required' &&
            booking != null &&
            {'unscheduled', 'expired', 'cancelled'}.contains(booking['status']),
      _ApplicantFilter.scheduled =>
        application.status == 'interview_required' &&
            booking != null &&
            {'confirmed', 'attended', 'no_show'}.contains(booking['status']),
    };
  }

  String _applicantStatus(MembershipApplication application) {
    final booking = application.interviewBooking;
    if (application.status != 'interview_required') {
      return application.statusLabel;
    }
    if (booking == null || booking['day_id'] == null) {
      return 'Awaiting day selection';
    }
    return switch (booking['status']) {
      'confirmed' => 'Scheduled',
      'unscheduled' => 'Unscheduled',
      'attended' => 'Attended',
      'no_show' => 'No-show',
      'cancelled' => 'Appointment cancelled',
      'expired' => 'Day ended',
      _ => application.statusLabel,
    };
  }

  String _applicantDetails(BuildContext context, MembershipApplication app) {
    final booking = app.interviewBooking;
    final day = booking?['day'] as String?;
    final starts = booking?['starts_at'] as String?;
    return [
      _applicantStatus(app),
      if (day != null) _displayDay(context, {'day': day}),
      if (starts != null) _localTime(context, starts),
    ].join(' · ');
  }

  void _openSchedule(String dayId) {
    setState(() {
      _selectedDayId = dayId;
      _tab = _InterviewTab.schedule;
      _appointmentFilter = _AppointmentFilter.all;
    });
    _refreshSchedule();
  }

  Future<void> _selectTab(_InterviewTab tab) async {
    setState(() => _tab = tab);
    if (tab == _InterviewTab.schedule) await _refreshSchedule();
  }

  String _nextActionLabel() =>
      _upcomingDays.isEmpty ? 'Create interview day' : 'Open schedule';

  void _nextAction() {
    if (_upcomingDays.isEmpty) {
      _editDay();
    } else {
      _selectTab(_InterviewTab.schedule);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedDay = _selectedDay;
    final selectedIsCancelled = selectedDay?['cancelled'] == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Interview management'),
        actions: [
          IconButton(
            tooltip: 'Refresh interviews',
            onPressed: _busy || _scheduleBusy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            tooltip: 'Interview day actions',
            onSelected: (action) {
              switch (action) {
                case 'create':
                  _editDay();
                  break;
                case 'edit':
                  if (selectedDay != null) _editDay(selectedDay);
                  break;
                case 'cancel':
                  _cancel({'scope': 'day'});
                  break;
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'create', child: Text('Create day')),
              if (selectedDay != null && !selectedIsCancelled)
                const PopupMenuItem(
                  value: 'edit',
                  child: Text('Edit availability'),
                ),
              if (selectedDay != null && !selectedIsCancelled) ...[
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'cancel',
                  child: Text(
                    'Cancel interview day',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Text(
                  widget.club.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                if (_days.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: _selectedDayId,
                    decoration: const InputDecoration(
                      labelText: 'Interview day',
                      isDense: true,
                    ),
                    items: [
                      for (final day in _days)
                        DropdownMenuItem(
                          value: day['id'] as String,
                          child: Text(
                            '${_displayDay(context, day)}${day['cancelled'] == true ? ' · Cancelled' : ''}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _busy || _scheduleBusy
                        ? null
                        : (value) {
                            if (value == null) return;
                            setState(() {
                              _selectedDayId = value;
                              _schedule = null;
                              _appointmentFilter = _AppointmentFilter.all;
                            });
                            if (_tab == _InterviewTab.schedule) {
                              _refreshSchedule();
                            }
                          },
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Chip(label: Text('${_applications.length} applicants')),
                    Chip(label: Text('$_awaitingDayCount awaiting day')),
                    Chip(label: Text('$_unscheduledCount unscheduled')),
                    Chip(label: Text('$_scheduledCount scheduled')),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _nextAction,
                    icon: Icon(
                      _upcomingDays.isEmpty
                          ? Icons.add_circle_outline
                          : Icons.schedule_outlined,
                    ),
                    label: Text(_nextActionLabel()),
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedButton<_InterviewTab>(
                  segments: const [
                    ButtonSegment(
                      value: _InterviewTab.applicants,
                      label: Text('Applicants'),
                      icon: Icon(Icons.people_outline),
                    ),
                    ButtonSegment(
                      value: _InterviewTab.schedule,
                      label: Text('Schedule'),
                      icon: Icon(Icons.event_note_outlined),
                    ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: _busy
                      ? null
                      : (selection) => _selectTab(selection.first),
                ),
                if (_busy || _scheduleBusy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  CampusFeedback(
                    _error!,
                    icon: Icons.error_outline,
                    retry: _busy || _scheduleBusy ? null : _refresh,
                    retryLabel: 'Refresh and retry',
                  ),
                ],
                const SizedBox(height: 12),
                if (_tab == _InterviewTab.applicants)
                  ..._buildApplicants(context)
                else
                  ..._buildSchedule(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildApplicants(BuildContext context) {
    final filtered = _applications.where(_matchesApplicant).toList();
    final filters = <(_ApplicantFilter, String, int)>[
      (_ApplicantFilter.all, 'All', _applications.length),
      (_ApplicantFilter.awaitingDay, 'Awaiting day', _awaitingDayCount),
      (_ApplicantFilter.unscheduled, 'Unscheduled', _unscheduledCount),
      (_ApplicantFilter.scheduled, 'Scheduled', _scheduledCount),
    ];
    return [
      Wrap(
        spacing: 8,
        runSpacing: 0,
        children: [
          for (final (filter, label, count) in filters)
            ChoiceChip(
              label: Text('$label · $count'),
              selected: _applicantFilter == filter,
              onSelected: _busy
                  ? null
                  : (_) => setState(() => _applicantFilter = filter),
            ),
        ],
      ),
      if (filtered.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            _applications.isEmpty
                ? 'No applicants yet.'
                : 'No applicants in this group.',
          ),
        ),
      for (final application in filtered)
        Builder(
          builder: (context) {
            final dayId = application.interviewBooking?['day_id'] as String?;
            return Card(
              margin: const EdgeInsets.only(top: 6),
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(application.applicantName),
                subtitle: Text(_applicantDetails(context, application)),
                trailing: dayId != null
                    ? IconButton(
                        tooltip: 'Open selected interview day',
                        onPressed: _busy ? null : () => _openSchedule(dayId),
                        icon: const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 18,
                        ),
                      )
                    : null,
              ),
            );
          },
        ),
    ];
  }

  List<Widget> _buildSchedule(BuildContext context) {
    final day = _selectedDay;
    if (day == null) {
      return [
        const Text('No interview days yet.'),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _editDay(),
          icon: const Icon(Icons.add),
          label: const Text('Create interview day'),
        ),
      ];
    }
    final data = _schedule;
    if (data == null) {
      return [
        if (!_scheduleBusy)
          OutlinedButton.icon(
            onPressed: _busy ? null : _refreshSchedule,
            icon: const Icon(Icons.refresh),
            label: const Text('Load schedule'),
          ),
      ];
    }
    final slots = _items(data, 'slots');
    final proposed = slots
        .where((slot) => slot['status'] == 'proposed')
        .toList();
    final published = slots
        .where((slot) => slot['status'] == 'confirmed')
        .length;
    final unscheduled = slots
        .where((slot) => slot['status'] == 'unscheduled')
        .length;
    final history = slots
        .where(
          (slot) => {
            'attended',
            'no_show',
            'cancelled',
            'expired',
          }.contains(slot['status']),
        )
        .length;
    final publishableCount = proposed
        .where((slot) => !_uncheckedDrafts.contains(slot['selection_id']))
        .length;
    final visible =
        slots.where((slot) {
          final status = slot['status'];
          return switch (_appointmentFilter) {
            _AppointmentFilter.all => true,
            _AppointmentFilter.drafts => status == 'proposed',
            _AppointmentFilter.published => status == 'confirmed',
            _AppointmentFilter.needsTime => status == 'unscheduled',
            _AppointmentFilter.history => {
              'attended',
              'no_show',
              'cancelled',
              'expired',
            }.contains(status),
          };
        }).toList()..sort((a, b) {
          final first = a['starts_at'] as String?;
          final second = b['starts_at'] as String?;
          if (first == null) return second == null ? 0 : 1;
          if (second == null) return -1;
          return DateTime.parse(first).compareTo(DateTime.parse(second));
        });
    final cancelled = data['cancelled'] == true;
    final breaks = day['break_minutes'] as int? ?? 0;
    final duration = day['duration_minutes'] as int? ?? 0;
    final selected = day['selected'] as int? ?? slots.length;
    final capacity = day['capacity'] as int? ?? 0;
    final filters = <(_AppointmentFilter, String, int)>[
      (_AppointmentFilter.all, 'All', slots.length),
      (_AppointmentFilter.drafts, 'Drafts', proposed.length),
      (_AppointmentFilter.published, 'Published', published),
      (_AppointmentFilter.needsTime, 'Needs time', unscheduled),
      (_AppointmentFilter.history, 'History', history),
    ];
    final children = <Widget>[
      Text(
        '$selected of $capacity selected · $duration min interviews · $breaks min break',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 8),
      if (cancelled)
        const CampusFeedback(
          'This interview day is cancelled. Its appointment history remains available.',
          icon: Icons.event_busy_outlined,
        )
      else ...[
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (filter, label, count) in filters)
              ChoiceChip(
                label: Text('$label · $count'),
                selected: _appointmentFilter == filter,
                onSelected: (_) => setState(() => _appointmentFilter = filter),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _busy || _scheduleBusy ? null : _refreshSchedule,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: const Text('Generate schedule'),
            ),
            FilledButton.icon(
              onPressed: _busy || _scheduleBusy || proposed.isEmpty
                  ? null
                  : () => _publish(proposed),
              icon: const Icon(Icons.publish_outlined),
              label: Text('Publish schedule · $publishableCount'),
            ),
          ],
        ),
      ],
      if (visible.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            slots.isEmpty
                ? 'No appointments have been selected for this day.'
                : 'No appointments in this group.',
          ),
        ),
      for (var index = 0; index < visible.length; index++) ...[
        if (index > 0)
          _breakBetween(context, visible[index - 1], visible[index]),
        _appointmentCard(context, visible[index], cancelled: cancelled),
      ],
      if ((data['periods'] as List).isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(
            'Availability periods · ${(data['periods'] as List).length}',
          ),
          children: [
            for (final period in _items(data, 'periods'))
              ListTile(
                dense: true,
                title: Text(_periodLabel(context, day, period)),
                trailing: !cancelled
                    ? PopupMenuButton<String>(
                        tooltip: 'Availability period actions',
                        onSelected: (_) =>
                            _cancel({'scope': 'period', 'period': period}),
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'cancel',
                            child: Text(
                              'Cancel period',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        ],
                      )
                    : null,
              ),
          ],
        ),
      if (_items(data, 'cancellations').isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(
            'Cancellation history · ${_items(data, 'cancellations').length}',
          ),
          children: [
            for (final audit in _items(data, 'cancellations'))
              ListTile(
                dense: true,
                leading: const Icon(Icons.history),
                title: Text(audit['reason'] as String),
                subtitle: Text(
                  _localTime(context, audit['created_at'] as String),
                ),
              ),
          ],
        ),
    ];
    return children;
  }

  Widget _breakBetween(
    BuildContext context,
    JsonObject previous,
    JsonObject next,
  ) {
    final end = previous['ends_at'] as String?;
    final start = next['starts_at'] as String?;
    if (end == null || start == null) return const SizedBox(height: 6);
    final minutes = DateTime.parse(start)
        .difference(DateTime.parse(end))
        .inMinutes;
    if (minutes <= 0) return const SizedBox(height: 6);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.coffee_outlined, size: 16),
          const SizedBox(width: 6),
          Text(
            'Break · $minutes min',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _appointmentCard(
    BuildContext context,
    JsonObject slot, {
    required bool cancelled,
  }) {
    final status = slot['status'];
    final start = slot['starts_at'] as String?;
    final end = slot['ends_at'] as String?;
    final ended =
        end != null && !DateTime.parse(end).toLocal().isAfter(DateTime.now());
    final actions = <PopupMenuEntry<String>>[];
    if (status == 'confirmed' && !cancelled) {
      actions.add(
        const PopupMenuItem(value: 'cancel', child: Text('Cancel appointment')),
      );
      if (ended) {
        actions.add(const PopupMenuDivider());
        actions.add(
          const PopupMenuItem(
            value: 'attended',
            child: Text('Record attended'),
          ),
        );
        actions.add(
          const PopupMenuItem(value: 'no_show', child: Text('Record no-show')),
        );
      }
    }
    return Card(
      margin: const EdgeInsets.only(top: 4),
      child: ListTile(
        leading: Icon(switch (status) {
          'confirmed' => Icons.event_available_outlined,
          'proposed' => Icons.schedule_outlined,
          'unscheduled' => Icons.hourglass_empty_rounded,
          'attended' => Icons.check_circle_outline,
          'no_show' => Icons.person_off_outlined,
          _ => Icons.history,
        }),
        title: Text(slot['applicant_name'] as String),
        subtitle: Text(
          [
            _scheduleStatus(status),
            if (start != null && end != null)
              '${_localTime(context, start)} – ${_localTime(context, end)}',
            if (slot['unscheduled_reason'] case final String reason) reason,
            if (slot['cancellation_reason'] case final String reason) reason,
          ].join('\n'),
        ),
        trailing: status == 'proposed'
            ? Checkbox(
                value: !_uncheckedDrafts.contains(slot['selection_id']),
                semanticLabel:
                    'Include ${slot['applicant_name']} in publication',
                onChanged: _busy
                    ? null
                    : (checked) => setState(() {
                        final id = slot['selection_id'] as String;
                        if (checked == true) {
                          _uncheckedDrafts.remove(id);
                        } else {
                          _uncheckedDrafts.add(id);
                        }
                      }),
              )
            : actions.isNotEmpty
            ? PopupMenuButton<String>(
                tooltip: 'Appointment actions',
                onSelected: (value) {
                  if (value == 'cancel') {
                    _cancel({
                      'scope': 'appointment',
                      'selection_id': slot['selection_id'],
                    });
                  } else {
                    _recordAttendance(slot, value);
                  }
                },
                itemBuilder: (_) => actions,
              )
            : null,
      ),
    );
  }

  String _periodLabel(BuildContext context, JsonObject day, JsonObject period) {
    final date = day['day'] as String;
    final start = _dayInstant(
      date,
      period['start_minute'] as int,
    ).toIso8601String();
    final end = _dayInstant(
      date,
      period['end_minute'] as int,
    ).toIso8601String();
    return '${_localTime(context, start)} – ${_localTime(context, end)}';
  }

  Future<void> _publish(List<JsonObject> proposed) async {
    final day = _selectedDay;
    if (day == null) return;
    final publishable = proposed
        .where((slot) => !_uncheckedDrafts.contains(slot['selection_id']))
        .toList();
    if (publishable.isEmpty) return;
    await _runAction(
      (api, token) =>
          api.publishInterviews(token, widget.club.id, day['id'] as String, [
            for (final slot in publishable)
              {
                'selection_id': slot['selection_id'],
                'starts_at': slot['starts_at'],
                'ends_at': slot['ends_at'],
              },
          ]),
    );
    _uncheckedDrafts.clear();
  }

  Future<void> _recordAttendance(JsonObject slot, String status) async {
    final day = _selectedDay;
    if (day == null) return;
    final label = status == 'attended' ? 'Attended' : 'No-show';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Record $label?'),
        content: Text('Record $label for ${slot['applicant_name']}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Record $label'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _runAction(
        (api, token) => api.recordInterviewAttendance(
          token,
          widget.club.id,
          day['id'] as String,
          slot['selection_id'] as String,
          status,
        ),
      );
    }
  }
}

class _DayForm extends StatefulWidget {
  const _DayForm(this.day);
  final JsonObject? day;

  @override
  State<_DayForm> createState() => _DayFormState();
}

class _DayFormState extends State<_DayForm> {
  late final _capacity = TextEditingController(
    text: widget.day?['capacity']?.toString(),
  );
  late int _duration = widget.day?['duration_minutes'] as int? ?? 20;
  late int _breakMinutes = widget.day?['break_minutes'] as int? ?? 5;
  late DateTime? _date =
      _periods.firstOrNull?.start ??
      (widget.day == null
          ? null
          : DateTime.parse(widget.day!['day'] as String));
  late List<({DateTime start, DateTime end})> _periods = widget.day == null
      ? []
      : [
          for (final period in _items(widget.day!, 'periods'))
            (
              start: _dayInstant(
                widget.day!['day'] as String,
                period['start_minute'] as int,
              ).toLocal(),
              end: _dayInstant(
                widget.day!['day'] as String,
                period['end_minute'] as int,
              ).toLocal(),
            ),
        ];
  String? _error;

  @override
  void dispose() {
    _capacity.dispose();
    super.dispose();
  }

  DateTime _at(DateTime date, TimeOfDay time) =>
      DateTime(date.year, date.month, date.day, time.hour, time.minute);

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(now.year + 10),
    );
    if (!mounted || date == null) return;
    setState(() {
      _date = date;
      if (_periods.isEmpty) {
        _periods.add((
          start: _at(date, const TimeOfDay(hour: 9, minute: 0)),
          end: _at(date, const TimeOfDay(hour: 11, minute: 0)),
        ));
      } else {
        _periods = [
          for (final period in _periods)
            (
              start: _at(date, TimeOfDay.fromDateTime(period.start)),
              end: _at(date, TimeOfDay.fromDateTime(period.end)),
            ),
        ];
      }
    });
  }

  Future<void> _pickTime(int index, {required bool start}) async {
    final period = _periods[index];
    final value = start ? period.start : period.end;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(value),
    );
    if (!mounted || time == null) return;
    setState(() {
      _error = null;
      _periods[index] = start
          ? (start: _at(value, time), end: period.end)
          : (start: period.start, end: _at(value, time));
    });
  }

  int get _slots => _periods.fold(0, (total, period) {
    final length = period.end.difference(period.start).inMinutes;
    final cycle = _duration + _breakMinutes;
    return total + (length > 0 ? (length + _breakMinutes) ~/ cycle : 0);
  });

  void _save() {
    final selected = _date;
    final applicants = int.tryParse(_capacity.text.trim());
    if (selected == null ||
        applicants == null ||
        applicants < 1 ||
        applicants > 2147483647) {
      setState(
        () => _error =
            'Choose a date and enter a positive maximum number of applicants.',
      );
      return;
    }
    final periods = [..._periods]..sort((a, b) => a.start.compareTo(b.start));
    final day =
        widget.day?['day'] as String? ??
        _dateKey((periods.firstOrNull?.start ?? selected).toUtc());
    final base = _dayInstant(day, 0);
    final setup = <JsonObject>[];
    DateTime? previousEnd;
    for (final period in periods) {
      final start = period.start.difference(base).inMinutes;
      final end = period.end.difference(base).inMinutes;
      if (start < 0 || end > 1440) {
        setState(
          () => _error = 'These hours cannot be saved together. Use separate interview days for the early and late periods.',
        );
        return;
      }
      if (end - start < _duration ||
          (previousEnd != null && period.start.isBefore(previousEnd))) {
        setState(
          () => _error = 'Choose hours that do not overlap. Each period must fit at least one interview.',
        );
        return;
      }
      previousEnd = period.end;
      setup.add({'start_minute': start, 'end_minute': end});
    }
    Navigator.of(context).pop((
      date: day,
      data: <String, dynamic>{
        'capacity': applicants,
        'duration_minutes': _duration,
        'break_minutes': _breakMinutes,
        'periods': setup,
      },
    ));
  }

  @override
  Widget build(BuildContext context) {
    final labels = MaterialLocalizations.of(context);
    final durations = {10, 15, 20, 30, 45, 60, _duration}.toList()..sort();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.day == null ? 'Create Interview Day' : 'Edit Availability',
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: CampusSpacing.pagePadding,
          children: [
            CampusHeader(
              widget.day == null
                  ? 'Configure interview availability'
                  : 'Update interview availability',
              'Choose the date, interview periods, duration, break and applicant capacity. Students can select the day after availability is saved.',
              icon: Icons.event_available_outlined,
            ),
            const SizedBox(height: CampusSpacing.field),
            OutlinedButton.icon(
              onPressed: widget.day == null ? _pickDate : null,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                _date == null
                    ? 'Choose interview date'
                    : labels.formatFullDate(_date!),
              ),
            ),
            for (var i = 0; i < _periods.length; i++) ...[
              const SizedBox(height: CampusSpacing.field),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Availability period ${i + 1}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => _pickTime(i, start: true),
                            icon: const Icon(Icons.play_arrow_outlined),
                            label: Text(
                              'Starts ${_time(i, start: true, labels: labels)}',
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _pickTime(i, start: false),
                            icon: const Icon(Icons.stop_outlined),
                            label: Text(
                              'Ends ${_time(i, start: false, labels: labels)}',
                            ),
                          ),
                        ],
                      ),
                      if (i > 0 || widget.day != null)
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton.icon(
                            onPressed: () =>
                                setState(() => _periods.removeAt(i)),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Remove period'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            if (_date case final date?)
              ExpansionTile(
                title: const Text('Additional availability periods'),
                subtitle: const Text(
                  'Add a separate time window for this day.',
                ),
                children: [
                  TextButton.icon(
                    onPressed: _periods.length >= 48
                        ? null
                        : () => setState(
                            () => _periods.add((
                              start: _at(
                                date,
                                const TimeOfDay(hour: 13, minute: 0),
                              ),
                              end: _at(
                                date,
                                const TimeOfDay(hour: 15, minute: 0),
                              ),
                            )),
                          ),
                    icon: const Icon(Icons.add),
                    label: const Text('Add period'),
                  ),
                ],
              ),
            const SizedBox(height: CampusSpacing.field),
            DropdownButtonFormField<int>(
              initialValue: _duration,
              isExpanded: true,
              decoration: const InputDecoration(
                hintText: 'Interview duration',
                prefixIcon: Icon(Icons.schedule_outlined),
              ),
              items: [
                for (final duration in durations)
                  DropdownMenuItem(
                    value: duration,
                    child: Text('$duration minutes'),
                  ),
              ],
              onChanged: (value) => setState(() => _duration = value!),
            ),
            const SizedBox(height: CampusSpacing.field),
            DropdownButtonFormField<int>(
              initialValue: _breakMinutes,
              isExpanded: true,
              decoration: const InputDecoration(
                hintText: 'Break between interviews',
                prefixIcon: Icon(Icons.coffee_outlined),
              ),
              items: [
                for (final minutes in {
                  0,
                  5,
                  10,
                  15,
                  20,
                  _breakMinutes,
                }.toList()..sort())
                  DropdownMenuItem(
                    value: minutes,
                    child: Text('$minutes minutes between interviews'),
                  ),
              ],
              onChanged: (value) => setState(() => _breakMinutes = value!),
            ),
            const SizedBox(height: CampusSpacing.field),
            TextField(
              controller: _capacity,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: 'Maximum applicants'),
            ),
            const SizedBox(height: CampusSpacing.field),
            Text(
              'Maximum from these periods: $_slots appointments',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Unscheduled applicants remain visible. Extend availability and generate the schedule again when more time is available.',
            ),
            if (_error case final error?)
              CampusFeedback(error, icon: Icons.error_outline),
            const SizedBox(height: CampusSpacing.section),
            FilledButton(
              onPressed: _save,
              child: Text(
                widget.day == null
                    ? 'Create and publish availability'
                    : 'Save availability changes',
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _time(
    int index, {
    required bool start,
    required MaterialLocalizations labels,
  }) {
    final period = _periods[index];
    return labels.formatTimeOfDay(
      TimeOfDay.fromDateTime(start ? period.start : period.end),
    );
  }
}

class InterviewAppointmentsScreen extends StatelessWidget {
  const InterviewAppointmentsScreen({super.key});

  @override
  Widget build(BuildContext context) => _InterviewPage(
    title: 'Interview Calendar',
    load: (api, token) => api.interviewAppointments(token),
    children: (context, data, busy, change) {
      final items = _items(data, 'appointments');
      return [
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const InterviewNoticesScreen(),
              ),
            ),
            icon: const Icon(Icons.notifications_outlined),
            label: const Text('Interview notifications'),
          ),
        ),
        if (items.isEmpty) const Text('No interview appointments yet.'),
        for (final item in items)
          Card(
            child: ListTile(
              leading: const Icon(Icons.event_available_outlined),
              title: Text(item['club_name'] as String),
              subtitle: Text(
                [
                  _statusLabel(item['status']),
                  if (item['starts_at'] case final String start)
                    _localTime(context, start)
                  else
                    _displayDay(context, item),
                  if (item['ends_at'] case final String end)
                    'Ends ${_localTime(context, end)}',
                  if (item['cancellation_reason'] case final String reason)
                    reason,
                ].join('\n'),
              ),
              onTap: () => _openBooking(context, item),
            ),
          ),
      ];
    },
  );
}

void _openBooking(BuildContext context, JsonObject item) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StudentInterviewScreen.forApplication(
        applicationId: item['application_id'] as String,
        clubName: item['club_name'] as String,
      ),
    ),
  );
}

class InterviewNoticesScreen extends StatelessWidget {
  const InterviewNoticesScreen({super.key});

  @override
  Widget build(BuildContext context) => _InterviewPage(
    title: 'Interview Notifications',
    load: (api, token) => api.interviewNotices(token),
    children: (context, data, busy, change) {
      final notices = _items(data, 'notices');
      return [
        if (notices.isEmpty) const Text('No interview notifications yet.'),
        for (final notice in notices)
          Card(
            child: ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: Text(notice['message'] as String),
              subtitle: Text(
                _localTime(context, notice['created_at'] as String),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openBooking(context, notice),
            ),
          ),
      ];
    },
  );
}

class _CancelInterviewScreen extends StatefulWidget {
  const _CancelInterviewScreen(this.club, this.day, this.target);
  final String club, day;
  final JsonObject target;

  @override
  State<_CancelInterviewScreen> createState() => _CancelInterviewScreenState();
}

class _CancelInterviewScreenState extends State<_CancelInterviewScreen> {
  final _reason = TextEditingController();
  Future<JsonObject>? _preview;
  bool _submitting = false;
  bool _stale = false;
  String? _error;
  String? _reasonLengthError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preview ??= _fetch();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<JsonObject> _fetch() {
    final session = StudentSessionScope.of(context);
    return session.authenticated(
      (token) => session.api.previewInterviewCancellation(
        token,
        widget.club,
        widget.day,
        widget.target,
      ),
    );
  }

  void _refresh() => setState(() {
    _preview = _fetch();
    _error = null;
    _stale = false;
  });

  Future<void> _cancel(String previewToken) async {
    final reason = _reason.text.trim();
    if (_reason.text.length > 1000) {
      setState(
        () => _reasonLengthError =
            'Cancellation reason cannot exceed 1000 characters.',
      );
      return;
    }
    if (reason.isEmpty) {
      setState(() => _error = 'Enter a reason the affected students can see.');
      return;
    }
    final session = StudentSessionScope.of(context);
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await session.authenticated(
        (token) => session.api.cancelInterview(
          token,
          widget.club,
          widget.day,
          widget.target,
          previewToken,
          reason,
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Cancellation saved.')));
      Navigator.pop(context, true);
    } on ApiFailure catch (error) {
      _error = error.message;
      _stale = error.statusCode == 409;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Confirm Interview Cancellation')),
    body: FutureBuilder<JsonObject>(
      future: _preview,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(snapshot.error.toString()),
                TextButton(onPressed: _refresh, child: const Text('Try again')),
              ],
            ),
          );
        }
        final data = snapshot.data!;
        final affected = _items(data, 'affected');
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('${affected.length} affected students'),
            if (affected.isEmpty) const Text('No students will be notified.'),
            for (final item in affected)
              ListTile(
                title: Text(item['applicant_name'] as String),
                subtitle: Text(_statusLabel(item['status'])),
              ),
            TextField(
              controller: _reason,
              inputFormatters: humanTextFormatters,
              enabled: !_submitting,
              maxLines: 3,
              onChanged: (value) => setState(() {
                _reasonLengthError = value.length > 1000
                    ? 'Cancellation reason cannot exceed 1000 characters.'
                    : null;
                if (value.trim().isNotEmpty &&
                    _error == 'Enter a reason the affected students can see.') {
                  _error = null;
                }
              }),
              decoration: InputDecoration(
                hintText: 'Cancellation reason shown to students',
                errorText: _reasonLengthError,
              ),
            ),
            if (_error case final error?) Text(error),
            if (_stale)
              TextButton(
                onPressed: _refresh,
                child: const Text('Refresh affected students'),
              ),
            if (_submitting) const LinearProgressIndicator(),
            FilledButton(
              onPressed: _submitting || _stale || _reasonLengthError != null
                  ? null
                  : () => _cancel(data['preview_token'] as String),
              child: const Text('Confirm cancellation'),
            ),
          ],
        );
      },
    ),
  );
}
