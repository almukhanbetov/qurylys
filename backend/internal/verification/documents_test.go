package verification

import "testing"

// The submission rule for documents by legal form. Now only the registration
// document is required; the form also asks for the head's document
// (docs/registration/company-registration.md, «Документ руководителя»).
func TestRequiredDocuments(t *testing.T) {
	for _, form := range []string{"ip", "too", "", "unknown"} {
		if err := missingDocument(form, map[string]bool{}); err != errDocRequired {
			t.Errorf("%q without documents: %v", form, err)
		}
		if err := missingDocument(form, map[string]bool{"registration": true}); err != nil {
			t.Errorf("%q with the registration document: %v", form, err)
		}
		if err := missingDocument(form, map[string]bool{"authority": true, "other": true}); err != errDocRequired {
			t.Errorf("%q without the registration document: %v", form, err)
		}
	}
}
