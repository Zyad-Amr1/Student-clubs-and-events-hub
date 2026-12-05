import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/input_text.dart';
import 'package:material_ui/material_ui.dart';

/// Student Affairs only; server validates JWT and role for every operation.
class ReviewEventsScreen extends StatefulWidget {
  const ReviewEventsScreen({super.key});

  @override
  State<ReviewEventsScreen> createState() => _ReviewEventsScreenState();
}

class _ReviewEventsScreenState extends State<ReviewEventsScreen> {
  final List<ManagedEvent> _events = [];
  bool _loading = true;
  bool _loadingMore = false;
  String? _actingId;
  String? _error;
  String? _lastAction;
  int _page = 1;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      setState(() {
        _events.clear();
        _page = 1;
        _total = 0;
        _loading = true;
        _error = null;
      });
    } else {
      if (_loadingMore || _events.length >= _total) return;
      setState(() {
        _loadingMore = true;
        _error = null;
      });
    }
    try {
      final session = StudentSessionScope.of(context);
      final result = await session.authenticated(
        (token) => session.api.pendingEventReviews(token, page: _page),
      );
      if (!mounted) return;
      setState(() {
        _events.addAll(result.events);
        _total = result.total;
        _page++;
      });
    } on ApiFailure catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load pending events.');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<String?> _askRejectionReason() async {
    return showDialog<String>(
      context: context,
      builder: (_) => const _EventRejectionDialog(),
    );
  }

  Future<void> _review(ManagedEvent event, String decision) async {
    final reason = decision == 'reject' ? await _askRejectionReason() : null;
    if (!mounted || (decision == 'reject' && reason == null)) return;
    setState(() {
      _actingId = event.id;
      _error = null;
      _lastAction = null;
    });
    try {
      final session = StudentSessionScope.of(context);
      final result = await session.authenticated(
        (token) => session.api.reviewEvent(
          token,
          event.id,
          decision: decision,
          reason: reason,
        ),
      );
      if (!mounted) return;
      setState(() {
        _lastAction = result.approvalStatus == 'approved'
            ? '${result.title}: approved and published'
            : '${result.title}: rejected and unpublished';
      });
      await _load(reset: true);
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
      if (error.statusCode == 409 && mounted) await _load(reset: true);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not review event.');
    } finally {
      if (mounted) setState(() => _actingId = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Pending event reviews'),
      actions: [
        IconButton(
          key: const ValueKey('refresh-pending'),
          tooltip: 'Refresh',
          onPressed: _actingId == null ? () => _load(reset: true) : null,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                CampusHeader(
                  'Awaiting review: $_total',
                  'Review submissions before they appear on the student calendar.',
                  icon: Icons.fact_check_outlined,
                ),
                const SizedBox(height: 12),
                if (_lastAction != null)
                  CampusFeedback(
                    _lastAction!,
                    key: const ValueKey('review-result'),
                  ),
                if (_error != null)
                  CampusFeedback(
                    _error!,
                    key: const ValueKey('review-error'),
                    icon: Icons.error_outline,
                    retry: () => _load(reset: true),
                  ),
                if (_events.isEmpty && _error == null)
                  const CampusFeedback(
                    'No pending events to review.',
                    icon: Icons.inbox_outlined,
                  ),
                for (final event in _events)
                  Card(
                    key: ValueKey('pending-event-${event.id}'),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            event.title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(event.description),
                          Text('Venue: ${event.venue}'),
                          Text(
                            'Start: ${MaterialLocalizations.of(context).formatFullDate(event.startsAt.toLocal())} · '
                            '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(event.startsAt.toLocal()))}',
                          ),
                          if (event.endsAt case final endsAt?)
                            Text(
                              'End: ${MaterialLocalizations.of(context).formatFullDate(endsAt.toLocal())} · '
                              '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(endsAt.toLocal()))}',
                            ),
                          Text('Capacity: ${event.seatCapacity}'),
                          const Text('Status: pending · Not published'),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              FilledButton(
                                key: ValueKey('approve-${event.id}'),
                                onPressed: _actingId == null
                                    ? () => _review(event, 'approve')
                                    : null,
                                child: const Text('Approve'),
                              ),
                              OutlinedButton(
                                key: ValueKey('reject-${event.id}'),
                                onPressed: _actingId == null
                                    ? () => _review(event, 'reject')
                                    : null,
                                child: const Text('Reject'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_events.length < _total)
                  TextButton(
                    key: const ValueKey('load-more-pending'),
                    onPressed: _loadingMore || _actingId != null
                        ? null
                        : () => _load(),
                    child: Text(_loadingMore ? 'Loading...' : 'Load more'),
                  ),
              ],
            ),
    ),
  );
}

class _EventRejectionDialog extends StatefulWidget {
  const _EventRejectionDialog();

  @override
  State<_EventRejectionDialog> createState() => _EventRejectionDialogState();
}

class _EventRejectionDialogState extends State<_EventRejectionDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_controller.text.length > 1000) {
      setState(
        () => _error = 'Rejection reason cannot exceed 1000 characters.',
      );
      return;
    }
    final reason = _controller.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'Enter a reason the Club Admin can act on.');
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Reject event submission?'),
    content: TextField(
      key: const ValueKey('event-rejection-reason'),
      controller: _controller,
      inputFormatters: humanTextFormatters,
      maxLines: 3,
      autofocus: true,
      onChanged: (value) => setState(() {
        _error = value.length > 1000
            ? 'Rejection reason cannot exceed 1000 characters.'
            : null;
      }),
      decoration: InputDecoration(
        hintText: 'Reason for rejection',
        helperText: 'This reason will be shown to the Club Admin.',
        errorText: _error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Keep pending'),
      ),
      FilledButton(
        key: const ValueKey('confirm-event-rejection'),
        onPressed: _submit,
        child: const Text('Reject event'),
      ),
    ],
  );
}
