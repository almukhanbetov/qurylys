"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { catalogRequestApi, sellerOfferApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { useSubmit } from "@/hooks/useSubmit";
import { useApiQuery } from "@/hooks/useApiQuery";
import type { OfferCard } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Button, ButtonLink } from "@/components/ui/Button";
import { Alert, Card, Field } from "@/components/ui/Field";
import { EmptyState } from "@/components/ui/StateMessage";
import { NoCompany } from "@/features/account/CompanyView";
import { useActiveCompany } from "@/features/account/MeContext";
import { QueryState } from "@/features/account/QueryState";
import { GtinNotice, gtinOf, useGtinCheck } from "@/features/catalog-requests/GtinNotice";
import { emptyOffer, OfferForm } from "./OfferForm";
import { CardLine } from "./parts";

/**
 * `search`: the card to find at once, after a request was approved;
 * `request`: the request whose drafted offer could not be created by itself.
 */
export function NewOfferView({ search, request }: { search: string; request: number | null }) {
  const { t } = useI18n();
  const router = useRouter();
  const active = useActiveCompany();
  const [card, setCard] = useState<OfferCard | null>(null);
  const drafted = useApiQuery(`offer-draft:${active?.id ?? 0}:${request ?? 0}`, (signal) =>
    active && request ? catalogRequestApi.get(active.id, request, signal).then((r) => r.offer) : Promise.resolve(null),
  );
  if (!active) return <NoCompany />;
  if (active.role !== "owner" || !active.is_supplier) {
    return <Alert>{active.is_supplier ? t.errors.forbidden : t.errors.not_supplier}</Alert>;
  }
  return (
    <div className="space-y-4">
      <Link href="/account/offers" className="text-sm font-semibold text-brand-700 hover:underline">{t.offers.title}</Link>
      <h1 className="text-2xl font-bold">{t.offers.create}</h1>
      {card ? (
        <>
          <Card>
            <CardLine card={card} />
            <Button variant="secondary" className="mt-4" onClick={() => setCard(null)}>{t.auth.back}</Button>
          </Card>
          <Card>
            <QueryState result={drafted}>
              {(offer) => (
                <OfferForm
                  initial={offer ?? emptyOffer}
                  unit={card.unit}
                  packages={card.packages}
                  onSave={async (f) => {
                    const created = await sellerOfferApi.create(active.id, card.id, f);
                    router.replace(`/account/offers/${created.id}`);
                  }}
                />
              )}
            </QueryState>
          </Card>
        </>
      ) : (
        <CardPicker companyId={active.id} search={search} onPick={setCard} />
      )}
    </div>
  );
}

/**
 * «Добавить товар» (K2A.1): find the card and make an offer, propose a change
 * of a card, or request a new card when there is none. A typed GTIN is also
 * checked against the company's own requests (K2A.2).
 */
function CardPicker({ companyId, search, onPick }: { companyId: number; search: string; onPick: (c: OfferCard) => void }) {
  const { t } = useI18n();
  const router = useRouter();
  const [input, setInput] = useState(search);
  const [q, setQ] = useState(search);
  const result = useApiQuery(`offer-cards:${companyId}:${q}`, (signal) => sellerOfferApi.cards(companyId, q, signal));
  const gtin = gtinOf(q);
  const check = useGtinCheck(companyId, q);
  const { pending, error, run } = useSubmit();
  const newCard = `/account/catalog-requests/new${gtin ? `?gtin=${gtin}` : ""}`;
  const propose = (card: OfferCard) =>
    void run(async () => {
      const created = await catalogRequestApi.change(companyId, card.id);
      router.push(`/account/catalog-requests/${created.id}`);
    });
  return (
    <>
    {/* Both ways at once (K2A.1): an existing card, or a new product through a request. */}
    <div className="flex flex-wrap items-center justify-between gap-3">
      <p className="min-w-0 flex-1 basis-80 text-sm text-ink-600">{t.offers.addIntro}</p>
      <ButtonLink href={newCard}>{t.offers.createCard}</ButtonLink>
    </div>
    <Card title={t.offers.chooseCard}>
      <form
        className="flex flex-wrap items-end gap-3"
        onSubmit={(e) => {
          e.preventDefault();
          setQ(input.trim());
        }}
      >
        <div className="min-w-0 flex-1 basis-60">
          <Field label={t.offers.cardSearch} name="card_q" value={input} maxLength={100} onChange={(e) => setInput(e.target.value)} />
        </div>
        <Button type="submit" className="h-11">{t.header.searchButton}</Button>
      </form>
      {gtin && check.status === "success" ? <div className="mt-4"><GtinNotice check={check.data} /></div> : null}
      {error ? <div className="mt-4"><Alert>{error}</Alert></div> : null}
      <div className="mt-4">
        <QueryState result={result}>
          {(cards) =>
            cards.length === 0 ? (
              <EmptyState
                title={t.offers.noCards}
                action={<ButtonLink href={newCard} variant="secondary">{t.offers.createCard}</ButtonLink>}
              />
            ) : (
              <>
                <ul className="divide-y divide-ink-100">
                  {cards.map((c) => (
                    <li key={c.id} className="flex flex-wrap items-center justify-between gap-3 py-3">
                      <CardLine card={c} />
                      <div className="flex flex-wrap items-center gap-2">
                        {c.has_offer ? <Badge tone="muted">{t.offers.hasOffer}</Badge> : (
                          <Button variant="secondary" onClick={() => onPick(c)}>{t.offers.select}</Button>
                        )}
                        {c.change_request_id ? (
                          <Link href={`/account/catalog-requests/${c.change_request_id}`} className="text-sm font-semibold text-brand-700 hover:underline">
                            {format(t.offers.changeRequest, { id: c.change_request_id })}
                          </Link>
                        ) : c.can_change ? (
                          <Button variant="secondary" disabled={pending} onClick={() => propose(c)}>{t.offers.proposeChange}</Button>
                        ) : null}
                      </div>
                    </li>
                  ))}
                </ul>
              </>
            )
          }
        </QueryState>
      </div>
    </Card>
    </>
  );
}
