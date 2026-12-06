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
  'proposed' => 'Generated · Awaiting Publication',
  'confirmed' => 'Published · Confirmed',
  'attended' => 'Completed · Attended',
  'no_show' => 'Completed · No-show',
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

class AdminInterviewDaysScreen extends StatelessWidget {
  const AdminInterviewDaysScreen(this.club, {super.key});
  final ManagedClub club;

  @override
  Widget build(BuildContext context) => _InterviewPage(
    title: 'Interview Days',
    load: (api, token) => api.interviewDays(token, club.id),
    children: (context, data, busy, change) {
      Future<void> edit([JsonObject? day]) async {
        final setup = await Navigator.of(context)
            .push<({String date, JsonObject data})>(
              MaterialPageRoute(builder: (_) => _DayForm(day)),
            );
        if (setup == null || !context.mounted) return;
        await change((api, token) async {
          await api.saveInterviewDay(token, club.id, setup.date, setup.data);
        });
      }

      final days = _items(data, 'days');
      return [
        CampusHeader(
          club.name,
          'Create and publish interview availability, then review generated appointments.',
          icon: Icons.event_available_outlined,
        ),
        const SizedBox(height: CampusSpacing.field),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton.icon(
            onPressed: busy ? null : () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('Create Interview Day'),
          ),
        ),
        if (days.isEmpty) const Text('No interview days have been published.'),
        for (final day in days)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CampusStatus(
                    day['cancelled'] == true
                        ? 'Cancelled'
                        : 'Availability published',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _displayDay(context, day),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    'Applicants selected: ${day['selected']} of ${day['capacity']}',
                  ),
                  Text('Minimum duration · ${day['duration_minutes']} min'),
                  Text(
                    'Break between interviews · ${day['break_minutes'] ?? 0} min',
                  ),
                  const SizedBox(height: CampusSpacing.field),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => _ScheduleScreen(
                                    club,
                                    day,
                                    onEditAvailability: () => edit(day),
                                  ),
                                ),
                              );
                              if (context.mounted) {
                                await change((_, _) async {});
                              }
                            },
                      icon: Icon(
                        day['cancelled'] == true
                            ? Icons.history
                            : Icons.schedule_outlined,
                      ),
                      label: Text(
                        day['cancelled'] == true
                            ? 'View appointment history'
                            : 'Generate and review schedule',
                      ),
                    ),
                  ),
                  if (day['cancelled'] != true) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : () => edit(day),
                        icon: const Icon(Icons.edit_calendar_outlined),
                        label: const Text('Edit availability'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ];
    },
  );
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

class _ScheduleScreen extends StatefulWidget {
  const _ScheduleScreen(
    this.club,
    this.day, {
    required this.onEditAvailability,
  });
  final ManagedClub club;
  final JsonObject day;
  final Future<void> Function() onEditAvailability;

  @override
  State<_ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<_ScheduleScreen> {
  final _unchecked = <String>{};

  @override
  Widget build(BuildContext context) => _InterviewPage(
    title: 'Interview Schedule · ${_displayDay(context, widget.day)}',
    load: (api, token) => api.interviewSchedule(
      token,
      widget.club.id,
      widget.day['id'] as String,
    ),
    children: (context, data, busy, change) {
      final slots = _items(data, 'slots');
      final applicants = _items(data, 'applicants_requiring_interview');
      final withoutDay = _items(data, 'applicants_without_day');
      final periods = _items(data, 'periods');
      final history = _items(data, 'cancellations');
      final cancelled = data['cancelled'] == true;
      final club = widget.club.id;
      final day = widget.day['id'] as String;
      final breakMinutes = widget.day['break_minutes'] as int? ?? 0;
      Future<void> cancel(JsonObject target) async {
        final changed = await Navigator.of(context).push<bool>(
          MaterialPageRoute<bool>(
            builder: (_) => _CancelInterviewScreen(club, day, target),
          ),
        );
        if (changed == true && context.mounted) await change((_, _) async {});
      }

      Future<void> recordAttendance(JsonObject slot, String status) async {
        final label = status == 'attended' ? 'Attended' : 'No-show';
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Record $label?'),
            content: Text('Record $label for ${slot['applicant_name']}?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Go Back'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text('Record $label'),
              ),
            ],
          ),
        );
        if (confirmed == true && context.mounted) {
          await change(
            (api, token) => api.recordInterviewAttendance(
              token,
              club,
              day,
              slot['selection_id'] as String,
              status,
            ),
          );
        }
      }

      final publishable = slots
          .where(
            (slot) =>
                slot['status'] == 'proposed' &&
                !_unchecked.contains(slot['selection_id']),
          )
          .toList();
      final generatedCount = slots
          .where((slot) => slot['status'] == 'proposed')
          .length;
      final publishedCount = slots.where((slot) {
        return slot['status'] == 'confirmed';
      }).length;
      final awaitingSelectionCount =
          applicants.length -
          applicants.where((row) => row['selected_day_id'] != null).length;
      final unscheduled = slots
          .where((slot) => slot['status'] == 'unscheduled')
          .toList();
      final generated = slots
          .where((slot) => slot['status'] == 'proposed')
          .toList();
      final published = slots
          .where((slot) => slot['status'] == 'confirmed')
          .toList();
      final selectedCount = slots
          .where(
            (slot) => {
              'proposed',
              'unscheduled',
              'confirmed',
              'attended',
              'no_show',
            }.contains(slot['status']),
          )
          .length;
      final outcomes = slots
          .where(
            (slot) => {
              'attended',
              'no_show',
              'cancelled',
              'expired',
            }.contains(slot['status']),
          )
          .toList();
      final timeline =
          slots
              .where(
                (slot) =>
                    {
                      'proposed',
                      'confirmed',
                      'attended',
                      'no_show',
                    }.contains(slot['status']) &&
                    slot['starts_at'] is String &&
                    slot['ends_at'] is String,
              )
              .toList()
            ..sort(
              (a, b) =>
                  DateTime.parse(a['starts_at'] as String)
                      .compareTo(DateTime.parse(b['starts_at'] as String)),
            );

      Widget appointmentCard(
        JsonObject slot, {
        bool selectable = false,
        bool canCancel = false,
      }) {
        final status = slot['status'];
        final start = slot['starts_at'] as String?;
        final end = slot['ends_at'] as String?;
        final ended =
            end != null &&
            !DateTime.parse(end).toLocal().isAfter(DateTime.now());
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            slot['applicant_name'] as String,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          CampusStatus(_scheduleStatus(status)),
                        ],
                      ),
                    ),
                    if (selectable)
                      Checkbox(
                        value: !_unchecked.contains(slot['selection_id']),
                        semanticLabel:
                            'Select ${slot['applicant_name']} for publication',
                        onChanged: busy
                            ? null
                            : (checked) => setState(() {
                                final id = slot['selection_id'] as String;
                                if (checked == true) {
                                  _unchecked.remove(id);
                                } else {
                                  _unchecked.add(id);
                                }
                              }),
                      ),
                  ],
                ),
                if (start != null && end != null) ...[
                  const SizedBox(height: 8),
                  Text('Starts · ${_localTime(context, start)}'),
                  Text('Ends · ${_localTime(context, end)}'),
                ],
                if (slot['unscheduled_reason'] case final String reason)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(reason),
                  ),
                if (slot['cancellation_reason'] case final String reason)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('Cancellation reason · $reason'),
                  ),
                if (canCancel && !cancelled) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => cancel({
                            'scope': 'appointment',
                            'selection_id': slot['selection_id'],
                          }),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    icon: const Icon(Icons.event_busy_outlined),
                    label: const Text('Cancel Appointment'),
                  ),
                ],
                if (status == 'confirmed' && ended) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => recordAttendance(slot, 'attended'),
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Record Attended'),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => recordAttendance(slot, 'no_show'),
                        icon: const Icon(Icons.person_off_outlined),
                        label: const Text('Record No-show'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      }

      return [
        CampusHeader(
          cancelled ? 'Cancelled interview day' : 'Interview schedule',
          cancelled
              ? 'This day is cancelled. Review its published appointments and history.'
              : 'Review available periods, applicant selections and appointment publication status.',
          icon: cancelled ? Icons.event_busy_outlined : Icons.schedule_outlined,
        ),
        const SizedBox(height: CampusSpacing.field),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            CampusStatus(cancelled ? 'Cancelled' : 'Availability Published'),
            CampusStatus(
              'Selected · $selectedCount / ${widget.day['capacity']}',
            ),
            CampusStatus('${widget.day['duration_minutes']} min interviews'),
            CampusStatus('$breakMinutes min break'),
          ],
        ),
        if (!cancelled) ...[
          const SizedBox(height: CampusSpacing.field),
          CampusFeedback(
            generatedCount > 0
                ? 'Review the generated appointment times, then publish the selected appointments.'
                : unscheduled.isNotEmpty
                ? 'Extend availability, then generate the schedule again to create more appointment times.'
                : 'Generate the schedule after students select this day. Review all times before publication.',
            icon: Icons.info_outline,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy ? null : () => change((_, _) async {}),
            icon: const Icon(Icons.refresh),
            label: const Text('Generate / Refresh Schedule'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy
                ? null
                : () async {
                    await widget.onEditAvailability();
                    if (context.mounted) await change((_, _) async {});
                  },
            icon: const Icon(Icons.edit_calendar_outlined),
            label: const Text('Edit Availability'),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: busy || publishable.isEmpty
                  ? null
                  : () => change(
                      (api, token) =>
                          api.publishInterviews(token, widget.club.id, day, [
                            for (final slot in publishable)
                              {
                                'selection_id': slot['selection_id'],
                                'starts_at': slot['starts_at'],
                                'ends_at': slot['ends_at'],
                              },
                          ]),
                    ),
              icon: const Icon(Icons.publish_outlined),
              label: Text(
                generatedCount == 0
                    ? 'Publish Schedule'
                    : 'Publish Schedule · ${publishable.length}',
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy ? null : () => cancel({'scope': 'day'}),
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            icon: const Icon(Icons.event_busy_outlined),
            label: const Text('Cancel Entire Day'),
          ),
        ],
        const SizedBox(height: CampusSpacing.section),
        CampusSectionHeader(
          title: 'Applicants requiring an interview · ${applicants.length}',
        ),
        if (applicants.isEmpty)
          const Text('No active applications currently require an interview.'),
        if (applicants.isNotEmpty)
          ExpansionTile(
            title: Text('View all ${applicants.length} applicants'),
            children: [
              for (final applicant in applicants)
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: Text(applicant['applicant_name'] as String),
                  subtitle: Text(
                    applicant['selected_day'] is String
                        ? 'Selected ${applicant['selected_day']}'
                        : 'No interview day selected',
                  ),
                ),
            ],
          ),
        CampusSectionHeader(
          title: 'Applicants without a selected day · $awaitingSelectionCount',
        ),
        if (withoutDay.isEmpty)
          const Text('All applicants have selected an interview day.'),
        for (final applicant in withoutDay)
          ListTile(
            leading: const Icon(Icons.event_busy_outlined),
            title: Text(applicant['applicant_name'] as String),
            subtitle: const Text('The student must choose an available day.'),
          ),
        CampusSectionHeader(title: 'Selected applicants · $selectedCount'),
        if (slots.isEmpty)
          const Text('No applicants have selected this interview day yet.'),
        CampusSectionHeader(
          title: 'Unscheduled applicants · ${unscheduled.length}',
        ),
        if (unscheduled.isEmpty)
          const Text(
            'No selected applicants are waiting for an appointment time.',
          ),
        for (final slot in unscheduled) appointmentCard(slot),
        CampusSectionHeader(
          title:
              'Generated appointments awaiting publication · $generatedCount',
        ),
        if (generated.isEmpty)
          const Text('No generated appointments are waiting for publication.'),
        for (final slot in generated) appointmentCard(slot, selectable: true),
        CampusSectionHeader(title: 'Published appointments · $publishedCount'),
        if (published.isEmpty)
          const Text('No appointment times have been published for this day.'),
        for (final slot in published) appointmentCard(slot, canCancel: true),
        CampusSectionHeader(
          title: 'Attendance and cancellation · ${outcomes.length}',
        ),
        if (outcomes.isEmpty)
          const Text(
            'No attendance or cancellation outcomes have been recorded.',
          ),
        for (final slot in outcomes) appointmentCard(slot),
        CampusSectionHeader(title: 'Interview timeline'),
        if (timeline.isEmpty)
          const Text(
            'Generated and published appointments will appear here in time order.',
          ),
        if (timeline.isNotEmpty)
          Card(
            child: Column(
              children: [
                for (var i = 0; i < timeline.length; i++) ...[
                  if (i > 0)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.coffee_outlined),
                      title: Text(
                        'Break · ${DateTime.parse(timeline[i]['starts_at'] as String).difference(DateTime.parse(timeline[i - 1]['ends_at'] as String)).inMinutes} minutes',
                      ),
                    ),
                  ListTile(
                    leading: const Icon(Icons.event_available_outlined),
                    title: Text(timeline[i]['applicant_name'] as String),
                    subtitle: Text(
                      '${_scheduleStatus(timeline[i]['status'])}\n'
                      '${_localTime(context, timeline[i]['starts_at'] as String)} – '
                      '${_localTime(context, timeline[i]['ends_at'] as String)}',
                    ),
                  ),
                  if (i < timeline.length - 1) const Divider(height: 1),
                ],
              ],
            ),
          ),
        for (final period in periods) ...[
          const SizedBox(height: CampusSpacing.field),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Availability period'),
                  const SizedBox(height: 6),
                  Text(
                    '${_localTime(context, _dayInstant(widget.day['day'] as String, period['start_minute'] as int).toIso8601String())} – '
                    '${_localTime(context, _dayInstant(widget.day['day'] as String, period['end_minute'] as int).toIso8601String())}',
                  ),
                  if (!cancelled) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => cancel({'scope': 'period', 'period': period}),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      icon: const Icon(Icons.remove_circle_outline),
                      label: const Text('Cancel Period'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
        if (history.isNotEmpty) ...[
          const SizedBox(height: CampusSpacing.section),
          CampusSectionHeader(title: 'Cancellation history'),
          for (final audit in history)
            ListTile(
              leading: const Icon(Icons.history),
              title: Text(audit['reason'] as String),
              subtitle: Text(
                _localTime(context, audit['created_at'] as String),
              ),
            ),
        ],
      ];
    },
  );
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
