import type { CompanyDetails } from "@/types/api";

// Client-side checks of the business registration form. The server repeats
// every rule (backend/internal/companies, validate.BINChecksum); these only
// show errors next to the fields before anything is sent.

/** БИН/ИИН control digit: weights 1..11, then 3..11, 1, 2 when the remainder is 10. */
export function binChecksum(v: string): boolean {
  if (!/^[0-9]{12}$/.test(v)) return false;
  const sum = (first: number) => {
    let s = 0;
    for (let i = 0; i < 11; i++) s += Number(v[i]) * (((first + i - 1) % 11) + 1);
    return s % 11;
  };
  let c = sum(1);
  if (c === 10) c = sum(3);
  return c !== 10 && c === Number(v[11]);
}

/** Kazakhstan mobile number as typed: "+7 (701) 234-56-78". Accepts 8…, 7…, +7…. */
export function formatPhone(raw: string): string {
  const t = raw.trim();
  let d = t.replace(/\D/g, "");
  // The country code: after "+", a trunk "8", or a full 11-digit number. "701…" is already local.
  if (t.startsWith("+") || d.startsWith("8") || (d.length === 11 && d.startsWith("7"))) d = d.slice(1);
  d = d.slice(0, 10);
  if (d === "") return t.startsWith("+") ? "+7 " : "";
  let out = "+7 (" + d.slice(0, 3);
  if (d.length >= 3) out += ")";
  if (d.length > 3) out += " " + d.slice(3, 6);
  if (d.length > 6) out += "-" + d.slice(6, 8);
  if (d.length > 8) out += "-" + d.slice(8, 10);
  return out;
}

export function phoneComplete(v: string): boolean {
  return /^\+7[0-9]{10}$/.test(v.replace(/[\s()-]/g, ""));
}

export const LEGAL_FORMS = ["ip", "too"] as const;
export type LegalForm = (typeof LEGAL_FORMS)[number];
export const CONTACT_POSITIONS = ["director", "deputy_director", "founder", "chief_accountant", "procurement_manager", "sales_manager", "other"] as const;
export type ContactPosition = (typeof CONTACT_POSITIONS)[number];
export const DOCUMENT_MAX_BYTES = 10 * 1024 * 1024;
export const DOCUMENT_TYPES = ["application/pdf", "image/jpeg", "image/png"] as const;
/** Per submission, as the server counts (verification.maxDocuments). */
export const MAX_DOCUMENTS = 10;

export type RegistrationForm = {
  role: "buyer" | "supplier";
  legalForm: LegalForm | "";
  bin: string;
  name: string;
  oked: string;
  vat: "yes" | "no" | "";
  taxRegime: string;
  commercialName: string;
  /** Typed city: only while the КАТО classifier is not loaded. */
  city: string;
  /** КАТО codes; a change of one clears the fields below it. */
  region: string;
  district: string;
  locality: string;
  legalAddress: string;
  actualAddress: string;
  fullName: string;
  position: ContactPosition | "";
  phone: string;
  email: string;
  password: string;
  consentData: boolean;
  consentTerms: boolean;
};

export type FieldKey = keyof RegistrationForm | "registrationDoc" | "authorityDoc" | "otherDocs";

/**
 * What the location fields require for the current choice; null while the
 * classifier is not loaded, then the city is typed as before. The district is
 * optional in a city of republican significance (the city is the first
 * choice); a settlement is required when the district has settlements.
 */
export type LocationRules = { district: boolean; locality: boolean } | null;

/** Error keys per field; the page translates them. `needPassword` for a guest. */
export type FormErrors = Partial<Record<FieldKey, "required" | "invalid" | "checksum" | "short">>;

const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

/**
 * Documents the form requires for a legal form (ИП / ТОО). The server has its
 * own list — verification.requiredDocuments — and both change together; see
 * docs/registration/company-registration.md, «Документ руководителя».
 * Now: both documents for ИП and ТОО (layout of 11.12.2026); the server
 * requires only the registration document.
 */
const REQUIRED_DOCUMENTS: Record<LegalForm | "", ("registration" | "authority")[]> = {
  ip: ["registration", "authority"],
  too: ["registration", "authority"],
  "": ["registration", "authority"], // form not chosen yet
};

export function requiredDocuments(legalForm: LegalForm | ""): ("registration" | "authority")[] {
  return REQUIRED_DOCUMENTS[legalForm];
}

export function validateForm(
  f: RegistrationForm,
  files: { registration: File | null; authority: File | null },
  needPassword: boolean,
  location: LocationRules,
): FormErrors {
  const e = validateCompany(f, location);
  if (needPassword) {
    if (f.password === "") e.password = "required";
    else if (f.password.length < 10) e.password = "short";
  }
  const need = requiredDocuments(f.legalForm);
  if (need.includes("registration") && !files.registration) e.registrationDoc = "required";
  if (need.includes("authority") && !files.authority) e.authorityDoc = "required";
  if (!f.consentData) e.consentData = "required";
  if (!f.consentTerms) e.consentTerms = "required";
  return e;
}

/** The company part of the form: requisites, location and contact person (also the SA's forms). */
export function validateCompany(f: RegistrationForm, location: LocationRules): FormErrors {
  const e: FormErrors = {};
  for (const k of requiredFields(location)) if (String(f[k]).trim() === "") e[k] = "required";
  if (!e.bin && !/^[0-9]{12}$/.test(f.bin)) e.bin = "invalid";
  else if (!e.bin && !binChecksum(f.bin)) e.bin = "checksum";
  if (!e.phone && !phoneComplete(f.phone)) e.phone = "invalid";
  if (!e.email && !EMAIL.test(f.email.trim())) e.email = "invalid";
  return e;
}

export function isEmail(v: string): boolean {
  return EMAIL.test(v.trim());
}

/** The request body of the company part; by КАТО the server writes the city from the classifier. */
export function companyDetails(f: RegistrationForm, location: LocationRules): CompanyDetails {
  return {
    name: f.name, bin: f.bin, legal_address: f.legalAddress, actual_address: f.actualAddress,
    ...(location === null
      ? { city: f.city }
      : { city: "", location: { region: f.region, district: f.district, locality: f.locality } }),
    work_phone: f.phone, representative_name: f.fullName, is_buyer: f.role === "buyer", is_supplier: f.role === "supplier",
    legal_form: f.legalForm || null, oked: f.oked || null, vat_payer: f.vat === "" ? null : f.vat === "yes",
    tax_regime: f.taxRegime || null, commercial_name: f.commercialName, contact_position: f.position || null, contact_email: f.email,
  };
}

export function emptyForm(role: RegistrationForm["role"]): RegistrationForm {
  return {
    role, legalForm: "too", bin: "", name: "", oked: "", vat: "", taxRegime: "", commercialName: "", city: "", region: "", district: "", locality: "",
    legalAddress: "", actualAddress: "", fullName: "", position: "", phone: "", email: "", password: "", consentData: false, consentTerms: false,
  };
}

/** The form of a stored company (the SA edits it). A supplier keeps the supplier choice. */
export function formFromCompany(c: CompanyDetails): RegistrationForm {
  const position = (CONTACT_POSITIONS as readonly string[]).includes(c.contact_position ?? "") ? (c.contact_position as ContactPosition) : "";
  return {
    ...emptyForm(c.is_supplier ? "supplier" : "buyer"),
    legalForm: c.legal_form === "ip" || c.legal_form === "too" ? c.legal_form : "",
    bin: c.bin, name: c.name, oked: c.oked ?? "", vat: c.vat_payer == null ? "" : c.vat_payer ? "yes" : "no",
    taxRegime: c.tax_regime ?? "", commercialName: c.commercial_name ?? "", city: c.city,
    region: c.location?.region ?? "", district: c.location?.district ?? "", locality: c.location?.locality ?? "",
    legalAddress: c.legal_address, actualAddress: c.actual_address, fullName: c.representative_name, position,
    phone: formatPhone(c.work_phone), email: c.contact_email ?? "",
  };
}

/** Fields that must not be empty, in the order of the form. */
export function requiredFields(location: LocationRules): (keyof RegistrationForm)[] {
  const place: (keyof RegistrationForm)[] = location === null
    ? ["city"]
    : ["region", ...(location.district ? ["district" as const] : []), ...(location.locality ? ["locality" as const] : [])];
  return ["legalForm", "bin", "name", "oked", "vat", "taxRegime", "commercialName", "legalAddress", "actualAddress", ...place, "fullName", "position", "phone", "email"];
}

/** null when the file can be sent; otherwise the reason. */
export function fileProblem(file: File): "type" | "size" | null {
  if (!(DOCUMENT_TYPES as readonly string[]).includes(file.type)) return "type";
  if (file.size > DOCUMENT_MAX_BYTES) return "size";
  return null;
}

/** Server field (invalid_<field>) → form field, for errors shown next to inputs. */
export const SERVER_FIELDS: Record<string, FieldKey> = {
  legal_form: "legalForm", bin: "bin", name: "name", oked: "oked", vat_payer: "vat", tax_regime: "taxRegime",
  commercial_name: "commercialName", city: "city", location_region: "region", location_district: "district", location_locality: "locality", legal_address: "legalAddress", actual_address: "actualAddress",
  representative_name: "fullName", contact_position: "position", work_phone: "phone", contact_email: "email",
  consent_personal_data: "consentData", consent_terms: "consentTerms", full_name: "fullName", contact: "email", password: "password",
};
