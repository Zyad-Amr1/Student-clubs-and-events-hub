import 'dart:async';

import 'package:campusconnect/core/input_text.dart';
import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:material_ui/material_ui.dart';

List<JsonObject> _items(JsonObject data, String key) =>
    (data[key] as List).cast<JsonObject>();

String _statusLabel(Object? status) => switch (status) {
  'confirmed' => 'Confirmed',
  'unscheduled' => 'Awaiting Booking',
  'withdrawn' => 'Withdrawn',
  'attended' => 'Attended',
  'no_show' => 'No-show',
  'cancelled' => 'Cancelled',
  'expired' => 'Expired',
  _ => 'Unscheduled',
};

String _scheduleStatus(Object? status) => switch (status) {
  'proposed' => 'Draft',
  'confirmed' => 'Booked',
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
      if (error.statusCode == 409) {
        try {
          _data = await session.authenticated(
            (token) => widget.load(session.api, token),
          );
        } catch (_) {
          // Keep the conflict explanation visible if refresh also fails.
        }
      }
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
    title: 'Book Interview',
    load: (api, token) => api.studentInterview(token, applicationId),
    children: (context, data, busy, change) {
      final booking = data['booking'] as JsonObject?;
      final status = booking?['status'];
      final days = _items(data, 'days');
      final canBook =
          booking == null ||
          {'unscheduled', 'cancelled', 'expired', 'withdrawn'}.contains(status);
      final applicationStatus = data['application_status'] as String?;
      final applicationLabel = switch (applicationStatus) {
        'interview_required' => 'Interview Required',
        'accepted' => 'Accepted',
        'rejected' => 'Application Rejected',
        _ => 'Application Pending',
      };

      Future<void> confirmBooking(JsonObject day, JsonObject slot) async {
        final startsAt = slot['starts_at'] as String;
        final endsAt = slot['ends_at'] as String;
        final localStart = DateTime.parse(startsAt).toLocal();
        final labels = MaterialLocalizations.of(context);
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Confirm interview booking?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${data['club_name'] as String? ?? clubName}\n'
                  '${labels.formatFullDate(localStart)}\n'
                  '${_slotRange(context, startsAt, endsAt)}\n\n'
                  'Confirm to reserve this time immediately.',
                ),
                const SizedBox(height: 12),
                const _SlotStateLabel('Selected'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Choose another slot'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Confirm booking'),
              ),
            ],
          ),
        );
        if (confirmed == true && context.mounted) {
          await change(
            (api, token) => api.bookInterviewSlot(
              token,
              applicationId,
              day['id'] as String,
              startsAt,
            ),
          );
        }
      }

      return [
        CampusHeader(
          data['club_name'] as String? ?? clubName,
          'Choose an available time and confirm your interview booking.',
          icon: Icons.event_available_outlined,
        ),
        const SizedBox(height: CampusSpacing.field),
        CampusSectionHeader(title: 'Membership application'),
        CampusStatus(applicationLabel),
        const SizedBox(height: CampusSpacing.field),
        CampusSectionHeader(title: 'Interview appointment'),
        if (booking == null)
          const CampusFeedback(
            'Choose a published interview day and an available time slot.',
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
                    Text('Interview day · ${_displayDay(context, booking)}'),
                  ],
                  if (booking['starts_at'] is String &&
                      {
                        'confirmed',
                        'attended',
                        'no_show',
                      }.contains(status)) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Confirmed · ${_localTime(context, booking['starts_at'] as String)}',
                    ),
                    if (booking['ends_at'] is String)
                      Text(
                        'Ends · ${_slotRange(context, booking['starts_at'] as String, booking['ends_at'] as String).split(' – ').last}',
                      ),
                    const SizedBox(height: 4),
                    const Text(
                      'This appointment is confirmed and appears in your calendar.',
                    ),
                  ],
                  if (status == 'unscheduled') ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Choose an available time below to confirm your booking.',
                    ),
                  ],
                  if (status == 'cancelled') ...[
                    const SizedBox(height: 8),
                    const Text(
                      'This appointment is cancelled. Choose another available slot.',
                    ),
                    if (booking['cancellation_reason'] case final String reason)
                      Text('Reason · $reason'),
                  ],
                  if (status == 'expired') ...[
                    const SizedBox(height: 8),
                    const Text(
                      'This interview day has ended. Choose another available slot.',
                    ),
                  ],
                  if (status == 'attended' || status == 'no_show') ...[
                    const SizedBox(height: 8),
                    Text('Interview outcome · ${_statusLabel(status)}'),
                  ],
                ],
              ),
            ),
          ),
        if (days.isNotEmpty) ...[
          const SizedBox(height: CampusSpacing.section),
          CampusSectionHeader(title: 'Published interview days'),
          for (final day in days)
            Card(
              child: ExpansionTile(
                initiallyExpanded: days.length == 1,
                title: Text(_displayDay(context, day)),
                subtitle: Text('${day['seats_available']} available slots'),
                children: [
                  for (final slot
                      in day['slots'] is List
                          ? _items(day, 'slots')
                          : const <JsonObject>[])
                    Builder(
                      builder: (context) {
                        final state =
                            slot['status'] as String? ??
                            (slot['available'] == true
                                ? 'available'
                                : 'booked');
                        final availableForStudent =
                            state == 'available' && canBook;
                        final stateLabel = switch (state) {
                          'available' => 'Available',
                          'booked' => 'Booked',
                          'expired' => 'Expired',
                          _ => 'Unavailable',
                        };
                        final bookingActive = {
                          'confirmed',
                          'attended',
                          'no_show',
                        }.contains(status);
                        final displayStateLabel = !canBook && bookingActive
                            ? state == 'booked'
                                  ? 'Booked'
                                  : 'Unavailable'
                            : stateLabel;
                        return ListTile(
                          leading: Icon(
                            availableForStudent
                                ? Icons.schedule_outlined
                                : Icons.event_busy_outlined,
                          ),
                          title: Text(
                            _slotRange(
                              context,
                              slot['starts_at'] as String,
                              slot['ends_at'] as String,
                            ),
                          ),
                          subtitle: Text(
                            availableForStudent
                                ? stateLabel
                                : !canBook && bookingActive
                                ? state == 'booked'
                                      ? 'Booked · your confirmed interview'
                                      : 'Unavailable while your interview is confirmed'
                                : stateLabel,
                          ),
                          trailing: availableForStudent
                              ? FilledButton(
                                  onPressed: busy
                                      ? null
                                      : () => confirmBooking(day, slot),
                                  child: const Text('Book'),
                                )
                              : _SlotStateLabel(displayStateLabel),
                        );
                      },
                    ),
                  if (day['slots'] is List && _items(day, 'slots').isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No future slots remain for this day.'),
                    ),
                  if (day['availability_message'] is String &&
                      day['can_select'] != true)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(day['availability_message'] as String),
                    ),
                ],
              ),
            ),
        ] else if (booking == null ||
            status == 'expired' ||
            status == 'cancelled') ...[
          const SizedBox(height: CampusSpacing.field),
          const CampusFeedback(
            'No published future interview days are available. Check again later or contact the club.',
            icon: Icons.event_busy_outlined,
          ),
        ],
      ];
    },
  );
}

String _slotRange(BuildContext context, String startsAt, String endsAt) {
  final start = DateTime.parse(startsAt).toLocal();
  final end = DateTime.parse(endsAt).toLocal();
  final labels = MaterialLocalizations.of(context);
  return '${labels.formatTimeOfDay(TimeOfDay.fromDateTime(start))} - '
      '${labels.formatTimeOfDay(TimeOfDay.fromDateTime(end))}';
}

class _SlotStateLabel extends StatelessWidget {
  const _SlotStateLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: label == 'Available' || label == 'Selected'
          ? CampusColors.lavenderActive
          : CampusColors.canvas,
      border: Border.all(color: CampusColors.line),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: label == 'Available' || label == 'Selected'
            ? CampusColors.purple
            : CampusColors.ink,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
    ),
  );
}

class _SlotMetrics extends StatelessWidget {
  const _SlotMetrics({
    required this.total,
    required this.booked,
    required this.available,
  });

  final int total;
  final int booked;
  final int available;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(
      color: CampusColors.canvas,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: CampusColors.line),
    ),
    child: Row(
      children: [
        _metric('Total slots', total),
        _metric('Booked', booked),
        _metric('Available', available),
      ],
    ),
  );

  Widget _metric(String label, int value) => Expanded(
    child: Column(
      children: [
        Text(
          '$value',
          style: const TextStyle(
            color: CampusColors.ink,
            fontWeight: FontWeight.w800,
            fontSize: 20,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          style: const TextStyle(
            color: CampusColors.inkMuted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

enum _AdminInterviewView { schedule, applicants }

class AdminInterviewDaysScreen extends StatefulWidget {
  const AdminInterviewDaysScreen(this.club, {super.key});
  final ManagedClub club;

  @override
  State<AdminInterviewDaysScreen> createState() =>
      _AdminInterviewDaysScreenState();
}

class _AdminInterviewDaysScreenState extends State<AdminInterviewDaysScreen> {
  List<JsonObject> _days = const [];
  final List<MembershipApplication> _applicants = [];
  JsonObject? _schedule;
  String? _selectedDayId;
  _AdminInterviewView _view = _AdminInterviewView.schedule;
  bool _busy = true;
  bool _scheduleBusy = false;
  bool _applicantsBusy = false;
  bool _applicantsMore = false;
  int _applicantsPage = 1;
  String? _error;
  Timer? _scheduleRefreshTimer;

  @override
  void initState() {
    super.initState();
    _scheduleRefreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted &&
          _view == _AdminInterviewView.schedule &&
          !_busy &&
          !_scheduleBusy &&
          _selectedDayId != null) {
        _refreshSchedule();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    _scheduleRefreshTimer?.cancel();
    super.dispose();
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

  Future<List<JsonObject>> _fetchDays() async {
    final session = StudentSessionScope.of(context);
    return session.authenticated((token) async {
      final daysResponse = await session.api.interviewDays(
        token,
        widget.club.id,
      );
      return _items(daysResponse, 'days');
    });
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final days = await _fetchDays();
      var selected = _selectedDayId;
      if (!days.any((day) => day['id'] == selected)) {
        selected = days.isEmpty
            ? null
            : days.where(_isUpcoming).firstOrNull?['id'] as String? ??
                  days.last['id'] as String;
      }
      if (!mounted) return;
      setState(() {
        _days = days;
        _selectedDayId = selected;
      });
      if (selected != null) await _refreshSchedule();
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

  Future<void> _loadApplicants({bool reset = false}) async {
    if (_applicantsBusy || (!reset && !_applicantsMore)) return;
    setState(() {
      _applicantsBusy = true;
      _error = null;
    });
    try {
      final session = StudentSessionScope.of(context);
      final page = reset ? 1 : _applicantsPage;
      final result = await session.authenticated(
        (token) =>
            session.api.applications(token, clubId: widget.club.id, page: page),
      );
      if (!mounted) return;
      setState(() {
        if (reset) _applicants.clear();
        _applicants.addAll(result.items);
        _applicantsMore = result.more;
        _applicantsPage = page + 1;
      });
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load club applicants.');
    } finally {
      if (mounted) setState(() => _applicantsBusy = false);
    }
  }

  void _selectView(_AdminInterviewView view) {
    if (_view == view) return;
    setState(() => _view = view);
    if (view == _AdminInterviewView.applicants) {
      _loadApplicants(reset: true);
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
      await _refresh();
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
            onPressed: _busy || _scheduleBusy || _applicantsBusy
                ? null
                : _view == _AdminInterviewView.applicants
                ? () => _loadApplicants(reset: true)
                : _refresh,
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            tooltip: 'Interview day actions',
            onSelected: (action) {
              switch (action) {
                case 'edit':
                  if (selectedDay != null) _editDay(selectedDay);
                  break;
                case 'cancel':
                  _cancel({'scope': 'day'});
                  break;
              }
            },
            itemBuilder: (context) => [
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        onPressed: _busy || _scheduleBusy || _applicantsBusy
                            ? null
                            : () => _selectView(_AdminInterviewView.schedule),
                        icon: const Icon(Icons.event_note_outlined, size: 18),
                        label: const Text('Schedule'),
                        style: _viewButtonStyle(
                          _view == _AdminInterviewView.schedule,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: _busy || _scheduleBusy || _applicantsBusy
                            ? null
                            : () => _selectView(_AdminInterviewView.applicants),
                        icon: const Icon(Icons.people_outline, size: 18),
                        label: const Text('Applicants'),
                        style: _viewButtonStyle(
                          _view == _AdminInterviewView.applicants,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_view == _AdminInterviewView.schedule) ...[
                  const SizedBox(height: 10),
                  if (_days.isNotEmpty)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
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
                              });
                              _refreshSchedule();
                            },
                    ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _editDay(),
                    icon: const Icon(Icons.add_circle_outline),
                    label: const Text('Add interview day'),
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
                  ..._buildSchedule(context),
                ] else ...[
                  const SizedBox(height: 10),
                  if (_error != null)
                    CampusFeedback(
                      _error!,
                      icon: Icons.error_outline,
                      retry: _applicantsBusy
                          ? null
                          : () => _loadApplicants(reset: true),
                      retryLabel: 'Refresh applicants',
                    ),
                  Text(
                    '${_applicants.length} applicants',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (_applicantsBusy) const LinearProgressIndicator(),
                  if (_applicants.isEmpty && !_applicantsBusy)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text('No applicants yet.'),
                    ),
                  for (final application in _applicants)
                    _applicantTile(context, application),
                  if (_applicantsMore)
                    Align(
                      alignment: Alignment.center,
                      child: TextButton(
                        onPressed: _applicantsBusy
                            ? null
                            : () => _loadApplicants(),
                        child: const Text('Load more applicants'),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  ButtonStyle _viewButtonStyle(bool selected) => TextButton.styleFrom(
    minimumSize: const Size.fromHeight(46),
    foregroundColor: selected ? CampusColors.purple : CampusColors.ink,
    backgroundColor: selected ? CampusColors.lavenderActive : Colors.white,
    side: BorderSide(color: selected ? CampusColors.purple : CampusColors.line),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    textStyle: const TextStyle(fontWeight: FontWeight.w700),
  );

  Widget _applicantTile(
    BuildContext context,
    MembershipApplication application,
  ) {
    final startsAt = application.interviewBooking?['starts_at'] as String?;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        leading: const Icon(Icons.person_outline, color: CampusColors.purple),
        title: Text(application.applicantName),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(application.statusLabel),
            if (startsAt != null) Text(_localTime(context, startsAt)),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildSchedule(BuildContext context) {
    final day = _selectedDay;
    if (day == null) {
      return [const Text('No interview days yet.')];
    }
    final data = _schedule;
    if (data == null) {
      return [if (!_scheduleBusy) const Text('Refresh to load the schedule.')];
    }
    final slots = _items(data, 'slots');
    final published = slots
        .where((slot) => slot['status'] == 'confirmed')
        .length;
    final visible = slots.toList()
      ..sort((a, b) {
        final first = a['starts_at'] as String?;
        final second = b['starts_at'] as String?;
        if (first == null) return second == null ? 0 : 1;
        if (second == null) return -1;
        return DateTime.parse(first).compareTo(DateTime.parse(second));
      });
    final cancelled = data['cancelled'] == true;
    final breaks = day['break_minutes'] as int? ?? 0;
    final duration = day['duration_minutes'] as int? ?? 0;
    final selected = day['selected'] as int? ?? published;
    final capacity = day['capacity'] as int? ?? 0;
    final children = <Widget>[
      _SlotMetrics(
        total: capacity,
        booked: selected,
        available:
            day['available'] as int? ??
            (capacity - selected).clamp(0, capacity).toInt(),
      ),
      const SizedBox(height: 8),
      Text(
        '$duration min interviews · $breaks min break',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 8),
      if (cancelled)
        const CampusFeedback(
          'This interview day is cancelled. Its appointment history remains available.',
          icon: Icons.event_busy_outlined,
        ),
      if (visible.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            slots.isEmpty
                ? 'No bookings yet. Students can book an available slot now.'
                : 'No appointments to display.',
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
        trailing: actions.isNotEmpty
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

  List<({DateTime start, DateTime end})> get _previewSlots {
    final slots = <({DateTime start, DateTime end})>[];
    final periods = [..._periods]..sort((a, b) => a.start.compareTo(b.start));
    DateTime? previousEnd;
    for (final period in periods) {
      var start = period.start;
      if (previousEnd != null &&
          start.isBefore(previousEnd.add(Duration(minutes: _breakMinutes)))) {
        start = previousEnd.add(Duration(minutes: _breakMinutes));
      }
      while (!start.add(Duration(minutes: _duration)).isAfter(period.end)) {
        final end = start.add(Duration(minutes: _duration));
        slots.add((start: start, end: end));
        previousEnd = end;
        start = end.add(Duration(minutes: _breakMinutes));
      }
    }
    return slots;
  }

  void _save() {
    final selected = _date;
    if (selected == null || _previewSlots.isEmpty) {
      setState(
        () =>
            _error = 'Choose a date and hours that fit at least one interview.',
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
      if (start < 0 || end > 2880) {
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
        'duration_minutes': _duration,
        'break_minutes': _breakMinutes,
        if (setup.length == 1) ...setup.single else 'periods': setup,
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
              'Choose the date, available hours, interview duration and break. Capacity and time slots are calculated for you.',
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
                        _periods.length == 1
                            ? 'Availability window'
                            : 'Saved availability window ${i + 1}',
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
                              'Start time · ${_time(i, start: true, labels: labels)}',
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => _pickTime(i, start: false),
                            icon: const Icon(Icons.stop_outlined),
                            label: Text(
                              'End time · ${_time(i, start: false, labels: labels)}',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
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
            Text(
              'Capacity · ${_previewSlots.length} applicants',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final slot in _previewSlots)
                  Chip(
                    label: Text(
                      '${labels.formatTimeOfDay(TimeOfDay.fromDateTime(slot.start))} – '
                      '${labels.formatTimeOfDay(TimeOfDay.fromDateTime(slot.end))}',
                    ),
                  ),
              ],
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
