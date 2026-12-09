import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/input_text.dart';
import 'package:material_ui/material_ui.dart';

String _eventDateTime(BuildContext context, DateTime value) {
  final local = value.toLocal();
  final labels = MaterialLocalizations.of(context);
  return '${labels.formatFullDate(local)} · '
      '${labels.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

/// Club-scoped editor for unpublished drafts and rejected event submissions.
class CreateEventScreen extends StatefulWidget {
  const CreateEventScreen({required this.club, this.event, super.key});

  final ManagedClub club;
  final ManagedEvent? event;

  @override
  State<CreateEventScreen> createState() => _CreateEventScreenState();
}

class _CreateEventScreenState extends State<CreateEventScreen> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  late final _title = TextEditingController(text: widget.event?.title);
  late final _description = TextEditingController(
    text: widget.event?.description,
  );
  late final _venue = TextEditingController(text: widget.event?.venue);
  late final _capacity = TextEditingController(
    text: widget.event?.seatCapacity.toString() ?? '40',
  );
  DateTime? _startsAt;
  DateTime? _endsAt;
  ManagedEvent? _draft;
  bool _editing = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _draft = widget.event;
    _startsAt = widget.event?.startsAt.toLocal();
    _endsAt = widget.event?.endsAt?.toLocal();
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _venue.dispose();
    _capacity.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    });
  }

  DateTime _at(DateTime date, TimeOfDay time) =>
      DateTime(date.year, date.month, date.day, time.hour, time.minute);

  Future<void> _chooseStart() async {
    final now = DateTime.now();
    final suggested = _startsAt != null && _startsAt!.isAfter(now)
        ? _startsAt!
        : now.add(const Duration(days: 1));
    final day = await showDatePicker(
      context: context,
      initialDate: DateUtils.dateOnly(suggested),
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(now.year + 10),
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: _startsAt == null
          ? const TimeOfDay(hour: 12, minute: 0)
          : TimeOfDay.fromDateTime(_startsAt!),
    );
    if (!mounted || time == null) return;
    setState(() {
      _startsAt = _at(day, time);
      _error = null;
    });
  }

  Future<void> _chooseEnd() async {
    final start = _startsAt;
    if (start == null) {
      setState(
        () => _error = 'Choose the start date before adding an end time.',
      );
      return;
    }
    final suggested = _endsAt ?? start.add(const Duration(hours: 1));
    final day = await showDatePicker(
      context: context,
      initialDate: DateUtils.dateOnly(suggested),
      firstDate: DateUtils.dateOnly(start),
      lastDate: DateTime(start.year + 10),
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(suggested),
    );
    if (!mounted || time == null) return;
    setState(() {
      _endsAt = _at(day, time);
      _error = null;
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final capacity = int.tryParse(_capacity.text.trim());
    if (capacity == null || capacity < 1 || capacity > 100000) {
      setState(() => _error = 'Capacity must be between 1 and 100000.');
      return;
    }
    final startsAt = _startsAt;
    if (startsAt == null || !startsAt.isAfter(DateTime.now())) {
      setState(() => _error = 'Select a future date and time.');
      return;
    }
    final endsAt = _endsAt;
    if (endsAt != null && !endsAt.isAfter(startsAt)) {
      setState(() => _error = 'The end time must be later than the start.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = StudentSessionScope.of(context);
      final current = _draft;
      final saved = await session.authenticated(
        (token) => current == null
            ? session.api.createDraftEvent(
                token: token,
                clubId: widget.club.id,
                title: _title.text,
                description: _description.text,
                venue: _venue.text,
                startsAt: startsAt,
                endsAt: endsAt,
                seatCapacity: capacity,
              )
            : session.api.updateDraftEvent(
                token: token,
                clubId: widget.club.id,
                eventId: current.id,
                title: _title.text,
                description: _description.text,
                venue: _venue.text,
                startsAt: startsAt,
                endsAt: endsAt,
                seatCapacity: capacity,
              ),
      );
      if (mounted) {
        setState(() {
          _draft = saved;
          _editing = false;
        });
        _scrollToTop();
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save this event.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final draft = _draft;
    if (draft == null || draft.approvalStatus != 'draft' || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = StudentSessionScope.of(context);
      final submitted = await session.authenticated(
        (token) =>
            session.api.submitDraftEvent(token, widget.club.id, draft.id),
      );
      if (mounted) setState(() => _draft = submitted);
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not submit this draft.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _edit(ManagedEvent event) {
    setState(() {
      _title.text = event.title;
      _description.text = event.description;
      _venue.text = event.venue;
      _capacity.text = event.seatCapacity.toString();
      _startsAt = event.startsAt.toLocal();
      _endsAt = event.endsAt?.toLocal();
      _editing = true;
      _error = null;
    });
    _scrollToTop();
  }

  void _newDraft() {
    setState(() {
      _draft = null;
      _title.clear();
      _description.clear();
      _venue.clear();
      _capacity.text = '40';
      _startsAt = null;
      _endsAt = null;
      _editing = true;
      _error = null;
    });
    _scrollToTop();
  }

  bool _canEdit(ManagedEvent event) =>
      event.cancelledAt == null &&
      (event.approvalStatus == 'draft' || event.approvalStatus == 'rejected');

  @override
  Widget build(BuildContext context) {
    final current = _draft;
    final reason = current?.rejectionReason;
    final formats = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _editing ? 'Manage events · ${widget.club.name}' : 'Event details',
        ),
      ),
      body: SafeArea(
        child: ListView(
          controller: _scrollController,
          padding: CampusSpacing.pagePadding,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            if (_editing) ...[
              CampusHeader(
                current == null
                    ? 'Create a draft for ${widget.club.name}'
                    : 'Revise ${current.title}',
                current?.approvalStatus == 'rejected'
                    ? 'Update the requested details, save your draft, then submit it again.'
                    : 'Drafts stay unpublished until Student Affairs approves them.',
                icon: current == null
                    ? Icons.edit_calendar_outlined
                    : Icons.edit_outlined,
              ),
              if (current?.approvalStatus == 'rejected') ...[
                const SizedBox(height: 12),
                CampusFeedback(
                  'Student Affairs: ${reason ?? 'No reason was recorded.'}',
                  icon: Icons.feedback_outlined,
                ),
              ],
              const SizedBox(height: 18),
              Form(
                key: _formKey,
                child: Column(
                  spacing: CampusSpacing.field,
                  children: [
                    TextFormField(
                      key: const ValueKey('draft-title'),
                      controller: _title,
                      inputFormatters: humanTextFormatters,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      validator: (text) => validateInputText(
                        text,
                        'Event title',
                        maxLength: 160,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Event title',
                        prefixIcon: Icon(Icons.event_note_outlined),
                      ),
                    ),
                    TextFormField(
                      key: const ValueKey('draft-description'),
                      controller: _description,
                      inputFormatters: humanTextFormatters,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      validator: (text) => validateInputText(
                        text,
                        'Description',
                        multiline: true,
                        maxLength: 10000,
                      ),
                      maxLines: 3,
                      decoration: const InputDecoration(
                        hintText: 'Description',
                        prefixIcon: Icon(Icons.notes_outlined),
                      ),
                    ),
                    TextFormField(
                      key: const ValueKey('draft-venue'),
                      controller: _venue,
                      inputFormatters: humanTextFormatters,
                      autovalidateMode: AutovalidateMode.onUserInteraction,
                      validator: (text) =>
                          validateInputText(text, 'Venue', maxLength: 200),
                      decoration: const InputDecoration(
                        hintText: 'Venue',
                        prefixIcon: Icon(Icons.place_outlined),
                      ),
                    ),
                    TextFormField(
                      key: const ValueKey('draft-capacity'),
                      controller: _capacity,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: 'Seat capacity',
                        prefixIcon: Icon(Icons.event_seat_outlined),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                key: const ValueKey('pick-start-date'),
                onPressed: _busy ? null : _chooseStart,
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  _startsAt == null
                      ? 'Select start date and time'
                      : 'Starts: ${_eventDateTime(context, _startsAt!)}',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const ValueKey('pick-end-date'),
                onPressed: _busy ? null : _chooseEnd,
                icon: const Icon(Icons.schedule_outlined),
                label: Text(
                  _endsAt == null
                      ? 'Add end time (optional)'
                      : 'Ends: ${_eventDateTime(context, _endsAt!)}',
                ),
              ),
              if (_endsAt != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: const ValueKey('clear-end-date'),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _endsAt = null),
                    child: const Text('Remove end time'),
                  ),
                ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: ValueKey(current == null ? 'create-draft' : 'save-event'),
                onPressed: _busy ? null : _save,
                icon: Icon(
                  current == null
                      ? Icons.edit_note_outlined
                      : Icons.save_outlined,
                ),
                label: Text(current == null ? 'Create draft' : 'Save changes'),
              ),
              if (current != null)
                TextButton(
                  key: const ValueKey('cancel-event-edit'),
                  onPressed: _busy
                      ? null
                      : () => setState(() => _editing = false),
                  child: const Text('Cancel edits'),
                ),
            ] else if (current != null) ...[
              CampusHeader(
                current.title,
                _eventDateTime(context, current.startsAt),
                icon: Icons.event_outlined,
              ),
              const SizedBox(height: 8),
              Text(
                'Status: ${current.approvalStatus}',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              CampusStatus('Published: ${current.isPublished ? 'Yes' : 'No'}'),
              const CampusSectionHeader(title: 'About this event'),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(current.description),
                      const SizedBox(height: 12),
                      CampusDetailRow(
                        Icons.place_outlined,
                        'Venue',
                        current.venue,
                      ),
                      CampusDetailRow(
                        Icons.schedule_outlined,
                        'Starts',
                        _eventDateTime(context, current.startsAt),
                      ),
                      if (current.endsAt case final end?)
                        CampusDetailRow(
                          Icons.schedule_outlined,
                          'Ends',
                          _eventDateTime(context, end),
                        ),
                      CampusDetailRow(
                        Icons.groups_outlined,
                        'Capacity',
                        '${current.seatCapacity}',
                      ),
                    ],
                  ),
                ),
              ),
              if (current.approvalStatus == 'rejected') ...[
                const SizedBox(height: 8),
                CampusFeedback(
                  'Student Affairs: ${reason ?? 'No reason was recorded.'}',
                  icon: Icons.feedback_outlined,
                ),
              ],
              if (_canEdit(current)) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: ValueKey('edit-event-${current.id}'),
                  onPressed: _busy ? null : () => _edit(current),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit event details'),
                ),
              ],
              if (current.approvalStatus == 'draft') ...[
                const SizedBox(height: 8),
                FilledButton.icon(
                  key: const ValueKey('submit-draft'),
                  onPressed: _busy ? null : _submit,
                  icon: const Icon(Icons.send_outlined),
                  label: const Text('Submit for Student Affairs review'),
                ),
              ],
              if (current.approvalStatus == 'pending')
                const CampusFeedback(
                  'Submitted. Awaiting Student Affairs approval.',
                  icon: Icons.check_circle_outline,
                ),
              if (current.approvalStatus == 'approved')
                const CampusFeedback(
                  'Approved and published for students.',
                  icon: Icons.check_circle_outline,
                ),
              if (current.cancelledAt != null)
                CampusFeedback(
                  'Cancelled: ${current.cancelledAt == null ? '' : formats.formatMediumDate(current.cancelledAt!.toLocal())}',
                  icon: Icons.event_busy_outlined,
                ),
              if (widget.event == null) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const ValueKey('new-draft'),
                  onPressed: _busy ? null : _newDraft,
                  child: const Text('Create another draft'),
                ),
              ],
            ],
            if (_busy) ...[
              const SizedBox(height: 12),
              const Center(child: CircularProgressIndicator()),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              CampusFeedback(
                error,
                key: const ValueKey('event-error'),
                icon: Icons.error_outline,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
