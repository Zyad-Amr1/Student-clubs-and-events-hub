import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/club_categories.dart';
import 'package:campusconnect/core/input_text.dart';
import 'package:campusconnect/shared/widgets/club_logo.dart';
import 'package:campusconnect/shared/widgets/pick_image.dart';
import 'package:material_ui/material_ui.dart';

class ClubManagementForm extends StatefulWidget {
  const ClubManagementForm({this.request, this.club, super.key});
  final ClubCreationRequest? request;
  final CampusClub? club;

  @override
  State<ClubManagementForm> createState() => _ClubManagementFormState();
}

class _ClubManagementFormState extends State<ClubManagementForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.club?.name ?? widget.request?.name,
  );
  late final _description = TextEditingController(
    text: widget.club?.description ?? widget.request?.description,
  );
  late final _headContact = TextEditingController(
    text: widget.club?.publicHeadContactPhone ?? '',
  );
  late final _originalCategory =
      widget.club?.category ?? widget.request?.category;
  late String? _category = _originalCategory;
  String? _image;
  bool _logoChanged = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _headContact.dispose();
    super.dispose();
  }

  Future<void> _selectImage() async {
    setState(() => _busy = true);
    try {
      final image = await pickImage();
      if (mounted && image != null) {
        _image = image;
        _logoChanged = true;
        _error = null;
      }
    } catch (_) {
      _error = 'Choose a JPEG or PNG up to 512 KiB.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeLogo() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove club logo?'),
        content: const Text(
          'The default club mark will be shown after saving.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep logo'),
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
        _logoChanged = true;
        _image = null;
      });
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final session = StudentSessionScope.of(context);
    final club = widget.club;
    final data = <String, dynamic>{
      if (club == null) 'name': _name.text.trim(),
      'description': _description.text.trim(),
      'category': _category!,
      if (_logoChanged) 'logo_base64': _image,
      if (club != null)
        'public_head_contact_phone': _headContact.text.trim().isEmpty
            ? null
            : _headContact.text.trim(),
    };
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (club != null) {
        await session.authenticated(
          (token) => session.api.updateManagedClub(token, club.id, data),
        );
      } else {
        await session.authenticated(
          (token) =>
              session.api.saveClubRequest(token, data, id: widget.request?.id),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiFailure catch (error) {
      _error = error.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editingClub = widget.club != null;
    final title = editingClub
        ? 'Edit Club Profile'
        : widget.request != null
        ? 'Edit Club Request'
        : 'Request a New Club';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: CampusSpacing.pagePadding,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              const CampusSectionHeader(title: 'Club information'),
              if (editingClub)
                Text('Club name · ${widget.club!.name}')
              else
                _field(_name, 'Club name', 120),
              const SizedBox(height: CampusSpacing.field),
              _field(_description, 'Description', 3000, lines: 5),
              const SizedBox(height: CampusSpacing.field),
              if (editingClub) ...[
                TextFormField(
                  controller: _headContact,
                  inputFormatters: humanTextFormatters,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  decoration: const InputDecoration(
                    hintText: 'Public Club Head phone (optional)',
                    prefixIcon: Icon(Icons.phone_outlined),
                    helperText: 'Shared with students who view this club. Leave empty to keep it private.',
                  ),
                  validator: (value) {
                    final phone = value?.trim() ?? '';
                    if (phone.isEmpty) return null;
                    if (phone.length > 32) {
                      return 'Public contact number cannot exceed 32 characters.';
                    }
                    final digits = phone.replaceAll(RegExp(r'\D'), '');
                    return RegExp(r'^\+?[0-9][0-9 ()-]*$').hasMatch(phone) &&
                            digits.length >= 7 &&
                            digits.length <= 15
                        ? null
                        : 'Enter a valid public contact number.';
                  },
                ),
                const SizedBox(height: CampusSpacing.field),
              ],
              DropdownButtonFormField<String>(
                key: const ValueKey('club-category-choice'),
                initialValue: _category,
                decoration: const InputDecoration(
                  hintText: 'Category',
                  prefixIcon: Icon(Icons.category_outlined),
                ),
                isExpanded: true,
                items: [
                  if (_originalCategory case final legacy?
                      when !clubCategories.contains(legacy))
                    DropdownMenuItem(value: legacy, child: Text(legacy)),
                  for (final category in clubCategories)
                    DropdownMenuItem(value: category, child: Text(category)),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _category = value),
                validator: (value) =>
                    value == null ? 'Select a category.' : null,
              ),
              const CampusSectionHeader(title: 'Club logo'),
              Center(
                child: ClubLogo(
                  name: widget.club?.name ?? widget.request?.name ?? '',
                  source: _logoChanged
                      ? (_image == null
                            ? null
                            : 'data:image/jpeg;base64,$_image')
                      : widget.club?.logoUrl ?? widget.request?.logoUrl,
                ),
              ),
              const SizedBox(height: CampusSpacing.section),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    height: 48,
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : _selectImage,
                      icon: const Icon(Icons.add_a_photo_outlined),
                      label: Text(
                        _image == null ? 'Choose logo' : 'Logo selected',
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _removeLogo,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('Remove logo'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: CampusColors.redFg,
                      ),
                    ),
                  ),
                ],
              ),
              if (_error != null)
                CampusFeedback(_error!, icon: Icons.error_outline),
              if (_busy) const LinearProgressIndicator(),
              const SizedBox(height: CampusSpacing.section),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(
                    editingClub || widget.request != null
                        ? 'Save changes'
                        : 'Submit request',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    int limit, {
    int lines = 1,
  }) => TextFormField(
    controller: controller,
    inputFormatters: humanTextFormatters,
    enabled: !_busy,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    maxLines: lines,
    decoration: InputDecoration(
      hintText: label,
      prefixIcon: Icon(
        label == 'Description' ? Icons.notes_outlined : Icons.groups_outlined,
      ),
    ),
    validator: (value) =>
        validateInputText(value, label, multiline: lines > 1, maxLength: limit),
  );
}

class ManagedClubProfileScreen extends StatefulWidget {
  const ManagedClubProfileScreen(this.clubId, {super.key});
  final String clubId;

  @override
  State<ManagedClubProfileScreen> createState() =>
      _ManagedClubProfileScreenState();
}

class _ManagedClubProfileScreenState extends State<ManagedClubProfileScreen> {
  Future<CampusClub>? _club;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _club ??= _fetch();
  }

  Future<CampusClub> _fetch() {
    final session = StudentSessionScope.of(context);
    return session.authenticated(
      (token) => session.api.managedClubProfile(token, widget.clubId),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<CampusClub>(
    future: _club,
    builder: (context, snapshot) {
      if (snapshot.hasData) return ClubManagementForm(club: snapshot.data);
      return Scaffold(
        appBar: AppBar(title: const Text('Edit Club Profile')),
        body: Center(
          child: snapshot.hasError
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('${snapshot.error}'),
                    TextButton(
                      onPressed: () => setState(() => _club = _fetch()),
                      child: const Text('Retry'),
                    ),
                  ],
                )
              : const CircularProgressIndicator(),
        ),
      );
    },
  );
}
