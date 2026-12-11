package validate

import (
	"fmt"
	"testing"
)

func TestContact(t *testing.T) {
	ok := map[string][2]string{
		" User@Example.KZ ":  {Email, "user@example.kz"},
		"+7 (701) 123-45-67": {Phone, "+77011234567"},
		"87011234567":        {Phone, "+77011234567"},
		"77011234567":        {Phone, "+77011234567"},
	}
	for in, want := range ok {
		k, v, err := Contact(in)
		if err != nil || k != want[0] || v != want[1] {
			t.Errorf("%q: got %q %q %v", in, k, v, err)
		}
	}
	for _, in := range []string{"", "abc", "a@b", "A <a@b.kz>", "a@b.kz\n", "a\x00@b.kz", "+1 202 555 0100", "123", "а@б.кз"} {
		if _, v, err := Contact(in); err == nil && in != "a@b.kz\n" {
			t.Errorf("%q: accepted as %q", in, v)
		}
	}
}

func TestTextAndBIN(t *testing.T) {
	for _, in := range []string{"", "   ", "a\x00b", "a\nb", "абвгд"} {
		if _, err := Text("f", in, 4); err == nil {
			t.Errorf("Text %q accepted", in)
		}
	}
	if v, err := Text("f", " Қала ", 4); err != nil || v != "Қала" {
		t.Errorf("Text: %q %v", v, err)
	}
	for _, in := range []string{"12345678901", "1234567890123", "12345678901a", "١٢٣٤٥٦٧٨٩٠١٢"} {
		if _, err := BIN(in); err == nil {
			t.Errorf("BIN %q accepted", in)
		}
	}
}

// withControl appends the control digit to 11 digits, or returns "" when the
// number cannot be issued.
func withControl(base string) string {
	for d := byte('0'); d <= '9'; d++ {
		if BINChecksum(base + string(d)) {
			return base + string(d)
		}
	}
	return ""
}

func TestBINChecksum(t *testing.T) {
	// Worked example: 9.40.74.0.000.35 → 1·9+2·4+3·0+4·7+5·4+6·0+7·0+8·0+9·0+10·3+11·5 = 150, 150 mod 11 = 7.
	if !BINChecksum("940740000357") {
		t.Fatal("940740000357 must be valid")
	}
	for _, bad := range []string{"940740000358", "94074000035", "9407400003577", "94074000035a", ""} {
		if BINChecksum(bad) {
			t.Errorf("%q must be invalid", bad)
		}
	}
	// The second pass: remainder 10 with weights 1..11.
	found := 0
	for n := 10000000000; n < 10000002000; n++ {
		base := fmt.Sprintf("%011d", n)
		s := 0
		for i := 0; i < 11; i++ {
			s += int(base[i]-'0') * (i + 1)
		}
		if s%11 != 10 {
			continue
		}
		if v := withControl(base); v != "" {
			found++
			if _, err := CheckedBIN(v); err != nil {
				t.Fatalf("%s: %v", v, err)
			}
		}
	}
	if found == 0 {
		t.Fatal("no number used the second weights")
	}
	if _, err := CheckedBIN("940740000358"); err == nil {
		t.Fatal("a wrong control digit must be refused")
	}
}
