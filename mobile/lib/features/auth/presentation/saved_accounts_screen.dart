import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/app/routes.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/portal_role.dart';
import 'package:campusconnect/core/session.dart';
import 'package:campusconnect/features/auth/presentation/auth_screen.dart';
import 'package:campusconnect/shared/widgets/pick_image.dart';
import 'package:material_ui/material_ui.dart';

class SavedAccountsButton extends StatelessWidget {
  const SavedAccountsButton({super.key});

  @override
  Widget build(BuildContext context) {
    final session = StudentSessionScope.of(context);
    if (!session.supportsSavedAccounts) return const SizedBox.shrink();
    return OutlinedButton.icon(
      onPressed: session.busy
          ? null
          : () => Navigator.of(context).pushNamed(AppRoutes.savedAccounts),
      icon: const Icon(Icons.switch_account_outlined),
      label: const Text('Switch account'),
    );
  }
}

class SavedAccountsScreen extends StatefulWidget {
  const SavedAccountsScreen({
    this.switchOnly = false,
    this.startupChooser = false,
    super.key,
  });

  final bool switchOnly;
  final bool startupChooser;

  @override
  State<SavedAccountsScreen> createState() => _SavedAccountsScreenState();
}

class _SavedAccountsScreenState extends State<SavedAccountsScreen> {
  String? _error;
  final Map<String, Future<String?>> _pictures = {};

  Future<String?> _pictureFor(StudentSession session, SavedAccount account) =>
      _pictures.putIfAbsent(
        account.id,
        () => session.savedAccountPicture(account.id),
      );

  Future<void> _select(SavedAccount account) async {
    setState(() => _error = null);
    try {
      final session = StudentSessionScope.of(context);
      final activated = await session.switchAccount(account.id);
      if (!mounted) return;
      if (activated) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      } else {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                AuthScreen(savedEmail: account.email, sessionExpired: true),
          ),
        );
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to open this saved account.');
      }
    }
  }

  Future<void> _remove(SavedAccount account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove saved account?'),
        content: Text(
          '${account.email} will be signed out and removed from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final session = StudentSessionScope.of(context);
    final current = session.profile?.id == account.id;
    setState(() => _error = null);
    try {
      await session.removeSavedAccount(account.id);
      if (mounted && current) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = StudentSessionScope.of(context);
    final accounts = session.savedAccounts;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.startupChooser
              ? 'Choose an account'
              : widget.switchOnly
              ? 'Switch account'
              : session.signedIn
              ? 'Switch or manage accounts'
              : 'Saved accounts',
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (widget.startupChooser) ...[
                  CampusGradientBanner(
                    height: 132,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Welcome back',
                          key: const ValueKey('startup-chooser-header'),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Choose a saved account to continue.',
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (session.restoreError != null) ...[
                  CampusFeedback(
                    session.restoreError!,
                    icon: Icons.error_outline,
                  ),
                  OutlinedButton.icon(
                    onPressed: session.busy ? null : session.restore,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Retry session'),
                  ),
                  const SizedBox(height: 12),
                ],
                if (accounts.isEmpty)
                  const CampusFeedback(
                    'Choose “Remember this account” when signing in to save it here.',
                    icon: Icons.person_outline,
                  ),
                if (_error != null)
                  CampusFeedback(_error!, icon: Icons.error_outline),
                if (session.busy) const LinearProgressIndicator(),
                for (final account in accounts)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      key: ValueKey('saved-account-${account.id}'),
                      contentPadding: EdgeInsets.zero,
                      leading: FutureBuilder<String?>(
                        future: _pictureFor(session, account),
                        builder: (context, snapshot) => CircleAvatar(
                          backgroundColor: CampusColors.lavender,
                          child: ClipOval(
                            child: UploadedImage(
                              snapshot.data ??
                                  (session.profile?.id == account.id
                                      ? session.profile?.picture
                                      : null),
                              size: 44,
                              placeholder: ProfileInitials(
                                account.fullName,
                                size: 44,
                              ),
                            ),
                          ),
                        ),
                      ),
                      title: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            account.fullName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Container(
                            key: ValueKey('saved-account-role-${account.id}'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: CampusColors.purple,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              account.portal.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Text(
                        '${account.email}\n${session.profile?.id == account.id
                            ? 'Active account'
                            : account.hasSession
                            ? 'Saved account'
                            : 'Password required'}',
                      ),
                      isThreeLine: true,
                      onTap: session.busy ? null : () => _select(account),
                      trailing: widget.switchOnly
                          ? null
                          : IconButton(
                              tooltip: 'Remove saved account',
                              onPressed: session.busy
                                  ? null
                                  : () => _remove(account),
                              icon: const Icon(Icons.person_remove_outlined),
                            ),
                    ),
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: session.busy
                      ? null
                      : () =>
                            Navigator.of(context)
                                .pushNamed(AppRoutes.authentication),
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: Text(
                    widget.startupChooser
                        ? 'Use another account'
                        : 'Add another account',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
