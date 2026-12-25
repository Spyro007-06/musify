import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../frame.dart';
import '../theme.dart';
import '../widgets/basics.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key, this.next});

  /// Where to go once you're in. Without it, back to where you came from.
  final String? next;

  @override
  Widget build(BuildContext context) => _AuthForm(
    title: 'Welcome back.',
    subtitle: 'Your next favorite track is waiting.',
    action: 'Log In',
    working: 'Logging in...',
    failed: 'Login failed. Please try again.',
    next: next,
    width: 384,
    fields: const [
      _Field(
        'Email or Username',
        'Enter your email or username',
        autofill: [AutofillHints.username, AutofillHints.email],
      ),
      _Field('Password', 'Enter your password', secret: true, autofill: [AutofillHints.password]),
    ],
    check: (values) => values.any((v) => v.trim().isEmpty) ? 'Please enter your email/username and password' : null,
    submit: (values) async {
      await api.login(values[0], values[1]);
      return true;
    },
    otherQuestion: "Don't have an account?",
    other: 'Sign up',
    otherPath: '/signup',
  );
}

class SignUpScreen extends StatelessWidget {
  const SignUpScreen({super.key, this.next});
  final String? next;

  @override
  Widget build(BuildContext context) => _AuthForm(
    title: 'Find your frequency.',
    subtitle: 'Make room for more music.',
    action: 'Create Account',
    working: 'Creating account...',
    failed: 'Signup failed. Please try again.',
    next: next,
    width: 448,
    fields: const [
      _Field('Email *', 'you@example.com', keyboard: TextInputType.emailAddress, autofill: [AutofillHints.email]),
      _Field('Username *', 'Pick a unique username', autofill: [AutofillHints.newUsername]),
      _Field('Display Name (Optional)', 'Your public name', autofill: [AutofillHints.name]),
      _Field(
        'Password *',
        '8+ chars, upper & lowercase, a number & symbol',
        secret: true,
        autofill: [AutofillHints.newPassword],
        hint: _passwordHint,
      ),
    ],
    check: signUpProblem,
    submit: (values) async {
      final [email, username, name, password] = values;
      final open = await api.signUp(
        email: email.trim(),
        username: username.trim(),
        password: password,
        displayName: name.trim().isEmpty ? null : name.trim(),
      );
      if (!open) toast('Your account is ready. Please log in.', kind: Tone.success);
      return open;
    },
    otherQuestion: 'Already have an account?',
    other: 'Log in',
    otherPath: '/login',
  );
}

/// What the password still needs. The login service has the same rules, but only says so after a round trip.
List<String> passwordNeeds(String password) => [
  if (password.length < 8) '8+ characters',
  if (!password.contains(RegExp('[a-z]'))) 'a lowercase letter',
  if (!password.contains(RegExp('[A-Z]'))) 'an uppercase letter',
  if (!password.contains(RegExp('[0-9]'))) 'a number',
  if (!password.contains(RegExp('[^A-Za-z0-9]'))) 'a symbol',
];

(String, Color)? _passwordHint(String password) {
  if (password.isEmpty) return null;
  final needs = passwordNeeds(password);
  return needs.isEmpty ? ('✓ Strong enough', brand400) : ('Still needs: ${needs.join(', ')}', warning400);
}

String? signUpProblem(List<String> values) {
  final [email, username, _, password] = values;
  if (email.trim().isEmpty || username.trim().isEmpty || password.isEmpty) return 'Please fill in all required fields';
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email.trim())) return 'Please enter a valid email address';
  if (username.trim().length < 3) return 'Username must be at least 3 characters';
  if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(username.trim())) {
    return 'Username can only contain letters, numbers, and underscores';
  }
  final needs = passwordNeeds(password);
  return needs.isEmpty ? null : 'Password needs ${needs.join(', ')}';
}

class _Field {
  const _Field(this.label, this.placeholder, {this.secret = false, this.keyboard, required this.autofill, this.hint});
  final String label, placeholder;
  final bool secret;
  final TextInputType? keyboard;
  final List<String> autofill;

  /// A line under the field that follows the typing.
  final (String, Color)? Function(String value)? hint;
}

class _AuthForm extends StatefulWidget {
  const _AuthForm({
    required this.title,
    required this.subtitle,
    required this.action,
    required this.working,
    required this.failed,
    required this.next,
    required this.width,
    required this.fields,
    required this.check,
    required this.submit,
    required this.otherQuestion,
    required this.other,
    required this.otherPath,
  });

  final String title, subtitle, action, working, failed, otherQuestion, other, otherPath;
  final String? next;
  final double width;
  final List<_Field> fields;

  /// What is wrong with the values, if anything.
  final String? Function(List<String> values) check;

  /// True once you're logged in.
  final Future<bool> Function(List<String> values) submit;

  @override
  State<_AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<_AuthForm> {
  late final _values = [for (final _ in widget.fields) TextEditingController()];
  bool _busy = false, _show = false;
  String? _error;

  @override
  void dispose() {
    for (final value in _values) {
      value.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final values = [for (final v in _values) v.text];
    final problem = widget.check(values);
    setState(() {
      _error = problem;
      _busy = problem == null;
    });
    if (problem != null) return;
    try {
      final loggedIn = await widget.submit(values);
      // Offers to remember the password.
      TextInput.finishAutofillContext();
      if (!mounted) return;
      if (!loggedIn) return _goTo(widget.otherPath);
      if (widget.next == null && router.canPop()) return router.pop();
      router.go(widget.next ?? '/home');
    } on ApiError catch (e) {
      _error = e.message;
    } catch (_) {
      _error = widget.failed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _goTo(String path) =>
      router.pushReplacement(widget.next == null ? path : '$path?redirect=${Uri.encodeComponent(widget.next!)}');

  @override
  Widget build(BuildContext context) => Scaffold(
    body: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.topCenter,
          radius: 1.2,
          colors: [Color(0xff1d3a2f), canvas],
          stops: [0, .65],
        ),
      ),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Container(
                  constraints: BoxConstraints(maxWidth: widget.width),
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: neutral800),
                    boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 40, offset: Offset(0, 20))],
                  ),
                  child: AutofillGroup(child: _form()),
                ),
                const SizedBox(height: 12),
                Tap(
                  onTap: () => router.canPop() ? router.pop() : router.go('/search'),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text('Continue without an account', style: text(13, color: neutral400)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _form() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: Brand(mark: 44, size: 24)),
      const SizedBox(height: 28),
      Semantics(
        header: true,
        child: Text(widget.title, textAlign: TextAlign.center, style: display(30)),
      ),
      const SizedBox(height: 8),
      Text(
        widget.subtitle,
        textAlign: TextAlign.center,
        style: text(14, color: neutral400),
      ),
      const SizedBox(height: 24),
      if (_error != null)
        Semantics(
          liveRegion: true,
          child: Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: danger500.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: danger500.withValues(alpha: .2)),
            ),
            child: Text(_error!, style: text(14, color: danger300)),
          ),
        ),
      for (final (i, field) in widget.fields.indexed) ...[
        Text(
          field.label,
          style: text(14, weight: FontWeight.w500, color: neutral400),
        ),
        const SizedBox(height: 4),
        Semantics(
          label: field.label,
          child: TextField(
            controller: _values[i],
            enabled: !_busy,
            obscureText: field.secret && !_show,
            keyboardType: field.keyboard ?? (field.secret ? TextInputType.visiblePassword : TextInputType.text),
            autofillHints: field.autofill,
            autocorrect: false,
            enableSuggestions: !field.secret,
            style: text(14),
            textInputAction: field == widget.fields.last ? TextInputAction.done : TextInputAction.next,
            onSubmitted: field == widget.fields.last ? (_) => _submit() : null,
            decoration: InputDecoration(
              hintText: field.placeholder,
              suffixIcon: !field.secret
                  ? null
                  : IconTap(
                      _show ? LucideIcons.eyeOff : LucideIcons.eye,
                      label: _show ? 'Hide password' : 'Show password',
                      size: 18,
                      onTap: () => setState(() => _show = !_show),
                    ),
            ),
          ),
        ),
        if (field.hint case final hint?)
          ValueListenableBuilder(
            valueListenable: _values[i],
            builder: (_, value, _) => switch (hint(value.text)) {
              (final words, final color) => Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(words, style: text(12, color: color)),
              ),
              null => const SizedBox.shrink(),
            },
          ),
        const SizedBox(height: 16),
      ],
      const SizedBox(height: 4),
      Pill(_busy ? widget.working : widget.action, onTap: _submit, busy: _busy, fill: brand400, height: 48),
      const Padding(padding: EdgeInsets.only(top: 12), child: SlowNotice()),
      const SizedBox(height: 12),
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(widget.otherQuestion, style: text(14, color: neutral400)),
          Tap(
            onTap: () => _goTo(widget.otherPath),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
              child: Text(
                widget.other,
                style: text(14, weight: FontWeight.w600, color: brand400),
              ),
            ),
          ),
        ],
      ),
    ],
  );
}
