// Types mirroring the backend JSON (backend/internal/*/model.go).

/** Exact money: integer tiyn, 1 KZT = 100 tiyn. See docs/money.md. */
export type Money = { amount_tiyn: number; currency: "KZT" };

export const UNITS = [
  "piece", "set", "kg", "tonne", "bag", "m", "m2", "m3", "litre", "pack", "roll", "sheet", "pallet",
] as const;

export type Unit =
  | "piece" | "set" | "kg" | "tonne" | "bag" | "m" | "m2" | "m3" | "litre" | "pack" | "roll" | "sheet" | "pallet";

export type CategoryNode = {
  id: number;
  parent_id: number | null;
  slug: string;
  name_kk: string;
  name_ru: string;
  depth: number;
  /** Includes products of all descendant categories. */
  product_count: number;
  children: CategoryNode[];
};

export type CategoryRef = { id: number; slug: string; name_kk: string; name_ru: string };

export type ProductListItem = {
  id: number;
  slug: string;
  /** Platform article of the shared card; not a seller's SKU. */
  catalog_no: string;
  /** Confirmed GTIN, 14 digits. */
  gtin: string | null;
  name_kk: string;
  name_ru: string;
  brand: string | null;
  /** Set only for cards explicitly linked to the brand directory. */
  brand_id: number | null;
  unit: Unit;
  is_demo: boolean;
  category: CategoryRef;
  /**
   * Lowest retail price (РРЦ, per base unit) among real public offers whose
   * retail level is in stock; null if none. Demo offers never count (R7).
   */
  min_price: Money | null;
  offer_count: number;
  /** The same over demo offers: shown apart, labelled, never compared. */
  demo_min_price: Money | null;
  demo_offer_count: number;
  /** Total stock, in base units, of the offers counted in offer_count; null if none. */
  stock_quantity: string | null;
  /** The main photo (imageApi.url); null when there is none. */
  image_id: number | null;
  attributes: ProductAttribute[];
  created_at: string;
};

/** value_kk and value_ru: cards filled in by a template; older ones have only `value`. */
export type ProductAttribute = { key: string; name_kk: string; name_ru: string; value: string; value_kk?: string; value_ru?: string };

export type PackKind = "coil" | "reel" | "box" | "balloon" | "bucket" | "canister" | "pallet" | "bag";

export type TemplateField = {
  code: string;
  /** multi_enum: several options at once, codes joined by commas in the order of the options. */
  type: "text" | "integer" | "number" | "boolean" | "enum" | "multi_enum" | "groups";
  name_kk: string;
  name_ru: string;
  unit_kk?: string;
  unit_ru?: string;
  /** The unit of measure_units and its quantity (Catalog 2.0); unit_kk and unit_ru stay. */
  unit_code?: string;
  quantity?: string;
  /** Most characters of a text; none: 200. */
  max_length?: number;
  min?: string;
  max?: string;
  options?: { code: string; name_kk: string; name_ru: string }[];
  required: boolean;
  show_if?: { attribute: string; in: string[] };
};

/** The published characteristics template of a leaf category. */
/** A filter of one characteristic with counts (GET /categories/:slug/facets, Catalog 2.0). */
export type Facet = {
  code: string;
  name_kk: string;
  name_ru: string;
  type: TemplateField["type"];
  kind: "options" | "values" | "boolean" | "number";
  /** primary: shown at once; secondary: under "more". */
  filter: "primary" | "secondary";
  unit_code?: string;
  unit_kk?: string;
  unit_ru?: string;
  quantity?: string;
  options?: { code: string; name_kk: string; name_ru: string; count: number; selected: boolean }[];
  values?: { value: string; count: number; selected: boolean }[];
  true_count?: number;
  false_count?: number;
  /** Exact decimal text in the unit of the characteristic. */
  min?: string;
  max?: string;
  count: number;
  selected: boolean;
};

export type Facets = { category: string; total: number; facets: Facet[] };

export type CategoryTemplate = {
  code: string;
  version: number;
  units: Unit[];
  packages: PackKind[];
  gtin_optional: boolean;
  attributes: TemplateField[];
};

export const MAX_PHOTOS = 5;

/** Weights in grams, sides of the package in millimetres; null: not known. */
export type ProductDetails = {
  manufacturer: string;
  country_code: string | null;
  /** The manufacturer's article; a seller's one belongs to the offer. */
  mpn: string;
  net_weight_g: number | null;
  gross_weight_g: number | null;
  package_length_mm: number | null;
  package_width_mm: number | null;
  package_height_mm: number | null;
  /** The manufacturer's model, as on the package (K2A). */
  model: string;
};

export type Country = { code: string; name_kk: string; name_ru: string };

export type ProductDetail = ProductListItem & {
  details: ProductDetails;
  country: Country | null;
  image_ids: number[];
  description_kk: string;
  description_ru: string;
  category_path: CategoryRef[];
  updated_at: string;
};

export type ProductPage = {
  items: ProductListItem[];
  page: number;
  page_size: number;
  total: number;
  total_pages: number;
};

export type ProductSort = "newest" | "price_asc" | "price_desc" | "offers";
export const PRODUCT_SORTS: ProductSort[] = ["newest", "price_asc", "price_desc", "offers"];

/** One price level, per base unit; amounts are calculated by the server (half up). */
export type PublicLevel = {
  price: Money;
  sale_mode: SaleMode;
  /** Decimal strings in base units. */
  min_quantity: string;
  step_quantity: string;
  /** price × pack size; shown apart from the unit price. */
  pack_price: Money | null;
  min_total: Money | null;
  /** The shared stock covers this level's minimum. */
  in_stock: boolean;
};

export type Offer = {
  id: number;
  supplier: { id: number; slug: string; name: string; city: string | null; verified: boolean; is_demo: boolean };
  is_demo: boolean;
  /** РРЦ: public for everyone (N1). Wholesale only via companyPrices. */
  retail: PublicLevel;
  /** Base units per pack; "" without a pack. */
  pack_size: string;
  stock_quantity: string;
  vat_status: Exclude<VatStatus, ""> | null;
  /** Same as retail.price / retail.min_quantity / retail.in_stock (older clients). */
  price: Money;
  min_order_quantity: string;
  is_available: boolean;
  delivery_available: boolean;
  delivery_days_min: number | null;
  delivery_days_max: number | null;
  delivery_terms_kk: string;
  delivery_terms_ru: string;
  city: string | null;
  updated_at: string;
};

/** Closed prices of the selected verified buyer company (GET /companies/:id/prices). */
export type ClosedPrices = {
  company_id: number;
  product_id: number;
  offers: { offer_id: number; wholesale: PublicLevel | null; large_wholesale: PublicLevel | null }[];
};

export type VerificationStatus =
  | "none" | "draft" | "in_review" | "needs_changes" | "approved" | "rejected" | "reverification";
export type ReviewStatus = "in_review" | "needs_changes" | "approved" | "rejected";
export const REVIEW_STATUSES: ReviewStatus[] = ["in_review", "needs_changes", "approved", "rejected"];

export type DocumentKind = "registration" | "authority" | "other";
export const DOCUMENT_KINDS: DocumentKind[] = ["registration", "authority", "other"];

export type VerificationDocument = {
  id: number;
  kind: DocumentKind;
  filename: string;
  content_type: string;
  size: number;
  created_at: string;
};

export type VerificationEvent = {
  id: number;
  submission_no: number;
  action: "created" | "submitted" | "approved" | "changes_requested" | "rejected" | "verification_lost";
  /** Empty for reviewers in the company's view. */
  actor: string;
  comment: string;
  changed: { field: string; old: string; new: string }[];
  created_at: string;
};

export type CompanyVerification = {
  status: VerificationStatus;
  comment: string;
  submitted_at: string | null;
  decided_at: string | null;
  can_edit: boolean;
  requisites: CompanyDetails;
  documents: VerificationDocument[];
  events: VerificationEvent[];
  max_file_size: number;
  max_documents: number;
};

export type ReviewListItem = {
  id: number;
  company_name: string;
  bin: string;
  city: string;
  status: ReviewStatus;
  submission_no: number;
  submitted_at: string | null;
  decided_at: string | null;
  conflict: boolean;
};

export type ReviewPage = { items: ReviewListItem[]; page: number; total: number; total_pages: number };

export type Review = {
  id: number;
  status: ReviewStatus;
  submission_no: number;
  comment: string;
  submitted_at: string | null;
  decided_at: string | null;
  requisites: CompanyDetails;
  documents: VerificationDocument[];
  events: VerificationEvent[];
};

export type ReviewDecision = "approve" | "request_changes" | "reject";

export type CatalogRequestStatus = "draft" | ReviewStatus;
export type GtinSourceKind = "manufacturer" | "packaging" | "official_catalog";
export const GTIN_SOURCE_KINDS: GtinSourceKind[] = ["manufacturer", "packaging", "official_catalog"];

export type CatalogRequestFields = {
  category_id: number | null;
  name_kk: string;
  name_ru: string;
  brand: string;
  /** A brand the company may choose; the server writes `brand` from it. */
  brand_id: number | null;
  unit: Unit | "";
  description_kk: string;
  description_ru: string;
  gtin: string | null;
  gtin_source_kind: GtinSourceKind | null;
  gtin_source: string;
  /** Instead of the GTIN, where the category allows it. */
  no_gtin_reason: string;
  characteristics: Record<string, string>;
  details: ProductDetails;
  /** The first one is the main one. */
  image_ids: number[];
};

/**
 * offer: absent — unchanged, null — removed. target_product_id on creation
 * starts a change request of that card; the server fills it in from the card.
 */
export type CatalogRequestInput = CatalogRequestFields & { offer?: SellerOfferInput | null; target_product_id?: number };

/** new: a request for a new card; change: a supplier's change of an existing one (K2A). */
export type CatalogRequestKind = "new" | "change";

/** The card of a change request as it is now. */
export type ChangeTarget = {
  id: number;
  catalog_no: string;
  category_id: number;
  category_kk: string;
  category_ru: string;
  name_kk: string;
  name_ru: string;
  brand: string | null;
  brand_id: number | null;
  unit: Unit;
  description_kk: string;
  description_ru: string;
  gtin: string | null;
  characteristics: Record<string, string>;
  attributes: ProductAttribute[];
  details: ProductDetails;
  image_ids: number[];
  version: number;
  /** Real offers of all suppliers: with any, only cosmetic changes (N3). */
  offer_count: number;
};

/** Where a GTIN already is, before a request is submitted (K2A.2). */
export type GtinCheck = {
  gtin: string;
  /** Named only when a supplier can offer it. */
  card: { id: number; catalog_no: string; name_kk: string | null; name_ru: string | null; usable: boolean; has_offer: boolean } | null;
  /** An unfinished request of the company itself. */
  request: { id: number; status: CatalogRequestStatus } | null;
};

export type CatalogRequest = CatalogRequestFields & {
  id: number;
  status: CatalogRequestStatus;
  kind: CatalogRequestKind;
  target_product_id: number | null;
  submission_no: number;
  category_kk: string;
  category_ru: string;
  gtin_confirmed: boolean;
  no_gtin_confirmed: boolean;
  /** Characteristics as text; single requests only. */
  attributes?: ProductAttribute[];
  comment: string;
  product_id: number | null;
  catalog_no: string | null;
  submitted_at: string | null;
  decided_at: string | null;
  updated_at: string;
};

export type CatalogEvent = {
  id: number;
  submission_no: number;
  action: "created" | "submitted" | "gtin_confirmed" | "no_gtin_confirmed" | "changes_requested" | "approved" | "rejected";
  actor: string;
  comment: string;
  created_at: string;
};

export type CompanyCatalogRequest = CatalogRequest & {
  /** Drafted with the request; becomes a draft offer when the card is approved. */
  offer: SellerOfferInput | null;
  offer_id: number | null;
  events: CatalogEvent[];
  target?: ChangeTarget;
  /** The card changed after the change request was written. */
  card_changed: boolean;
};

export type ModerationItem = CatalogRequest & { company_name: string; conflict: boolean };
export type ModerationPage = { items: ModerationItem[]; page: number; total: number; total_pages: number };

export type ModerationReview = CatalogRequest & {
  company_name: string;
  confirmed_source_kind: GtinSourceKind | null;
  confirmed_source: string | null;
  similar: {
    id: number;
    catalog_no: string;
    name_kk: string;
    name_ru: string;
    brand: string | null;
    gtin: string | null;
    same_gtin: boolean;
    is_demo: boolean;
  }[];
  same_gtin_requests: number;
  events: CatalogEvent[];
  target?: ChangeTarget;
  card_changed: boolean;
};

export type OfferState = "draft" | "published" | "hidden";
export type SaleMode = "piece" | "pack";
export type PriceLevel = "retail" | "wholesale" | "large_wholesale";
export const PRICE_LEVELS: PriceLevel[] = ["retail", "wholesale", "large_wholesale"];

/** Quantities are exact decimal strings in base units; prices are integer tiyn. */
export type OfferLevel = { price_tiyn: number | null; sale_mode: SaleMode; min_quantity: string; step_quantity: string };

export type OfferLevelView = OfferLevel & {
  pack_price_tiyn: number | null;
  min_total_tiyn: number | null;
  in_stock: boolean;
};

export type OfferReason =
  | "company_suspended" | "company_not_supplier" | "company_not_verified" | "card_inactive" | "card_demo" | "card_blocked"
  | "card_needs_review" | "card_gtin_unconfirmed" | "price_missing" | "seller_sku_missing" | "vat_missing";

export type OfferCard = {
  id: number;
  catalog_no: string;
  name_kk: string;
  name_ru: string;
  unit: Unit;
  gtin: string;
  has_offer: boolean;
  packages: PackKind[];
  /** The company offers it or may sell its brand: it may propose a change. */
  can_change: boolean;
  /** Its unfinished change request of this card. */
  change_request_id: number | null;
};

export type VatStatus = "" | "with_vat" | "without_vat";

export type SellerOfferInput = {
  seller_sku: string;
  vat_status: VatStatus;
  pack_size: string;
  pack_kind: PackKind | "";
  /** The barcode of the supplier's pack. */
  pack_gtin: string;
  stock_quantity: string;
  city: string;
  retail: OfferLevel;
  wholesale: OfferLevel | null;
  large_wholesale: OfferLevel | null;
};

export type SellerOffer = Omit<SellerOfferInput, PriceLevel> & {
  id: number;
  card: OfferCard;
  owner_state: OfferState;
  retail: OfferLevelView;
  wholesale: OfferLevelView | null;
  large_wholesale: OfferLevelView | null;
  version: number;
  updated_at: string;
  reasons: OfferReason[];
  /** Shown in the public catalogue now; derived by the server, not the owner's choice. */
  public: boolean;
};

export type SellerOfferView = SellerOffer & { can_manage: boolean };
export type SellerOfferList = { items: SellerOffer[]; can_manage: boolean; can_create: boolean };

export type CompanyRole = "owner" | "employee";

export type Membership = {
  id: number;
  name: string;
  role: CompanyRole;
  is_buyer: boolean;
  is_supplier: boolean;
  status: "active" | "suspended";
  verification: VerificationStatus;
};

export type Me = {
  id: number;
  full_name: string;
  email: string | null;
  phone: string | null;
  platform_roles: ("mrx" | "sa")[];
  platform_permissions: PlatformPermission[];
  companies: Membership[];
  active_company_id: number | null;
  pending_invitations: number;
  /** Sign-in role codes the account can use now (MP, SL, MRX). */
  role_codes: string[];
};

/** Channels that can currently receive confirmation codes. */
export type DeliveryOptions = { email: boolean; phone: boolean };

export type SessionInfo = {
  id: number;
  user_agent: string;
  created_at: string;
  last_seen_at: string;
  current: boolean;
};

export type CompanyDetails = {
  name: string;
  bin: string;
  city: string;
  legal_address: string;
  actual_address: string;
  work_phone: string;
  representative_name: string;
  is_buyer: boolean;
  is_supplier: boolean;
  // Business registration (migration 00016). null: never filled in; omitted or
  // null in a request: the stored value stays.
  legal_form?: "ip" | "too" | null;
  oked?: string | null;
  vat_payer?: boolean | null;
  tax_regime?: string | null;
  commercial_name?: string | null;
  contact_position?: string | null;
  contact_email?: string | null;
  // Location by КАТО (migration 00017). Omitted or null: the city is the text
  // above, as before. Sent: the server checks the codes and writes the city.
  location?: LocationChoice | null;
};

/** Codes from the top down; "" where nothing is chosen. */
export type LocationChoice = { region: string; district: string; locality: string };
export type LocationUnit = {
  code: string;
  name_kk: string;
  name_ru: string;
  /** A city or village itself: nothing to choose below it. */
  is_settlement: boolean;
  /** A settlement must be chosen below this unit. */
  has_settlements: boolean;
  /** For a settlement: its rural okrug or city administration. */
  within_kk?: string;
  within_ru?: string;
};

export type RegistrationConsents = { personal_data: boolean; terms: boolean };
export type ReferenceOption = { code: string; name_kk: string; name_ru: string };
export type RegistrationOptions = {
  oked: ReferenceOption[];
  tax_regimes: ReferenceOption[];
  legal_forms: string[];
  contact_positions: string[];
};

export type Company = CompanyDetails & {
  id: number;
  status: "active" | "suspended";
  verification: VerificationStatus;
  role: CompanyRole;
  /** Names of the chosen location, top down; empty when the city is free text. */
  location_units: LocationUnit[];
};

export type CompanyMember = {
  user_id: number;
  full_name: string;
  role: CompanyRole;
  /** Present for owners only. */
  email?: string | null;
  phone?: string | null;
  is_me: boolean;
};

export type CompanyInvitation = { id: number; contact: string; expires_at: string };

export type MyInvitation = {
  id: number;
  company_name: string;
  bin: string | null;
  invited_by: string | null;
  expires_at: string;
  role: CompanyRole;
  /** An owner invitation from the SA: the person gives the consents on accepting (decision Q9). */
  needs_consents: boolean;
};

/** Granted by an administrator; no role implies them. Keep in sync with auth.GrantablePermissions. */
export const PLATFORM_PERMISSIONS = ["catalog.moderate", "catalog.categories", "catalog.brands"] as const;
export type PlatformPermission = (typeof PLATFORM_PERMISSIONS)[number];
export type PlatformRole = "mrx" | "sa";

export type Paged<T> = { items: T[]; page: number; total: number; total_pages: number };

export type AdminUserItem = {
  id: number;
  full_name: string;
  email: string | null;
  phone: string | null;
  status: "active" | "blocked" | "deleted";
  created_at: string;
  platform_roles: PlatformRole[];
  platform_permissions: PlatformPermission[];
  company_count: number;
};

export type UserAccessFilter = "" | "staff" | "none" | PlatformRole | PlatformPermission;
export type UserFilter = { q: string; access: UserAccessFilter; membership: "" | "with" | "without"; status: "" | "active" | "blocked" | "deleted"; page: number };

export type AdminUserDetail = {
  id: number;
  full_name: string;
  email: string | null;
  email_verified_at: string | null;
  phone: string | null;
  phone_verified_at: string | null;
  status: "active" | "blocked" | "deleted";
  created_at: string;
  last_seen_at: string | null;
  deletion: AdminDeletion | null;
  /** Open password reset and email change links (migration 00022). */
  pending_links: { id: number; purpose: "reset_password" | "change_email"; email: string; expires_at: string; sent_at: string | null }[];
  /** Live sessions of the user (all devices). */
  sessions: number;
  grants: { kind: "role" | "permission"; value: string; granted_at: string }[];
  history: { action: string; value: string; actor: string; created_at: string }[];
  memberships: {
    company_id: number;
    name: string;
    role: CompanyRole;
    status: "active" | "suspended";
    is_demo: boolean;
    verification: VerificationStatus;
    joined_at: string;
  }[];
};

/** Counts on the SA home page (GET /admin/dashboard); demo data is counted apart. */
export type AdminDashboard = {
  users: { total: number; active: number; blocked: number; new_7d: number; without_company: number };
  access: { sa: number; mrx: number; permissions: Partial<Record<PlatformPermission, number>> };
  companies: { total: number; buyers: number; suppliers: number; verified: number; suspended: number; demo: number };
  verification: { in_review: number; needs_changes: number };
  catalog: {
    requests_in_review: number;
    cards: number;
    cards_needs_review: number;
    cards_blocked: number;
    public_offers: number;
    demo_cards: number;
  };
};

export type AdminCompanyItem = {
  id: number;
  name: string;
  bin: string | null;
  city: string | null;
  is_buyer: boolean;
  is_supplier: boolean;
  status: "active" | "suspended" | "deleted";
  is_demo: boolean;
  verification: VerificationStatus;
  member_count: number;
};

/** Logical deletion by the SA (migration 00021). */
export type AdminDeletion = {
  deleted_at: string;
  deleted_by: { id: number; name: string } | null;
  reason: string;
  previous_status: string;
};

/** What the SA's creation made (migration 00022): an activation link or an invitation of an existing account. */
export type AdminCreated = {
  outcome: "activation" | "invitation";
  invite_id?: number;
  user_id?: number;
  company_id?: number;
  /** false: the email did not go out; the invitation can be sent again. */
  sent: boolean;
};

export type AdminPerson = { full_name: string; email: string };
export type AdminScenario = "standalone" | "existing_company" | "new_company";

/** An open activation link of a new person. */
export type AdminInvite = {
  id: number;
  email: string;
  full_name: string;
  company: { id: number; name: string } | null;
  company_role: CompanyRole | null;
  created_by: { id: number; name: string } | null;
  created_at: string;
  expires_at: string;
  sent_at: string | null;
  send_count: number;
  expired: boolean;
};

/** What the activation page shows before the person acts; the email is masked. */
export type LinkInfo = {
  purpose: "activate" | "reset_password" | "change_email";
  full_name?: string;
  email: string;
  company_name: string | null;
  company_role: CompanyRole | null;
  expires_at: string;
};

export type AdminCompanyFilter = {
  q: string;
  type: "" | "buyer" | "supplier";
  status: "" | "active" | "suspended" | "deleted";
  verification: "" | VerificationStatus;
  demo: "" | "real" | "demo";
  page: number;
};

export type AdminNamed = { code: string; name_kk: string; name_ru: string };

/** The company card for SA (decision SA14): requisites, contacts and members, no documents content. */
export type AdminCompanyCard = AdminCompanyItem & {
  slug: string;
  legal_form: string | null;
  commercial_name: string | null;
  oked: AdminNamed | null;
  vat_payer: boolean | null;
  tax_regime: AdminNamed | null;
  kato: AdminNamed | null;
  legal_address: string | null;
  actual_address: string | null;
  work_phone: string | null;
  contact_email: string | null;
  representative_name: string | null;
  contact_position: string | null;
  created_at: string;
  updated_at: string;
  verification_request_id: number | null;
  submitted_request_id: number | null;
  members: {
    user_id: number;
    full_name: string;
    email: string | null;
    phone: string | null;
    user_status: "active" | "blocked";
    role: CompanyRole;
    joined_at: string;
  }[];
  offers: { total: number; published: number; public: number };
  catalog_requests: { total: number; in_review: number };
  deletion: AdminDeletion | null;
  /** Pending invitations of existing accounts. */
  invitations: { id: number; contact: string; role: CompanyRole; invited_by: string | null; invited_by_sa: boolean; created_at: string; expires_at: string }[];
};

export type SAReviewItem = {
  id: number;
  company_id: number;
  company_name: string;
  bin: string;
  city: string;
  status: ReviewStatus;
  submission_no: number;
  submitted_at: string | null;
  decided_at: string | null;
  is_demo: boolean;
};

export type SAReview = Review & { company_id: number; company_name: string; is_demo: boolean };

export const AUDIT_SOURCES = ["security", "verification", "catalog", "offers"] as const;
export type AuditSource = (typeof AUDIT_SOURCES)[number];

export type AuditFilter = {
  source: "" | AuditSource;
  action: string;
  user: string;
  company: string;
  from: string;
  to: string;
  page: number;
};

export type AuditRef = { id: number; name: string };

export type AuditEntry = {
  source: AuditSource;
  id: number;
  created_at: string;
  action: string;
  /** null: a server command, not a person. */
  actor: AuditRef | null;
  company: AuditRef | null;
  target: AuditRef | null;
  comment: string;
  details: Record<string, unknown> | null;
};

export type AuditAction = { source: AuditSource; action: string };

export type AdminSettings = {
  backend_version: string;
  environment: string;
  migrations: { applied: number; expected: number };
  mail: { mode: "disabled" | "smtp" | "local"; host: string; port: string; tls: string; daily_limit: number; sent_today: number };
  sms: { mode: "none" | "local" };
  sa_sessions: { user_id: number; full_name: string; device: string; signed_in_at: string; last_seen_at: string; current: boolean }[];
};

export type AdminCompanyMembers = {
  company: AdminCompanyItem;
  members: { user_id: number; full_name: string; role: CompanyRole; joined_at: string }[];
};

export type AdminCategory = {
  id: number;
  parent_id: number | null;
  slug: string;
  name_kk: string;
  name_ru: string;
  sort_order: number;
  is_active: boolean;
  version: number;
  product_count: number;
  child_count: number;
  request_count: number;
};

export type CategoryInput = { parent_id: number | null; slug?: string; name_kk: string; name_ru: string; sort_order: number };

export type BrandRef = { id: number; name: string; product_count: number; version: number };
export type BrandLogo = { content_type: string; size: number; sha256: string };
/** A directory entry as administrators see it (A9). Public pages get only id, name and count. */
export type Brand = BrandRef & {
  category_id: number | null;
  category_kk: string;
  category_ru: string;
  country: string;
  official_distributor: string;
  aliases: string[];
  certificates: string[];
  is_published: boolean;
  logo: BrandLogo | null;
};
export type BrandInput = {
  name: string;
  category_id: number | null;
  country: string;
  official_distributor: string;
  aliases: string[];
  certificates: string[];
  is_published: boolean;
};
/** Logo limits, checked again on the server by content. */
export const BRAND_LOGO_TYPES = ["image/jpeg", "image/png", "image/webp"] as const;
export const BRAND_LOGO_MAX_BYTES = 3 * 1024 * 1024;
export type LegacyBrandText = { text: string; product_count: number; match: BrandRef | null };

export const CARD_STATES = ["needs_review", "reviewed", "blocked", "no_gtin", "real", "demo"] as const;
export type CardState = (typeof CARD_STATES)[number];
export type CardFilter = { q: string; category_id: number | null; brand: string; state: CardState | ""; page: number };

export type AdminCardItem = {
  id: number;
  catalog_no: string;
  name_kk: string;
  name_ru: string;
  brand: string | null;
  brand_id: number | null;
  category_id: number;
  category_kk: string;
  category_ru: string;
  unit: Unit;
  gtin: string | null;
  needs_review: boolean;
  is_demo: boolean;
  blocked: boolean;
  offer_count: number;
};

export type CardFields = {
  category_id: number;
  name_kk: string;
  name_ru: string;
  description_kk: string;
  description_ru: string;
  brand_id: number | null;
  unit: Unit | "";
  characteristics: Record<string, string>;
  details: ProductDetails;
  image_ids: number[];
};

export type GtinConfirmation = { gtin: string; source_kind: GtinSourceKind; source: string };

/** An unfinished new card of the catalog admin (00029); any field may be empty. */
export type CardDraftData = Omit<CardFields, "image_ids"> & { gtin: GtinConfirmation; no_gtin_reason: string };

export type CardDraftItem = {
  id: number;
  version: number;
  name: string;
  category_id: number | null;
  category_kk: string | null;
  category_ru: string | null;
  photo_count: number;
  updated_by: string;
  updated_at: string;
};

export type CardDraft = CardDraftItem & { data: CardDraftData; image_ids: number[]; created_by: string; created_at: string };

export type CardEvent = {
  id: number;
  action: string;
  actor: string;
  comment: string;
  details: { kind?: string; old?: Record<string, unknown>; new?: Record<string, unknown>; request_id?: number; company?: string } | null;
  created_at: string;
};

export type AdminCard = AdminCardItem & {
  description_kk: string;
  description_ru: string;
  attributes: ProductAttribute[];
  characteristics: Record<string, string>;
  details: ProductDetails;
  image_ids: number[];
  no_gtin_reason: string | null;
  gtin_source_kind: GtinSourceKind | null;
  gtin_source: string | null;
  gtin_confirmed_at: string | null;
  blocked_at: string | null;
  block_reason: string | null;
  version: number;
  updated_at: string;
  offer_stats: { total: number; draft: number; published: number; hidden: number; demo: number };
  request_id: number | null;
  /** The company of the request that created the card. */
  request_company: string | null;
  conflict: boolean;
  events: CardEvent[];
  /** Without prices, stock, articles or reasons (K2A.5). */
  suppliers: CardSupplier[];
  /** Change requests not decided yet. */
  change_requests: CardChangeRequest[];
};

export type CardSupplier = { offer_id: number; company_id: number; company_name: string; owner_state: OfferState; public: boolean; updated_at: string };
export type CardChangeRequest = { id: number; status: CatalogRequestStatus; company_name: string; submitted_at: string | null };

export const SYSTEM_ROLE_CODES = ["MP", "SL", "MRX", "GD", "BD", "ACC", "WH", "DR", "SR", "OP", "SV", "LG", "PR", "CA", "AU", "HR", "TS", "CC", "SA"] as const;
export type SystemRoleCode = (typeof SYSTEM_ROLE_CODES)[number];

export type SystemRole = {
  code: SystemRoleCode;
  contour: "marketplace" | "erp" | "platform";
  scope: "platform" | "organization";
  branch_scope: "none" | "all" | "assigned" | "unspecified";
  status: "implemented" | "partial" | "planned";
  via: "platform_role" | "company_direction" | "none";
  assignable: boolean;
  holders: number;
  companies: number;
};

export type AccessMechanism = { key: "owner" | "employee" | PlatformPermission; holders: number };
export type RoleDirectory = { roles: SystemRole[]; mechanisms: AccessMechanism[] };

/** Public brand: only brands with publicly shown cards. */
export type PublicBrand = { id: number; name: string; product_count: number };
export type PublicBrandPage = { items: PublicBrand[]; page: number; page_size: number; total: number; total_pages: number };

/** A published brand in the catalogue's brand block; logo is a version key of the file. */
export type CatalogBrand = PublicBrand & { logo: string | null };

/** The whole public record of a supplier; nothing else is published. */
export type PublicSupplier = {
  id: number;
  /** The registered name. */
  name: string;
  commercial_name: string | null;
  city: string | null;
  region: SupplierRegion | null;
  verified: boolean;
  /** Passed the current verification within the last 30 days. */
  is_new: boolean;
  /** Equals the total of the catalogue filtered by this supplier. */
  product_count: number;
  /** At least one public offer has delivery. */
  delivery: boolean;
};
export type SupplierRegion = { code: string; name_kk: string; name_ru: string };
export const SUPPLIER_SORTS = ["newest", "name", "products"] as const;
export type SupplierSort = (typeof SUPPLIER_SORTS)[number];
/** Totals and the number of suppliers per filter value, whatever is chosen. */
export type SupplierFacets = {
  suppliers: number;
  new: number;
  products: number;
  regions: (SupplierRegion & { count: number })[];
  cities: { city: string; region: string; count: number }[];
  categories: { slug: string; count: number }[];
};
export type PublicSupplierPage = {
  items: PublicSupplier[];
  page: number;
  page_size: number;
  total: number;
  total_pages: number;
  cities: string[];
};

export type ApiErrorBody = { error: { code: string; message: string } };

/** A directory brand offered for a choice (reviewer search, permitted brands). */
export type BrandOption = { id: number; name: string; is_published: boolean };
export type AllowedBrand = BrandOption & { granted_at: string };
/** Brands the company of a verification request may choose. */
export type CompanyBrands = { is_supplier: boolean; items: AllowedBrand[]; added?: BrandOption[] };
