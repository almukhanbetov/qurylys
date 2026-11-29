import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/app_providers.dart';
import '../../../core/format/money.dart';
import '../../../core/format/quantity.dart';
import '../../../core/l10n.dart';
import '../../../core/labels.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ui.dart';
import '../../account/data/session_controller.dart';
import '../../account/ui/guards.dart';
import '../data/seller_offer_models.dart';
import '../data/seller_offer_repository.dart';

String offerStateLabel(AppLocalizations l, OfferState s) => switch (s) {
  OfferState.draft => l.offerDraft,
  OfferState.published => l.offerPublished,
  OfferState.hidden => l.offerHidden,
};

String levelLabel(AppLocalizations l, PriceLevel p) => switch (p) {
  PriceLevel.retail => l.levelRetail,
  PriceLevel.wholesale => l.levelWholesale,
  PriceLevel.largeWholesale => l.levelLargeWholesale,
};

class OffersScreen extends ConsumerWidget {
  const OffersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l;
    return WithCompany(
      title: l.myOffers,
      supplierOnly: true,
      builder: (context, me, company) {
        final offers = ref.watch(sellerOffersProvider);
        return Scaffold(
          appBar: AppBar(title: Text(l.myOffers)),
          floatingActionButton: offers.value?.canCreate == true
              ? FloatingActionButton.extended(
                  onPressed: () => context.push('/account/offers/new'),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(l.newOffer),
                )
              : null,
          body: RefreshIndicator(
            onRefresh: () => ref.refresh(sellerOffersProvider.future),
            child: switch (offers) {
              AsyncData(:final value) when value.items.isEmpty => EmptyView(
                icon: Icons.local_offer_outlined,
                title: l.noOffersYet,
                body: value.canCreate ? l.noOffersYetBody : l.noOffersEmployee,
              ),
              AsyncData(:final value) => ListView(
                key: const PageStorageKey('offers'),
                padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, 96),
                children: [
                  SoonNote(text: l.offerPublicNote),
                  const SizedBox(height: Space.gap),
                  for (final o in value.items) ...[_OfferTile(offer: o), const SizedBox(height: Space.gap)],
                ],
              ),
              AsyncError(:final error) => ErrorView(error: error, onRetry: () => ref.invalidate(sellerOffersProvider)),
              _ => ListView(
                padding: const EdgeInsets.all(Space.page),
                children: [
                  for (var i = 0; i < 4; i++) ...[
                    const SkeletonBox(width: double.infinity, height: 132, radius: Radii.lg),
                    const SizedBox(height: Space.gap),
                  ],
                ],
              ),
            },
          ),
        );
      },
    );
  }
}

class _OfferTile extends StatelessWidget {
  const _OfferTile({required this.offer});

  final SellerOffer offer;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final o = offer;
    final price = o.retail.priceTiyn;
    final unit = unitLabel(l, o.card.unit);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Radii.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/account/offers/${o.id}'),
        child: Padding(
          padding: const EdgeInsets.all(Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(width: 56, height: 56, child: ProductImage(iconSize: 26)),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pick(context.locale, o.card.nameKk, o.card.nameRu),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${o.card.catalogNo} · ${l.sellerSku}: ${o.sellerSku.isEmpty ? '—' : o.sellerSku}',
                          style: t.bodySmall?.copyWith(color: Neutral.c600),
                        ),
                        const SizedBox(height: Space.sm),
                        // Below the text, so long labels never squeeze the article.
                        Wrap(
                          spacing: Space.sm,
                          runSpacing: Space.xs,
                          children: [
                            OfferStatePill(state: o.state),
                            PublicPill(public: o.public),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: Space.xl),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.levelRetail, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                        Text(
                          price == null ? l.priceNotSet : '${formatTiyn(price)} / $unit',
                          style: price == null
                              ? t.bodyMedium?.copyWith(color: Neutral.c600)
                              : t.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Text(
                      l.stock('${formatQuantity(o.stockQuantity)} $unit'),
                      textAlign: TextAlign.end,
                      style: t.bodyMedium?.copyWith(color: Neutral.c700),
                    ),
                  ),
                ],
              ),
              if (o.reasons.isNotEmpty) ...[const SizedBox(height: Space.md), _ReasonsSummary(reasons: o.reasons)],
            ],
          ),
        ),
      ),
    );
  }
}

/// The first unmet publication condition in words, and how many more.
class _ReasonsSummary extends StatelessWidget {
  const _ReasonsSummary({required this.reasons});

  final List<String> reasons;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final more = reasons.length - 1;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
      decoration: BoxDecoration(color: Gold.c100, borderRadius: BorderRadius.circular(Radii.sm)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: Gold.goldInk),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              '${l.cannotPublish}: ${offerReasonLabel(l, reasons.first)}${more > 0 ? ' ${l.moreReasons(more)}' : ''}',
              style: t.bodySmall?.copyWith(color: const Color(0xFF5C3D08)),
            ),
          ),
        ],
      ),
    );
  }
}

class OfferStatePill extends StatelessWidget {
  const OfferStatePill({super.key, required this.state});

  final OfferState state;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (state) {
      OfferState.published => (Brand.c100, Brand.c800),
      OfferState.hidden => (Neutral.c100, Neutral.c700),
      OfferState.draft => (Surfaces.field, Neutral.c700),
    };
    return Pill(label: offerStateLabel(context.l, state), background: bg, foreground: fg);
  }
}

/// Whether the offer is shown in the public catalogue now (derived by the server).
class PublicPill extends StatelessWidget {
  const PublicPill({super.key, required this.public});

  final bool public;

  @override
  Widget build(BuildContext context) => Pill(
    label: public ? context.l.offerPublicYes : context.l.offerPublicNo,
    background: public ? Brand.c50 : Surfaces.field,
    foreground: public ? Brand.c800 : Neutral.c600,
  );
}

class OfferDetailScreen extends ConsumerStatefulWidget {
  const OfferDetailScreen({super.key, required this.id});

  final int id;

  @override
  ConsumerState<OfferDetailScreen> createState() => _OfferDetailScreenState();
}

class _OfferDetailScreenState extends ConsumerState<OfferDetailScreen> {
  bool _busy = false;

  Future<void> _setState(SellerOffer o, bool publish) async {
    if (_busy) return;
    setState(() => _busy = true);
    final repo = ref.read(sellerOfferRepositoryProvider);
    final companyId = ref.read(activeCompanyIdProvider)!;
    try {
      publish ? await repo.publish(companyId, o.id, o.version) : await repo.hide(companyId, o.id, o.version);
      ref.invalidate(sellerOfferProvider(o.id));
      ref.invalidate(sellerOffersProvider);
    } catch (e) {
      if (mounted) showError(context, e);
      // A version conflict means someone else changed it: show the fresh copy.
      ref.invalidate(sellerOfferProvider(o.id));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    return WithCompany(
      title: l.offer,
      supplierOnly: true,
      builder: (context, me, company) {
        final value = ref.watch(sellerOfferProvider(widget.id));
        final o = value.value;
        return Scaffold(
          appBar: AppBar(
            title: Text(l.offer),
            actions: [
              if (o?.canManage == true)
                IconButton(
                  tooltip: l.edit,
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => context.push('/account/offers/${widget.id}/edit'),
                ),
            ],
          ),
          bottomNavigationBar: o == null
              ? null
              : BottomActionBar(
                  child: !o.canManage
                      ? Text(l.ownerOnlyActions, style: t.bodyMedium?.copyWith(color: Neutral.c700))
                      : o.state == OfferState.published
                      ? OutlinedButton.icon(
                          onPressed: _busy ? null : () => _setState(o, false),
                          icon: _busy
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.visibility_off_outlined),
                          label: Text(l.hideOffer),
                        )
                      : BusyButton(
                          label: l.publishOffer,
                          icon: Icons.publish_outlined,
                          busy: _busy,
                          onPressed: o.reasons.isEmpty ? () => _setState(o, true) : null,
                        ),
                ),
          body: RefreshIndicator(
            onRefresh: () => ref.refresh(sellerOfferProvider(widget.id).future),
            child: AsyncView(
              value: value,
              onRetry: () => ref.invalidate(sellerOfferProvider(widget.id)),
              data: (o) => _OfferDetailBody(offer: o),
            ),
          ),
        );
      },
    );
  }
}

class _OfferDetailBody extends StatelessWidget {
  const _OfferDetailBody({required this.offer});

  final SellerOffer offer;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final o = offer;
    final unit = unitLabel(l, o.card.unit);
    return ListView(
      padding: const EdgeInsets.only(bottom: Space.xl),
      children: [
        ColoredBox(
          color: Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(Space.page),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(width: 64, height: 64, child: ProductImage(iconSize: 30)),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(pick(context.locale, o.card.nameKk, o.card.nameRu), style: t.titleMedium),
                      const SizedBox(height: 2),
                      Text('${l.catalogNo}: ${o.card.catalogNo}', style: t.bodySmall?.copyWith(color: Neutral.c600)),
                      const SizedBox(height: Space.sm),
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.xs,
                        children: [
                          OfferStatePill(state: o.state),
                          PublicPill(public: o.public),
                        ],
                      ),
                      const SizedBox(height: Space.sm),
                      Text(l.offerPublicNote, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (o.reasons.isNotEmpty) ...[
          const SizedBox(height: Space.gap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: Container(
              padding: const EdgeInsets.all(Space.lg),
              decoration: BoxDecoration(color: Gold.c100, borderRadius: BorderRadius.circular(Radii.lg)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.cannotPublish, style: t.titleSmall?.copyWith(color: const Color(0xFF4A3205))),
                  const SizedBox(height: Space.sm),
                  for (final r in o.reasons)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.xs),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 18, color: Gold.goldInk),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: Text(
                              offerReasonLabel(l, r),
                              style: t.bodyMedium?.copyWith(color: const Color(0xFF4A3205)),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
        BlockTitle(title: l.offerBlockMain),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          child: Panel(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
            child: Column(
              children: _divided([
                SpecRow(label: l.sellerSku, value: o.sellerSku),
                SpecRow(label: l.gtin, value: o.card.gtin),
                SpecRow(label: l.vat, value: vatLabel(l, o.vatStatus)),
                SpecRow(label: l.stockLabel, value: '${formatQuantity(o.stockQuantity)} $unit'),
                SpecRow(
                  label: l.packSize,
                  value: o.packSize.isEmpty ? '—' : l.unitPerPack('${formatQuantity(o.packSize)} $unit'),
                ),
                SpecRow(label: l.city, value: o.city),
              ]),
            ),
          ),
        ),
        BlockTitle(title: l.offerBlockPrices),
        for (final (level, view) in [
          (PriceLevel.retail, o.retail as OfferLevelView?),
          (PriceLevel.wholesale, o.wholesale),
          (PriceLevel.largeWholesale, o.largeWholesale),
        ])
          if (view != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.gap),
              child: _LevelPanel(level: level, view: view, unit: unit),
            ),
      ],
    );
  }
}

List<Widget> _divided(List<Widget> rows) => [
  for (var i = 0; i < rows.length; i++) ...[if (i > 0) const Divider(), rows[i]],
];

String vatLabel(AppLocalizations l, String v) => switch (v) {
  'with_vat' => l.withVat,
  'without_vat' => l.withoutVat,
  _ => '—',
};

class _LevelPanel extends StatelessWidget {
  const _LevelPanel({required this.level, required this.view, required this.unit});

  final PriceLevel level;
  final OfferLevelView view;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(levelLabel(l, level), style: t.titleSmall?.copyWith(color: Neutral.c700)),
              ),
              if (!view.inStock) Pill(label: l.notEnoughStock, background: Danger.bg, foreground: Danger.ink),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(
            view.priceTiyn == null ? l.priceNotSet : '${formatTiyn(view.priceTiyn!)} / $unit',
            style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: Space.xs),
          ..._divided([
            SpecRow(label: l.saleMode, value: view.saleMode == 'pack' ? l.byPack : l.byPiece),
            SpecRow(label: l.minQuantityLabel, value: '${formatQuantity(view.minQuantity)} $unit'),
            SpecRow(label: l.stepQuantityLabel, value: '${formatQuantity(view.stepQuantity)} $unit'),
            if (view.packPriceTiyn != null) SpecRow(label: l.packPriceLabel, value: formatTiyn(view.packPriceTiyn!)),
            if (view.minTotalTiyn != null) SpecRow(label: l.minTotalLabel, value: formatTiyn(view.minTotalTiyn!)),
          ]),
        ],
      ),
    );
  }
}

/// Create (pick a card first) or edit an offer. Amounts are typed in tenge and
/// sent as integer tiyn; quantities are sent as exact decimal strings. The
/// server applies all rules (multiples, units, publication conditions).
class OfferFormScreen extends ConsumerStatefulWidget {
  const OfferFormScreen({super.key, this.offerId});

  final int? offerId;

  @override
  ConsumerState<OfferFormScreen> createState() => _OfferFormScreenState();
}

class _LevelControllers {
  _LevelControllers({this.enabled = true});

  bool enabled;
  final price = TextEditingController();
  final min = TextEditingController(text: '1');
  final step = TextEditingController(text: '1');
  String mode = 'piece';

  void fill(OfferLevel v) {
    price.text = v.priceTiyn == null ? '' : tiynToInput(v.priceTiyn!);
    min.text = v.minQuantity;
    step.text = v.stepQuantity;
    mode = v.saleMode.isEmpty ? 'piece' : v.saleMode;
  }

  OfferLevel toLevel() => OfferLevel(
    priceTiyn: parseTengeToTiyn(price.text),
    saleMode: mode,
    minQuantity: normalizeQuantity(min.text) ?? min.text.trim(),
    stepQuantity: normalizeQuantity(step.text) ?? step.text.trim(),
  );

  void dispose() {
    price.dispose();
    min.dispose();
    step.dispose();
  }
}

class _OfferFormScreenState extends ConsumerState<OfferFormScreen> {
  final _form = GlobalKey<FormState>();
  final _sku = TextEditingController();
  final _pack = TextEditingController();
  final _stock = TextEditingController(text: '0');
  final _city = TextEditingController();
  String _vat = '';
  final _levels = {
    PriceLevel.retail: _LevelControllers(),
    PriceLevel.wholesale: _LevelControllers(enabled: false),
    PriceLevel.largeWholesale: _LevelControllers(enabled: false),
  };
  OfferCard? _card;
  int? _version;
  bool _filled = false;
  bool _busy = false;

  /// Something was typed or chosen since the form was opened or saved.
  bool _dirty = false;

  bool get _isEdit => widget.offerId != null;

  Iterable<TextEditingController> get _controllers => [
    _sku,
    _pack,
    _stock,
    _city,
    for (final c in _levels.values) ...[c.price, c.min, c.step],
  ];

  @override
  void initState() {
    super.initState();
    for (final c in _controllers) {
      c.addListener(_markDirty);
    }
  }

  void _markDirty() {
    if (!_dirty && !_filling && mounted) setState(() => _dirty = true);
  }

  /// Filling from the server is not an edit.
  bool _filling = false;

  void _change(VoidCallback fn) => setState(() {
    fn();
    _dirty = true;
  });

  @override
  void dispose() {
    for (final c in [_sku, _pack, _stock, _city]) {
      c.dispose();
    }
    for (final c in _levels.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(SellerOffer o) {
    if (_filled) return;
    _filled = true;
    _filling = true;
    _card = o.card;
    _version = o.version;
    _sku.text = o.sellerSku;
    _pack.text = o.packSize;
    _stock.text = o.stockQuantity;
    _city.text = o.city;
    _vat = o.vatStatus;
    _levels[PriceLevel.retail]!.fill(o.retail);
    if (o.wholesale != null) {
      _levels[PriceLevel.wholesale]!
        ..enabled = true
        ..fill(o.wholesale!);
    }
    if (o.largeWholesale != null) {
      _levels[PriceLevel.largeWholesale]!
        ..enabled = true
        ..fill(o.largeWholesale!);
    }
    _filling = false;
  }

  Future<void> _save() async {
    final l = context.l;
    if (_busy) return;
    if (_card == null) {
      showMessage(context, l.pickCardFirst);
      return;
    }
    if (!_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final input = SellerOfferInput(
      sellerSku: _sku.text.trim(),
      vatStatus: _vat,
      packSize: _pack.text.trim().isEmpty ? '' : (normalizeQuantity(_pack.text) ?? _pack.text.trim()),
      stockQuantity: normalizeQuantity(_stock.text) ?? _stock.text.trim(),
      city: _city.text.trim(),
      retail: _levels[PriceLevel.retail]!.toLevel(),
      wholesale: _levels[PriceLevel.wholesale]!.enabled ? _levels[PriceLevel.wholesale]!.toLevel() : null,
      largeWholesale: _levels[PriceLevel.largeWholesale]!.enabled
          ? _levels[PriceLevel.largeWholesale]!.toLevel()
          : null,
    );
    setState(() => _busy = true);
    final repo = ref.read(sellerOfferRepositoryProvider);
    final companyId = ref.read(activeCompanyIdProvider)!;
    try {
      if (_isEdit) {
        await repo.update(companyId, widget.offerId!, _version!, input);
        ref.invalidate(sellerOfferProvider(widget.offerId!));
      } else {
        final id = await repo.create(companyId, _card!.id, input);
        if (mounted) setState(() => _dirty = false);
        if (mounted) context.pushReplacement('/account/offers/$id');
      }
      ref.invalidate(sellerOffersProvider);
      if (!mounted) return;
      setState(() => _dirty = false);
      showMessage(context, l.saved);
      if (_isEdit) context.pop();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final title = _isEdit ? l.editOffer : l.newOffer;
    return WithCompany(
      title: title,
      supplierOnly: true,
      ownerOnly: true,
      builder: (context, me, company) {
        Widget body;
        if (!_isEdit) {
          body = _body(context);
        } else {
          body = AsyncView(
            value: ref.watch(sellerOfferProvider(widget.offerId!)),
            onRetry: () => ref.invalidate(sellerOfferProvider(widget.offerId!)),
            data: (o) {
              _fill(o);
              return _body(context);
            },
          );
        }
        return UnsavedGuard(
          dirty: _dirty && !_busy,
          child: Scaffold(
            appBar: AppBar(title: Text(title)),
            body: body,
          ),
        );
      },
    );
  }

  Widget _section(String title, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BlockTitle(title: title, padding: const EdgeInsets.fromLTRB(Space.xs, Space.lg, Space.xs, Space.sm)),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    ],
  );

  Widget _body(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final unit = _card == null ? '' : unitLabel(l, _card!.unit);
    // The save bar stays above the keyboard: the scaffold resizes the body.
    return Column(
      children: [
        Expanded(
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                _section(l.offerBlockCard, [
                  InkWell(
                    borderRadius: BorderRadius.circular(Radii.md),
                    onTap: _isEdit ? null : _pickCard,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Row(
                        children: [
                          const SizedBox(width: 48, height: 48, child: ProductImage(iconSize: 24)),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _card == null ? l.pickCard : pick(context.locale, _card!.nameKk, _card!.nameRu),
                                  style: t.titleSmall,
                                ),
                                Text(
                                  _card == null
                                      ? l.pickCardHelp
                                      : '${_card!.catalogNo} · ${l.gtin} ${_card!.gtin} · ${unitLabel(l, _card!.unit)}',
                                  style: t.bodySmall?.copyWith(color: Neutral.c600),
                                ),
                              ],
                            ),
                          ),
                          if (!_isEdit) const Icon(Icons.search_rounded, color: Brand.c700),
                        ],
                      ),
                    ),
                  ),
                ]),
                _section(l.offerBlockMain, [
                  TextFormField(
                    controller: _sku,
                    maxLength: 64,
                    decoration: InputDecoration(labelText: l.sellerSku, helperText: l.sellerSkuHelp),
                  ),
                  const SizedBox(height: Space.sm),
                  Text(l.vat, style: t.labelLarge),
                  const SizedBox(height: Space.xs),
                  SegmentedButton<String>(
                    emptySelectionAllowed: true,
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 'with_vat', label: Text(l.withVat)),
                      ButtonSegment(value: 'without_vat', label: Text(l.withoutVat)),
                    ],
                    selected: _vat.isEmpty ? {} : {_vat},
                    onSelectionChanged: (v) => _change(() => _vat = v.isEmpty ? '' : v.first),
                  ),
                  const SizedBox(height: Space.md),
                  TextFormField(
                    controller: _city,
                    maxLength: 100,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(labelText: l.city, counterText: ''),
                  ),
                ]),
                _section(l.offerBlockStock, [
                  _quantityField(
                    _stock,
                    l.stockLabel,
                    unit,
                    required: true,
                    helper: unit.isEmpty ? null : l.stockUnitHelp(unit),
                  ),
                  _quantityField(
                    _pack,
                    l.packSize,
                    unit,
                    helper: unit.isEmpty ? l.packSizeHelp : l.packSizeUnitHelp(unit),
                  ),
                ]),
                BlockTitle(
                  title: l.offerBlockPrices,
                  padding: const EdgeInsets.fromLTRB(Space.xs, Space.lg, Space.xs, Space.sm),
                ),
                for (final level in PriceLevel.values) _levelEditor(context, level, unit),
                const SizedBox(height: Space.sm),
                Text(l.offerSaveNote, style: t.bodySmall?.copyWith(color: Neutral.c600)),
              ],
            ),
          ),
        ),
        BottomActionBar(
          child: BusyButton(label: l.save, busy: _busy, onPressed: _save),
        ),
      ],
    );
  }

  Future<void> _pickCard() async {
    final picked = await showModalBottomSheet<OfferCard>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _CardPicker(),
    );
    if (picked != null) _change(() => _card = picked);
  }

  Widget _quantityField(TextEditingController c, String label, String unit, {bool required = false, String? helper}) {
    final l = context.l;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: TextFormField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(labelText: label, suffixText: unit, helperText: helper),
        validator: (v) {
          final s = (v ?? '').trim();
          if (s.isEmpty) return required ? l.required : null;
          return normalizeQuantity(s) == null ? l.quantityRule : null;
        },
      ),
    );
  }

  Widget _levelEditor(BuildContext context, PriceLevel level, String unit) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final c = _levels[level]!;
    final retail = level == PriceLevel.retail;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.gap),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (retail)
              Text(levelLabel(l, level), style: t.titleSmall)
            else
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(levelLabel(l, level), style: t.titleSmall),
                subtitle: Text(l.wholesalePrivate, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                value: c.enabled,
                onChanged: (v) => _change(() => c.enabled = v),
              ),
            if (c.enabled) ...[
              const SizedBox(height: Space.sm),
              TextFormField(
                controller: c.price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(labelText: l.pricePerUnit(unit.isEmpty ? '—' : unit), suffixText: '₸'),
                validator: (v) {
                  final s = (v ?? '').trim();
                  if (s.isEmpty) return retail ? null : l.required;
                  return parseTengeToTiyn(s) == null ? l.priceRule : null;
                },
              ),
              const SizedBox(height: Space.md),
              Text(l.saleMode, style: t.labelLarge),
              const SizedBox(height: Space.xs),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'piece', label: Text(l.byPiece)),
                  ButtonSegment(value: 'pack', label: Text(l.byPack)),
                ],
                selected: {c.mode},
                onSelectionChanged: (v) => _change(() => c.mode = v.first),
              ),
              const SizedBox(height: Space.md),
              _quantityField(c.min, l.minQuantityLabel, unit, required: true),
              _quantityField(c.step, l.stepQuantityLabel, unit, required: true),
            ],
          ],
        ),
      ),
    );
  }
}

class _CardPicker extends ConsumerStatefulWidget {
  const _CardPicker();

  @override
  ConsumerState<_CardPicker> createState() => _CardPickerState();
}

class _CardPickerState extends ConsumerState<_CardPicker> {
  String _q = '';
  Future<List<OfferCard>>? _future;

  void _search() {
    final companyId = ref.read(activeCompanyIdProvider);
    if (companyId == null) return;
    setState(() => _future = ref.read(sellerOfferRepositoryProvider).cards(companyId, _q));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _search());
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: TextField(
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(hintText: l.searchCards, prefixIcon: const Icon(Icons.search)),
              onChanged: (v) => _q = v,
              onSubmitted: (_) => _search(),
            ),
          ),
          const SizedBox(height: Space.sm),
          Expanded(
            child: FutureBuilder<List<OfferCard>>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) return ErrorView(error: snap.error!, onRetry: _search);
                if (!snap.hasData) return const LoadingView();
                final list = snap.data!;
                if (list.isEmpty) return EmptyView(title: l.nothingFound, body: l.cardMissingHint);
                return ListView.builder(
                  controller: scroll,
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final c = list[i];
                    return ListTile(
                      enabled: !c.hasOffer,
                      title: Text(pick(context.locale, c.nameKk, c.nameRu)),
                      subtitle: Text(
                        c.hasOffer
                            ? '${c.catalogNo} · ${l.alreadyHasOffer}'
                            : '${c.catalogNo} · ${unitLabel(l, c.unit)}',
                      ),
                      onTap: () => Navigator.of(context).pop(c),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
