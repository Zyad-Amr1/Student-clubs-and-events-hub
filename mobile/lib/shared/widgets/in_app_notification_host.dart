import 'dart:async';
import 'dart:collection';

import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/clubs/presentation/interview_screens.dart';
import 'package:campusconnect/features/clubs/presentation/membership_screen.dart';
import 'package:campusconnect/features/events/presentation/my_events_screen.dart';
import 'package:material_ui/material_ui.dart';

class InAppNotificationHost extends StatefulWidget {
  const InAppNotificationHost({
    required this.session,
    required this.navigatorKey,
    required this.messengerKey,
    required this.child,
    super.key,
  });

  final StudentSession session;
  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  @override
  State<InAppNotificationHost> createState() => _InAppNotificationHostState();
}

class _QueuedNotification {
  const _QueuedNotification(this.accountId, this.notification);

  final String accountId;
  final CampusNotification notification;
}

class _InAppNotificationHostState extends State<InAppNotificationHost>
    with WidgetsBindingObserver {
  static const _pollInterval = Duration(seconds: 25);
  static const _displayDuration = Duration(seconds: 10);

  final Queue<_QueuedNotification> _queue = Queue();
  final Set<String> _knownIds = {};
  final Set<String> _pendingAcknowledgements = {};
  Timer? _pollTimer;
  String? _activeAccountId;
  bool _polling = false;
  bool _displaying = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.addListener(_onSessionChanged);
    _pollTimer = Timer.periodic(_pollInterval, (_) => _poll());
    WidgetsBinding.instance.addPostFrameCallback((_) => _selectAccount());
  }

  @override
  void didUpdateWidget(covariant InAppNotificationHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.removeListener(_onSessionChanged);
      widget.session.addListener(_onSessionChanged);
      _selectAccount();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.session.removeListener(_onSessionChanged);
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _poll();
  }

  void _onSessionChanged() => _selectAccount();

  void _selectAccount() {
    final session = widget.session;
    final nextAccountId = session.signedIn ? session.profile?.id : null;
    if (nextAccountId == _activeAccountId) return;

    _activeAccountId = nextAccountId;
    _queue.clear();
    _knownIds.clear();
    _pendingAcknowledgements.clear();
    widget.messengerKey.currentState?.hideCurrentSnackBar();
    if (nextAccountId != null) _poll();
  }

  Future<void> _poll() async {
    final session = widget.session;
    final accountId = _activeAccountId;
    if (_polling || accountId == null || !session.signedIn) return;
    _polling = true;
    try {
      final notices = await session.authenticated(
        session.api.unreadNotifications,
      );
      if (!mounted || session.profile?.id != accountId) return;
      for (final notice in notices) {
        if (_knownIds.add(notice.id)) {
          _queue.add(_QueuedNotification(accountId, notice));
        }
      }
      await _retryAcknowledgements(session, accountId);
      _showNext();
    } on Object {
      // Keep persisted notifications unread through offline and server errors.
    } finally {
      _polling = false;
      if (mounted &&
          _activeAccountId != accountId &&
          _activeAccountId != null) {
        _poll();
      }
    }
  }

  Future<void> _retryAcknowledgements(
    StudentSession session,
    String accountId,
  ) async {
    for (final id in _pendingAcknowledgements.toList()) {
      if (!mounted || session.profile?.id != accountId) return;
      try {
        await session.authenticated(
          (token) => session.api.markNotificationRead(token, id),
        );
        _pendingAcknowledgements.remove(id);
        _knownIds.remove(id);
      } on Object {
        // A later active poll retries the acknowledgement without replaying it.
      }
    }
  }

  void _showNext() {
    if (!mounted || _displaying) return;
    while (_queue.isNotEmpty) {
      final queued = _queue.first;
      if (queued.accountId != _activeAccountId) {
        _queue.removeFirst();
        continue;
      }
      final messenger = widget.messengerKey.currentState;
      if (messenger == null) return;
      _queue.removeFirst();
      _displaying = true;
      final controller = messenger.showSnackBar(
        SnackBar(
          duration: _displayDuration,
          behavior: SnackBarBehavior.floating,
          content: Row(
            children: [
              Expanded(
                child: Text(
                  queued.notification.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Dismiss notification',
                onPressed: () => messenger.hideCurrentSnackBar(
                  reason: SnackBarClosedReason.dismiss,
                ),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          action: SnackBarAction(label: 'Open', onPressed: () => _open(queued)),
        ),
      );
      unawaited(_finishDisplay(queued, controller.closed));
      return;
    }
  }

  Future<void> _finishDisplay(
    _QueuedNotification queued,
    Future<SnackBarClosedReason> closed,
  ) async {
    await closed;
    _displaying = false;
    final session = widget.session;
    if (mounted &&
        _activeAccountId == queued.accountId &&
        session.profile?.id == queued.accountId) {
      _pendingAcknowledgements.add(queued.notification.id);
      await _retryAcknowledgements(session, queued.accountId);
    }
    if (mounted) _showNext();
  }

  void _open(_QueuedNotification queued) {
    if (_activeAccountId != queued.accountId ||
        widget.session.profile?.id != queued.accountId) {
      return;
    }
    final notification = queued.notification;
    final target = notification.target;
    final applicationId = target['application_id'] as String?;
    final clubName = target['club_name'] as String?;
    final Widget? page = switch (notification.kind) {
      'reservation_confirmed' ||
      'reservation_waitlist_position' => const MyEventsScreen(),
      'membership_accepted' => const MembershipScreen(memberships: true),
      'membership_rejected' => const MembershipScreen(),
      'interview_required' || 'interview_day_available'
          when applicationId != null && clubName != null =>
        StudentInterviewScreen.forApplication(
          applicationId: applicationId,
          clubName: clubName,
        ),
      'interview_appointment_published' ||
      'interview_appointment_cancelled' => const InterviewAppointmentsScreen(),
      _ => null,
    };
    if (page == null) return;
    widget.navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
