package brands

import (
	"bytes"
	"encoding/binary"
	"image"
	_ "image/jpeg" // registers the decoder
	_ "image/png"
)

// maxLogoPixels bounds the declared image size, so a small file cannot claim
// a huge canvas.
const maxLogoPixels = 40_000_000

// detectLogo decides the type by content only; the file name and the declared
// type are ignored. Only JPEG, PNG and WebP are accepted: no SVG, no PDF.
func detectLogo(data []byte) (string, error) {
	if len(data) == 0 {
		return "", errLogoType
	}
	if len(data) > MaxLogoSize {
		return "", errLogoSize
	}
	if w, h, ok := webpSize(data); ok {
		if w < 1 || h < 1 || w > maxLogoPixels/h {
			return "", errLogoType
		}
		return "image/webp", nil
	}
	// Only the header is decoded, so the file cannot expand in memory.
	cfg, format, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil || cfg.Width < 1 || cfg.Height < 1 || cfg.Width > maxLogoPixels/cfg.Height {
		return "", errLogoType
	}
	switch {
	case format == "jpeg" && bytes.Contains(data[max(0, len(data)-64):], []byte{0xFF, 0xD9}):
		return "image/jpeg", nil
	case format == "png" && bytes.HasSuffix(data, []byte("IEND\xaeB`\x82")):
		return "image/png", nil
	}
	return "", errLogoType
}

// webpSize reads the canvas size of a WebP file (RIFF container, the first
// chunk VP8, VP8L or VP8X). The standard library has no WebP decoder; the
// header is enough to know the file is a whole WebP image of a sane size.
func webpSize(d []byte) (w, h int, ok bool) {
	if len(d) < 30 || string(d[0:4]) != "RIFF" || string(d[8:12]) != "WEBP" {
		return 0, 0, false
	}
	// The RIFF size covers the rest of the file: a truncated or padded file fails.
	if int(binary.LittleEndian.Uint32(d[4:8]))+8 != len(d) {
		return 0, 0, false
	}
	chunk := int(binary.LittleEndian.Uint32(d[16:20]))
	if chunk < 10 || 20+chunk > len(d) {
		return 0, 0, false
	}
	switch string(d[12:16]) {
	case "VP8 ":
		// Key frame: start code 9d 01 2a, then 14-bit width and height.
		if d[20]&1 != 0 || d[23] != 0x9d || d[24] != 0x01 || d[25] != 0x2a {
			return 0, 0, false
		}
		return int(binary.LittleEndian.Uint16(d[26:28]) & 0x3fff), int(binary.LittleEndian.Uint16(d[28:30]) & 0x3fff), true
	case "VP8L":
		if d[20] != 0x2f {
			return 0, 0, false
		}
		b := binary.LittleEndian.Uint32(d[21:25])
		return int(b&0x3fff) + 1, int((b>>14)&0x3fff) + 1, true
	case "VP8X":
		return int(uint32(d[24])|uint32(d[25])<<8|uint32(d[26])<<16) + 1,
			int(uint32(d[27])|uint32(d[28])<<8|uint32(d[29])<<16) + 1, true
	}
	return 0, 0, false
}
