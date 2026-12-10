import 'package:campusconnect/features/clubs/presentation/club_head_screen.dart';
import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/app/routes.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/club_categories.dart';
import 'package:campusconnect/features/clubs/presentation/club_gallery.dart';
import 'package:campusconnect/features/clubs/presentation/membership_screen.dart';
import 'package:campusconnect/shared/widgets/club_cover_photo.dart';
import 'package:campusconnect/shared/widgets/club_logo.dart';
import 'package:flutter/foundation.dart';
import 'package:campusconnect/shared/widgets/pick_image.dart';
import 'package:campusconnect/features/events/presentation/student_event_details_screen.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class ClubDetailsScreen extends StatefulWidget {
  const ClubDetailsScreen({required this.club, super.key});

  final CampusClub club;

  @override
  State<ClubDetailsScreen> createState() => _ClubDetailsScreenState();
}

class _ClubDetailsScreenState extends State<ClubDetailsScreen> {
  ClubDetails? _details;
  final List<CampusEvent> _events = [];
  int _page = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _applying = false;
  bool _hasApplication = false;
  String? _applicationStatus;
  bool _descriptionExpanded = false;
  String? _error;

  Future<void> _apply() async {
    if (_applying) return;
    final session = StudentSessionScope.of(context);
    setState(() => _applying = true);
    String message;
    try {
      await session.authenticated(
        (token) => session.api.applyToClub(token, widget.club.id),
      );
      _hasApplication = true;
      _applicationStatus = 'pending';
      message = 'Application submitted. Track it in My Applications.';
    } on ApiFailure catch (error) {
      _hasApplication = error.statusCode == 409;
      _applicationStatus =
          error.message.startsWith('Your previous application was declined.')
          ? 'rejected'
          : _hasApplication
          ? 'on_file'
          : null;
      message = error.message;
    } finally {
      if (mounted) setState(() => _applying = false);
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      setState(() {
        _details = null;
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
      final result = await session.authenticated((token) async {
        final details = await session.api.clubDetails(
          token,
          widget.club.id,
          page: _page,
        );
        MembershipApplication? application;
        try {
          application = await session.api.myApplicationForClub(
            token,
            widget.club.id,
          );
        } on ApiFailure {
          // Club details remain useful for roles that cannot submit applications.
        }
        return (details: details, application: application);
      });
      if (!mounted) return;
      setState(() {
        _details = result.details;
        _events.addAll(result.details.events);
        _total = result.details.total;
        _applicationStatus = result.application?.status;
        _hasApplication = result.application != null;
        _page++;
      });
    } on ApiFailure catch (error) {
      if (!mounted) return;
      if (error.statusCode == 401) {
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil(AppRoutes.authentication, (route) => false);
        return;
      }
      setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load club details.');
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final club = _details?.club ?? widget.club;
    final expandable = club.description.length > 180;
    return Scaffold(
      appBar: AppBar(title: const Text('Club details')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null && _details == null
            ? ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  CampusFeedback(
                    _error!,
                    icon: Icons.error_outline,
                    retry: () => _load(reset: true),
                    retryLabel: 'Retry details',
                  ),
                ],
              )
            : RefreshIndicator(
                onRefresh: () => _load(reset: true),
                child: ListView(
                  key: const ValueKey('club-details'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: SizedBox(
                        height: 174,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClubCoverPhoto(
                              category: club.category,
                              clubName: club.name,
                              height: 174,
                            ),
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Color(0xCC271047),
                                    Color(0x38271047),
                                  ],
                                  begin: Alignment.bottomLeft,
                                  end: Alignment.topRight,
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  ClubLogo(
                                    name: club.name,
                                    source: club.logoUrl,
                                    size: 64,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(bottom: 2),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            club.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleLarge
                                                ?.copyWith(
                                                  color: Colors.white,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                          const SizedBox(height: 7),
                                          DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(
                                                alpha: 0.94,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 4,
                                                  ),
                                              child: Text(
                                                displayClubCategory(
                                                  club.category,
                                                ),
                                                style: const TextStyle(
                                                  color:
                                                      CampusColors.purpleDark,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    const CampusSectionHeader(title: 'About'),
                    Text(
                      club.description,
                      maxLines: expandable && !_descriptionExpanded ? 4 : null,
                      overflow: expandable && !_descriptionExpanded
                          ? TextOverflow.ellipsis
                          : TextOverflow.clip,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    if (expandable)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => setState(
                            () => _descriptionExpanded = !_descriptionExpanded,
                          ),
                          child: Text(
                            _descriptionExpanded ? 'Show less' : 'Read more',
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    const CampusSectionHeader(title: 'Club Head'),
                    _buildClubHead(club),
                    ClubGallery(clubId: club.id),
                    const CampusSectionHeader(title: 'Upcoming events'),
                    if (_events.isEmpty)
                      const CampusFeedback(
                        'No upcoming published events for this club.',
                        icon: Icons.event_busy_outlined,
                      ),
                    for (final event in _events)
                      Card(
                        key: ValueKey('event-${event.id}'),
                        margin: const EdgeInsets.only(bottom: 8),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  StudentEventDetailsScreen(event: event),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.asset(
                                    'assets/images/events/workshop-reference.jpg',
                                    width: 72,
                                    height: 72,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const SizedBox(
                                      width: 72,
                                      height: 72,
                                      child: ColoredBox(
                                        color: CampusColors.lavender,
                                        child: Icon(
                                          Icons.event_rounded,
                                          color: CampusColors.purple,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        event.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${MaterialLocalizations.of(context).formatShortDate(event.startsAt.toLocal())} · ${_formatEventTime(context, event.startsAt)} · ${event.venue}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  color: CampusColors.purple,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_error != null && _details != null)
                      CampusFeedback(_error!, icon: Icons.error_outline),
                    if (_events.length < _total)
                      TextButton(
                        key: const ValueKey('load-more-events'),
                        onPressed: _loadingMore ? null : () => _load(),
                        child: Text(
                          _loadingMore ? 'Loading...' : 'Load more events',
                        ),
                      ),
                    const SizedBox(height: 18),
                    const CampusSectionHeader(title: 'Membership'),
                    FilledButton(
                      key: const ValueKey('apply-to-join-club'),
                      onPressed: _applying || _hasApplication ? null : _apply,
                      child: Text(
                        _applying
                            ? 'Submitting...'
                            : _hasApplication
                            ? _applicationStatus == 'rejected'
                                  ? 'Application Rejected'
                                  : 'Application on file'
                            : 'Apply to join',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const MembershipScreen(),
                        ),
                      ),
                      child: const Text('My Applications'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildClubHead(CampusClub club) {
    final head = _details?.clubHead;
    if (head != null) {
      return Card(
        child: InkWell(
          key: const ValueKey('public-club-head'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => _showClubHeadContact(club, head),
          child: ListTile(
            leading: CircleAvatar(
              radius: 22,
              backgroundColor: CampusColors.lavender,
              child: ClipOval(
                child: UploadedImage(
                  head.profilePictureUrl,
                  size: 44,
                  placeholder: ProfileInitials(head.fullName, size: 44),
                ),
              ),
            ),
            title: Text(head.fullName),
            subtitle: const Text('Club Head · View public contact'),
            trailing: const Icon(Icons.chevron_right_rounded),
          ),
        ),
      );
    }
    switch (_details?.clubHeadAvailability) {
      case 'occupied':
      case 'assigned':
        return const CampusFeedback(
          'A Club Head is assigned.',
          icon: Icons.badge_outlined,
        );
      case 'pending':
      case 'locked':
        return const CampusFeedback(
          'A Club Head application is under review.',
          icon: Icons.hourglass_top_outlined,
        );
      case 'vacant':
      case 'open':
        return OutlinedButton.icon(
          key: const ValueKey('apply-club-head'),
          onPressed: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ClubHeadScreen(club: club),
              ),
            );
            if (mounted) await _load(reset: true);
          },
          icon: const Icon(Icons.badge_outlined),
          label: const Text('Apply for Club Head'),
        );
      default:
        return const SizedBox.shrink();
    }
  }

  Future<void> _showClubHeadContact(
    CampusClub club,
    PublicClubHead head,
  ) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: CampusColors.lavender,
                  child: ClipOval(
                    child: UploadedImage(
                      head.profilePictureUrl,
                      size: 60,
                      placeholder: ProfileInitials(head.fullName, size: 60),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        head.fullName,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 3),
                      Text('${club.name} · Club Head'),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (head.publicContactPhone case final phone?) ...[
              SelectableText(phone, key: const ValueKey('club-head-phone')),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: phone));
                      if (sheetContext.mounted) {
                        ScaffoldMessenger.of(sheetContext).showSnackBar(
                          const SnackBar(content: Text('Phone number copied.')),
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy number'),
                  ),
                  if (!kIsWeb)
                    FilledButton.icon(
                      onPressed: () async {
                        try {
                          await const MethodChannel('campusconnect/contact')
                              .invokeMethod<void>('dial', {'number': phone});
                        } on PlatformException {
                          if (sheetContext.mounted) {
                            ScaffoldMessenger.of(sheetContext).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'The phone dialer is unavailable.',
                                ),
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.call_outlined),
                      label: const Text('Call'),
                    ),
                ],
              ),
            ] else
              const CampusFeedback(
                'The Club Head has not shared a contact number.',
                icon: Icons.visibility_off_outlined,
              ),
          ],
        ),
      ),
    ),
  );

  String _formatEventTime(BuildContext context, DateTime time) {
    final local = time.toLocal();
    final l10n = MaterialLocalizations.of(context);
    return '${l10n.formatFullDate(local)} · ${l10n.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }
}
