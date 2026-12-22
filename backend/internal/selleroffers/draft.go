package selleroffers

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"io"

	"github.com/qurylys/qurylys/backend/internal/httpx"
)

// An offer drafted together with a request for a new card (internal/catalog).
// The caller has locked and authorised the company.

// ParseDraft reads the stored or sent draft; unknown fields are refused, as in
// httpx.BindJSON.
func ParseDraft(raw []byte) (in Input, err error) {
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&in); err != nil || dec.Decode(&struct{}{}) != io.EOF {
		return in, httpx.Invalid("offer", "must be an offer")
	}
	return in, nil
}

// CheckDraft validates the draft against the card the request will become.
func CheckDraft(ctx context.Context, tx *sql.Tx, categoryID int64, unit string, in Input) (Input, error) {
	var packs string
	err := tx.QueryRowContext(ctx, `SELECT `+packagesSQL+` FROM (SELECT $1::bigint AS category_id) p`, categoryID).Scan(&packs)
	if err != nil {
		return in, err
	}
	return in.validate(Card{Unit: unit, Packages: packages(packs)}, "", "")
}

// CreateDraft adds the offer to the approved card on behalf of the author of
// the request. A returned httpx.AppError means the draft no longer fits.
func CreateDraft(ctx context.Context, tx *sql.Tx, authorID, companyID, productID int64, in Input) (int64, error) {
	var supplier bool
	err := tx.QueryRowContext(ctx, `SELECT is_supplier AND status = 'active' FROM companies WHERE id = $1`, companyID).Scan(&supplier)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && !supplier) {
		return 0, errNotSupplier
	}
	if err != nil {
		return 0, err
	}
	return insertDraft(ctx, tx, authorID, companyID, productID, in)
}
