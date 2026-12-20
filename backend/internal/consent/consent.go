// Package consent holds the versions of the consent wording recorded in
// user_consents. The business registration (package companies) and the
// activation of an account created by the super administrator (package auth)
// record the same versions.
package consent

// Versions of the consent wording. Change a version whenever its checkbox
// text or its linked document changes: the approved texts are linked in
// frontend/src/lib/legal.ts (docs/registration/company-registration.md).
// Until they are approved there is no linked text, the version names the
// checkbox wording of 11.12.2026.
const (
	PersonalDataVersion = "2026-12-11"
	TermsVersion        = "2026-12-11"
)
