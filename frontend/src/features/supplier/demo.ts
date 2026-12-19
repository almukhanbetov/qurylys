// Demo figures for the supplier home page (QURYLYS_B2B_supplier_template.json).
// Shown only when useCabinetDemo() allows it — a local stand — and always
// marked «ДЕМО». Orders, sales and returns do not exist in QURYLYS yet; texts
// for these rows are in the dictionaries (supplier.demo).

export const DEMO_ORDER_STATS = { new: 6, processing: 7, warehouse: 3, delivered: 12, returns: 1, complaints: 2 } as const;

/** Monthly sales, tenge; the labels are supplier.demo.months. */
export const DEMO_SALES = [2_400_000, 3_100_000, 3_800_000, 4_200_000, 5_500_000, 6_400_000];
export const DEMO_ORDERS_COUNT = 128;

export type DemoOrder = {
  number: string;
  client: number;
  amount: number;
  positions: number;
  quantity: number;
  day: "today" | "yesterday";
  time: string;
  status: "new" | "processing" | "warehouse" | "delivered";
};

export const DEMO_ORDERS: DemoOrder[] = [
  { number: "4587", client: 1, amount: 500_000, positions: 3, quantity: 24, day: "today", time: "10:24", status: "new" },
  { number: "4586", client: 2, amount: 1_200_000, positions: 8, quantity: 120, day: "today", time: "09:47", status: "new" },
  { number: "4585", client: 3, amount: 750_000, positions: 5, quantity: 75, day: "yesterday", time: "17:30", status: "processing" },
  { number: "4584", client: 4, amount: 320_000, positions: 4, quantity: 40, day: "yesterday", time: "15:02", status: "warehouse" },
  { number: "4583", client: 5, amount: 980_000, positions: 6, quantity: 96, day: "yesterday", time: "14:18", status: "delivered" },
];

/** Quantities sold of supplier.demo.products, same order. */
export const DEMO_TOP = [342, 280, 196, 158, 146];

export const DEMO_NOTIFICATION_TIMES = ["10:24", "09:47", "—"];
