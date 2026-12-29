package router

import (
	"fmt"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/auth"
)

// The cleaner of photos that were uploaded but never saved with a form
// (images.purge, run on each upload): only photos without any link and older
// than 24 hours go, at most 50 at a time; photos of drafts, of requests in
// review, of cards and of card drafts stay at any age (stage 9, F-4; stage 10; 00029).
func TestPhotoPurge(t *testing.T) {
	clearDetails(t)
	t.Cleanup(func() { clearDetails(t) })
	owner, company := verifiedSupplier(t)
	age := func(id int64, interval string) {
		t.Helper()
		_, err := testDB.Exec(`UPDATE product_images SET created_at = now() - $2::interval WHERE id = $1`, id, interval)
		must(err)
	}
	exists := func(id int64) bool {
		var ok bool
		must(testDB.QueryRow(`SELECT EXISTS (SELECT 1 FROM product_images WHERE id = $1)`, id).Scan(&ok))
		return ok
	}
	upload := func() { owner.upload("/product-images", "a.jpg", photoFile(20, 10), 201, "") }

	young, edge := owner.photo(), owner.photo()
	age(edge, "23 hours 59 minutes")

	// A saved draft, a request in review and a card keep their photos.
	draft := owner.photo()
	owner.newRequest(company, with(cardFields(t), "image_ids", []int64{draft}))
	review := owner.photo()
	id := owner.newRequest(company, with(cardFields(t), "image_ids", []int64{review}))
	owner.do("POST", fmt.Sprintf("%s/%d/submit", cr(company), id), nil, 204, "", nil)
	// A draft of the catalog admin (00029) keeps its photos as well.
	editor := withPermission(t, auth.PermCatalogModerate)
	cardDraft := editor.photo()
	editor.do("POST", "/admin/product-drafts", m{"data": m{"name_ru": "Черновик"}, "image_ids": []int64{cardDraft}}, 201, "", nil)
	card := owner.photo()
	_, err := testDB.Exec(`INSERT INTO product_image_links (product_id, image_id, position) SELECT min(id), $1, 1 FROM products`, card)
	must(err)
	for _, x := range []int64{draft, review, card, cardDraft} {
		age(x, "30 days")
	}

	// 55 forgotten photos: the first upload takes 50 of them, the next one the rest.
	var first, last int64
	must(testDB.QueryRow(`
		WITH n AS (INSERT INTO product_images (uploaded_by, sha256, width, height, data, thumb, created_at)
			SELECT $1, repeat('0', 64), 4, 4, data, thumb, now() - interval '25 hours' FROM product_images, generate_series(1, 55)
			WHERE id = $2 RETURNING id)
		SELECT min(id), max(id) FROM n`, owner.me().ID, young).Scan(&first, &last))
	forgotten := func() (n int) {
		must(testDB.QueryRow(`SELECT count(*) FROM product_images WHERE id BETWEEN $1 AND $2`, first, last).Scan(&n))
		return
	}

	upload()
	if n := forgotten(); n != 5 {
		t.Fatalf("after one upload %d forgotten photos are left, want 5 (at most 50 at a time)", n)
	}
	upload()
	if n := forgotten(); n != 0 {
		t.Fatalf("after two uploads %d forgotten photos are left", n)
	}
	for name, x := range map[string]int64{"young": young, "23:59": edge, "draft": draft, "in review": review, "card": card, "card draft": cardDraft} {
		if !exists(x) {
			t.Errorf("the %s photo was removed", name)
		}
	}

	// Once older than 24 hours, an unlinked photo goes too.
	age(edge, "24 hours 1 minute")
	upload()
	if exists(edge) {
		t.Error("an unlinked photo older than 24 hours stays")
	}
	if !exists(young) || !exists(draft) || !exists(review) || !exists(card) || !exists(cardDraft) {
		t.Error("a young or linked photo was removed")
	}
}
