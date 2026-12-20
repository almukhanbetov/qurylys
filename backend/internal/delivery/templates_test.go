package delivery

import (
	"strings"
	"testing"
)

func TestLinkTemplates(t *testing.T) {
	const link = "https://qurylys-b2b.kz/account/activate#abc"
	for _, kind := range []string{KindAccountInvite, KindAdminPasswordReset, KindConfirmNewEmail, KindCompanyInvite} {
		subject, text := mailText(Message{Kind: kind, Link: link, Locale: "ru"})
		if !strings.HasPrefix(subject, "QURYLYS B2B: ") {
			t.Errorf("%s: subject %q", kind, subject)
		}
		// The link once in each language, nothing left unformatted.
		if strings.Count(text, link) != 2 || strings.Contains(text, "%!") || strings.Contains(text, "%[") {
			t.Errorf("%s: text %q", kind, text)
		}
		if !strings.Contains(text, "Сәлеметсіз бе!") || !strings.Contains(text, "Здравствуйте!") {
			t.Errorf("%s: not in both languages", kind)
		}
	}
}
