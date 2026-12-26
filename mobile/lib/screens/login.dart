import 'dart:math';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../app.dart';
import '../frame.dart';
import '../theme.dart';
import '../widgets/basics.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key, this.next, this.email});

  /// Where to go once you're in. Without it, back to where you came from.
  final String? next;
  final String? email;

  @override
  Widget build(BuildContext context) => _AuthForm(
    title: 'Welcome back.',
    subtitle: 'Your next favorite track is waiting.',
    action: 'Log In',
    working: 'Logging in...',
    failed: 'Login failed. Please try again.',
    next: next,
    width: 384,
    fields: [
      _Field(
        'Email or Username',
        'Enter your email or username',
        value: email,
        autofill: const [AutofillHints.username, AutofillHints.email],
      ),
      const _Field('Password', 'Enter your password', secret: true, autofill: [AutofillHints.password]),
    ],
    check: (values) => values.any((v) => v.trim().isEmpty) ? 'Please enter your email/username and password' : null,
    submit: (values) async {
      await api.login(values[0], values[1]);
      return null;
    },
    aside: ('Forgot password?', '/forgot-password'),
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
      if (open) return null;
      toast('Your account is ready. Please log in.', kind: Tone.success);
      return '/login';
    },
    otherQuestion: 'Already have an account?',
    other: 'Log in',
    otherPath: '/login',
  );
}

class ForgotPasswordScreen extends StatelessWidget {
  const ForgotPasswordScreen({super.key, this.next, this.email});
  final String? next, email;

  @override
  Widget build(BuildContext context) => _AuthForm(
    title: 'Forgot your password?',
    subtitle: "We'll email you a code for a new one.",
    action: 'Send Code',
    working: 'Sending...',
    failed: "Couldn't send the code. Please try again.",
    next: next,
    width: 384,
    // Your username may be what you typed on the login page.
    fields: [_emailField(_isEmail(email ?? '') ? email : null)],
    check: (values) => _isEmail(values.single) ? null : _notAnEmail,
    submit: (values) async {
      await api.sendCode(values.single.trim());
      return '/reset-password';
    },
    aside: ('I have a code', '/reset-password'),
    checkAside: true,
    back: '/login',
    otherQuestion: 'Remembered it?',
    other: 'Log in',
    otherPath: '/login',
  );
}

class ResetPasswordScreen extends StatelessWidget {
  const ResetPasswordScreen({super.key, this.next, required this.email});
  final String? next;
  final String email;

  @override
  Widget build(BuildContext context) => _AuthForm(
    title: 'Check your email.',
    // Musify doesn't say whether an address has an account.
    subtitle: 'If $email has an account, a code is on its way. Look in your spam folder too.',
    action: 'Verify Code',
    working: 'Checking...',
    failed: "Couldn't check the code. Please try again.",
    next: next,
    email: email,
    width: 384,
    fields: const [
      _Field('6-digit code', '', boxes: true, autofill: [AutofillHints.oneTimeCode]),
    ],
    check: (values) => values.single.length < _codeLength ? 'Please enter the 6-digit code from the email' : null,
    submit: (values) async {
      await api.checkCode(email, values.single);
      return '/new-password';
    },
    aside: ('Send a new code', '/forgot-password'),
    back: '/forgot-password',
    otherQuestion: 'Remembered it?',
    other: 'Log in',
    otherPath: '/login',
  );
}

class NewPasswordScreen extends StatelessWidget {
  const NewPasswordScreen({super.key, this.next, required this.email});
  final String? next;
  final String email;

  @override
  Widget build(BuildContext context) => _AuthForm(
    title: 'Choose a new password.',
    subtitle: 'Your code was right. One last step.',
    action: 'Set New Password',
    working: 'Saving...',
    failed: "Couldn't set the password. Please try again.",
    next: next,
    email: email,
    width: 384,
    fields: const [
      _Field(
        'New Password',
        '8+ chars, upper & lowercase, a number & symbol',
        secret: true,
        autofill: [AutofillHints.newPassword],
        hint: _passwordHint,
      ),
    ],
    check: (values) => _passwordProblem(values.single),
    submit: (values) async {
      await api.setPassword(values.single);
      toast('Your new password is set.', kind: Tone.success);
      return null;
    },
    aside: ('Send a new code', '/forgot-password'),
    back: '/forgot-password',
    otherQuestion: 'Remembered it?',
    other: 'Log in',
    otherPath: '/login',
  );
}

_Field _emailField(String? value) => _Field(
  'Email',
  'you@example.com',
  value: value,
  keyboard: TextInputType.emailAddress,
  autofill: const [AutofillHints.email],
);

/// As set in Supabase, see Backend/RUNBOOK.md.
const _codeLength = 6;

const _notAnEmail = 'Please enter a valid email address';
bool _isEmail(String value) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim());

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

String? _passwordProblem(String password) {
  final needs = passwordNeeds(password);
  return needs.isEmpty ? null : 'Password needs ${needs.join(', ')}';
}

String? signUpProblem(List<String> values) {
  final [email, username, _, password] = values;
  if (email.trim().isEmpty || username.trim().isEmpty || password.isEmpty) return 'Please fill in all required fields';
  if (!_isEmail(email)) return _notAnEmail;
  if (username.trim().length < 3) return 'Username must be at least 3 characters';
  if (!RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(username.trim())) {
    return 'Username can only contain letters, numbers, and underscores';
  }
  return _passwordProblem(password);
}

class _Field {
  const _Field(
    this.label,
    this.placeholder, {
    this.value,
    this.secret = false,
    this.boxes = false,
    this.keyboard,
    required this.autofill,
    this.hint,
  });
  final String label, placeholder;

  /// What it starts with.
  final String? value;
  final bool secret;

  /// A box for each digit of the emailed code.
  final bool boxes;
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
    this.email,
    required this.width,
    required this.fields,
    required this.check,
    required this.submit,
    this.aside,
    this.checkAside = false,
    this.back,
    required this.otherQuestion,
    required this.other,
    required this.otherPath,
  });

  final String title, subtitle, action, working, failed, otherQuestion, other, otherPath;
  final String? next;

  /// Whose password this is about, where an earlier page has asked for it.
  final String? email;
  final double width;
  final List<_Field> fields;

  /// What is wrong with the values, if anything.
  final String? Function(List<String> values) check;

  /// The page to go on with, or null once you're logged in.
  final Future<String?> Function(List<String> values) submit;

  /// A link under the fields, and where it leads.
  final (String, String)? aside;

  /// Whether the values have to be right for it.
  final bool checkAside;

  /// Where Back leads. These pages take each other's place, so by itself it would leave them all.
  final String? back;

  @override
  State<_AuthForm> createState() => _AuthFormState();
}

class _AuthFormState extends State<_AuthForm> {
  late final _values = [for (final field in widget.fields) TextEditingController(text: field.value)];
  bool _busy = false, _show = false;
  String? _error;

  @override
  void dispose() {
    for (final value in _values) {
      value.dispose();
    }
    super.dispose();
  }

  List<String> get _typed => [for (final v in _values) v.text];

  Future<void> _submit() async {
    if (_busy) return;
    final values = _typed;
    final problem = widget.check(values);
    setState(() {
      _error = problem;
      _busy = problem == null;
    });
    if (problem != null) return;
    try {
      final goOn = await widget.submit(values);
      // Offers to remember the password.
      TextInput.finishAutofillContext();
      if (!mounted) return;
      if (goOn != null) return _goTo(goOn);
      if (widget.next == null && router.canPop()) return router.pop();
      router.go(widget.next ?? '/home');
    } on ApiError catch (e) {
      _error = e.message;
      // Only a refused code is useless. Without a connection, it may still be right.
      if (widget.fields.last.boxes && e.status == 400) _values.last.clear();
    } catch (_) {
      _error = widget.failed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _goTo(String path) => router.pushReplacement(
    widget.next == null ? path : '$path?redirect=${Uri.encodeComponent(widget.next!)}',
    extra: widget.email ?? _values.first.text.trim(),
  );

  Widget _link(String label, String path, {bool check = false}) => Tap(
    onTap: () {
      final problem = check ? widget.check(_typed) : null;
      problem == null ? _goTo(path) : setState(() => _error = problem);
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      child: Text(
        label,
        style: text(14, weight: FontWeight.w600, color: brand400),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: widget.back == null,
    onPopInvokedWithResult: (left, _) {
      if (!left) _goTo(widget.back!);
    },
    child: _page(),
  );

  Widget _page() => Scaffold(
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
      // Not shown, but the phone saves the new password together with it.
      if (widget.email case final email?)
        ExcludeFocus(
          child: Offstage(
            child: TextFormField(initialValue: email, autofillHints: const [AutofillHints.username]),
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
          child: field.boxes
              ? _CodeBoxes(_values[i], autofill: field.autofill, onDone: _submit)
              : TextField(
                  controller: _values[i],
                  enabled: !_busy,
                  // With the email known, it is the only thing left to type.
                  autofocus: widget.email != null,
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
        if (field != widget.fields.last || widget.aside == null) const SizedBox(height: 16),
      ],
      if (widget.aside case (final label, final path)?)
        Align(
          alignment: Alignment.centerRight,
          child: _link(label, path, check: widget.checkAside),
        ),
      const SizedBox(height: 4),
      Pill(_busy ? widget.working : widget.action, onTap: _submit, busy: _busy, fill: brand400, height: 48),
      const Padding(padding: EdgeInsets.only(top: 12), child: SlowNotice()),
      const SizedBox(height: 12),
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(widget.otherQuestion, style: text(14, color: neutral400)),
          _link(widget.other, widget.otherPath),
        ],
      ),
    ],
  );
}

/// The boxes are only a picture on top of a single field, so that pasting and TalkBack work as in any other field.
class _CodeBoxes extends StatelessWidget {
  const _CodeBoxes(this.code, {required this.autofill, required this.onDone});
  final TextEditingController code;
  final List<String> autofill;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        // The drop under the cursor would point at digits you can't see.
        child: TextSelectionTheme(
          data: const TextSelectionThemeData(selectionHandleColor: Colors.transparent),
          child: TextField(
            controller: code,
            autofocus: true,
            keyboardType: TextInputType.number,
            autofillHints: autofill,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(_codeLength)],
            // The digits in the field don't line up with the boxes, so a tap goes to the next empty one.
            onTap: () => code.selection = TextSelection.collapsed(offset: code.text.length),
            onSubmitted: (_) => onDone(),
          ),
        ),
      ),
      IgnorePointer(
        child: ExcludeSemantics(
          // As dark as the card, or the field would show between the boxes.
          child: ColoredBox(
            color: surface,
            child: ValueListenableBuilder(
              valueListenable: code,
              builder: (_, value, _) {
                final cursor = value.selection.isValid ? value.selection.extentOffset : value.text.length;
                return Row(
                  spacing: 8,
                  children: [
                    for (var i = 0; i < _codeLength; i++)
                      Expanded(
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 56),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: neutral900,
                            borderRadius: BorderRadius.circular(6),
                            border: i == min(cursor, _codeLength - 1)
                                ? Border.all(color: brand400, width: 2)
                                : Border.all(color: neutral700),
                          ),
                          child: Text(
                            i < value.text.length ? value.text[i] : '',
                            style: text(24, weight: FontWeight.w600),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ],
  );
}
