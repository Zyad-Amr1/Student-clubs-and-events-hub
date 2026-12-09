import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/features/clubs/presentation/interview_screens.dart';
import 'package:material_ui/material_ui.dart';

String _interviewLabel(Object? status) => switch (status) {
  'confirmed' => 'Appointment Confirmed',
  'unscheduled' => 'Awaiting Booking',
  'attended' => 'Interview Completed',
  'no_show' => 'No-show',
  'cancelled' => 'Interview Cancelled',
  'expired' => 'Day Expired',
  _ => 'Interview booking needed',
};

class MembershipScreen extends StatefulWidget {
  const MembershipScreen({this.club, this.memberships = false, super.key});
  final ManagedClub? club;
  final bool memberships;

  @override
  State<MembershipScreen> createState() => _MembershipScreenState();
}

class _MembershipScreenState extends State<MembershipScreen> {
  final _items = <MembershipApplication>[];
  bool _busy = false;
  bool _more = false;
  int _page = 1;
  String? _error;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(reset: true);
    });
  }

  Future<void> _load({bool reset = false}) async {
    if (_busy) return;
    final session = StudentSessionScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = await session.authenticated(
        (token) => session.api.applications(
          token,
          clubId: widget.club?.id,
          memberships: widget.memberships,
          page: reset ? 1 : _page,
        ),
      );
      if (!mounted) return;
      if (reset) {
        _page = 1;
        _items.clear();
      }
      _items.addAll(data.items);
      _page++;
      _more = data.more;
    } on ApiFailure catch (error) {
      _error = error.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(
    MembershipApplication application,
    String decision,
  ) async {
    if (_busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm application decision'),
        content: Text(
          decision == 'accepted'
              ? 'Accept ${application.applicantName} as a member?'
              : decision == 'rejected'
              ? 'Reject ${application.applicantName}\'s membership application?'
              : 'Require an interview for ${application.applicantName}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    final session = StudentSessionScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _feedback = null;
    });
    final operatorId = session.profile?.id;
    MembershipApplication? updated;
    try {
      updated = await session.authenticated(
        (token) => session.api.reviewApplication(
          token,
          widget.club!.id,
          application.id,
          decision,
        ),
      );
    } on ApiFailure catch (error) {
      _error = error.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || updated == null) return;
    if (session.profile?.id != operatorId) {
      setState(() {
        _feedback = 'The decision was saved before the account changed.';
        _error = 'Reopen applications with the currently selected account.';
      });
      return;
    }
    setState(() {
      final index = _items.indexWhere((item) => item.id == updated!.id);
      if (index >= 0) _items[index] = updated!;
      _feedback = '${updated!.applicantName}: ${updated.statusLabel}.';
    });
    await _load(reset: true);
  }

  Widget _interviewSummary(
    BuildContext context,
    MembershipApplication application,
  ) {
    final booking = application.interviewBooking;
    final day = booking?['day'] as String?;
    final status = booking?['status'];
    final startsAt = booking?['starts_at'] as String?;
    final endsAt = booking?['ends_at'] as String?;
    final labels = MaterialLocalizations.of(context);
    final nextStep = switch (status) {
      'confirmed' =>
        'Your appointment time is confirmed and available in Calendar.',
      'unscheduled' =>
        'Choose an available interview time to confirm your appointment.',
      'cancelled' =>
        'Review the cancellation details and choose another day if available.',
      'expired' => 'Choose another interview day.',
      'attended' => 'Your interview is complete.',
      'no_show' => 'Your appointment was marked as a no-show. Contact the club if this needs review.',
      _ => 'Choose an interview day and time to book.',
    };
    final canChoose =
        booking == null ||
        status == 'unscheduled' ||
        status == 'cancelled' ||
        status == 'expired';
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CampusStatus(_interviewLabel(status)),
          if (day != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Selected interview day · ${labels.formatMediumDate(DateTime.parse(day))}',
              ),
            ),
          if (startsAt != null && status == 'confirmed')
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Confirmed · ${labels.formatMediumDate(DateTime.parse(startsAt).toLocal())} · '
                '${labels.formatTimeOfDay(TimeOfDay.fromDateTime(DateTime.parse(startsAt).toLocal()))}'
                '${endsAt == null ? '' : '–${labels.formatTimeOfDay(TimeOfDay.fromDateTime(DateTime.parse(endsAt).toLocal()))}'}',
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(nextStep),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StudentInterviewScreen(application),
              ),
            ),
            icon: const Icon(Icons.event_available_outlined),
            label: Text(
              canChoose ? 'Book Interview' : 'View Interview Details',
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final admin = widget.club != null;
    final signedIn = StudentSessionScope.of(context).signedIn;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          admin
              ? 'Membership Applications'
              : widget.memberships
              ? 'My Clubs'
              : 'My Applications',
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh applications',
            onPressed: _busy || !signedIn ? null : () => _load(reset: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!signedIn)
              const Text('Sign in again to see applications.')
            else ...[
              if (admin)
                CampusHeader(
                  widget.club!.name,
                  'Review applications and decide which students need an interview.',
                  icon: Icons.assignment_outlined,
                ),
              if (widget.club case final club?)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event_available_outlined),
                    label: const Text('Manage Interviews'),
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AdminInterviewDaysScreen(club),
                            ),
                          ),
                  ),
                ),
              if (_busy) const LinearProgressIndicator(),
              if (_feedback != null)
                CampusFeedback(
                  _feedback!,
                  icon: Icons.check_circle_outline,
                  key: const ValueKey('membership-feedback'),
                ),
              if (_error != null)
                CampusFeedback(
                  _error!,
                  icon: Icons.error_outline,
                  retry: _busy ? null : () => _load(reset: true),
                )
              else if (!_busy && _items.isEmpty)
                CampusFeedback(
                  widget.memberships
                      ? 'You have no accepted memberships yet.'
                      : 'No applications yet.',
                  icon: Icons.inbox_outlined,
                ),
              for (final application in _items)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          admin
                              ? application.applicantName
                              : application.clubName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: CampusStatus(application.statusLabel),
                        ),
                        if (!admin &&
                            application.status == 'interview_required')
                          _interviewSummary(context, application),
                        Text(
                          MaterialLocalizations.of(
                            context,
                          ).formatMediumDate(application.submittedAt.toLocal()),
                        ),
                        if (admin && application.status == 'pending')
                          Wrap(
                            children: [
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _review(
                                        application,
                                        'interview_required',
                                      ),
                                child: const Text('Require interview'),
                              ),
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _review(application, 'accepted'),
                                child: const Text('Accept membership'),
                              ),
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _review(application, 'rejected'),
                                child: const Text('Reject application'),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              if (_more)
                TextButton(
                  onPressed: _busy ? null : _load,
                  child: const Text('Load more'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
