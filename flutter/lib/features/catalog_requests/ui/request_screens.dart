import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/app_providers.dart';
import '../../../core/format/dates.dart';
import '../../../core/format/quantity.dart';
import '../../../core/l10n.dart';
import '../../../core/labels.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/state_views.dart';
import '../../account/data/session_controller.dart';
import '../../account/ui/guards.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/catalog_request_models.dart';
import '../data/catalog_request_repository.dart';

class RequestsScreen extends ConsumerWidget {
  const RequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    return WithCompany(
      title: l.catalogRequests,
      supplierOnly: true,
      ownerOnly: true,
      builder: (context, me, company) => Scaffold(
        appBar: AppBar(title: Text(l.catalogRequests)),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => context.push('/account/requests/new'),
          icon: const Icon(Icons.add),
          label: Text(l.newRequest),
        ),
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(catalogRequestsProvider.future),
          child: AsyncView(
            value: ref.watch(catalogRequestsProvider),
            onRetry: () => ref.invalidate(catalogRequestsProvider),
            isEmpty: (v) => v.isEmpty,
            empty: EmptyView(icon: Icons.post_add_outlined, title: l.noRequests, body: l.noRequestsBody),
            data: (list) => ListView.separated(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 96),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
              itemBuilder: (context, i) {
                final r = list[i];
                final name = pick(context.locale, r.nameKk, r.nameRu);
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    title: Text(name.isEmpty ? l.untitled : name, style: Theme.of(context).textTheme.titleMedium),
                    subtitle: Text(
                      '${requestStatusLabel(l, r.status)} · ${formatDateTime(r.updatedAt, context.locale.languageCode)}',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push('/account/requests/${r.id}'),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class RequestDetailScreen extends ConsumerStatefulWidget {
  const RequestDetailScreen({super.key, required this.id});

  final int id;

  @override
  ConsumerState<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends ConsumerState<RequestDetailScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final value = ref.watch(catalogRequestProvider(widget.id));
    return WithCompany(
      title: l.catalogRequest,
      supplierOnly: true,
      ownerOnly: true,
      builder: (context, me, company) => Scaffold(
        appBar: AppBar(
          title: Text(l.catalogRequest),
          actions: [
            if (value.value?.editable == true)
              IconButton(
                tooltip: l.edit,
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => context.push('/account/requests/${widget.id}/edit'),
              ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: () => ref.refresh(catalogRequestProvider(widget.id).future),
          child: AsyncView(
            value: value,
            onRetry: () => ref.invalidate(catalogRequestProvider(widget.id)),
            data: (r) => ListView(
              padding: const EdgeInsets.all(Space.page),
              children: [
                Text(pick(context.locale, r.nameKk, r.nameRu), style: t.headlineSmall),
                const SizedBox(height: Space.sm),
                Row(
                  children: [
                    Pill(label: requestStatusLabel(l, r.status), background: Brand.c50, foreground: Brand.c800),
                  ],
                ),
                if (r.comment.isNotEmpty) ...[
                  const SizedBox(height: Space.lg),
                  Panel(
                    child: InfoRow(label: l.moderatorComment, value: r.comment),
                  ),
                ],
                if (r.productId != null) ...[
                  const SizedBox(height: Space.lg),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.check_circle_outline, color: Brand.c700),
                      title: Text(l.cardCreated(r.catalogNo ?? '')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/product/${r.productId}'),
                    ),
                  ),
                ],
                const SizedBox(height: Space.lg),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InfoRow(label: l.category, value: pick(context.locale, r.categoryKk, r.categoryRu)),
                      InfoRow(label: l.nameKk, value: r.nameKk),
                      InfoRow(label: l.nameRu, value: r.nameRu),
                      InfoRow(label: l.brand, value: r.brand),
                      InfoRow(label: l.unit, value: r.unit.isEmpty ? '' : unitLabel(l, r.unit)),
                      InfoRow(
                        label: l.gtin,
                        value: '${r.gtin ?? '—'}${r.gtinConfirmed ? ' · ${l.gtinConfirmed}' : ''}',
                      ),
                      InfoRow(
                        label: l.gtinSource,
                        value: [
                          if (r.gtinSourceKind != null) gtinSourceLabel(l, r.gtinSourceKind!),
                          r.gtinSource,
                        ].where((s) => s.isNotEmpty).join(': '),
                      ),
                      InfoRow(label: l.descriptionKk, value: r.descriptionKk),
                      InfoRow(label: l.descriptionRu, value: r.descriptionRu),
                    ],
                  ),
                ),
                if (r.editable) ...[
                  const SizedBox(height: Space.lg),
                  BusyButton(
                    label: l.submitForModeration,
                    icon: Icons.send_outlined,
                    busy: _busy,
                    onPressed: () async {
                      setState(() => _busy = true);
                      try {
                        await ref
                            .read(catalogRequestRepositoryProvider)
                            .submit(ref.read(activeCompanyIdProvider)!, r.id);
                        ref.invalidate(catalogRequestProvider(r.id));
                        ref.invalidate(catalogRequestsProvider);
                        if (context.mounted) showMessage(context, l.submitted);
                      } catch (e) {
                        if (context.mounted) showError(context, e);
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    },
                  ),
                ],
                if (r.events.isNotEmpty) ...[
                  const SizedBox(height: Space.lg),
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.history, style: t.titleMedium),
                        for (final e in r.events.reversed)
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

String gtinSourceLabel(AppLocalizations l, String kind) => switch (kind) {
  'manufacturer' => l.srcManufacturer,
  'packaging' => l.srcPackaging,
  'official_catalog' => l.srcOfficialCatalog,
  _ => kind,
};

/// Draft or fix a request. Saving keeps it a draft; submitting sends it to a
/// moderator, who confirms the GTIN from a source before approving.
class RequestFormScreen extends ConsumerStatefulWidget {
  const RequestFormScreen({super.key, this.id});

  final int? id;

  @override
  ConsumerState<RequestFormScreen> createState() => _RequestFormScreenState();
}

class _RequestFormScreenState extends ConsumerState<RequestFormScreen> {
  final _form = GlobalKey<FormState>();
  final _nameKk = TextEditingController();
  final _nameRu = TextEditingController();
  // The brand: one of the permitted brands, none, or the one saved before.
  int? _brandId;
  String _brand = '';
  ({int? id, String name})? _savedBrand;
  final _descKk = TextEditingController();
  final _descRu = TextEditingController();
  final _gtin = TextEditingController();
  final _source = TextEditingController();
  int? _categoryId;
  String _unit = '';
  String? _sourceKind;
  bool _filled = false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_nameKk, _nameRu, _descKk, _descRu, _gtin, _source]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(CatalogRequest r) {
    if (_filled) return;
    _filled = true;
    _categoryId = r.categoryId;
    _nameKk.text = r.nameKk;
    _nameRu.text = r.nameRu;
    _brand = r.brand;
    _brandId = r.brandId;
    if (r.brand.isNotEmpty) _savedBrand = (id: r.brandId, name: r.brand);
    _unit = r.unit;
    _descKk.text = r.descriptionKk;
    _descRu.text = r.descriptionRu;
    _gtin.text = r.gtin ?? '';
    _sourceKind = r.gtinSourceKind;
    _source.text = r.gtinSource;
  }

  Future<void> _save() async {
    final l = context.l;
    if (!_form.currentState!.validate()) return;
    final fields = CatalogRequestFields(
      categoryId: _categoryId,
      nameKk: _nameKk.text.trim(),
      nameRu: _nameRu.text.trim(),
      brand: _brand,
      brandId: _brandId,
      unit: _unit,
      descriptionKk: _descKk.text.trim(),
      descriptionRu: _descRu.text.trim(),
      gtin: _gtin.text.trim().isEmpty ? null : _gtin.text.trim(),
      gtinSourceKind: _sourceKind,
      gtinSource: _source.text.trim(),
    );
    setState(() => _busy = true);
    final repo = ref.read(catalogRequestRepositoryProvider);
    final companyId = ref.read(activeCompanyIdProvider)!;
    try {
      if (widget.id == null) {
        final id = await repo.create(companyId, fields);
        ref.invalidate(catalogRequestsProvider);
        if (mounted) context.pushReplacement('/account/requests/$id');
      } else {
        await repo.update(companyId, widget.id!, fields);
        ref.invalidate(catalogRequestProvider(widget.id!));
        ref.invalidate(catalogRequestsProvider);
        if (mounted) context.pop();
      }
      if (mounted) showMessage(context, l.savedDraft);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final title = widget.id == null ? l.newRequest : l.editRequest;
    return WithCompany(
      title: title,
      supplierOnly: true,
      ownerOnly: true,
      builder: (context, me, company) {
        if (widget.id == null) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: _body(context),
          );
        }
        return Scaffold(
          appBar: AppBar(title: Text(title)),
          body: AsyncView(
            value: ref.watch(catalogRequestProvider(widget.id!)),
            onRetry: () => ref.invalidate(catalogRequestProvider(widget.id!)),
            data: (r) {
              _fill(r);
              if (!r.editable) return MessageView(icon: Icons.lock_outline, title: l.errRequestNotEditable);
              return _body(context);
            },
          ),
        );
      },
    );
  }

  /// Only brands permitted to the company; a brand saved before stays
  /// selectable, so other fields can be changed (the server keeps it).
  Widget _brandField(BuildContext context) {
    final l = context.l;
    final allowed = ref.watch(allowedBrandsProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: switch (allowed) {
        AsyncData(:final value) => () {
          final saved = _savedBrand;
          final showSaved = saved != null && !value.any((b) => b.id == saved.id);
          final current = showSaved && _brand == saved.name && _brandId == saved.id
              ? 'saved'
              : _brandId != null
              ? '$_brandId'
              : '';
          return DropdownButtonFormField<String>(
            initialValue: current,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: l.brand,
              helperText: value.isEmpty ? l.brandNoneAllowed : l.brandHint,
              helperMaxLines: 4,
            ),
            items: [
              DropdownMenuItem(value: '', child: Text(l.brandNone)),
              if (showSaved)
                DropdownMenuItem(
                  value: 'saved',
                  child: Text(l.brandSaved(saved.name), overflow: TextOverflow.ellipsis),
                ),
              for (final b in value)
                DropdownMenuItem(
                  value: '${b.id}',
                  child: Text(b.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() {
              if (v == null || v.isEmpty) {
                _brandId = null;
                _brand = '';
              } else if (v == 'saved') {
                _brandId = saved?.id;
                _brand = saved?.name ?? '';
              } else {
                final b = value.firstWhere((b) => '${b.id}' == v);
                _brandId = b.id;
                _brand = b.name;
              }
            }),
          );
        }(),
        AsyncError(:final error) => ErrorView(
          error: error,
          compact: true,
          onRetry: () => ref.invalidate(allowedBrandsProvider),
        ),
        _ => const LinearProgressIndicator(),
      },
    );
  }

  Widget _body(BuildContext context) {
    final l = context.l;
    final tree = ref.watch(categoryTreeProvider);
    Widget text(TextEditingController c, String label, {int lines = 1, int max = 200, bool required = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: Space.md),
          child: TextFormField(
            controller: c,
            minLines: lines,
            maxLines: lines == 1 ? 1 : 8,
            maxLength: max,
            decoration: InputDecoration(labelText: label, counterText: '', alignLabelWithHint: lines > 1),
            validator: required ? (v) => (v ?? '').trim().isEmpty ? l.required : null : null,
          ),
        );

    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(Space.page),
        children: [
          Text(l.requestFormNote, style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: Space.lg),
          switch (tree) {
            AsyncData(:final value) => DropdownButtonFormField<int>(
              initialValue: _categoryId,
              isExpanded: true,
              decoration: InputDecoration(labelText: l.category),
              items: [
                for (final root in value)
                  for (final n in root.walk())
                    DropdownMenuItem(
                      value: n.id,
                      child: Text(
                        '${'  ' * n.depth}${pick(context.locale, n.nameKk, n.nameRu)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            AsyncError(:final error) => ErrorView(
              error: error,
              compact: true,
              onRetry: () => ref.invalidate(categoryTreeProvider),
            ),
            _ => const LinearProgressIndicator(),
          },
          const SizedBox(height: Space.md),
          text(_nameKk, l.nameKk, required: true),
          text(_nameRu, l.nameRu, required: true),
          _brandField(context),
          DropdownButtonFormField<String>(
            initialValue: _unit.isEmpty ? null : _unit,
            isExpanded: true,
            decoration: InputDecoration(labelText: l.unit),
            items: [for (final u in units) DropdownMenuItem(value: u, child: Text(unitLabel(l, u)))],
            onChanged: (v) => setState(() => _unit = v ?? ''),
          ),
          const SizedBox(height: Space.md),
          text(_descKk, l.descriptionKk, lines: 3, max: 4000),
          text(_descRu, l.descriptionRu, lines: 3, max: 4000),
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: TextFormField(
              controller: _gtin,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(14)],
              decoration: InputDecoration(labelText: l.gtin, helperText: l.gtinHelp),
              validator: (v) {
                final s = (v ?? '').trim();
                return s.isEmpty || const {8, 12, 13, 14}.contains(s.length) ? null : l.gtinRule;
              },
            ),
          ),
          DropdownButtonFormField<String>(
            initialValue: _sourceKind,
            isExpanded: true,
            decoration: InputDecoration(labelText: l.gtinSourceKind),
            items: [
              for (final k in const ['manufacturer', 'packaging', 'official_catalog'])
                DropdownMenuItem(value: k, child: Text(gtinSourceLabel(l, k))),
            ],
            onChanged: (v) => setState(() => _sourceKind = v),
          ),
          const SizedBox(height: Space.md),
          text(_source, l.gtinSource, max: 500),
          const SizedBox(height: Space.sm),
          BusyButton(label: l.saveDraft, busy: _busy, onPressed: _save),
        ],
      ),
    );
  }
}
