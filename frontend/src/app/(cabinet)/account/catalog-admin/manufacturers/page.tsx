"use client";

import { RefList } from "@/features/catalog-admin/components/ref-list";
import { Code, DemoBadge, Td } from "@/features/catalog-admin/components/ui";
import type { Manufacturer } from "@/features/catalog-admin/lib/types";

export default function ManufacturersPage() {
  return (
    <RefList<Manufacturer>
      title="Производители"
      sub="Производители (юридические лица) и связанные с ними бренды и товары"
      endpoint="/manufacturers"
      placeholder="Название производителя…"
      head={["Производитель", "Юридическое название", "Страна", "Сайт", "Брендов", "Товаров", "Источник"]}
      row={(m) => (
        <tr key={m.id}>
          <Td className="font-medium">
            {m.name} <DemoBadge demo={m.is_demo} />
          </Td>
          <Td>{m.legal_name ?? "—"}</Td>
          <Td>{m.country_code ?? "—"}</Td>
          <Td className="text-xs">{m.website ?? "—"}</Td>
          <Td className="tabular-nums">{m.brands}</Td>
          <Td className="tabular-nums">{m.products}</Td>
          <Td>
            <Code>{m.source}</Code>
          </Td>
        </tr>
      )}
    />
  );
}
