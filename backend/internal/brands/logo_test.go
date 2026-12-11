package brands

import (
	"bytes"
	"encoding/binary"
	"errors"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"slices"
	"testing"
)

func testImage() image.Image {
	m := image.NewRGBA(image.Rect(0, 0, 4, 3))
	m.Set(1, 1, color.RGBA{R: 200, A: 255})
	return m
}

// webpFile builds a lossless WebP header of the given canvas with a padded body.
func webpFile(w, h int) []byte {
	var body bytes.Buffer
	body.WriteByte(0x2f)
	_ = binary.Write(&body, binary.LittleEndian, uint32(w-1)|uint32(h-1)<<14)
	body.Write(make([]byte, 11))
	chunk := append([]byte("VP8L"), binary.LittleEndian.AppendUint32(nil, uint32(body.Len()))...)
	chunk = append(chunk, body.Bytes()...)
	out := append([]byte("RIFF"), binary.LittleEndian.AppendUint32(nil, uint32(4+len(chunk)))...)
	return append(append(out, "WEBP"...), chunk...)
}

func TestDetectLogo(t *testing.T) {
	var pngFile, jpgFile bytes.Buffer
	if err := png.Encode(&pngFile, testImage()); err != nil {
		t.Fatal(err)
	}
	if err := jpeg.Encode(&jpgFile, testImage(), nil); err != nil {
		t.Fatal(err)
	}
	for name, c := range map[string]struct {
		data []byte
		want string
		err  error
	}{
		"png":            {pngFile.Bytes(), "image/png", nil},
		"jpeg":           {jpgFile.Bytes(), "image/jpeg", nil},
		"webp":           {webpFile(120, 80), "image/webp", nil},
		"svg":            {[]byte(`<svg xmlns="http://www.w3.org/2000/svg"><script>alert(1)</script></svg>`), "", errLogoType},
		"pdf":            {[]byte("%PDF-1.7\n%%EOF\n"), "", errLogoType},
		"text as png":    {[]byte("hello, I am a png"), "", errLogoType},
		"truncated png":  {pngFile.Bytes()[:pngFile.Len()-12], "", errLogoType},
		"truncated jpeg": {jpgFile.Bytes()[:jpgFile.Len()-2], "", errLogoType},
		"truncated webp": {webpFile(10, 10)[:28], "", errLogoType},
		"webp huge":      {webpFile(16384, 16384), "", errLogoType},
		"html in riff":   {append([]byte("RIFF\x10\x00\x00\x00WEBP"), "<html><script>"...), "", errLogoType},
		"empty":          {nil, "", errLogoType},
		"over 3 MB":      {append(pngFile.Bytes(), make([]byte, MaxLogoSize)...), "", errLogoSize},
	} {
		got, err := detectLogo(c.data)
		if got != c.want || !errors.Is(err, c.err) {
			t.Errorf("%s: %q %v, want %q %v", name, got, err, c.want, c.err)
		}
	}
}

func TestDetails(t *testing.T) {
	d, err := details(Details{
		Country: "  Қазақстан ", Distributor: " ТОО  Тест ",
		Aliases:      []string{" Кнауф ", "кнауф", "", "Knauf", "KNAUF  Group"},
		Certificates: []string{"СТ РК", " ISO 9001 ", "ст рк"},
	}, "Knauf")
	if err != nil {
		t.Fatal(err)
	}
	if d.Country != "Қазақстан" || d.Distributor != "ТОО Тест" ||
		!slices.Equal(d.Aliases, []string{"Кнауф", "KNAUF Group"}) || !slices.Equal(d.Certificates, []string{"СТ РК", "ISO 9001"}) {
		t.Fatalf("details: %+v", d)
	}
	long := string(bytes.Repeat([]byte("я"), 101))
	many := make([]string, 31)
	for i := range many {
		many[i] = string(rune('A' + i))
	}
	for name, in := range map[string]Details{
		"country too long": {Country: long},
		"control char":     {Distributor: "a\u0007b"},
		"alias too long":   {Aliases: []string{long}},
		"too many certs":   {Certificates: many},
		"bad category":     {CategoryID: new(int64)},
	} {
		if _, err := details(in, "X"); err == nil {
			t.Errorf("%s: accepted", name)
		}
	}
}
