import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/features/events/presentation/create_event_screen.dart';
import 'package:material_ui/material_ui.dart';

class ManageClubEventsScreen extends StatefulWidget {
  const ManageClubEventsScreen({required this.club, super.key});

  final ManagedClub club;

  @override
  State<ManageClubEventsScreen> createState() => _ManageClubEventsScreenState();
}

class _ManageClubEventsScreenState extends State<ManageClubEventsScreen> {
  final _events = <ManagedEvent>[];
  int _page = 1;
  int _total = 0;
  bool _busy = false;
  String? _error;
  String? _statusFilter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(reset: true);
    });
  }

  Future<void> _load({bool reset = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = StudentSessionScope.of(context);
    final page = reset ? 1 : _page;
    try {
      final result = await session.authenticated(
        (token) => session.api.managedClubEvents(
          token,
          widget.club.id,
          page: page,
          status: _statusFilter,
        ),
      );
      if (!mounted) return;
      if (reset) _events.clear();
      _events.addAll(result.events);
      _total = result.total;
      _page = page + 1;
    } on ApiFailure catch (error) {
      if (mounted) _error = error.message;
    } catch (_) {
      if (mounted) _error = 'Could not load events. Please retry.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CreateEventScreen(club: widget.club),
      ),
    );
    if (mounted) await _load(reset: true);
  }

  Future<void> _edit(ManagedEvent event) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CreateEventScreen(club: widget.club, event: event),
      ),
    );
    if (mounted) await _load(reset: true);
  }

  Future<void> _submit(ManagedEvent event) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = StudentSessionScope.of(context);
    try {
      final result = await session.authenticated(
        (token) =>
            session.api.submitDraftEvent(token, widget.club.id, event.id),
      );
      if (!mounted) return;
      _events[_events.indexWhere((item) => item.id == event.id)] = result;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Event submitted to Student Affairs.')),
      );
    } on ApiFailure catch (error) {
      if (mounted) _error = error.message;
    } catch (_) {
      if (mounted) _error = 'Could not submit this draft. Please retry.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _status(ManagedEvent event) {
    if (event.cancelledAt != null) return 'Cancelled';
    return switch (event.approvalStatus) {
      'draft' => 'Draft',
      'pending' => 'Pending review',
      'approved' => event.isPublished ? 'Approved · Published' : 'Approved',
      'rejected' => 'Rejected',
      _ => 'Unavailable',
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = MaterialLocalizations.of(context);
    String time(DateTime value) {
      final local = value.toLocal();
      return '${l10n.formatMediumDate(local)} Â· '
          '${l10n.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Manage Events')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _load(reset: true),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              CampusHeader(
                widget.club.name,
                'Review drafts and track Student Affairs decisions.',
                icon: Icons.event_outlined,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _create,
                icon: const Icon(Icons.add),
                label: const Text('Create Event'),
              ),
              const SizedBox(height: 12),
              Text(
                'Filter by status',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in const [
                    (label: 'All', value: null),
                    (label: 'Draft', value: 'draft'),
                    (label: 'Pending', value: 'pending'),
                    (label: 'Approved', value: 'approved'),
                    (label: 'Rejected', value: 'rejected'),
                    (label: 'Cancelled', value: 'cancelled'),
                  ])
                    ChoiceChip(
                      label: Text(option.label),
                      selected: _statusFilter == option.value,
                      onSelected: _busy
                          ? null
                          : (_) {
                              setState(() => _statusFilter = option.value);
                              _load(reset: true);
                            },
                    ),
                ],
              ),
              if (_busy) const LinearProgressIndicator(),
              if (_error case final error?)
                CampusFeedback(
                  error,
                  icon: Icons.error_outline,
                  retry: _busy ? null : () => _load(reset: true),
                )
              else if (!_busy && _events.isEmpty)
                const CampusFeedback(
                  'There are no events matching this status.',
                  icon: Icons.event_busy_outlined,
                ),
              for (final event in _events)
                Card(
                  key: ValueKey('managed-event-${event.id}'),
                  child: ExpansionTile(
                    initiallyExpanded: event.approvalStatus == 'rejected',
                    tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    title: Text(event.title),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CampusStatus(_status(event)),
                          const SizedBox(height: 4),
                          Text(event.venue),
                          if ((event.approvalStatus == 'draft' ||
                                  event.approvalStatus == 'rejected') &&
                              event.cancelledAt == null) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                OutlinedButton.icon(
                                  key: ValueKey('edit-event-${event.id}'),
                                  onPressed: _busy ? null : () => _edit(event),
                                  icon: const Icon(Icons.edit_outlined),
                                  label: Text(
                                    event.approvalStatus == 'rejected'
                                        ? 'Edit and resubmit'
                                        : 'Edit draft',
                                  ),
                                ),
                                if (event.approvalStatus == 'draft')
                                  FilledButton.tonal(
                                    onPressed: _busy
                                        ? null
                                        : () => _submit(event),
                                    child: const Text('Submit for Review'),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          event.description,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ),
                      const SizedBox(height: 12),
                      CampusDetailRow(
                        Icons.schedule_outlined,
                        'Starts',
                        time(event.startsAt),
                      ),
                      if (event.endsAt case final endsAt?)
                        CampusDetailRow(
                          Icons.schedule_outlined,
                          'Ends',
                          time(endsAt),
                        ),
                      CampusDetailRow(
                        Icons.groups_outlined,
                        'Capacity',
                        '${event.seatCapacity}',
                      ),
                      if (event.approvalStatus == 'rejected') ...[
                        const SizedBox(height: 8),
                        CampusFeedback(
                          'Student Affairs: ${event.rejectionReason ?? 'No reason was recorded.'}',
                          icon: Icons.feedback_outlined,
                        ),
                      ],
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              if (_events.length < _total)
                TextButton(
                  onPressed: _busy ? null : _load,
                  child: const Text('Load more events'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
