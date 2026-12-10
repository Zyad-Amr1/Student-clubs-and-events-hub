import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/input_text.dart';
import 'package:material_ui/material_ui.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    this.initialRegistration = false,
    this.savedEmail,
    this.sessionExpired = false,
  });

  final bool initialRegistration;
  final String? savedEmail;
  final bool sessionExpired;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  late final _email = TextEditingController(text: widget.savedEmail);
  final _universityId = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();

  late bool _register = widget.initialRegistration;
  bool _rememberAccount = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _universityId.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'This field is required' : null;

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final session = StudentSessionScope.of(context);
    try {
      if (_register) {
        await session.registerAndSignIn(
          fullName: _name.text,
          email: _email.text,
          universityId: _universityId.text,
          password: _password.text,
          confirmPassword: _confirmation.text,
          rememberAccount: _rememberAccount,
        );
      } else {
        await session.signIn(
          _email.text,
          _password.text,
          rememberAccount: _rememberAccount,
        );
      }
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Sign-in failed. Please retry.');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = StudentSessionScope.of(context);
    final canSubmit = session.ready && session.restoreError == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(_register ? 'Create student account' : 'Sign in'),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CampusHeader(
                      _register ? 'Join CampusConnect' : 'Welcome back',
                      _register
                          ? 'Create an account with your university details.'
                          : 'Sign in with your campus account.',
                      branded: true,
                    ),
                    const SizedBox(height: 20),
                    if (widget.sessionExpired &&
                        !_register &&
                        _error == null) ...[
                      const CampusFeedback(
                        'Your session expired or was revoked. Enter your password to continue.',
                        icon: Icons.lock_outline,
                      ),
                      const SizedBox(height: CampusSpacing.field),
                    ],
                    if (!session.ready) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: CampusSpacing.field),
                    ] else if (session.restoreError != null) ...[
                      CampusFeedback(
                        '${session.restoreError} Sign-in is paused so existing '
                        'secure accounts are not overwritten.',
                        icon: Icons.lock_outline,
                      ),
                      const SizedBox(height: CampusSpacing.field),
                      OutlinedButton.icon(
                        onPressed: session.busy
                            ? null
                            : session.prepareColdStart,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry secure storage'),
                      ),
                      const SizedBox(height: CampusSpacing.field),
                    ],
                    if (_register) ...[
                      TextFormField(
                        key: const ValueKey('register-name'),
                        controller: _name,
                        inputFormatters: humanTextFormatters,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          hintText: 'Full name',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                        validator: (value) {
                          final error = validateInputText(value, 'full name');
                          if (error != null) return error;
                          return value!.trim().length < 2
                              ? 'Enter your full name'
                              : null;
                        },
                      ),
                      const SizedBox(height: CampusSpacing.field),
                    ],
                    TextFormField(
                      key: const ValueKey('auth-email'),
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        hintText: 'University email',
                        prefixIcon: Icon(Icons.mail_outline_rounded),
                      ),
                      validator: (value) {
                        final error = validateInputText(
                          value,
                          'university email',
                        );
                        if (error != null) return error;
                        return !value!.contains('@')
                            ? 'Enter a valid email'
                            : null;
                      },
                    ),
                    const SizedBox(height: CampusSpacing.field),
                    if (_register) ...[
                      TextFormField(
                        key: const ValueKey('register-university-id'),
                        controller: _universityId,
                        decoration: const InputDecoration(
                          hintText: 'University ID',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        validator: (value) =>
                            validateInputText(value, 'university ID'),
                      ),
                      const SizedBox(height: CampusSpacing.field),
                    ],
                    TextFormField(
                      key: const ValueKey('auth-password'),
                      controller: _password,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: _register
                          ? const [AutofillHints.newPassword]
                          : const [AutofillHints.password],
                      decoration: const InputDecoration(
                        hintText: 'Password',
                        prefixIcon: Icon(Icons.lock_outline_rounded),
                      ),
                      validator: (value) {
                        final required = _required(value);
                        if (required != null) return required;
                        if (_register && value!.length < 8) {
                          return 'Use at least 8 characters';
                        }
                        return null;
                      },
                    ),
                    if (_register) ...[
                      const SizedBox(height: CampusSpacing.field),
                      TextFormField(
                        key: const ValueKey('register-confirm-password'),
                        controller: _confirmation,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          hintText: 'Confirm password',
                          prefixIcon: Icon(Icons.lock_outline_rounded),
                        ),
                        validator: (value) {
                          if (value != _password.text) {
                            return 'Passwords do not match';
                          }
                          return _required(value);
                        },
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      CampusFeedback(
                        _error!,
                        key: const ValueKey('auth-error'),
                        icon: Icons.error_outline,
                      ),
                    ],
                    if (session.supportsSavedAccounts)
                      CheckboxListTile(
                        key: const ValueKey('remember-account'),
                        title: const Text(
                          'Remember for in-app account switching',
                        ),
                        subtitle: const Text(
                          'Saves your name and email in this browser only. '
                          'Passwords and sessions are never saved; sign in '
                          'again after a page reload.',
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        value: _rememberAccount,
                        onChanged: _submitting || !canSubmit
                            ? null
                            : (value) => setState(
                                () => _rememberAccount = value ?? false,
                              ),
                      ),
                    const SizedBox(height: 24),
                    FilledButton(
                      key: const ValueKey('auth-submit'),
                      onPressed: _submitting || !canSubmit ? null : _submit,
                      child: _submitting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _register ? 'Register and sign in' : 'Sign in',
                            ),
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      key: const ValueKey('auth-toggle'),
                      onPressed: _submitting
                          ? null
                          : () => setState(() {
                              _register = !_register;
                              _error = null;
                              _formKey.currentState?.reset();
                            }),
                      child: Text(
                        _register
                            ? 'Already have an account? Sign in'
                            : 'New student? Create an account',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

