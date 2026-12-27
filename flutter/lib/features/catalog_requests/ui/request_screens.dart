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
import '../../../core/widgets/ui.dart';
import '../../account/data/session_controller.dart';
import '../../account/ui/guards.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../product_form/data/characteristics.dart';
import '../../product_form/data/product_form_repository.dart';
import '../../product_form/ui/characteristic_fields.dart';
import '../../product_form/ui/detail_fields.dart';
import '../../product_form/ui/photo_field.dart';
import '../../seller_offers/ui/offer_fields.dart';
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

  String _countryName(BuildContext context, String? code) {
    if (code == null) return '';
    for (final c in ref.watch(countriesProvider).value ?? const []) {
      if (c.code == code) return pick(context.locale, c.nameKk, c.nameRu);
    }
    return code;
  }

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
                if (r.offerId != null) ...[
                  const SizedBox(height: Space.sm),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.sell_outlined, color: Brand.c700),
                      title: Text(l.pfOpenOffer),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/account/offers/${r.offerId}'),
                    ),
                  ),
                ] else if (r.offer != null) ...[
                  const SizedBox(height: Space.lg),
                  SoonNote(text: l.pfOfferKept),
                ],
                if (r.imageIds.isNotEmpty) ...[
                  const SizedBox(height: Space.lg),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      for (final (i, id) in r.imageIds.indexed)
                        Semantics(
                          label: l.pfPhotoAlt(i + 1),
                          image: true,
                          child: SizedBox(width: 96, height: 96, child: ProductImage(imageId: id)),
                        ),
                    ],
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
                      for (final (label, value) in detailRows(
                        l,
                        r.details,
                        _countryName(context, r.details.countryCode),
                      ))
                        InfoRow(label: label, value: value),
                      for (final a in r.attributes)
                        InfoRow(
                          label: pick(context.locale, a.nameKk, a.nameRu),
                          value: pick(context.locale, a.valueKk, a.valueRu),
                        ),
                      if (r.noGtinReason.isNotEmpty) InfoRow(label: l.pfNoGtinReason, value: r.noGtinReason),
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
  final _noGtinReason = TextEditingController();
  bool _noGtin = false;
  Map<String, String> _values = {};
  final _details = DetailsEditor();
  List<int> _images = [];
  bool _uploading = false;
  final _offer = OfferEditor();
  bool _withOffer = false;
  bool _filled = false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_nameKk, _nameRu, _descKk, _descRu, _gtin, _source, _noGtinReason]) {
      c.dispose();
    }
    _details.dispose();
    _offer.dispose();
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
    _noGtinReason.text = r.noGtinReason;
    _noGtin = r.noGtinReason.isNotEmpty;
    _values = {...r.characteristics};
    _details.fill(r.details);
    _images = r.imageIds;
    if (r.offer != null) {
      _withOffer = true;
      _offer.fill(r.offer!);
    }
  }

  /// The template of the chosen category; saving waits for it, otherwise the
  /// characteristics would be lost.
  AsyncValue<CategoryTemplate?> get _template =>
      _categoryId == null ? const AsyncData(null) : ref.watch(categoryTemplateProvider(_categoryId!));

  Future<void> _save(CategoryTemplate? template) async {
    final l = context.l;
    if (!_form.currentState!.validate()) return;
    final noGtin = _noGtin && (template?.gtinOptional ?? false);
    final fields = CatalogRequestFields(
      categoryId: _categoryId,
      nameKk: _nameKk.text.trim(),
      nameRu: _nameRu.text.trim(),
      brand: _brand,
      brandId: _brandId,
      unit: allowedUnit(template, _unit),
      descriptionKk: _descKk.text.trim(),
      descriptionRu: _descRu.text.trim(),
      gtin: noGtin || _gtin.text.trim().isEmpty ? null : _gtin.text.trim(),
      gtinSourceKind: noGtin ? null : _sourceKind,
      gtinSource: noGtin ? '' : _source.text.trim(),
      noGtinReason: noGtin ? _noGtinReason.text.trim() : '',
      characteristics: applicable(template, _values),
      details: _details.value(),
      imageIds: _images,
      offer: _withOffer ? _offer.input(packages: template?.packages ?? const []) : null,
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
    final loaded = _template;
    final template = loaded.value;
    final unit = allowedUnit(template, _unit);
    final choices = template?.units ?? units;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: Space.lg, bottom: Space.md),
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    );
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
                      // Products belong to the last level only.
                      enabled: n.children.isEmpty,
                      child: Text(
                        '${'  ' * n.depth}${pick(context.locale, n.nameKk, n.nameRu)}',
                        overflow: TextOverflow.ellipsis,
                        style: n.children.isEmpty ? null : const TextStyle(color: Neutral.c500),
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
          DropdownButtonFormField<String>(
            // The list and the only possible unit depend on the category.
            key: ValueKey('unit-${choices.join('-')}'),
            initialValue: choices.contains(unit) ? unit : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: l.unit),
            items: [for (final u in choices) DropdownMenuItem(value: u, child: Text(unitLabel(l, u)))],
            onChanged: (v) => setState(() => _unit = v ?? ''),
          ),
          heading(l.pfSectionName),
          text(_nameKk, l.nameKk, required: true),
          text(_nameRu, l.nameRu, required: true),
          heading(l.pfSectionBrand),
          _brandField(context),
          OriginFields(editor: _details, onCountry: (v) => setState(() => _details.countryCode = v)),
          heading(l.pfSectionCharacteristics),
          switch (loaded) {
            AsyncData(value: final t?) => CharacteristicFields(
              key: ValueKey('characteristics-$_categoryId'),
              template: t,
              values: _values,
              showRequired: widget.id != null,
              onChanged: (code, v) => setState(() => _values = {..._values, code: v}),
            ),
            AsyncData() => Text(_categoryId == null ? l.pfChooseCategory : l.pfNoTemplate),
            AsyncError(:final error) => ErrorView(
              error: error,
              compact: true,
              onRetry: () => ref.invalidate(categoryTemplateProvider(_categoryId!)),
            ),
            _ => const LinearProgressIndicator(),
          },
          heading(l.pfSectionPhotos),
          PhotoField(
            initial: _images,
            // An upload may answer after the form is closed.
            onChanged: (v) {
              if (mounted) setState(() => _images = v);
            },
            onBusy: (v) {
              if (mounted) setState(() => _uploading = v);
            },
          ),
          heading(l.pfSectionDescription),
          text(_descKk, l.descriptionKk, lines: 3, max: 2000),
          text(_descRu, l.descriptionRu, lines: 3, max: 2000),
          heading(l.gtin),
          if (template?.gtinOptional ?? false)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.pfWithoutGtin),
              value: _noGtin,
              onChanged: (v) => setState(() => _noGtin = v),
            ),
          if (_noGtin && (template?.gtinOptional ?? false)) ...[
            text(_noGtinReason, l.pfNoGtinReason, lines: 2, max: 500, required: true),
            Text(l.pfNoGtinHint, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Neutral.c600)),
          ] else ...[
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
          ],
          heading(l.pfSectionSize),
          SizeFields(editor: _details),
          heading(l.pfSectionOffer),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.pfOfferNow),
            subtitle: Text(_withOffer ? l.pfOfferNowText : l.pfOfferLater),
            value: _withOffer,
            onChanged: (v) => setState(() => _withOffer = v),
          ),
          if (_withOffer && unit.isEmpty)
            Text(l.pfOfferUnit)
          else if (_withOffer)
            OfferFields(
              editor: _offer,
              unit: unitLabel(l, unit),
              packages: template?.packages ?? const [],
              onChanged: () => setState(() {}),
            ),
          const SizedBox(height: Space.lg),
          BusyButton(
            label: l.saveDraft,
            busy: _busy,
            onPressed: _uploading || !loaded.hasValue ? null : () => _save(template),
          ),
        ],
      ),
    );
  }
}
