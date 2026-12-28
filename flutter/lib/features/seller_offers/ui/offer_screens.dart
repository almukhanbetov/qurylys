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
import '../../catalog_requests/data/catalog_request_models.dart';
import '../../catalog_requests/data/catalog_request_repository.dart';
import '../../catalog_requests/ui/gtin_notice.dart';
import '../data/seller_offer_models.dart';
import '../data/seller_offer_repository.dart';
import 'offer_fields.dart';

String offerStateLabel(AppLocalizations l, OfferState s) => switch (s) {
  OfferState.draft => l.offerDraft,
  OfferState.published => l.offerPublished,
  OfferState.hidden => l.offerHidden,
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
                if (o.packKind.isNotEmpty) SpecRow(label: l.packKind, value: packKindLabel(l, o.packKind)),
                if (o.packGtin.isNotEmpty) SpecRow(label: l.packGtin, value: o.packGtin),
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

class _OfferFormScreenState extends ConsumerState<OfferFormScreen> {
  final _form = GlobalKey<FormState>();
  final _offer = OfferEditor();
  OfferCard? _card;
  int? _version;
  bool _filled = false;
  bool _busy = false;

  /// Something was typed or chosen since the form was opened or saved.
  bool _dirty = false;

  bool get _isEdit => widget.offerId != null;

  @override
  void initState() {
    super.initState();
    for (final c in _offer.controllers) {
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
    _offer.dispose();
    super.dispose();
  }

  void _fill(SellerOffer o) {
    if (_filled) return;
    _filled = true;
    _filling = true;
    _card = o.card;
    _version = o.version;
    _offer.fill(o.input);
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
    final input = _offer.input();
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
                OfferSection(
                  title: l.offerBlockCard,
                  children: [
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
                    // No such product in the catalogue: a new one, through a request (K2A.1).
                    if (!_isEdit && _card == null)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.sm),
                        child: OutlinedButton.icon(
                          onPressed: () => context.push('/account/requests/new'),
                          icon: const Icon(Icons.post_add_outlined),
                          label: Text(l.createCard),
                        ),
                      ),
                  ],
                ),
                OfferFields(
                  editor: _offer,
                  unit: unit,
                  packages: _card?.packages ?? const [],
                  onChanged: () => _change(() {}),
                ),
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
}

class _CardPicker extends ConsumerStatefulWidget {
  const _CardPicker();

  @override
  ConsumerState<_CardPicker> createState() => _CardPickerState();
}

class _CardPickerState extends ConsumerState<_CardPicker> {
  String _q = '';
  String _searched = '';
  Future<List<OfferCard>>? _future;
  int? _changing;

  void _search() {
    final companyId = ref.read(activeCompanyIdProvider);
    if (companyId == null) return;
    setState(() {
      _searched = _q.trim();
      _future = ref.read(sellerOfferRepositoryProvider).cards(companyId, _q);
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _search());
  }

  /// Closes the sheet and opens a cabinet screen.
  void _open(String path) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.push(path);
  }

  /// K2A: the server fills in a change request from the card as it is now.
  Future<void> _proposeChange(OfferCard c) async {
    setState(() => _changing = c.id);
    try {
      final id = await ref.read(catalogRequestRepositoryProvider).change(ref.read(activeCompanyIdProvider)!, c.id);
      ref.invalidate(catalogRequestsProvider);
      if (mounted) _open('/account/requests/$id');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _changing = null);
    }
  }

  /// A new card is created only through a request; a typed GTIN is carried over.
  void _createCard() {
    final gtin = gtinOf(_searched);
    _open(gtin == null ? '/account/requests/new' : '/account/requests/new?gtin=$gtin');
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final gtin = gtinOf(_searched);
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
          if (gtin != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 0),
              child: GtinNotice(raw: gtin, onOpenRequest: (id) => _open('/account/requests/$id')),
            ),
          // Both ways at once (K2A.1): an existing card below, or a new product.
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 0),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _createCard,
                icon: const Icon(Icons.post_add_outlined),
                label: Text(l.createCard),
              ),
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
                if (list.isEmpty) {
                  return ListView(
                    controller: scroll,
                    children: [EmptyView(title: l.nothingFound, body: l.cardMissingHint)],
                  );
                }
                return ListView.builder(
                  controller: scroll,
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final c = list[i];
                    final change = c.changeRequestId != null
                        ? TextButton(
                            onPressed: () => _open('/account/requests/${c.changeRequestId}'),
                            child: Text(l.changeRequestN(c.changeRequestId!)),
                          )
                        : c.canChange
                        ? TextButton(
                            onPressed: _changing == null ? () => _proposeChange(c) : null,
                            child: _changing == c.id
                                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                : Text(l.proposeChange),
                          )
                        : null;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          title: Text(
                            pick(context.locale, c.nameKk, c.nameRu),
                            style: c.hasOffer ? const TextStyle(color: Neutral.c500) : null,
                          ),
                          subtitle: Text(
                            c.hasOffer
                                ? '${c.catalogNo} · ${l.alreadyHasOffer}'
                                : '${c.catalogNo} · ${unitLabel(l, c.unit)}',
                          ),
                          // A card already offered is not chosen again, but a
                          // change of it can still be proposed below.
                          onTap: c.hasOffer ? null : () => Navigator.of(context).pop(c),
                        ),
                        if (change != null)
                          Padding(
                            padding: const EdgeInsets.only(left: Space.sm),
                            child: change,
                          ),
                      ],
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
