import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/labels.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ui.dart';
import '../data/account_models.dart';
import '../data/session_controller.dart';

/// "Cabinet" tab. What it lists comes only from `GET /me`: memberships, the
/// role in the active company, the company's directions and platform rights.
/// The server still checks every action; hiding a section is a convenience.
class CabinetScreen extends ConsumerWidget {
  const CabinetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final session = ref.watch(sessionProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.cabinet)),
      body: AsyncView(
        value: session,
        onRetry: () => ref.invalidate(sessionProvider),
        data: (me) => me == null
            ? const _Guest()
            : RefreshIndicator(
                onRefresh: () => ref.read(sessionProvider.notifier).refreshMe(),
                child: _Member(me: me),
              ),
      ),
    );
  }
}

class _Guest extends ConsumerWidget {
  const _Guest();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final expired = ref.watch(expiredProvider);
    return ListView(
      padding: const EdgeInsets.all(Space.page),
      children: [
        MessageView(
          compact: true,
          icon: expired ? Icons.lock_clock_outlined : Icons.person_outline_rounded,
          title: expired ? l.sessionExpiredTitle : l.guestTitle,
          body: expired ? l.sessionExpiredBody : l.guestBody,
        ),
        FilledButton(onPressed: () => context.push('/login'), child: Text(l.signIn)),
        const SizedBox(height: Space.sm),
        OutlinedButton(onPressed: () => context.push('/register'), child: Text(l.register)),
        const SizedBox(height: Space.xl),
        const _LanguageTile(),
      ],
    );
  }
}

class _Member extends ConsumerWidget {
  const _Member({required this.me});

  final Me me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final active = me.activeCompany;

    return ListView(
      key: const PageStorageKey('cabinet'),
      padding: const EdgeInsets.only(bottom: Space.xl),
      children: [
        _UserCard(me: me),
        BlockTitle(title: l.activeCompany),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: active == null ? _NoCompany(me: me) : _ActiveCompany(me: me, company: active),
        ),
        if (me.pendingInvitations > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.gap, Space.page, 0),
            child: Material(
              color: Gold.c100,
              borderRadius: BorderRadius.circular(Radii.lg),
              clipBehavior: Clip.antiAlias,
              child: NavRow(
                icon: Icons.mail_outline_rounded,
                iconColor: Gold.goldInk,
                iconBackground: Colors.white,
                title: l.invitationsPending(me.pendingInvitations),
                onTap: () => context.push('/account/invitations'),
              ),
            ),
          ),
        if (active != null) ...[
          BlockTitle(title: l.companySections),
          RowGroup(
            children: [
              NavRow(
                icon: Icons.apartment_outlined,
                title: l.companyData,
                onTap: () => context.push('/account/company'),
              ),
              NavRow(icon: Icons.group_outlined, title: l.members, onTap: () => context.push('/account/members')),
              NavRow(
                icon: Icons.verified_user_outlined,
                title: l.verification,
                subtitle: verificationLabel(l, active.verification),
                onTap: () => context.push('/account/verification'),
              ),
            ],
          ),
          if (active.isSupplier) ...[
            BlockTitle(title: l.supplierSections),
            RowGroup(
              children: [
                NavRow(
                  icon: Icons.local_offer_outlined,
                  title: l.myOffers,
                  onTap: () => context.push('/account/offers'),
                ),
                // Only owners file requests for new cards (server rule).
                if (active.isOwner)
                  NavRow(
                    icon: Icons.post_add_outlined,
                    title: l.catalogRequests,
                    onTap: () => context.push('/account/requests'),
                  ),
              ],
            ),
          ],
          if (active.isBuyer) ...[
            BlockTitle(title: l.buyerSections),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              child: SoonNote(text: l.ordersSoon),
            ),
          ],
        ],
        if (me.isPlatformStaff) ...[
          BlockTitle(title: l.platformStaff),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      for (final r in [...me.platformRoles, ...me.platformPermissions])
                        Pill(label: staffLabel(l, r), background: Brand.c50, foreground: Brand.c800),
                    ],
                  ),
                  const SizedBox(height: Space.md),
                  Text(l.staffWebOnly, style: t.bodyMedium?.copyWith(color: Neutral.c700)),
                ],
              ),
            ),
          ),
        ],
        BlockTitle(title: l.personalSection),
        RowGroup(
          children: [
            NavRow(icon: Icons.person_outline_rounded, title: l.profile, onTap: () => context.push('/account/profile')),
            NavRow(icon: Icons.devices_outlined, title: l.sessions, onTap: () => context.push('/account/sessions')),
            NavRow(
              icon: Icons.mail_outline_rounded,
              title: l.myInvitations,
              onTap: () => context.push('/account/invitations'),
            ),
          ],
        ),
        const SizedBox(height: Space.gap),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: Space.page),
          child: _LanguageTile(),
        ),
        const SizedBox(height: Space.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: Danger.ink, backgroundColor: Colors.white),
            icon: const Icon(Icons.logout_rounded),
            label: Text(l.signOut),
            onPressed: () async {
              await ref.read(sessionProvider.notifier).logout();
              if (context.mounted) showMessage(context, l.signedOut);
            },
          ),
        ),
      ],
    );
  }
}

/// Name and contact of the signed-in user; opens the profile.
class _UserCard extends StatelessWidget {
  const _UserCard({required this.me});

  final Me me;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final initials = me.fullName
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first.toUpperCase())
        .join();
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: () => context.push('/account/profile'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.md, Space.lg),
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: Brand.c800,
                foregroundColor: Colors.white,
                child: Text(initials.isEmpty ? '?' : initials, style: t.titleMedium?.copyWith(color: Colors.white)),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(me.fullName, style: t.titleLarge),
                    Text(me.email ?? me.phone ?? '', style: t.bodyMedium?.copyWith(color: Neutral.c600)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Neutral.c400),
            ],
          ),
        ),
      ),
    );
  }
}

String staffLabel(AppLocalizations l, String code) => switch (code) {
  'mrx' => l.roleMrx,
  'admin' => l.roleAdmin,
  'catalog.moderate' => l.permModerate,
  'catalog.categories' => l.permCategories,
  'catalog.brands' => l.permBrands,
  _ => code,
};

/// What to do next about the company check, by status of `GET /me`.
String verificationNext(AppLocalizations l, String status) => switch (status) {
  'approved' => l.verifNextApproved,
  'draft' => l.verifNextDraft,
  'in_review' => l.verifNextInReview,
  'needs_changes' => l.verifNextNeedsChanges,
  'rejected' => l.verifNextRejected,
  'reverification' => l.verifNextReverification,
  _ => l.verifNextNone,
};

class _ActiveCompany extends StatelessWidget {
  const _ActiveCompany({required this.me, required this.company});

  final Me me;
  final Membership company;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final c = company;
    final approved = c.verification == 'approved';
    // The owner can act on these statuses; in review means waiting.
    final actionable = !approved && c.verification != 'in_review';
    final directions = [if (c.isSupplier) l.directionSupplier, if (c.isBuyer) l.directionBuyer].join(' · ');

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Radii.lg),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: Brand.c50, borderRadius: BorderRadius.circular(Radii.md)),
                  child: const Icon(Icons.apartment_rounded, color: Brand.c700),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.name, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        [c.isOwner ? l.roleOwner : l.roleEmployee, if (directions.isNotEmpty) directions].join(' · '),
                        style: t.bodySmall?.copyWith(color: Neutral.c600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                approved
                    ? const VerifiedBadge()
                    : Pill(
                        label: verificationLabel(l, c.verification),
                        background: Gold.c100,
                        foreground: Gold.goldInk,
                      ),
                if (c.suspended) Pill(label: l.suspended, background: Danger.bg, foreground: Danger.ink),
              ],
            ),
            const SizedBox(height: Space.sm),
            Text(verificationNext(l, c.verification), style: t.bodyMedium?.copyWith(color: Neutral.c700)),
            if (actionable && !c.isOwner) ...[
              const SizedBox(height: Space.xs),
              Text(l.verifNextOwnerOnly, style: t.bodySmall?.copyWith(color: Neutral.c600)),
            ],
            const SizedBox(height: Space.md),
            Row(
              children: [
                if (actionable && c.isOwner) ...[
                  Expanded(
                    child: FilledButton(
                      onPressed: () => context.push('/account/verification'),
                      child: Text(l.openVerification, textAlign: TextAlign.center),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                ],
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => showCompanySwitcher(context, me),
                    icon: const Icon(Icons.swap_horiz_rounded),
                    label: Text(l.switchCompany),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NoCompany extends StatelessWidget {
  const _NoCompany({required this.me});

  final Me me;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(me.companies.isEmpty ? l.noCompanyBody : l.chooseCompanyBody),
          const SizedBox(height: Space.md),
          if (me.companies.isNotEmpty)
            FilledButton(onPressed: () => showCompanySwitcher(context, me), child: Text(l.chooseCompany))
          else
            FilledButton(onPressed: () => context.push('/account/company/new'), child: Text(l.createCompany)),
        ],
      ),
    );
  }
}

/// Bottom sheet listing the user's companies. Choosing one makes it the
/// session's active company on the server; data of the previous one is dropped.
Future<void> showCompanySwitcher(BuildContext context, Me me) {
  return showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CompanySwitcher(me: me),
  );
}

class _CompanySwitcher extends ConsumerStatefulWidget {
  const _CompanySwitcher({required this.me});

  final Me me;

  @override
  ConsumerState<_CompanySwitcher> createState() => _CompanySwitcherState();
}

class _CompanySwitcherState extends ConsumerState<_CompanySwitcher> {
  int? _busy;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(0, 0, 0, Space.lg),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.sm),
          child: Text(l.chooseCompany, style: Theme.of(context).textTheme.headlineSmall),
        ),
        for (final c in widget.me.companies)
          ListTile(
            leading: Icon(
              c.id == widget.me.activeCompanyId ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: Brand.c700,
            ),
            title: Text(c.name),
            subtitle: Text('${c.isOwner ? l.roleOwner : l.roleEmployee} · ${verificationLabel(l, c.verification)}'),
            trailing: _busy == c.id
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                : null,
            onTap: _busy != null || c.id == widget.me.activeCompanyId
                ? null
                : () async {
                    setState(() => _busy = c.id);
                    try {
                      await ref.read(sessionProvider.notifier).setActiveCompany(c.id);
                      if (context.mounted) Navigator.of(context).pop();
                    } catch (e) {
                      if (context.mounted) showError(context, e);
                    } finally {
                      if (mounted) setState(() => _busy = null);
                    }
                  },
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.add_business_outlined),
          title: Text(l.createCompany),
          onTap: () {
            Navigator.of(context).pop();
            context.push('/account/company/new');
          },
        ),
      ],
    );
  }
}

class _LanguageTile extends ConsumerWidget {
  const _LanguageTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    final current = ref.watch(localeProvider);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.language, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: Space.sm),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'kk', label: Text('Қазақша')),
              ButtonSegment(value: 'ru', label: Text('Русский')),
            ],
            selected: {current.languageCode},
            onSelectionChanged: (v) => ref.read(localeProvider.notifier).set(Locale(v.first)),
          ),
        ],
      ),
    );
  }
}
