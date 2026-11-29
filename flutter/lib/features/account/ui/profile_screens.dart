import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/dates.dart';
import '../../../core/l10n.dart';
import '../../../core/network/error_text.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/auth_screens.dart';
import '../data/account_models.dart';
import '../data/account_repository.dart';
import '../data/session_controller.dart';
import 'guards.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return SignedIn(
      title: l.profile,
      builder: (context, me) => Scaffold(
        appBar: AppBar(title: Text(l.profile)),
        body: ListView(
          padding: const EdgeInsets.all(Space.page),
          children: [
            _NameForm(me: me),
            const SizedBox(height: Space.lg),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InfoRow(label: l.email, value: me.email ?? '—'),
                  InfoRow(label: l.phone, value: me.phone ?? '—'),
                  const SizedBox(height: Space.xs),
                  Text(l.contactsWebOnly, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Neutral.c500)),
                ],
              ),
            ),
            const SizedBox(height: Space.lg),
            const _PasswordForm(),
          ],
        ),
      ),
    );
  }
}

class _NameForm extends ConsumerStatefulWidget {
  const _NameForm({required this.me});

  final Me me;

  @override
  ConsumerState<_NameForm> createState() => _NameFormState();
}

class _NameFormState extends ConsumerState<_NameForm> {
  late final _name = TextEditingController(text: widget.me.fullName);
  final _form = GlobalKey<FormState>();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Panel(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _name,
              maxLength: 120,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: l.fullName),
              validator: (v) => (v ?? '').trim().length < 2 ? l.required : null,
            ),
            const SizedBox(height: Space.sm),
            BusyButton(
              label: l.save,
              busy: _busy,
              onPressed: () async {
                if (!_form.currentState!.validate()) return;
                setState(() => _busy = true);
                try {
                  await ref.read(accountRepositoryProvider).updateName(_name.text.trim());
                  await ref.read(sessionProvider.notifier).refreshMe();
                  if (context.mounted) showMessage(context, l.saved);
                } catch (e) {
                  if (context.mounted) showError(context, e);
                } finally {
                  if (mounted) setState(() => _busy = false);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PasswordForm extends ConsumerStatefulWidget {
  const _PasswordForm();

  @override
  ConsumerState<_PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends ConsumerState<_PasswordForm> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Panel(
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.changePassword, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Space.xs),
            Text(l.changePasswordNote, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Neutral.c500)),
            const SizedBox(height: Space.md),
            TextFormField(
              controller: _current,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: InputDecoration(labelText: l.currentPassword),
              validator: (v) => (v ?? '').isEmpty ? l.required : null,
            ),
            const SizedBox(height: Space.md),
            TextFormField(
              controller: _next,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(labelText: l.newPassword, helperText: l.passwordRule),
              validator: (v) => passwordProblem(l, v ?? ''),
            ),
            if (_error != null) ...[
              const SizedBox(height: Space.sm),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: Space.md),
            BusyButton(
              label: l.savePassword,
              busy: _busy,
              onPressed: () async {
                if (!_form.currentState!.validate()) return;
                setState(() {
                  _busy = true;
                  _error = null;
                });
                try {
                  await ref.read(accountRepositoryProvider).changePassword(_current.text, _next.text);
                  _current.clear();
                  _next.clear();
                  if (context.mounted) showMessage(context, l.passwordChanged);
                } catch (e) {
                  if (mounted) setState(() => _error = errorText(l, e));
                } finally {
                  if (mounted) setState(() => _busy = false);
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

final sessionsProvider = FutureProvider.autoDispose<List<SessionInfo>>(
  (ref) => ref.watch(accountRepositoryProvider).sessions(),
);

/// The user's sessions; any can be ended, the current one included.
class SessionsScreen extends ConsumerWidget {
  const SessionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    return SignedIn(
      title: l.sessions,
      builder: (context, me) => Scaffold(
        appBar: AppBar(title: Text(l.sessions)),
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(sessionsProvider.future),
          child: AsyncView(
            value: ref.watch(sessionsProvider),
            onRetry: () => ref.invalidate(sessionsProvider),
            data: (list) => ListView(
              padding: const EdgeInsets.all(Space.page),
              children: [
                Text(l.sessionsNote, style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: Space.md),
                for (final s in list) ...[
                  Card(
                    child: ListTile(
                      leading: Icon(s.current ? Icons.smartphone : Icons.devices_other_outlined),
                      title: Text(
                        s.userAgent.isEmpty ? l.unknownDevice : s.userAgent,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${s.current ? '${l.thisDevice} · ' : ''}${l.lastActive(formatDateTime(s.lastSeenAt, context.locale.languageCode))}',
                      ),
                      trailing: IconButton(
                        tooltip: l.endSession,
                        icon: const Icon(Icons.logout),
                        onPressed: () async {
                          try {
                            await ref.read(accountRepositoryProvider).endSession(s.id);
                            if (s.current) {
                              await ref.read(sessionProvider.notifier).logout();
                            } else {
                              ref.invalidate(sessionsProvider);
                            }
                          } catch (e) {
                            if (context.mounted) showError(context, e);
                          }
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                ],
                if (list.length > 1)
                  OutlinedButton(
                    onPressed: () async {
                      try {
                        await ref.read(accountRepositoryProvider).endOtherSessions();
                        ref.invalidate(sessionsProvider);
                        if (context.mounted) showMessage(context, l.otherSessionsEnded);
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      }
                    },
                    child: Text(l.endOtherSessions),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final invitationsProvider = FutureProvider.autoDispose<List<MyInvitation>>(
  (ref) => ref.watch(accountRepositoryProvider).invitations(),
);

class InvitationsScreen extends ConsumerWidget {
  const InvitationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    return SignedIn(
      title: l.myInvitations,
      builder: (context, me) => Scaffold(
        appBar: AppBar(title: Text(l.myInvitations)),
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(invitationsProvider.future),
          child: AsyncView(
            value: ref.watch(invitationsProvider),
            onRetry: () => ref.invalidate(invitationsProvider),
            isEmpty: (v) => v.isEmpty,
            empty: EmptyView(icon: Icons.mail_outline, title: l.noInvitations, body: l.noInvitationsBody),
            data: (list) => ListView.separated(
              padding: const EdgeInsets.all(Space.page),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
              itemBuilder: (context, i) => _InvitationCard(invitation: list[i]),
            ),
          ),
        ),
      ),
    );
  }
}

class _InvitationCard extends ConsumerStatefulWidget {
  const _InvitationCard({required this.invitation});

  final MyInvitation invitation;

  @override
  ConsumerState<_InvitationCard> createState() => _InvitationCardState();
}

class _InvitationCardState extends ConsumerState<_InvitationCard> {
  bool _busy = false;

  Future<void> _answer(bool accept) async {
    setState(() => _busy = true);
    try {
      await ref.read(accountRepositoryProvider).answerInvitation(widget.invitation.id, accept: accept);
      ref.invalidate(invitationsProvider);
      await ref.read(sessionProvider.notifier).refreshMe();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final inv = widget.invitation;
    final t = Theme.of(context).textTheme;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(inv.companyName, style: t.titleMedium),
          if (inv.invitedBy != null) Text(l.invitedBy(inv.invitedBy!), style: t.bodyMedium),
          Text(
            l.expiresAt(formatDateTime(inv.expiresAt, context.locale.languageCode)),
            style: t.bodySmall?.copyWith(color: Neutral.c500),
          ),
          const SizedBox(height: Space.md),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(onPressed: _busy ? null : () => _answer(false), child: Text(l.decline)),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: FilledButton(onPressed: _busy ? null : () => _answer(true), child: Text(l.accept)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
