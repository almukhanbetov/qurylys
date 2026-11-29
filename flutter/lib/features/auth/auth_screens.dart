import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/auth_trace.dart';
import '../../core/network/error_text.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/common.dart';
import '../account/data/account_repository.dart';
import '../account/data/session_controller.dart';

/// Contact as the API expects: an email, or a Kazakh phone in +7 format.
String normalizeContact(String raw) {
  final s = raw.trim();
  if (s.contains('@')) return s.toLowerCase();
  final digits = s.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 11 && (digits.startsWith('8') || digits.startsWith('7'))) return '+7${digits.substring(1)}';
  if (digits.length == 10) return '+7$digits';
  return s;
}

bool looksLikeContact(String raw) {
  final c = normalizeContact(raw);
  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(c) || RegExp(r'^\+7\d{10}$').hasMatch(c);
}

/// Same length rule as the API (10–128); the server also rejects common passwords.
String? passwordProblem(AppLocalizations l, String v) => v.length < 10 || v.length > 128 ? l.passwordRule : null;

class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({required this.title, required this.subtitle, required this.child});

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xxl),
              children: [
                Text(title, style: t.headlineMedium),
                const SizedBox(height: Space.sm),
                Text(subtitle, style: t.bodyLarge?.copyWith(color: Neutral.c600)),
                const SizedBox(height: Space.xl),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.from});

  /// Where to return after signing in.
  final String? from;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _contact = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _contact.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    authTrace('login tap: busy=$_busy');
    if (_busy) return;
    final valid = _form.currentState!.validate();
    authTrace(
      'login validation: contact=${looksLikeContact(_contact.text) ? (normalizeContact(_contact.text).contains('@') ? 'email' : 'phone') : 'invalid'}, '
      'password=${_password.text.isEmpty ? 'empty' : 'filled'}, valid=$valid',
    );
    if (!valid) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(accountRepositoryProvider).login(normalizeContact(_contact.text), _password.text);
      await ref.read(sessionProvider.notifier).signedIn();
      authTrace('login done: mounted=$mounted, go=${widget.from ?? '/account'}');
      if (!mounted) return;
      _password.clear();
      context.go(widget.from ?? '/account');
    } catch (e) {
      authTrace('login failed: ${e.runtimeType}${e is ApiException ? ' ${e.status} ${e.code}' : ''}');
      if (mounted) setState(() => _error = errorText(context.l, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final expired = ref.watch(expiredProvider);
    return _AuthScaffold(
      title: l.signInTitle,
      subtitle: l.signInSubtitle,
      child: Form(
        key: _form,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (expired) ...[SoonNote(text: l.sessionExpiredBody), const SizedBox(height: Space.lg)],
              TextFormField(
                controller: _contact,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email, AutofillHints.telephoneNumber],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: l.contact, helperText: l.contactHelp),
                validator: (v) => looksLikeContact(v ?? '') ? null : l.errInvalidContact,
              ),
              const SizedBox(height: Space.lg),
              TextFormField(
                controller: _password,
                obscureText: _hidden,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: l.password,
                  suffixIcon: IconButton(
                    tooltip: _hidden ? l.showPassword : l.hidePassword,
                    icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _hidden = !_hidden),
                  ),
                ),
                validator: (v) => (v ?? '').isEmpty ? l.required : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: Space.md),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: Space.xl),
              BusyButton(label: l.signIn, busy: _busy, onPressed: _submit),
              const SizedBox(height: Space.sm),
              TextButton(onPressed: () => context.push('/forgot'), child: Text(l.forgotPassword)),
              const Divider(height: Space.xxl),
              Text(l.noAccount, textAlign: TextAlign.center),
              const SizedBox(height: Space.sm),
              OutlinedButton(onPressed: () => context.push('/register'), child: Text(l.register)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Six-digit code from the message. Used by registration and recovery.
class CodeField extends StatelessWidget {
  const CodeField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return TextFormField(
      controller: controller,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(letterSpacing: 8),
      decoration: InputDecoration(labelText: l.code, helperText: l.codeHelp),
      validator: (v) => (v ?? '').length == 6 ? null : l.codeRule,
    );
  }
}

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _contact = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  String? _challenge;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _contact, _password, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(context.l, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() => _run(() async {
    final challenge = await ref
        .read(accountRepositoryProvider)
        .register(fullName: _name.text.trim(), contact: normalizeContact(_contact.text), password: _password.text);
    if (mounted) setState(() => _challenge = challenge);
  });

  Future<void> _confirm() => _run(() async {
    await ref.read(accountRepositoryProvider).confirmRegistration(_challenge!, _code.text);
    _password.clear();
    await ref.read(sessionProvider.notifier).signedIn();
    if (mounted) context.go('/account');
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final codeStep = _challenge != null;
    return _AuthScaffold(
      title: codeStep ? l.confirmTitle : l.registerTitle,
      subtitle: codeStep ? l.codeSent(normalizeContact(_contact.text)) : l.registerSubtitle,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!codeStep) ...[
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                textInputAction: TextInputAction.next,
                maxLength: 120,
                decoration: InputDecoration(labelText: l.fullName),
                validator: (v) => (v ?? '').trim().length < 2 ? l.required : null,
              ),
              const SizedBox(height: Space.sm),
              TextFormField(
                controller: _contact,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: l.contact, helperText: l.contactRegisterHelp),
                validator: (v) => looksLikeContact(v ?? '') ? null : l.errInvalidContact,
              ),
              const SizedBox(height: Space.lg),
              TextFormField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(labelText: l.password, helperText: l.passwordRule),
                validator: (v) => passwordProblem(l, v ?? ''),
              ),
            ] else
              CodeField(controller: _code),
            if (_error != null) ...[
              const SizedBox(height: Space.md),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: Space.xl),
            BusyButton(label: codeStep ? l.confirm : l.getCode, busy: _busy, onPressed: codeStep ? _confirm : _start),
            if (codeStep)
              TextButton(
                onPressed: _busy ? null : () => setState(() => _challenge = null),
                child: Text(l.changeContact),
              ),
          ],
        ),
      ),
    );
  }
}

class ForgotScreen extends ConsumerStatefulWidget {
  const ForgotScreen({super.key});

  @override
  ConsumerState<ForgotScreen> createState() => _ForgotScreenState();
}

class _ForgotScreenState extends ConsumerState<ForgotScreen> {
  final _form = GlobalKey<FormState>();
  final _contact = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  String? _challenge;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_contact, _code, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(context.l, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final codeStep = _challenge != null;
    return _AuthScaffold(
      title: l.recoveryTitle,
      subtitle: codeStep ? l.recoveryCodeSent : l.recoverySubtitle,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!codeStep)
              TextFormField(
                controller: _contact,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: l.contact),
                validator: (v) => looksLikeContact(v ?? '') ? null : l.errInvalidContact,
              )
            else ...[
              CodeField(controller: _code),
              const SizedBox(height: Space.lg),
              TextFormField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(labelText: l.newPassword, helperText: l.passwordRule),
                validator: (v) => passwordProblem(l, v ?? ''),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: Space.md),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: Space.xl),
            BusyButton(
              label: codeStep ? l.savePassword : l.getCode,
              busy: _busy,
              onPressed: codeStep
                  ? () => _run(() async {
                      await ref.read(accountRepositoryProvider).reset(_challenge!, _code.text, _password.text);
                      _password.clear();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.passwordResetDone)));
                      context.go('/login');
                    })
                  : () => _run(() async {
                      final c = await ref.read(accountRepositoryProvider).forgot(normalizeContact(_contact.text));
                      if (mounted) setState(() => _challenge = c);
                    }),
            ),
          ],
        ),
      ),
    );
  }
}
