package router

import (
	"bytes"
	"context"
	"encoding/binary"
	"fmt"
	"hash/crc32"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"strings"
	"testing"

	"github.com/pressly/goose/v3"

	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/images"
	"github.com/qurylys/qurylys/backend/migrations"
)

// anyPhoto stands for one photo of the user who sends the request (client.request).
const anyPhoto = "a photo of this user"

func photoFile(w, h int) []byte {
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := range h {
		for x := range w {
			img.Set(x, y, color.RGBA{R: uint8(x), G: uint8(y), B: 90, A: 255})
		}
	}
	var b bytes.Buffer
	must(jpeg.Encode(&b, img, nil))
	return b.Bytes()
}

// photo stores a tiny photo of the user directly; the upload has its own test.
func (c *client) photo() (id int64) {
	c.t.Helper()
	b := photoFile(4, 4)
	must(testDB.QueryRow(`INSERT INTO product_images (uploaded_by, sha256, width, height, data, thumb)
		VALUES ($1, repeat('0', 64), 4, 4, $2, $2) RETURNING id`, c.me().ID, b).Scan(&id))
	return
}

// clearDetails removes what only migrations 00025, 00028 and 00029 can hold, so a test may go
// down to an older schema; the refusal itself is tested in TestRequestForm.
func clearDetails(t *testing.T) {
	t.Helper()
	requireDB(t)
	for _, q := range []string{
		`ALTER TABLE products DISABLE TRIGGER USER`, `ALTER TABLE catalog_requests DISABLE TRIGGER USER`, `ALTER TABLE catalog_request_images DISABLE TRIGGER USER`,
		`UPDATE products SET manufacturer = '', mpn = '', country_code = NULL, net_weight_g = NULL, gross_weight_g = NULL, package_length_mm = NULL, package_width_mm = NULL, package_height_mm = NULL
			WHERE manufacturer <> '' OR mpn <> '' OR num_nonnulls(country_code, net_weight_g, gross_weight_g, package_length_mm, package_width_mm, package_height_mm) > 0`,
		`UPDATE catalog_requests SET manufacturer = '', mpn = '', country_code = NULL, net_weight_g = NULL, gross_weight_g = NULL, package_length_mm = NULL, package_width_mm = NULL, package_height_mm = NULL
			WHERE manufacturer <> '' OR mpn <> '' OR num_nonnulls(country_code, net_weight_g, gross_weight_g, package_length_mm, package_width_mm, package_height_mm) > 0`,
		// 00029: drafts of the catalog admin hold photos; a test may be below it.
		`DO $$ BEGIN IF to_regclass('product_drafts') IS NOT NULL THEN DELETE FROM product_drafts; END IF; END $$`,
		`DELETE FROM catalog_request_images`, `DELETE FROM product_image_links`, `DELETE FROM product_images`, `DELETE FROM catalog_request_offers`,
		// 00028: change requests and models.
		`DELETE FROM catalog_requests WHERE kind = 'change'`, `UPDATE products SET model = '' WHERE model <> ''`, `UPDATE catalog_requests SET model = '' WHERE model <> ''`,
		`UPDATE offers SET pack_gtin = NULL WHERE pack_gtin IS NOT NULL`,
		`ALTER TABLE products ENABLE TRIGGER USER`, `ALTER TABLE catalog_requests ENABLE TRIGGER USER`, `ALTER TABLE catalog_request_images ENABLE TRIGGER USER`,
	} {
		_, err := testDB.Exec(q)
		must(err)
	}
}

type detailsDTO struct {
	Manufacturer string
	Country      *string `json:"country_code"`
	MPN          string  `json:"mpn"`
	Net          *int64  `json:"net_weight_g"`
	Gross        *int64  `json:"gross_weight_g"`
	Length       *int64  `json:"package_length_mm"`
}

var fullDetails = m{"manufacturer": "ТЕСТ зауыты", "country_code": "KZ", "mpn": "MPN-77/1", "net_weight_g": 750, "gross_weight_g": 900,
	"package_length_mm": 300, "package_width_mm": 65, "package_height_mm": 65}

func (d detailsDTO) check(t *testing.T) {
	t.Helper()
	if d.Manufacturer != "ТЕСТ зауыты" || d.Country == nil || *d.Country != "KZ" || d.MPN != "MPN-77/1" || d.Net == nil || *d.Net != 750 || *d.Gross != 900 || *d.Length != 300 {
		t.Fatalf("details: %+v", d)
	}
}

func (c *client) image(id int64, query string, status int) string {
	c.t.Helper()
	w := c.send(c.request("GET", fmt.Sprintf("/product-images/%d%s", id, query), nil))
	if w.Code != status {
		c.t.Fatalf("image %d: %d, want %d", id, w.Code, status)
	}
	if status == 200 && (w.Header().Get("Content-Type") != "image/jpeg" || w.Header().Get("X-Content-Type-Options") != "nosniff") {
		c.t.Fatalf("headers: %v", w.Header())
	}
	return w.Header().Get("Cache-Control")
}

// A supplier's request with every field, photos and a drafted offer becomes a
// card with the same fields and a draft offer; the moderator never sees the offer.
func TestRequestDetailsPhotosAndOffer(t *testing.T) {
	hideRealCards(t)
	owner, company := verifiedSupplier(t)
	stranger, _ := registered(t)
	guest := newClient(t)
	moder := newModerator(t)

	// Upload: content decides, only supplier owners and moderators.
	stranger.upload("/product-images", "a.jpg", photoFile(20, 10), 403, "forbidden")
	owner.upload("/product-images", "a.jpg", pdfFile, 422, "image_type")
	owner.upload("/product-images", "a.jpg", photoFile(2000, 1000), 201, "")
	var trans bytes.Buffer
	must(png.Encode(&trans, image.NewNRGBA(image.Rect(0, 0, 8, 8))))
	owner.upload("/product-images", "b.png", trans.Bytes(), 201, "")
	var a, b int64
	var w, h int
	must(testDB.QueryRow(`SELECT min(id), max(id), max(width), max(height) FROM product_images WHERE uploaded_by = $1`, owner.me().ID).Scan(&a, &b, &w, &h))
	if a == b || w != 1600 || h != 800 {
		t.Fatalf("stored: %d %d %dx%d", a, b, w, h)
	}
	if owner.image(a, "", 200) != "private, no-store" {
		t.Error("a private photo may be cached")
	}
	stranger.image(a, "", 404)
	guest.image(a, "?size=thumb", 404)
	moder.image(a, "?size=thumb", 200)

	// The draft may be incomplete; the submission may not.
	f := cardFields(t)
	id := owner.newRequest(company, with(f, "description_kk", "", "image_ids", []int64{}))
	url := fmt.Sprintf("%s/%d", cr(company), id)
	owner.do("POST", url+"/submit", nil, 400, "invalid_description_kk", nil)
	owner.do("PUT", url, with(f, "image_ids", []int64{}), 204, "", nil)
	owner.do("POST", url+"/submit", nil, 400, "invalid_images", nil)
	owner.do("PUT", url, with(f, "image_ids", []int64{moder.photo()}), 400, "invalid_images", nil)
	owner.do("PUT", url, with(f, "image_ids", []int64{a, a}), 400, "invalid_images", nil)
	owner.do("PUT", url, with(f, "details", with(fullDetails, "country_code", "XX")), 400, "invalid_country_code", nil)
	owner.do("PUT", url, with(f, "details", with(fullDetails, "gross_weight_g", 700)), 400, "invalid_gross_weight_g", nil)

	offer := with(foam("SKU-DRAFT"), "pack_size", "12", "pack_kind", "", "pack_gtin", "12000000000753")
	owner.do("PUT", url, with(f, "offer", with(offer, "pack_gtin", "12000000000750")), 400, "invalid_pack_gtin", nil)
	owner.do("PUT", url, with(f, "offer", with(offer, "is_active", true)), 400, "invalid_offer", nil)
	packGTIN := "1" + newGTIN()[:12]
	packGTIN += checkDigit(packGTIN)
	offer = with(offer, "pack_gtin", packGTIN)
	owner.do("PUT", url, with(f, "details", fullDetails, "image_ids", []int64{b, a}, "offer", offer), 204, "", nil)

	// An older client knows none of the new fields and must not lose them.
	old := with2(f, "image_ids", nil, "details", nil)
	owner.do("PUT", url, old, 204, "", nil)
	type reqView struct {
		Details   detailsDTO
		ImageIDs  []int64 `json:"image_ids"`
		Offer     map[string]any
		OfferID   *int64 `json:"offer_id"`
		ProductID *int64 `json:"product_id"`
	}
	var r reqView
	owner.do("GET", url, nil, 200, "", &r)
	r.Details.check(t)
	if fmt.Sprint(r.ImageIDs) != fmt.Sprint([]int64{b, a}) || r.Offer["seller_sku"] != "SKU-DRAFT" || r.Offer["pack_gtin"] != packGTIN {
		t.Fatalf("request: %+v", r)
	}
	owner.do("POST", url+"/submit", nil, 204, "", nil)
	for _, q := range []string{`UPDATE catalog_requests SET mpn = 'X' WHERE id = $1`, `DELETE FROM catalog_request_images WHERE request_id = $1`} {
		if _, err := testDB.Exec(q, id); err == nil {
			t.Errorf("changed under review: %s", q)
		}
	}

	rec := moder.send(moder.request("GET", mod(id), nil))
	if s := rec.Body.String(); rec.Code != 200 || strings.Contains(s, "SKU-DRAFT") || strings.Contains(s, "price") || !strings.Contains(s, "MPN-77/1") {
		t.Fatalf("review: %d %s", rec.Code, s)
	}
	moder.confirm(id, 1, 204, "")
	moder.moderate(id, 1, "approve", "", 204, "")

	r = reqView{}
	owner.do("GET", url, nil, 200, "", &r)
	if r.ProductID == nil || r.OfferID == nil || r.Offer != nil {
		t.Fatalf("approved: %+v", r)
	}
	t.Cleanup(func() { _, _ = testDB.Exec(`DELETE FROM offers WHERE product_id = $1`, *r.ProductID) })
	var o struct {
		State string `json:"owner_state"`
		SKU   string `json:"seller_sku"`
		GTIN  string `json:"pack_gtin"`
	}
	owner.do("GET", fmt.Sprintf("%s/%d", so(company), *r.OfferID), nil, 200, "", &o)
	if o.State != "draft" || o.SKU != "SKU-DRAFT" || o.GTIN != packGTIN {
		t.Fatalf("offer: %+v", o)
	}

	// The public card shows the fields and the photos, the offer stays private.
	var pub struct {
		Details  detailsDTO
		Country  struct{ Code string }
		ImageID  int64   `json:"image_id"`
		ImageIDs []int64 `json:"image_ids"`
	}
	guest.do("GET", fmt.Sprintf("/products/%d", *r.ProductID), nil, 200, "", &pub)
	pub.Details.check(t)
	if pub.Country.Code != "KZ" || pub.ImageID != b || len(pub.ImageIDs) != 2 {
		t.Fatalf("public: %+v", pub)
	}
	if guest.image(a, "", 200) != "public, max-age=3600" {
		t.Error("a public photo is not cached")
	}
	var found struct{ Items []struct{ ID int64 } }
	guest.do("GET", "/products?q=mpn-77/1", nil, 200, "", &found)
	if len(found.Items) != 1 || found.Items[0].ID != *r.ProductID {
		t.Errorf("search by the manufacturer's article: %+v", found)
	}
	_, err := testDB.Exec(`UPDATE products SET is_active = FALSE WHERE id = $1`, *r.ProductID)
	must(err)
	guest.image(a, "", 404)
	owner.image(a, "", 200)
}

func checkDigit(d string) string {
	sum := 0
	for i, r := range d {
		n := int(r - '0')
		if i%2 == 0 {
			n *= 3
		}
		sum += n
	}
	return fmt.Sprint((10 - sum%10) % 10)
}

// A drafted offer that no longer fits does not hold the card back.
func TestDraftedOfferConflict(t *testing.T) {
	hideRealCards(t)
	owner, company := verifiedSupplier(t)
	moder := newModerator(t)
	id := owner.newRequest(company, with(cardFields(t), "offer", foam("TAKEN")))
	url := fmt.Sprintf("%s/%d", cr(company), id)
	owner.do("POST", url+"/submit", nil, 204, "", nil)
	card := realCard(t, "piece")
	owner.newOffer(company, card, foam("TAKEN"))
	moder.confirm(id, 1, 204, "")
	moder.moderate(id, 1, "approve", "", 204, "")
	var r struct {
		Status  string
		Offer   map[string]any
		OfferID *int64 `json:"offer_id"`
	}
	owner.do("GET", url, nil, 200, "", &r)
	if r.Status != "approved" || r.OfferID != nil || r.Offer["seller_sku"] != "TAKEN" {
		t.Fatalf("%+v", r)
	}
	// null removes the draft.
	id = owner.newRequest(company, with(cardFields(t), "offer", foam("OTHER")))
	url = fmt.Sprintf("%s/%d", cr(company), id)
	owner.do("PUT", url, with(cardFields(t), "offer", nil), 204, "", nil)
	r.Offer = nil
	owner.do("GET", url, nil, 200, "", &r)
	if r.Offer != nil {
		t.Fatalf("offer left: %+v", r)
	}
}

// The moderator's form has the same fields; with offers only empty ones are filled in (N3).
func TestCardDetails(t *testing.T) {
	productForm(t)
	hideRealCards(t)
	moder := withPermission(t, auth.PermCatalogModerate)
	owner, company := verifiedSupplier(t)
	moder.do("POST", "/admin/products", formFields("bricks", "image_ids", nil), 400, "invalid_images", nil)
	moder.do("POST", "/admin/products", formFields("bricks", "description_ru", " "), 400, "invalid_description_ru", nil)
	var created struct{ ID int64 }
	moder.do("POST", "/admin/products", formFields("bricks", "details", with(fullDetails, "mpn", "")), 201, "", &created)
	type view struct {
		cardDTO
		Details  detailsDTO
		ImageIDs []int64 `json:"image_ids"`
	}
	url := fmt.Sprintf("/admin/products/%d", created.ID)
	read := func() (v view) {
		moder.do("GET", url, nil, 200, "", &v)
		return
	}
	v := read()
	if v.Details.Manufacturer == "" || len(v.ImageIDs) != 1 {
		t.Fatalf("created: %+v", v)
	}
	offer := foam("BR-1")
	owner.newOffer(company, created.ID, offer)
	edit := func(kv ...any) m {
		return cardEdit(v.cardDTO, "ТЕСТ", append([]any{"name_kk", "Тест тауар"}, kv...)...)
	}
	moder.do("PUT", url, edit("details", with(fullDetails, "country_code", "RU")), 409, "card_locked", nil)
	moder.do("PUT", url, edit("details", fullDetails), 204, "", nil)
	v = read()
	v.Details.check(t)
	photo := moder.photo()
	moder.do("PUT", url, edit("image_ids", []int64{photo}), 204, "", nil)
	if v = read(); len(v.ImageIDs) != 1 || v.ImageIDs[0] != photo {
		t.Fatalf("photo: %+v", v)
	}
	// The replacement is in the card's history with both sets, and in the audit log.
	var oldPhotos, newPhotos string
	if err := testDB.QueryRow(`SELECT details->'old'->>'image_ids', details->'new'->>'image_ids' FROM catalog_events
		WHERE product_id = $1 AND action = 'card_edited' AND details ? 'new' AND details->'new' ? 'image_ids'
		ORDER BY id DESC LIMIT 1`, created.ID).Scan(&oldPhotos, &newPhotos); err != nil {
		t.Fatalf("photo event: %v", err)
	}
	if want := fmt.Sprintf("[%d]", photo); newPhotos != want || oldPhotos == want || oldPhotos == "" {
		t.Errorf("photo event: old %s new %s", oldPhotos, newPhotos)
	}
	var audited bool
	must(testDB.QueryRow(`SELECT EXISTS (SELECT 1 FROM audit_events WHERE action = 'catalog.card_edited' AND (details->>'product_id')::bigint = $1)`,
		created.ID).Scan(&audited))
	if !audited {
		t.Error("the photo replacement is not in the audit log")
	}
	v.Details.check(t) // absent in the update: unchanged
	if _, err := testDB.Exec(`UPDATE products SET net_weight_g = 1 WHERE id = $1`, created.ID); err == nil {
		t.Error("the database let a filled-in weight change")
	}
}

func TestCountryList(t *testing.T) {
	requireDB(t)
	var list []struct {
		Code   string
		NameRU string `json:"name_ru"`
	}
	newClient(t).do("GET", "/countries", nil, 200, "", &list)
	if len(list) != 249 {
		t.Errorf("%d countries", len(list))
	}
}

// 00025 down and up: cards, offers and requests keep every value.
func TestDetailsMigrationKeepsData(t *testing.T) {
	clearDetails(t)
	before := catalogSum()
	ctx := context.Background()
	goose.SetBaseFS(migrations.FS)
	must(goose.DownToContext(ctx, testDB, ".", 24))
	must(goose.UpContext(ctx, testDB, "."))
	if catalogSum() != before {
		t.Fatal("data changed")
	}
}

// pngHeader is the start of a gray PNG of w×h: enough for the size check, which
// reads only the header; there is no picture after it.
func pngHeader(w, h uint32) []byte {
	ihdr := binary.BigEndian.AppendUint32(binary.BigEndian.AppendUint32([]byte("IHDR"), w), h)
	ihdr = append(ihdr, 8, 0, 0, 0, 0)
	out := binary.BigEndian.AppendUint32([]byte("\x89PNG\r\n\x1a\n"), 13)
	return binary.BigEndian.AppendUint32(append(out, ihdr...), crc32.ChecksumIEEE(ihdr))
}

// Photo limits at their edges: one photo per request, up to 10 MB and 40 megapixels.
// Nginx lets 11 MB through (docs/deployment.md), so the API answers, not Nginx.
func TestPhotoUploadLimits(t *testing.T) {
	owner, _ := verifiedSupplier(t)
	pad := func(data []byte, size int) []byte { // a JPEG ends with its EOI marker; bytes after it are ignored
		return append(data, make([]byte, size-len(data))...)
	}
	owner.upload("/product-images", "max.jpg", pad(photoFile(40, 20), images.MaxFileSize), 201, "")
	owner.upload("/product-images", "over.jpg", pad(photoFile(40, 20), images.MaxFileSize+1), 413, "image_too_large")
	owner.upload("/product-images", "empty.jpg", nil, 400, "invalid_body")
	owner.upload("/product-images", "tiny.jpg", photoFile(1, 1), 201, "")
	// 8000×5000 is exactly 40 megapixels: it passes the size check and fails only
	// because no picture follows the header; one pixel more is too large.
	owner.upload("/product-images", "40mp.png", pngHeader(8000, 5000), 422, "image_type")
	owner.upload("/product-images", "40mp+.png", pngHeader(8001, 5000), 413, "image_too_large")
	owner.upload("/product-images", "tall.png", pngHeader(1, 40_000_001), 413, "image_too_large")
	var n int
	must(testDB.QueryRow(`SELECT count(*) FROM product_images WHERE uploaded_by = $1`, owner.me().ID).Scan(&n))
	if n != 2 {
		t.Fatalf("stored %d photos, want 2", n)
	}
}
