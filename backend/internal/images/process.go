package images

import (
	"bytes"
	"encoding/binary"
	"image"
	"image/color"
	"image/jpeg"
	_ "image/png" // registers the decoder
)

const (
	// MaxFileSize of an upload; Nginx lets 11 MB through (docs/deployment.md).
	MaxFileSize = 10 << 20
	maxPixels   = 40_000_000
	mainSide    = 1600
	thumbSide   = 480
)

type picture struct {
	width, height int
	data, thumb   []byte
}

// process decides the type by content only and stores the server's own JPEG:
// the uploaded bytes, EXIF with coordinates included, are never kept or served.
func process(data []byte) (*picture, error) {
	if len(data) > MaxFileSize {
		return nil, errSize
	}
	cfg, format, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil || (format != "jpeg" && format != "png") || cfg.Width < 1 || cfg.Height < 1 {
		return nil, errType
	}
	if cfg.Width > maxPixels/cfg.Height {
		return nil, errSize
	}
	src, _, err := image.Decode(bytes.NewReader(data))
	if err != nil {
		return nil, errType
	}
	full := shrink(src, mainSide)
	if format == "jpeg" {
		full = orient(full, orientation(data))
	}
	p := &picture{width: full.Rect.Dx(), height: full.Rect.Dy()}
	for _, x := range []struct {
		img *image.RGBA
		out *[]byte
	}{{full, &p.data}, {shrink(full, thumbSide), &p.thumb}} {
		var b bytes.Buffer
		if err := jpeg.Encode(&b, x.img, &jpeg.Options{Quality: 85}); err != nil {
			return nil, err
		}
		*x.out = b.Bytes()
	}
	return p, nil
}

// shrink fits the image into side×side by averaging source pixels, over a
// white background; a smaller image keeps its size.
func shrink(src image.Image, side int) *image.RGBA {
	b := src.Bounds()
	w, h := b.Dx(), b.Dy()
	dw, dh := w, h
	if w > side || h > side {
		if w >= h {
			dw, dh = side, max(1, h*side/w)
		} else {
			dw, dh = max(1, w*side/h), side
		}
	}
	at := func(x, y int) color.RGBA64 {
		r, g, bl, a := src.At(x, y).RGBA()
		return color.RGBA64{R: uint16(r), G: uint16(g), B: uint16(bl), A: uint16(a)}
	}
	if s, ok := src.(image.RGBA64Image); ok { // every decoder of the standard library; no allocations
		at = s.RGBA64At
	}
	out := image.NewRGBA(image.Rect(0, 0, dw, dh))
	for y := range dh {
		y0, y1 := y*h/dh, (y+1)*h/dh
		for x := range dw {
			x0, x1 := x*w/dw, (x+1)*w/dw
			var r, g, bl, n uint64
			for sy := y0; sy < y1; sy++ {
				for sx := x0; sx < x1; sx++ {
					c := at(b.Min.X+sx, b.Min.Y+sy)
					white := uint64(0xffff - c.A)
					r, g, bl, n = r+uint64(c.R)+white, g+uint64(c.G)+white, bl+uint64(c.B)+white, n+1
				}
			}
			out.SetRGBA(x, y, color.RGBA{R: uint8(r / n >> 8), G: uint8(g / n >> 8), B: uint8(bl / n >> 8), A: 0xff})
		}
	}
	return out
}

// orient applies the EXIF orientation: phones store a portrait photo on its side.
func orient(src *image.RGBA, o int) *image.RGBA {
	if o < 2 || o > 8 {
		return src
	}
	w, h := src.Rect.Dx(), src.Rect.Dy()
	dw, dh := w, h
	if o >= 5 {
		dw, dh = h, w
	}
	out := image.NewRGBA(image.Rect(0, 0, dw, dh))
	for y := range h {
		for x := range w {
			dx, dy := x, y
			switch o {
			case 2:
				dx = w - 1 - x
			case 3:
				dx, dy = w-1-x, h-1-y
			case 4:
				dy = h - 1 - y
			case 5:
				dx, dy = y, x
			case 6:
				dx, dy = h-1-y, x
			case 7:
				dx, dy = h-1-y, w-1-x
			case 8:
				dx, dy = y, w-1-x
			}
			out.SetRGBA(dx, dy, src.RGBAAt(x, y))
		}
	}
	return out
}

// orientation reads tag 0x0112 of the first IFD; 1 when there is none.
func orientation(d []byte) int {
	for i := 2; i+4 <= len(d) && d[i] == 0xff && d[i+1] != 0xda; {
		size := int(binary.BigEndian.Uint16(d[i+2:]))
		end := i + 2 + size
		if size < 2 || end > len(d) {
			break
		}
		seg := d[i+4 : end]
		if d[i+1] == 0xe1 && bytes.HasPrefix(seg, []byte("Exif\x00\x00")) {
			return tiffOrientation(seg[6:])
		}
		i = end
	}
	return 1
}

func tiffOrientation(t []byte) int {
	var bo binary.ByteOrder = binary.BigEndian
	if len(t) < 8 {
		return 1
	}
	if t[0] == 'I' {
		bo = binary.LittleEndian
	}
	at := int64(bo.Uint32(t[4:]))
	if at+2 > int64(len(t)) {
		return 1
	}
	n := int64(bo.Uint16(t[at:]))
	for i := range n {
		e := at + 2 + i*12
		if e+12 > int64(len(t)) {
			break
		}
		if bo.Uint16(t[e:]) == 0x0112 {
			return int(bo.Uint16(t[e+8:]))
		}
	}
	return 1
}
