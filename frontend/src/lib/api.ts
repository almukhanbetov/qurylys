import type {
  Facets,
  AdminCard,
  AdminCardItem,
  CardDraft,
  CardDraftData,
  CardDraftItem,
  AdminCategory,
  AdminCompanyCard,
  AdminCompanyFilter,
  AdminCompanyItem,
  AdminCompanyMembers,
  AdminCreated,
  AdminDashboard,
  AdminInvite,
  AdminPerson,
  AdminScenario,
  AdminSettings,
  AdminUserDetail,
  AdminUserItem,
  AllowedBrand,
  GtinCheck,
  AuditAction,
  AuditEntry,
  AuditFilter,
  Brand,
  BrandInput,
  BrandOption,
  CardFields,
  CardFilter,
  CatalogBrand,
  CatalogRequest,
  CatalogRequestInput,
  CategoryInput,
  CategoryNode,
  CategoryTemplate,
  ClosedPrices,
  Company,
  CompanyBrands,
  CompanyCatalogRequest,
  CompanyDetails,
  CompanyInvitation,
  CompanyMember,
  CompanyRole,
  CompanyVerification,
  Country,
  DeliveryOptions,
  DocumentKind,
  GtinConfirmation,
  GtinSourceKind,
  LegacyBrandText,
  LinkInfo,
  LocationUnit,
  Me,
  ModerationPage,
  ModerationReview,
  MyInvitation,
  Offer,
  OfferCard,
  Paged,
  PlatformPermission,
  ProductDetail,
  ProductPage,
  ProductSort,
  PublicBrand,
  PublicBrandPage,
  PublicSupplier,
  PublicSupplierPage,
  RegistrationConsents,
  RegistrationOptions,
  Review,
  ReviewDecision,
  ReviewPage,
  ReviewStatus,
  RoleDirectory,
  SAReview,
  SAReviewItem,
  SellerOfferInput,
  SellerOfferList,
  SellerOfferView,
  SessionInfo,
  SupplierFacets,
  UserFilter,
} from "@/types/api";

import { supplierQueryString, type SupplierQuery } from "@/lib/suppliers";
import { appendAttrs } from "@/lib/facets";

/** Thrown for any failed API call. status 0 means a network error. */
export class ApiError extends Error {
  constructor(
    public readonly status: number,
    public readonly code: string,
    message: string,
    /** What is wrong in the characteristics of a product. */
    public readonly fields: { code: string; reason: string }[] = [],
  ) {
    super(message);
    this.name = "ApiError";
  }
}

/**
 * Base URL differs between server and browser:
 * - server (SSR) uses API_INTERNAL_URL, read at runtime (http://api:8080/api/v1 in Docker);
 * - browser uses NEXT_PUBLIC_API_BASE_URL, baked in at build time ("/api/v1" behind Nginx).
 */
function baseUrl(): string {
  if (typeof window === "undefined") {
    return process.env.API_INTERNAL_URL || process.env.NEXT_PUBLIC_API_BASE_URL || "http://localhost:8081/api/v1";
  }
  return process.env.NEXT_PUBLIC_API_BASE_URL || "/api/v1";
}

type RequestOptions = {
  signal?: AbortSignal;
  method?: "GET" | "POST" | "PUT" | "PATCH" | "DELETE";
  body?: unknown;
  /** Server-side rendering only: the visitor's session cookie. */
  cookie?: string;
};

async function request<T>(path: string, init: RequestOptions = {}): Promise<T> {
  const { signal, method = "GET", body: payload, cookie } = init;
  const headers: Record<string, string> = { Accept: "application/json" };
  // Required by the API for state-changing requests (CSRF protection).
  if (method !== "GET") headers["X-Qurylys-Csrf"] = "1";
  const form = payload instanceof FormData;
  // The browser sets the multipart boundary itself.
  if (payload !== undefined && !form) headers["Content-Type"] = "application/json";
  if (cookie) headers.Cookie = cookie;
  let res: Response;
  try {
    res = await fetch(baseUrl() + path, {
      method,
      headers,
      body: payload === undefined ? undefined : form ? payload : JSON.stringify(payload),
      // Needed in development, where the API runs on another port.
      credentials: "include",
      cache: "no-store",
      signal,
    });
  } catch (err) {
    if (err instanceof DOMException && err.name === "AbortError") throw err;
    throw new ApiError(0, "network_error", err instanceof Error ? err.message : "Network error");
  }

  if (res.status === 204) return undefined as T;
  const body: unknown = await res.json().catch(() => null);
  if (!res.ok) {
    const e = (body as { error?: { code?: string; message?: string; fields?: { code: string; reason: string }[] } } | null)?.error;
    throw new ApiError(res.status, e?.code ?? (res.status === 413 ? "file_too_large" : "http_error"), e?.message ?? res.statusText, e?.fields);
  }
  return (body as { data: T }).data;
}

export type ProductQuery = {
  q?: string;
  category?: string;
  brand?: number;
  /** Cards with a public offer of this supplier, at its own prices. */
  supplier?: number;
  /** Barcode, 8, 12, 13 or 14 digits. */
  gtin?: string;
  /** Limits of the shown price "from", in tiyn; real offers only. */
  priceMin?: number;
  priceMax?: number;
  inStock?: boolean;
  sort?: ProductSort;
  page?: number;
  pageSize?: number;
  /** Characteristic filters as sent: f.<code>, b.<code>, min.<code>, max.<code> (lib/facets.ts); only with a category. */
  attrs?: Record<string, string>;
};

export function productQueryString(q: ProductQuery): string {
  const p = new URLSearchParams();
  if (q.q) p.set("q", q.q);
  if (q.category) p.set("category", q.category);
  if (q.brand) p.set("brand", String(q.brand));
  if (q.supplier) p.set("supplier", String(q.supplier));
  if (q.gtin) p.set("gtin", q.gtin);
  if (q.priceMin) p.set("price_min", String(q.priceMin));
  if (q.priceMax) p.set("price_max", String(q.priceMax));
  if (q.inStock) p.set("in_stock", "true");
  if (q.sort) p.set("sort", q.sort);
  if (q.page && q.page > 1) p.set("page", String(q.page));
  if (q.pageSize) p.set("page_size", String(q.pageSize));
  if (q.category) appendAttrs(p, q.attrs);
  const s = p.toString();
  return s ? `?${s}` : "";
}

export const api = {
  categoryTree: (signal?: AbortSignal) => request<CategoryNode[]>("/categories/tree", { signal }),
  /** null: the category has no characteristics template yet. */
  categoryTemplate: (id: number, signal?: AbortSignal) => request<CategoryTemplate | null>(`/categories/${id}/template`, { signal }),
  countries: (signal?: AbortSignal) => request<Country[]>("/countries", { signal }),
  /** The characteristic filters of a category for the same query; none without a template. */
  facets: (q: ProductQuery & { category: string }, signal?: AbortSignal) => {
    // The same query as the products; the category goes in the path.
    const p = new URLSearchParams(productQueryString({ ...q, sort: undefined, page: undefined, pageSize: undefined }));
    p.delete("category");
    const s = p.toString();
    return request<Facets>(`/categories/${encodeURIComponent(q.category)}/facets${s ? `?${s}` : ""}`, { signal });
  },
  products: (q: ProductQuery, signal?: AbortSignal) =>
    request<ProductPage>("/products" + productQueryString(q), { signal }),
  product: (id: number) => request<ProductDetail>(`/products/${id}`),
  offers: (productId: number, signal?: AbortSignal) =>
    request<Offer[]>(`/products/${productId}/offers`, { signal }),
  brands: (q: string, page: number, signal?: AbortSignal) =>
    request<PublicBrandPage>(`/brands?${new URLSearchParams({ q, page: String(page) })}`, { signal }),
  catalogBrands: (signal?: AbortSignal) => request<CatalogBrand[]>("/catalog/brands", { signal }),
  brandLogoUrl: (id: number, logo: string) => `${baseUrl()}/brands/${id}/logo?v=${logo}`,
  brand: (id: number, signal?: AbortSignal) => request<PublicBrand>(`/brands/${id}`, { signal }),
  suppliers: (q: SupplierQuery, signal?: AbortSignal) =>
    request<PublicSupplierPage>("/suppliers" + supplierQueryString(q), { signal }),
  supplierFacets: (signal?: AbortSignal) => request<SupplierFacets>("/suppliers/filters", { signal }),
  supplier: (id: number, signal?: AbortSignal) => request<PublicSupplier>(`/suppliers/${id}`, { signal }),
};

/**
 * Wholesale prices (N1): browser only, after the page has loaded, so they never
 * reach HTML, SSR data, metadata or a shared cache. The server checks the
 * selected verified buyer company on every request.
 */
export const pricesApi = {
  /** The visitor's own session (cookie sent by the browser); 401 for a guest. */
  me: (signal?: AbortSignal) => request<Me>("/me", { signal }),
  company: (companyId: number, productId: number, signal?: AbortSignal) =>
    request<ClosedPrices>(`/companies/${companyId}/prices?product_id=${productId}`, { signal }),
};

const post = <T = void>(path: string, body?: unknown) => request<T>(path, { method: "POST", body });
type Challenge = { challenge: string };

export const authApi = {
  options: (signal?: AbortSignal) => request<DeliveryOptions>("/auth/options", { signal }),
  register: (b: { full_name: string; contact: string; password: string }) => post<Challenge>("/auth/register", b),
  confirmRegistration: (b: Challenge & { code: string }) => post("/auth/register/confirm", b),
  /**
   * role_code is optional; without it sign-in works as before. The SA code
   * opens no session: the answer is a challenge for confirmLogin.
   */
  login: (b: { contact: string; password: string; role_code?: string }) => post<Challenge | undefined>("/auth/login", b),
  confirmLogin: (b: Challenge & { code: string }) => post("/auth/login/confirm", b),
  logout: () => post("/auth/logout"),
  forgot: (contact: string) => post<Challenge>("/auth/password/forgot", { contact }),
  reset: (b: Challenge & { code: string; password: string }) => post("/auth/password/reset", b),
};

export const accountApi = {
  me: (cookie: string, signal?: AbortSignal) => request<Me>("/me", { cookie, signal }),
  updateProfile: (full_name: string) => request<void>("/me", { method: "PATCH", body: { full_name } }),
  changePassword: (current_password: string, password: string) => post("/me/password", { current_password, password }),
  startContact: (contact: string, current_password: string) =>
    post<Challenge>("/me/contacts", { contact, current_password }),
  confirmContact: (b: Challenge & { code: string }) => post("/me/contacts/confirm", b),
  sessions: (signal?: AbortSignal) => request<SessionInfo[]>("/me/sessions", { signal }),
  endSession: (id: number) => request<void>(`/me/sessions/${id}`, { method: "DELETE" }),
  endOtherSessions: () => post("/me/sessions/revoke-others"),
  setActiveCompany: (company_id: number) =>
    request<void>("/me/active-company", { method: "PUT", body: { company_id } }),
  invitations: (signal?: AbortSignal) => request<MyInvitation[]>("/me/invitations", { signal }),
  /** consents: for an owner invitation from the SA (needs_consents). */
  answerInvitation: (id: number, accept: boolean, consents?: RegistrationConsents) =>
    post(`/me/invitations/${id}/${accept ? "accept" : "decline"}`, consents ? { consents } : undefined),
};

export const companyApi = {
  /** With consents: the business registration (stricter rules, consents recorded). */
  create: (d: CompanyDetails, consents?: RegistrationConsents) => post<{ id: number }>("/companies", consents ? { ...d, consents } : d),
  get: (id: number, signal?: AbortSignal) => request<Company>(`/companies/${id}`, { signal }),
  update: (id: number, body: CompanyDetails) => request<void>(`/companies/${id}`, { method: "PUT", body }),
  members: (id: number, signal?: AbortSignal) => request<CompanyMember[]>(`/companies/${id}/members`, { signal }),
  setRole: (id: number, userId: number, role: CompanyRole) =>
    request<void>(`/companies/${id}/members/${userId}`, { method: "PATCH", body: { role } }),
  removeMember: (id: number, userId: number) =>
    request<void>(`/companies/${id}/members/${userId}`, { method: "DELETE" }),
  invitations: (id: number, signal?: AbortSignal) =>
    request<CompanyInvitation[]>(`/companies/${id}/invitations`, { signal }),
  invite: (id: number, contact: string) => post(`/companies/${id}/invitations`, { contact }),
  cancelInvitation: (id: number, invitationId: number) =>
    request<void>(`/companies/${id}/invitations/${invitationId}`, { method: "DELETE" }),
};

export const locationsApi = {
  /** Regions and cities of republican significance, or the units below `parent`. */
  children: (parent: string, signal?: AbortSignal) =>
    request<LocationUnit[]>(parent ? `/locations?parent=${encodeURIComponent(parent)}` : "/locations", { signal }),
  /** Settlements below a district or city administration. */
  settlements: (under: string, signal?: AbortSignal) =>
    request<LocationUnit[]>(`/locations?settlements=${encodeURIComponent(under)}`, { signal }),
};

export const registrationApi = {
  options: (signal?: AbortSignal) => request<RegistrationOptions>("/registration/options", { signal }),
  /** Validates the form before the account exists; 204 or a field error. */
  check: (d: CompanyDetails, consents: RegistrationConsents) => post<void>("/registration/check", { ...d, consents }),
};

export const verificationApi = {
  get: (companyId: number, signal?: AbortSignal) =>
    request<CompanyVerification>(`/companies/${companyId}/verification`, { signal }),
  create: (companyId: number) => post(`/companies/${companyId}/verification`),
  submit: (companyId: number) => post(`/companies/${companyId}/verification/submit`),
  upload: (companyId: number, kind: DocumentKind, file: File) => {
    const form = new FormData();
    form.append("file", file);
    return post(`/companies/${companyId}/verification/documents?kind=${kind}`, form);
  },
  removeDocument: (companyId: number, id: number) =>
    request<void>(`/companies/${companyId}/verification/documents/${id}`, { method: "DELETE" }),
  /** Needs the session cookie; not a public link. */
  documentUrl: (companyId: number, id: number) => `${baseUrl()}/companies/${companyId}/verification/documents/${id}`,
};

export const mrxApi = {
  list: (status: ReviewStatus | "", page: number, signal?: AbortSignal) =>
    request<ReviewPage>(`/mrx/requests?status=${status}&page=${page}`, { signal }),
  get: (id: number, signal?: AbortSignal) => request<Review>(`/mrx/requests/${id}`, { signal }),
  decide: (id: number, submission_no: number, decision: ReviewDecision, comment: string) =>
    post(`/mrx/requests/${id}/decision`, { submission_no, decision, comment }),
  documentUrl: (id: number, documentId: number) => `${baseUrl()}/mrx/requests/${id}/documents/${documentId}`,
  brands: (id: number, signal?: AbortSignal) => request<CompanyBrands>(`/mrx/requests/${id}/brands`, { signal }),
  allowBrands: (id: number, brand_ids: number[]) => post<CompanyBrands>(`/mrx/requests/${id}/brands`, { brand_ids }),
  searchBrands: (q: string, signal?: AbortSignal) =>
    request<BrandOption[]>(`/mrx/brands?q=${encodeURIComponent(q)}`, { signal }),
};

export const catalogRequestApi = {
  list: (companyId: number, signal?: AbortSignal) =>
    request<CatalogRequest[]>(`/companies/${companyId}/catalog-requests`, { signal }),
  get: (companyId: number, id: number, signal?: AbortSignal) =>
    request<CompanyCatalogRequest>(`/companies/${companyId}/catalog-requests/${id}`, { signal }),
  create: (companyId: number, f: CatalogRequestInput) =>
    post<{ id: number }>(`/companies/${companyId}/catalog-requests`, f),
  update: (companyId: number, id: number, body: CatalogRequestInput) =>
    request<void>(`/companies/${companyId}/catalog-requests/${id}`, { method: "PUT", body }),
  submit: (companyId: number, id: number) => post(`/companies/${companyId}/catalog-requests/${id}/submit`),
  /** Brands the company may choose in a request. */
  brands: (companyId: number, signal?: AbortSignal) => request<AllowedBrand[]>(`/companies/${companyId}/brands`, { signal }),
  /** Starts a change request of an existing card (K2A). */
  change: (companyId: number, productId: number) =>
    post<{ id: number }>(`/companies/${companyId}/catalog-requests`, { target_product_id: productId }),
  /** Where the GTIN already is: a card, or the company's own unfinished request. */
  gtinCheck: (companyId: number, gtin: string, signal?: AbortSignal) =>
    request<GtinCheck>(`/companies/${companyId}/gtin-check?gtin=${encodeURIComponent(gtin)}`, { signal }),
};

export const moderationApi = {
  list: (status: ReviewStatus | "", page: number, signal?: AbortSignal) =>
    request<ModerationPage>(`/catalog/moderation/requests?status=${status}&page=${page}`, { signal }),
  get: (id: number, signal?: AbortSignal) => request<ModerationReview>(`/catalog/moderation/requests/${id}`, { signal }),
  confirmGtin: (id: number, b: { submission_no: number; source_kind: GtinSourceKind; source: string }) =>
    post(`/catalog/moderation/requests/${id}/gtin`, b),
  confirmNoGtin: (id: number, submission_no: number) => post(`/catalog/moderation/requests/${id}/no-gtin`, { submission_no }),
  decide: (id: number, b: { submission_no: number; decision: ReviewDecision; comment: string }) =>
    post(`/catalog/moderation/requests/${id}/decision`, b),
};

export const sellerOfferApi = {
  cards: (companyId: number, q: string, signal?: AbortSignal) =>
    request<OfferCard[]>(`/companies/${companyId}/offer-cards?q=${encodeURIComponent(q)}`, { signal }),
  list: (companyId: number, signal?: AbortSignal) => request<SellerOfferList>(`/companies/${companyId}/offers`, { signal }),
  get: (companyId: number, id: number, signal?: AbortSignal) =>
    request<SellerOfferView>(`/companies/${companyId}/offers/${id}`, { signal }),
  create: (companyId: number, productId: number, f: SellerOfferInput) =>
    post<{ id: number }>(`/companies/${companyId}/offers`, { product_id: productId, ...f }),
  update: (companyId: number, id: number, version: number, f: SellerOfferInput) =>
    request<void>(`/companies/${companyId}/offers/${id}`, { method: "PUT", body: { version, ...f } }),
  publish: (companyId: number, id: number, version: number) =>
    post(`/companies/${companyId}/offers/${id}/publish`, { version }),
  hide: (companyId: number, id: number, version: number) => post(`/companies/${companyId}/offers/${id}/hide`, { version }),
};

function query(params: Record<string, string | number | null | undefined>): string {
  const q = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) if (v !== "" && v !== null && v !== undefined) q.set(k, String(v));
  return q.toString();
}

export const adminApi = {
  dashboard: (signal?: AbortSignal) => request<AdminDashboard>("/admin/dashboard", { signal }),
  users: (f: UserFilter, signal?: AbortSignal) => request<Paged<AdminUserItem>>(`/admin/users?${query(f)}`, { signal }),
  user: (id: number, signal?: AbortSignal) => request<AdminUserDetail>(`/admin/users/${id}`, { signal }),
  setMrx: (id: number, enabled: boolean) =>
    request<void>(`/admin/users/${id}/mrx`, { method: "PUT", body: { enabled } }),
  setSA: (id: number, enabled: boolean) =>
    request<void>(`/admin/users/${id}/sa`, { method: "PUT", body: { enabled } }),
  revokeSessions: (id: number) => request<{ sessions: number }>(`/admin/users/${id}/sessions/revoke`, { method: "POST" }),
  setBlocked: (id: number, blocked: boolean) =>
    request<void>(`/admin/users/${id}/status`, { method: "PUT", body: { blocked } }),
  setCompanySuspended: (id: number, suspended: boolean) =>
    request<void>(`/admin/companies/${id}/status`, { method: "PUT", body: { suspended } }),
  setPermission: (id: number, permission: PlatformPermission, enabled: boolean) =>
    request<void>(`/admin/users/${id}/permissions/${permission}`, { method: "PUT", body: { enabled } }),
  companies: (f: AdminCompanyFilter, signal?: AbortSignal) =>
    request<Paged<AdminCompanyItem>>(`/admin/companies?${query(f)}`, { signal }),
  company: (id: number, signal?: AbortSignal) => request<AdminCompanyCard>(`/admin/companies/${id}`, { signal }),
  audit: (f: AuditFilter, signal?: AbortSignal) => request<Paged<AuditEntry>>(`/admin/audit?${query(f)}`, { signal }),
  auditActions: (signal?: AbortSignal) => request<AuditAction[]>("/admin/audit/actions", { signal }),
  settings: (signal?: AbortSignal) => request<AdminSettings>("/admin/settings", { signal }),
  companyMembers: (id: number, signal?: AbortSignal) =>
    request<AdminCompanyMembers>(`/admin/companies/${id}/members`, { signal }),
  roles: (signal?: AbortSignal) => request<RoleDirectory>("/admin/roles", { signal }),

  // Logical deletion and restore (migration 00021).
  deleteUser: (id: number, reason: string) => post(`/admin/users/${id}/delete`, { reason }),
  restoreUser: (id: number) => post(`/admin/users/${id}/restore`),
  deleteCompany: (id: number, reason: string) => post(`/admin/companies/${id}/delete`, { reason }),
  restoreCompany: (id: number) => post(`/admin/companies/${id}/restore`),

  // People and companies created by the SA (migration 00022).
  createUser: (b: AdminPerson & { scenario: AdminScenario; company_id?: number; role?: CompanyRole; company?: CompanyDetails }) =>
    post<AdminCreated>("/admin/users", b),
  createCompany: (company: CompanyDetails, owner: AdminPerson) => post<AdminCreated>("/admin/companies", { company, owner }),
  companyDetails: (id: number, signal?: AbortSignal) => request<Company>(`/admin/companies/${id}/details`, { signal }),
  updateCompany: (id: number, d: CompanyDetails) => request<void>(`/admin/companies/${id}`, { method: "PUT", body: d }),
  addMember: (id: number, b: AdminPerson & { role: CompanyRole }) => post<AdminCreated>(`/admin/companies/${id}/members`, b),
  setMemberRole: (id: number, userId: number, role: CompanyRole) =>
    request<void>(`/admin/companies/${id}/members/${userId}`, { method: "PATCH", body: { role } }),
  removeMember: (id: number, userId: number) => request<void>(`/admin/companies/${id}/members/${userId}`, { method: "DELETE" }),
  cancelInvitation: (id: number, invitationId: number) =>
    request<void>(`/admin/companies/${id}/invitations/${invitationId}`, { method: "DELETE" }),
  updateUser: (id: number, b: { full_name?: string; remove_phone?: boolean }) =>
    request<void>(`/admin/users/${id}`, { method: "PATCH", body: b }),
  changeEmail: (id: number, email: string) => post<{ sent: boolean }>(`/admin/users/${id}/email`, { email }),
  resetPassword: (id: number) => post<{ sent: boolean }>(`/admin/users/${id}/password-reset`),
  invites: (company: number, signal?: AbortSignal) =>
    request<AdminInvite[]>(`/admin/invites${company ? `?company=${company}` : ""}`, { signal }),
  resendInvite: (id: number) => post<{ sent: boolean }>(`/admin/invites/${id}/resend`),
  cancelInvite: (id: number) => post(`/admin/invites/${id}/cancel`),
};

/**
 * Links from the SA's emails (activation, password reset, email change). The
 * token comes from the URL fragment and is sent only in the body.
 */
export const linksApi = {
  inspect: (token: string) => post<LinkInfo>("/auth/links/inspect", { token }),
  use: (b: { token: string; password?: string; consents?: RegistrationConsents }) => post("/auth/links/use", b),
};

/** SA view of company verification: read-only, decisions stay with MRX (decision SA14). */
export const saVerificationApi = {
  list: (f: { status: ReviewStatus | ""; q: string; page: number }, signal?: AbortSignal) =>
    request<Paged<SAReviewItem>>(`/admin/verification?${query(f)}`, { signal }),
  get: (id: number, signal?: AbortSignal) => request<SAReview>(`/admin/verification/${id}`, { signal }),
  /** Needs the session cookie; every opening is written to the journal. */
  documentUrl: (id: number, documentId: number) => `${baseUrl()}/admin/verification/${id}/documents/${documentId}`,
};

export const categoryAdminApi = {
  list: (signal?: AbortSignal) => request<AdminCategory[]>("/admin/categories", { signal }),
  create: (b: CategoryInput) => request<{ id: number }>("/admin/categories", { method: "POST", body: b }),
  update: (id: number, version: number, b: CategoryInput) =>
    request<void>(`/admin/categories/${id}`, { method: "PUT", body: { ...b, version } }),
  remove: (id: number, version: number) => request<void>(`/admin/categories/${id}`, { method: "DELETE", body: { version } }),
};

export const brandApi = {
  list: (q: string, page: number, signal?: AbortSignal) => request<Paged<Brand>>(`/admin/brands?${query({ q, page })}`, { signal }),
  unlinked: (q: string, signal?: AbortSignal) => request<LegacyBrandText[]>(`/admin/brands/unlinked?${query({ q })}`, { signal }),
  get: (id: number, signal?: AbortSignal) => request<Brand>(`/admin/brands/${id}`, { signal }),
  create: (b: Partial<BrandInput> & { name: string }) => request<{ id: number }>("/admin/brands", { method: "POST", body: b }),
  update: (id: number, version: number, b: Partial<BrandInput>) =>
    request<{ version: number }>(`/admin/brands/${id}`, { method: "PUT", body: { ...b, version } }),
  uploadLogo: (id: number, version: number, file: File) => {
    const form = new FormData();
    form.append("file", file);
    return request<{ version: number }>(`/admin/brands/${id}/logo?version=${version}`, { method: "POST", body: form });
  },
  removeLogo: (id: number, version: number) =>
    request<{ version: number }>(`/admin/brands/${id}/logo`, { method: "DELETE", body: { version } }),
  /** Needs the session cookie; the hash makes a replaced logo load anew. */
  logoUrl: (id: number, sha256: string) => `${baseUrl()}/admin/brands/${id}/logo?v=${sha256.slice(0, 16)}`,
  remove: (id: number, version: number) => request<void>(`/admin/brands/${id}`, { method: "DELETE", body: { version } }),
  link: (id: number, text: string) => request<{ linked: number }>(`/admin/brands/${id}/link`, { method: "POST", body: { text } }),
};

export const imageApi = {
  upload: (file: File) => {
    const body = new FormData();
    body.append("file", file);
    return request<{ id: number; width: number; height: number }>("/product-images", { method: "POST", body });
  },
  /** The browser's address also when a page is rendered on the server. */
  url: (id: number, size?: "thumb") => `${process.env.NEXT_PUBLIC_API_BASE_URL || "/api/v1"}/product-images/${id}${size ? `?size=${size}` : ""}`,
};

export const cardApi = {
  list: (f: CardFilter, signal?: AbortSignal) => request<Paged<AdminCardItem>>(`/admin/products?${query(f)}`, { signal }),
  get: (id: number, signal?: AbortSignal) => request<AdminCard>(`/admin/products/${id}`, { signal }),
  create: (f: CardFields, gtin: GtinConfirmation | { no_gtin_reason: string }) =>
    request<{ id: number }>("/admin/products", { method: "POST", body: "no_gtin_reason" in gtin ? { ...f, ...gtin } : { ...f, gtin } }),
  update: (id: number, version: number, f: CardFields, reason: string) =>
    request<void>(`/admin/products/${id}`, { method: "PUT", body: { ...f, version, reason } }),
  confirmGtin: (id: number, version: number, g: GtinConfirmation, reason: string) =>
    post(`/admin/products/${id}/gtin`, { ...g, version, reason }),
  block: (id: number, version: number, reason: string) => post(`/admin/products/${id}/block`, { version, reason }),
  unblock: (id: number, version: number, reason: string) => post(`/admin/products/${id}/unblock`, { version, reason }),
};

/** Drafts of new cards, kept for holders of catalog.moderate only (00029). */
export const draftApi = {
  list: (signal?: AbortSignal) => request<{ items: CardDraftItem[] }>("/admin/product-drafts", { signal }),
  get: (id: number, signal?: AbortSignal) => request<CardDraft>(`/admin/product-drafts/${id}`, { signal }),
  create: (data: CardDraftData, image_ids: number[]) =>
    request<{ id: number; version: number }>("/admin/product-drafts", { method: "POST", body: { data, image_ids } }),
  update: (id: number, version: number, data: CardDraftData, image_ids: number[]) =>
    request<{ id: number; version: number }>(`/admin/product-drafts/${id}`, { method: "PUT", body: { version, data, image_ids } }),
  remove: (id: number, version: number) => request<void>(`/admin/product-drafts/${id}`, { method: "DELETE", body: { version } }),
  publish: (id: number, version: number) => request<{ id: number }>(`/admin/product-drafts/${id}/publish`, { method: "POST", body: { version } }),
};
