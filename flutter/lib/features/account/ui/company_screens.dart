import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format/bin.dart';
import '../../../core/format/dates.dart';
import '../../../core/l10n.dart';
import '../../../core/labels.dart';
import '../../../core/network/error_text.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/state_views.dart';
import '../data/account_models.dart';
import '../data/account_repository.dart';
import '../data/session_controller.dart';
import 'guards.dart';

/// Data of the active company; dropped when the company changes.
final companyProvider = FutureProvider.autoDispose<Company>((ref) {
  final id = ref.watch(activeCompanyIdProvider);
  if (id == null) throw StateError('no active company');
  return ref.watch(accountRepositoryProvider).company(id);
});

final membersProvider = FutureProvider.autoDispose<List<CompanyMember>>((ref) {
  final id = ref.watch(activeCompanyIdProvider);
  if (id == null) throw StateError('no active company');
  return ref.watch(accountRepositoryProvider).members(id);
});

final verificationProvider = FutureProvider.autoDispose<CompanyVerification>((ref) {
  final id = ref.watch(activeCompanyIdProvider);
  if (id == null) throw StateError('no active company');
  return ref.watch(accountRepositoryProvider).verification(id);
});

class CompanyScreen extends ConsumerWidget {
  const CompanyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    return WithCompany(
      title: l.companyData,
      builder: (context, me, membership) => Scaffold(
        appBar: AppBar(
          title: Text(l.companyData),
          actions: [
            if (membership.isOwner)
              IconButton(
                tooltip: l.edit,
                onPressed: () => context.push('/account/company/edit'),
                icon: const Icon(Icons.edit_outlined),
              ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(companyProvider.future),
          child: AsyncView(
            value: ref.watch(companyProvider),
            onRetry: () => ref.invalidate(companyProvider),
            data: (c) => ListView(
              padding: const EdgeInsets.all(Space.page),
              children: [
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.name, style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: Space.sm),
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.sm,
                        children: [
                          if (c.isSupplier)
                            Pill(label: l.directionSupplier, background: Neutral.c50, foreground: Neutral.c700),
                          if (c.isBuyer)
                            Pill(label: l.directionBuyer, background: Neutral.c50, foreground: Neutral.c700),
                          Pill(
                            label: verificationLabel(l, c.verification),
                            background: Brand.c50,
                            foreground: Brand.c800,
                          ),
                        ],
                      ),
                      const Divider(height: Space.xl),
                      InfoRow(label: l.bin, value: c.bin),
                      InfoRow(label: l.city, value: c.city),
                      InfoRow(label: l.legalAddress, value: c.legalAddress),
                      InfoRow(label: l.actualAddress, value: c.actualAddress),
                      InfoRow(label: l.workPhone, value: c.workPhone),
                      InfoRow(label: l.representative, value: c.representativeName),
                    ],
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

/// Create a company, or edit the active one (owner). Changing key requisites
/// of a verified company sends it back to verification (server rule).
class CompanyFormScreen extends ConsumerStatefulWidget {
  const CompanyFormScreen({super.key, required this.edit});

  final bool edit;

  @override
  ConsumerState<CompanyFormScreen> createState() => _CompanyFormScreenState();
}

class _CompanyFormScreenState extends ConsumerState<CompanyFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _bin = TextEditingController();
  final _city = TextEditingController();
  final _legal = TextEditingController();
  final _actual = TextEditingController();
  final _phone = TextEditingController();
  final _rep = TextEditingController();
  String? _savedBin; // the stored number when editing
  bool _buyer = true;
  bool _supplier = false;
  bool _wasSupplier = false;
  bool _busy = false;
  bool _filled = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _bin, _city, _legal, _actual, _phone, _rep]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Company c) {
    if (_filled) return;
    _filled = true;
    _name.text = c.name;
    _bin.text = c.bin;
    _savedBin = c.bin;
    _city.text = c.city;
    _legal.text = c.legalAddress;
    _actual.text = c.actualAddress;
    _phone.text = c.workPhone;
    _rep.text = c.representativeName;
    _buyer = c.isBuyer;
    _supplier = c.isSupplier;
    _wasSupplier = c.isSupplier;
  }

  /// C10: dropping the direction keeps the offers but hides published ones.
  Future<bool> _confirmSupplierRemoval() async {
    final l = context.l;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.supplierRemovalTitle),
        content: Text(l.supplierRemovalBody),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l.confirm)),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _save() async {
    final l = context.l;
    if (!_form.currentState!.validate()) return;
    if (!_buyer && !_supplier) {
      setState(() => _error = l.directionRequired);
      return;
    }
    if (widget.edit && _wasSupplier && !_supplier && !await _confirmSupplierRemoval()) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final details = CompanyDetails(
      name: _name.text.trim(),
      bin: _bin.text.trim(),
      city: _city.text.trim(),
      legalAddress: _legal.text.trim(),
      actualAddress: _actual.text.trim(),
      workPhone: _phone.text.trim(),
      representativeName: _rep.text.trim(),
      isBuyer: _buyer,
      isSupplier: _supplier,
    );
    final repo = ref.read(accountRepositoryProvider);
    try {
      if (widget.edit) {
        await repo.updateCompany(ref.read(activeCompanyIdProvider)!, details);
        ref.invalidate(companyProvider);
      } else {
        final id = await repo.createCompany(details);
        await ref.read(sessionProvider.notifier).setActiveCompany(id);
      }
      await ref.read(sessionProvider.notifier).refreshMe();
      if (!mounted) return;
      showMessage(context, l.saved);
      context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(l, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final title = widget.edit ? l.editCompany : l.createCompany;
    if (widget.edit) {
      return WithCompany(
        title: title,
        ownerOnly: true,
        builder: (context, me, m) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: AsyncView(
            value: ref.watch(companyProvider),
            onRetry: () => ref.invalidate(companyProvider),
            data: (c) {
              _fill(c);
              return _formBody(context, showKeyNote: c.verification == 'approved');
            },
          ),
        ),
      );
    }
    return SignedIn(
      title: title,
      builder: (context, me) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: _formBody(context, showKeyNote: false),
      ),
    );
  }

  Widget _formBody(BuildContext context, {required bool showKeyNote}) {
    final l = context.l;
    Widget field(
      TextEditingController c,
      String label, {
      TextInputType? type,
      int maxLength = 200,
      List<TextInputFormatter>? fmt,
      String? Function(String)? check,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: Space.sm),
      child: TextFormField(
        controller: c,
        keyboardType: type,
        inputFormatters: fmt,
        maxLength: maxLength,
        decoration: InputDecoration(labelText: label, counterText: ''),
        validator: (v) => (v ?? '').trim().isEmpty ? l.required : check?.call(v!.trim()),
      ),
    );
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(Space.page),
        children: [
          if (showKeyNote) ...[SoonNote(text: l.keyFieldsNote), const SizedBox(height: Space.lg)],
          field(_name, l.companyName),
          field(
            _bin,
            l.bin,
            type: TextInputType.number,
            maxLength: 12,
            fmt: [FilteringTextInputFormatter.digitsOnly],
            check: (v) => binAccepted(v, current: _savedBin) ? null : l.errInvalidBin,
          ),
          field(_city, l.city, maxLength: 100),
          field(_legal, l.legalAddress),
          field(_actual, l.actualAddress),
          field(_phone, l.workPhone, type: TextInputType.phone, maxLength: 30),
          field(_rep, l.representative, maxLength: 120),
          const SizedBox(height: Space.sm),
          Text(l.directions, style: Theme.of(context).textTheme.titleMedium),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _buyer,
            onChanged: (v) => setState(() => _buyer = v ?? false),
            title: Text(l.directionBuyer),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _supplier,
            onChanged: (v) => setState(() => _supplier = v ?? false),
            title: Text(l.directionSupplier),
          ),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: Space.lg),
          BusyButton(label: l.save, busy: _busy, onPressed: _save),
        ],
      ),
    );
  }
}

class MembersScreen extends ConsumerWidget {
  const MembersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    return WithCompany(
      title: l.members,
      builder: (context, me, m) => Scaffold(
        appBar: AppBar(title: Text(l.members)),
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(membersProvider.future),
          child: AsyncView(
            value: ref.watch(membersProvider),
            onRetry: () => ref.invalidate(membersProvider),
            data: (list) => ListView(
              padding: const EdgeInsets.all(Space.page),
              children: [
                for (final mem in list) ...[
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Brand.c50,
                        foregroundColor: Brand.c800,
                        child: Text(mem.fullName.isEmpty ? '?' : mem.fullName.characters.first.toUpperCase()),
                      ),
                      title: Text(mem.isMe ? '${mem.fullName} (${l.you})' : mem.fullName),
                      subtitle: Text(
                        [
                          mem.role == CompanyRole.owner ? l.roleOwner : l.roleEmployee,
                          ?mem.email,
                          ?mem.phone,
                        ].join(' · '),
                      ),
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                ],
                const SizedBox(height: Space.sm),
                Text(l.membersWebOnly, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Neutral.c500)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class VerificationScreen extends ConsumerStatefulWidget {
  const VerificationScreen({super.key});

  @override
  ConsumerState<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends ConsumerState<VerificationScreen> {
  bool _busy = false;

  Future<void> _act(Future<void> Function(int companyId) action) async {
    setState(() => _busy = true);
    try {
      await action(ref.read(activeCompanyIdProvider)!);
      ref.invalidate(verificationProvider);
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
    final t = Theme.of(context).textTheme;
    final repo = ref.read(accountRepositoryProvider);
    return WithCompany(
      title: l.verification,
      builder: (context, me, m) => Scaffold(
        appBar: AppBar(title: Text(l.verification)),
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(verificationProvider.future),
          child: AsyncView(
            value: ref.watch(verificationProvider),
            onRetry: () => ref.invalidate(verificationProvider),
            data: (v) => ListView(
              padding: const EdgeInsets.all(Space.page),
              children: [
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.status, style: t.bodySmall?.copyWith(color: Neutral.c500)),
                      Text(verificationLabel(l, v.status), style: t.headlineSmall),
                      if (v.comment.isNotEmpty) ...[
                        const SizedBox(height: Space.md),
                        Text(l.reviewerComment, style: t.bodySmall?.copyWith(color: Neutral.c500)),
                        Text(v.comment, style: t.bodyLarge),
                      ],
                      const SizedBox(height: Space.md),
                      Text(l.verificationMeaning, style: t.bodySmall?.copyWith(color: Neutral.c500)),
                    ],
                  ),
                ),
                const SizedBox(height: Space.lg),
                if (m.isOwner && v.status == 'none')
                  BusyButton(label: l.startVerification, busy: _busy, onPressed: () => _act(repo.createVerification)),
                if (m.isOwner && v.canEdit) ...[
                  SoonNote(text: l.documentsWebOnly),
                  const SizedBox(height: Space.md),
                  BusyButton(label: l.submitVerification, busy: _busy, onPressed: () => _act(repo.submitVerification)),
                ],
                if (!m.isOwner) Text(l.ownerOnlyActions, style: t.bodyMedium),
                const SizedBox(height: Space.lg),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.documents, style: t.titleMedium),
                      if (v.documents.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.sm),
                          child: Text(l.noDocuments),
                        ),
                      for (final d in v.documents)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.description_outlined),
                          title: Text(d.filename, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Text(documentKindLabel(l, d.kind)),
                        ),
                    ],
                  ),
                ),
                if (v.events.isNotEmpty) ...[
                  const SizedBox(height: Space.lg),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.history, style: t.titleMedium),
                        for (final e in v.events.reversed)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(eventLabel(l, e.action)),
                            subtitle: Text(
                              [
                                formatDateTime(e.createdAt, context.locale.languageCode),
                                if (e.comment.isNotEmpty) e.comment,
                              ].join('\n'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String documentKindLabel(AppLocalizations l, String kind) => switch (kind) {
  'registration' => l.docRegistration,
  'authority' => l.docAuthority,
  _ => l.docOther,
};
