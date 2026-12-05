import 'package:campusconnect/features/auth/presentation/saved_accounts_screen.dart';
import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/app/routes.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/input_text.dart';
import 'package:campusconnect/core/portal_role.dart';
import 'package:campusconnect/shared/widgets/pick_image.dart';
import 'package:material_ui/material_ui.dart';

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen(this.profile, {super.key});
  final StudentProfile profile;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final _name = TextEditingController(text: widget.profile.fullName);
  late String? _faculty = widget.profile.faculty;
  late String? _department = widget.profile.department;
  late int? _year = widget.profile.academicYear;
  late Future<JsonObject> _catalog;
  String? _image;
  String? _error;
  String? _nameError;
  bool _changedImage = false;
  bool _busy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _loadCatalog();
    }
  }

  bool _initialized = false;

  void _loadCatalog() {
    if (widget.profile.accountType != 'student') {
      _catalog = Future.value({
        'faculties': <String, List<String>>{},
        'years': <int>[],
      });
      return;
    }
    final session = StudentSessionScope.of(context);
    _catalog = session.authenticated(session.api.academicCatalog);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final image = await pickImage();
      if (mounted && image != null) {
        setState(() {
          _image = image;
          _changedImage = true;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Choose a JPEG or PNG up to 512 KiB.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removePicture() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove profile picture?'),
        content: const Text(
          'Your initials will appear until you add another picture.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep picture'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (mounted && confirm == true) {
      setState(() {
        _changedImage = true;
        _image = null;
      });
    }
  }

  Future<void> _save() async {
    final invalidName = validateInputText(
      _name.text,
      'Full name',
      maxLength: 120,
    );
    if (invalidName != null) {
      setState(() => _error = invalidName);
      return;
    }
    if (_name.text.trim().length < 2) {
      setState(() => _error = 'Enter your full name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await StudentSessionScope.of(context).updateProfile({
        'full_name': _name.text.trim(),
        if (widget.profile.accountType == 'student') ...{
          'faculty': _faculty,
          'department': _department,
          'academic_year': _year,
        },
        if (_changedImage) 'picture_base64': _image,
      });
      if (mounted) Navigator.of(context).pop();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _dropdown<T>(
    String label,
    T? value,
    Iterable<T> values,
    ValueChanged<T?> change,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: InputDecorator(
      decoration: InputDecoration(
        enabled: !_busy,
        prefixIcon: Icon(_academicFieldIcon(label)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          isDense: true,
          value: values.contains(value) ? value : null,
          hint: Text(label),
          items: [
            const DropdownMenuItem(value: null, child: Text('Not specified')),
            for (final item in values)
              DropdownMenuItem(value: item, child: Text('$item')),
          ],
          onChanged: _busy ? null : change,
        ),
      ),
    ),
  );

  IconData _academicFieldIcon(String label) => switch (label) {
    'Faculty' => Icons.school_outlined,
    'Department' => Icons.account_tree_outlined,
    'Academic year' => Icons.calendar_today_outlined,
    _ => Icons.tune_outlined,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Edit Profile')),
    body: FutureBuilder<JsonObject>(
      future: _catalog,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.all(20),
            child: CampusFeedback(
              '${snapshot.error}',
              icon: Icons.error_outline,
              retry: () => setState(_loadCatalog),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final faculties = (snapshot.data!['faculties'] as Map)
            .cast<String, List>();
        final departments =
            faculties[_faculty]?.cast<String>() ?? const <String>[];
        final years = (snapshot.data!['years'] as List).cast<int>();
        return ListView(
          key: const ValueKey('edit-profile-form'),
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              color: CampusColors.lavender,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Semantics(
                      button: true,
                      label: 'Choose profile picture',
                      child: InkWell(
                        onTap: _busy ? null : _pick,
                        customBorder: const CircleBorder(),
                        child: Stack(
                          alignment: Alignment.bottomRight,
                          children: [
                            UploadedImage(
                              _changedImage
                                  ? (_image == null
                                        ? null
                                        : 'data:image/jpeg;base64,$_image')
                                  : widget.profile.picture,
                              size: 88,
                              placeholder: ProfileInitials(
                                widget.profile.fullName,
                                size: 88,
                              ),
                            ),
                            const CircleAvatar(
                              radius: 15,
                              backgroundColor: Colors.white,
                              child: Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: CampusColors.purple,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: _busy ? null : _pick,
                          icon: const Icon(Icons.add_a_photo_outlined),
                          label: Text(
                            _image == null
                                ? 'Choose picture'
                                : 'Picture selected',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _removePicture,
                          icon: const Icon(Icons.delete_outline_rounded),
                          label: const Text('Remove picture'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const CampusSectionHeader(title: 'Personal information'),
            TextField(
              controller: _name,
              inputFormatters: humanTextFormatters,
              onChanged: (value) => setState(
                () => _nameError = validateInputText(
                  value,
                  'Full name',
                  maxLength: 120,
                ),
              ),
              enabled: !_busy,
              decoration: InputDecoration(
                hintText: 'Full name',
                prefixIcon: const Icon(Icons.person_outline_rounded),
                errorText: _nameError,
              ),
            ),
            Text('Email · ${widget.profile.email}'),
            Text('University ID · ${widget.profile.universityId}'),
            if (widget.profile.accountType == 'student') ...[
              const SizedBox(height: 12),
              const CampusSectionHeader(title: 'Academic information'),
              _dropdown(
                'Faculty',
                _faculty,
                faculties.keys,
                (value) => setState(() {
                  _faculty = value;
                  if (!(faculties[value]?.contains(_department) ?? false)) {
                    _department = null;
                  }
                }),
              ),
              _dropdown(
                'Department',
                _department,
                departments,
                (value) => setState(() => _department = value),
              ),
              _dropdown(
                'Academic year',
                _year,
                years,
                (value) => setState(() => _year = value),
              ),
            ],
            if (_error != null)
              CampusFeedback(_error!, icon: Icons.error_outline),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: const Text('Save profile'),
            ),
          ],
        );
      },
    ),
  );
}

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  String? _message;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    if ([_current, _new, _confirm].any((field) => field.text.length > 128)) {
      setState(() => _message = 'Passwords cannot exceed 128 characters.');
      return;
    }
    if (_current.text.isEmpty ||
        _new.text.length < 8 ||
        _new.text != _confirm.text) {
      setState(
        () => _message = 'Enter your current password and matching new passwords of at least 8 characters.',
      );
      return;
    }
    final session = StudentSessionScope.of(context);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await session.authenticated(
        (token) => session.api.changePassword(token, {
          'current_password': _current.text,
          'new_password': _new.text,
          'confirm_password': _confirm.text,
        }),
      );
      if (!mounted) return;
      _current.clear();
      _new.clear();
      _confirm.clear();
      _message = 'Password changed.';
    } on ApiFailure catch (error) {
      _message = error.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = StudentSessionScope.of(context).signedIn;
    return Scaffold(
      appBar: AppBar(title: const Text('Change password')),
      body: SafeArea(
        child: ListView(
          padding: CampusSpacing.pagePadding,
          children: [
            if (!signedIn)
              const Text('Sign in again to change your password.')
            else ...[
              const CampusSectionHeader(title: 'Password'),
              for (final entry in {
                'Current password': _current,
                'New password': _new,
                'Confirm new password': _confirm,
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: CampusSpacing.field),
                  child: TextField(
                    controller: entry.value,
                    enabled: !_busy,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: entry.key,
                      prefixIcon: const Icon(Icons.lock_outline_rounded),
                      errorText: entry.value.text.length > 128
                          ? '${entry.key} cannot exceed 128 characters.'
                          : null,
                    ),
                  ),
                ),
              if (_message != null) CampusFeedback(_message!),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _change,
                child: const Text('Change password'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class AccountSettingsScreen extends StatefulWidget {
  const AccountSettingsScreen({super.key});

  @override
  State<AccountSettingsScreen> createState() => _AccountSettingsScreenState();
}

class _AccountSettingsScreenState extends State<AccountSettingsScreen> {
  bool _busy = false;

  Future<void> _logout() async {
    setState(() => _busy = true);
    String? warning;
    try {
      await StudentSessionScope.of(context).logout();
    } on ApiFailure catch (error) {
      warning = error.message;
    }
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil(AppRoutes.home, (_) => false);
    if (warning != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(warning)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = StudentSessionScope.of(context);
    final user = session.profile;
    void open(Widget screen) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen));
    return Scaffold(
      appBar: AppBar(title: const Text('My Account')),
      body: SafeArea(
        child: ListView(
          padding: CampusSpacing.pagePadding,
          children: [
            if (user != null) ...[
              Card(
                child: ListTile(
                  leading: UploadedImage(user.picture, size: 48),
                  title: Text(user.fullName),
                  subtitle: Text('${user.email}\n${session.portal.label}'),
                ),
              ),
              const SizedBox(height: CampusSpacing.section),
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Change password'),
                onTap: () => open(const ChangePasswordScreen()),
              ),
              if (session.supportsSavedAccounts) ...[
                ListTile(
                  leading: const Icon(Icons.switch_account_outlined),
                  title: const Text('Switch account'),
                  onTap: () =>
                      open(const SavedAccountsScreen(switchOnly: true)),
                ),
                ListTile(
                  leading: const Icon(Icons.manage_accounts_outlined),
                  title: const Text('Manage saved accounts'),
                  onTap: () => open(const SavedAccountsScreen()),
                ),
              ],
              const SizedBox(height: CampusSpacing.section),
              OutlinedButton.icon(
                key: const ValueKey('role-logout'),
                onPressed: _busy || session.busy ? null : _logout,
                icon: const Icon(Icons.logout),
                label: Text(_busy ? 'Signing out...' : 'Sign out'),
              ),
            ] else
              const CampusFeedback('Sign in again to manage your account.'),
          ],
        ),
      ),
    );
  }
}
