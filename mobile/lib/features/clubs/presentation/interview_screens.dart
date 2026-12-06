import 'package:campusconnect/core/input_text.dart';
import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:material_ui/material_ui.dart';

List<JsonObject> _items(JsonObject data, String key) =>
    (data[key] as List).cast<JsonObject>();

String _statusLabel(Object? status) => switch (status) {
  'confirmed' => 'Confirmed',
  'attended' => 'Attended',
  'no_show' => 'No-show',
  'cancelled' => 'Cancelled',
  'expired' => 'Expired',
  _ => 'Unscheduled',
};

String _scheduleStatus(Object? status) => switch (status) {
  'proposed' => 'Generated / Not published',
  'confirmed' => 'Published / Scheduled',
  'attended' => 'Completed / Attended',
  'no_show' => 'Completed / No-show',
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
    title: 'Interview · $clubName',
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
      return [
        if (hasAppointment) ...[
          Text('${_statusLabel(status)} interview'),
          Text(_localTime(context, booking!['starts_at'] as String)),
          Text('Ends ${_localTime(context, booking['ends_at'] as String)}'),
        ] else ...[
          if (status == 'cancelled') ...[
            const Text('Interview cancelled.'),
            if (booking?['day'] is String) Text(_displayDay(context, booking!)),
            if (booking?['starts_at'] case final String startsAt)
              Text('Scheduled: ${_localTime(context, startsAt)}'),
            if (booking?['cancellation_reason'] case final String reason)
              Text(reason),
          ],
          if (status == 'expired')
            const Text(
              'Your interview day expired without an appointment. Choose another day.',
            ),
          if (waiting && booking != null) ...[
            Text('Day selected · ${_displayDay(context, booking)}'),
            const Text('Appointment status · Unscheduled'),
            const Text(
              'Your appointment time will appear after the club publishes it.',
            ),
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () => change(
                      (api, token) =>
                          api.withdrawInterviewDay(token, applicationId),
                    ),
              child: const Text('Withdraw day selection'),
            ),
          ],
          if (days.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Choose an interview day'),
          ],
          if (days.isEmpty ||
              (!waiting && days.every((day) => day['seats_available'] == 0)))
            const Text('No Available Days'),
          for (final day in days)
            ListTile(
              title: Text(_displayDay(context, day)),
              subtitle: Text(
                day['seats_available'] == 0
                    ? 'Full'
                    : '${day['seats_available']} places available',
              ),
              trailing: waiting && booking?['day_id'] == day['id']
                  ? const Icon(Icons.check)
                  : null,
              enabled:
                  !busy &&
                  day['seats_available'] != 0 &&
                  (!waiting || booking?['day_id'] != day['id']),
              onTap: () => change(
                (api, token) => api.selectInterviewDay(
                  token,
                  applicationId,
                  day['id'] as String,
                ),
              ),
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
                                  builder: (_) => _ScheduleScreen(club, day),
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
    return total + (length > 0 ? length ~/ _duration : 0);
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
              'Choose a date, available periods, interview duration and applicant capacity. Saving publishes these periods to eligible students.',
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
            TextField(
              controller: _capacity,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: 'Maximum applicants'),
            ),
            const SizedBox(height: CampusSpacing.field),
            Text(
              'Available schedule capacity: $_slots appointments',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Applicants beyond the available appointments stay unscheduled.',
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
  const _ScheduleScreen(this.club, this.day);
  final ManagedClub club;
  final JsonObject day;

  @override
  State<_ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<_ScheduleScreen> {
  final _unchecked = <String>{};

  @override
  Widget build(BuildContext context) => _InterviewPage(
    title: 'Schedule · ${_displayDay(context, widget.day)}',
    load: (api, token) => api.interviewSchedule(
      token,
      widget.club.id,
      widget.day['id'] as String,
    ),
    children: (context, data, busy, change) {
      final slots = _items(data, 'slots');
      final cancelled = data['cancelled'] == true;
      final club = widget.club.id;
      final day = widget.day['id'] as String;
      Future<void> cancel(JsonObject target) async {
        final changed = await Navigator.of(context).push<bool>(
          MaterialPageRoute<bool>(
            builder: (_) => _CancelInterviewScreen(club, day, target),
          ),
        );
        if (changed == true && context.mounted) await change((_, _) async {});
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
        final status = slot['status'];
        return status == 'confirmed' ||
            status == 'attended' ||
            status == 'no_show';
      }).length;
      return [
        CampusHeader(
          cancelled
              ? 'Cancelled interview day'
              : generatedCount > 0
              ? 'Generated schedule preview'
              : publishedCount > 0
              ? 'Published appointments'
              : 'Schedule review',
          cancelled
              ? 'This availability was cancelled. Review its appointment history.'
              : generatedCount > 0
              ? '$generatedCount proposed appointments remain hidden until publication; ${publishable.length} are selected for publishing.'
              : 'Published appointments and applicant outcomes are listed below.',
          icon: cancelled ? Icons.event_busy_outlined : Icons.schedule_outlined,
        ),
        const SizedBox(height: CampusSpacing.field),
        if (cancelled)
          const CampusStatus('Cancelled')
        else ...[
          OutlinedButton(
            onPressed: busy ? null : () => cancel({'scope': 'day'}),
            child: const Text('Cancel entire day'),
          ),
          for (final period in _items(data, 'periods'))
            TextButton(
              onPressed: busy
                  ? null
                  : () => cancel({'scope': 'period', 'period': period}),
              child: Text(
                'Cancel period · ${_localTime(context, _dayInstant(widget.day['day'] as String, period['start_minute'] as int).toIso8601String())}',
              ),
            ),
        ],
        if (slots.isEmpty)
          const Text('No eligible students have selected this day.'),
        for (final slot in slots)
          if (slot['status'] == 'proposed')
            CheckboxListTile(
              value: !_unchecked.contains(slot['selection_id']),
              title: Text(slot['applicant_name'] as String),
              subtitle: Text(
                'Proposed · ${_localTime(context, slot['starts_at'] as String)}',
              ),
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
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CampusStatus(_scheduleStatus(slot['status'])),
                ListTile(
                  title: Text(slot['applicant_name'] as String),
                  subtitle: Text(
                    [
                      _statusLabel(slot['status']),
                      if (slot['starts_at'] case final String start)
                        _localTime(context, start),
                      if (slot['cancellation_reason'] case final String reason)
                        reason,
                    ].join('\n'),
                  ),
                ),
                if (slot['status'] == 'confirmed')
                  Wrap(
                    children: [
                      if (!cancelled)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => cancel({
                                  'scope': 'appointment',
                                  'selection_id': slot['selection_id'],
                                }),
                          child: const Text('Cancel appointment'),
                        ),
                      if (slot['ends_at'] case final String end)
                        if (!DateTime.parse(end).isAfter(DateTime.now()))
                          for (final status in ['attended', 'no_show'])
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      final yes = await showDialog<bool>(
                                        context: context,
                                        builder: (context) => AlertDialog(
                                          title: Text(
                                            'Record ${_statusLabel(status)}?',
                                          ),
                                          content: Text(
                                            slot['applicant_name'] as String,
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, false),
                                              child: const Text('Back'),
                                            ),
                                            FilledButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, true),
                                              child: const Text(
                                                'Record attendance',
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (yes == true && context.mounted) {
                                        await change(
                                          (api, token) =>
                                              api.recordInterviewAttendance(
                                                token,
                                                club,
                                                day,
                                                slot['selection_id'] as String,
                                                status,
                                              ),
                                        );
                                      }
                                    },
                              child: Text('Record ${_statusLabel(status)}'),
                            ),
                    ],
                  ),
              ],
            ),
        if (publishable.isNotEmpty)
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: busy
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
                'Publish ${publishable.length} selected appointments',
              ),
            ),
          ),
        if (_items(data, 'cancellations').isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('Cancellation history'),
          for (final audit in _items(data, 'cancellations'))
            ListTile(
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
        TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const InterviewNoticesScreen(),
            ),
          ),
          child: const Text('Interview notifications'),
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
