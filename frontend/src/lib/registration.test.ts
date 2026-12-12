import { test } from "node:test";
import assert from "node:assert/strict";
import { binChecksum, formatPhone, phoneComplete, requiredDocuments, validateForm, type RegistrationForm } from "./registration.ts";

// Same cases as backend/internal/validate (TestBINChecksum).
test("binChecksum", () => {
  assert.equal(binChecksum("940740000357"), true);
  for (const bad of ["940740000358", "94074000035", "9407400003577", "94074000035a", ""]) assert.equal(binChecksum(bad), false, bad);
  // Remainder 10 on the first pass: the second weights decide.
  let found = 0;
  for (let n = 10000000000; n < 10000002000; n++) {
    const base = String(n).padStart(11, "0");
    let s = 0;
    for (let i = 0; i < 11; i++) s += Number(base[i]) * (i + 1);
    if (s % 11 !== 10) continue;
    for (let d = 0; d <= 9; d++) if (binChecksum(base + d)) found++;
  }
  assert.ok(found > 0);
});

test("formatPhone and phoneComplete", () => {
  assert.equal(formatPhone("87012345678"), "+7 (701) 234-56-78");
  assert.equal(formatPhone("+7 701 234 56 78"), "+7 (701) 234-56-78");
  assert.equal(formatPhone("7012"), "+7 (701) 2");
  assert.equal(formatPhone(""), "");
  assert.equal(phoneComplete("+7 (701) 234-56-78"), true);
  assert.equal(phoneComplete("+7 (701) 234-56"), false);
});

const filled: RegistrationForm = {
  role: "buyer", legalForm: "too", bin: "940740000357", name: "ТОО Тест", oked: "46.73.0", vat: "yes", taxRegime: "x",
  commercialName: "Тест Дүкен", city: "Алматы", region: "", district: "", locality: "", legalAddress: "ул. 1", actualAddress: "ул. 2", fullName: "Иванов Иван", position: "director",
  phone: "+7 (701) 234-56-78", email: "a@b.kz", password: "correct horse battery", consentData: true, consentTerms: true,
};
const pdf = {} as File;

test("validateForm", () => {
  assert.deepEqual(validateForm(filled, { registration: pdf, authority: pdf }, true, null), {});
  assert.deepEqual(validateForm({ ...filled, password: "" }, { registration: pdf, authority: pdf }, false, null), {});
  const e = validateForm({ ...filled, bin: "940740000358", consentTerms: false, commercialName: "" }, { registration: pdf, authority: null }, true, null);
  assert.deepEqual(e, { bin: "checksum", commercialName: "required", consentTerms: "required", authorityDoc: "required" });
  // Spaces only are empty.
  assert.equal(validateForm({ ...filled, commercialName: "   " }, { registration: pdf, authority: pdf }, true, null).commercialName, "required");
  assert.equal(validateForm({ ...filled, bin: "123" }, { registration: pdf, authority: pdf }, true, null).bin, "invalid");
  assert.equal(validateForm({ ...filled, password: "short" }, { registration: pdf, authority: pdf }, true, null).password, "short");
});

test("validateForm: location by КАТО", () => {
  const docs = { registration: pdf, authority: pdf };
  const kato = { ...filled, city: "" };
  // Oblast → district → village: each level required in turn.
  assert.deepEqual(validateForm(kato, docs, false, { district: true, locality: false }), { region: "required", district: "required" });
  assert.deepEqual(validateForm({ ...kato, region: "100000000", district: "103200000" }, docs, false, { district: true, locality: true }),
    { locality: "required" });
  assert.deepEqual(
    validateForm({ ...kato, region: "100000000", district: "103200000", locality: "103230100" }, docs, false, { district: true, locality: true }), {});
  // Almaty: the city is the first choice, its district is optional.
  assert.deepEqual(validateForm({ ...kato, region: "750000000" }, docs, false, { district: false, locality: false }), {});
  // The classifier is not loaded: the city is typed.
  assert.deepEqual(validateForm(kato, docs, false, null), { city: "required" });
});

test("requiredDocuments: the form's rule for ИП and ТОО", () => {
  // Layout of 11.12.2026: both documents for both forms. Change together with
  // verification.requiredDocuments on the server.
  for (const form of ["ip", "too", ""] as const) {
    assert.deepEqual(requiredDocuments(form), ["registration", "authority"]);
  }
});
