package images

import (
	"bytes"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"testing"
)

func file(t *testing.T, w, h int) []byte {
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := range h {
		for x := range w {
			c := color.RGBA{R: 255, A: 255}
			if x >= w/2 {
				c = color.RGBA{B: 255, A: 255}
			}
			img.SetRGBA(x, y, c)
		}
	}
	var b bytes.Buffer
	if err := jpeg.Encode(&b, img, nil); err != nil {
		t.Fatal(err)
	}
	return b.Bytes()
}

func TestProcess(t *testing.T) {
	p, err := process(file(t, 3200, 800))
	if err != nil || p.width != 1600 || p.height != 400 {
		t.Fatalf("%+v %v", p, err)
	}
	if c, _, _ := image.DecodeConfig(bytes.NewReader(p.thumb)); c.Width != 480 || c.Height != 120 {
		t.Errorf("thumb %dx%d", c.Width, c.Height)
	}

	// EXIF orientation 6: the stored picture stands upright and has no EXIF.
	raw := file(t, 40, 20)
	exif := []byte("\xff\xe1\x00\x22Exif\x00\x00II*\x00\x08\x00\x00\x00\x01\x00\x12\x01\x03\x00\x01\x00\x00\x00\x06\x00\x00\x00\x00\x00\x00\x00")
	p, err = process(append(append(append([]byte{}, raw[:2]...), exif...), raw[2:]...))
	if err != nil || p.width != 20 || p.height != 40 || bytes.Contains(p.data, []byte("Exif")) {
		t.Fatalf("orientation: %+v %v", p, err)
	}
	img, _ := jpeg.Decode(bytes.NewReader(p.data))
	if r, _, b, _ := img.At(10, 5).RGBA(); r < 0xc000 || b > 0x4000 {
		t.Error("the left half must become the top")
	}

	// Transparent pixels become white.
	var b bytes.Buffer
	_ = png.Encode(&b, image.NewNRGBA(image.Rect(0, 0, 8, 8)))
	if p, err = process(b.Bytes()); err != nil {
		t.Fatal(err)
	}
	img, _ = jpeg.Decode(bytes.NewReader(p.data))
	if r, _, _, _ := img.At(4, 4).RGBA(); r < 0xf000 {
		t.Error("transparency is not white")
	}

	for name, d := range map[string][]byte{"pdf": []byte("%PDF-1.7"), "cut": raw[:len(raw)/2], "gif": []byte("GIF89a\x01\x00\x01\x00\x00\x00\x00;"), "empty": {}} {
		if _, err := process(d); err != errType {
			t.Errorf("%s: %v", name, err)
		}
	}
	// A few bytes that claim 60000×60000 pixels.
	huge := append([]byte{}, b.Bytes()...)
	copy(huge[16:], []byte{0, 0, 0xea, 0x60, 0, 0, 0xea, 0x60})
	if _, err := process(huge); err == nil {
		t.Error("a huge canvas accepted")
	}
}
