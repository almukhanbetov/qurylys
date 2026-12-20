package admin

import (
	"context"
	"database/sql"
	"errors"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/auth"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/validate"
)

// statusDeleted marks a logically deleted company (migration 00021).
const statusDeleted = "deleted"

// lockCompany locks the company row; the actor must still hold SA.
func lockCompany(ctx context.Context, tx *sql.Tx, actorID, companyID int64) (status string, demo bool, err error) {
	ok, err := auth.HasRole(ctx, tx, actorID, auth.RoleSA)
	if err != nil {
		return "", false, err
	}
	if !ok {
		return "", false, errForbidden
	}
	err = tx.QueryRowContext(ctx, `SELECT status, is_demo FROM companies WHERE id = $1 FOR UPDATE`, companyID).Scan(&status, &demo)
	if errors.Is(err, sql.ErrNoRows) {
		return "", false, errNotFound
	}
	return status, demo, err
}

// deleteCompany logically deletes a company: status "deleted" with when, who
// and why. Nothing is removed: offers, cards, requests, documents, members and
// history stay; the company disappears for its members and from public lists
// (public_offers admits only active companies). Sessions working in it lose
// the selection, pending invitations are cancelled. Demo companies belong to
// the seed; a company under review waits for the MRX decision.
func (r *Repository) deleteCompany(ctx context.Context, actorID, companyID int64, reason string) error {
	reason, err := validate.Text("reason", reason, auth.MaxReasonLength)
	if err != nil {
		return err
	}
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		status, demo, err := lockCompany(ctx, tx, actorID, companyID)
		if err != nil {
			return err
		}
		if demo {
			return errDemo
		}
		if status == statusDeleted {
			return nil // already deleted
		}
		var inReview bool
		if err := tx.QueryRowContext(ctx, `
			SELECT EXISTS (SELECT 1 FROM verification_requests WHERE company_id = $1 AND status = 'in_review')`,
			companyID).Scan(&inReview); err != nil {
			return err
		}
		if inReview {
			return errInReview
		}
		// status_before_delete takes the old value: SET sees the row before the update.
		if _, err := tx.ExecContext(ctx, `
			UPDATE companies SET status = 'deleted', status_before_delete = status, deleted_at = now(),
				deleted_by = $2, delete_reason = $3
			WHERE id = $1`, companyID, actorID, reason); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `UPDATE sessions SET active_company_id = NULL WHERE active_company_id = $1`, companyID); err != nil {
			return err
		}
		res, err := tx.ExecContext(ctx, `UPDATE company_invitations SET status = 'cancelled' WHERE company_id = $1 AND status = 'pending'`, companyID)
		if err != nil {
			return err
		}
		cancelled, _ := res.RowsAffected()
		// Activation links into the company (00022) close with it.
		res, err = tx.ExecContext(ctx, `
			UPDATE auth_links SET cancelled_at = now()
			WHERE company_id = $1 AND consumed_at IS NULL AND cancelled_at IS NULL`, companyID)
		if err != nil {
			return err
		}
		links, _ := res.RowsAffected()
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: companyID, Action: "company.deleted",
			Details: map[string]any{"reason": reason, "previous_status": status, "invitations_cancelled": cancelled, "links_cancelled": links}})
	})
}

// restoreCompany returns a deleted company to its status before (active or
// suspended). Cancelled invitations and session selections do not come back.
func (r *Repository) restoreCompany(ctx context.Context, actorID, companyID int64) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		status, _, err := lockCompany(ctx, tx, actorID, companyID)
		if err != nil {
			return err
		}
		if status != statusDeleted {
			return nil // nothing to restore
		}
		var restored string
		if err := tx.QueryRowContext(ctx, `
			UPDATE companies SET status = status_before_delete, status_before_delete = NULL,
				deleted_at = NULL, deleted_by = NULL, delete_reason = NULL
			WHERE id = $1 RETURNING status`, companyID).Scan(&restored); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, CompanyID: companyID, Action: "company.restored",
			Details: map[string]any{"restored_status": restored}})
	})
}

// deletionRow scans the deletion columns of a user or company.
type deletionRow struct {
	at       sql.NullTime
	by       sql.NullInt64
	byName   sql.NullString
	reason   sql.NullString
	previous sql.NullString
}

func (d deletionRow) value() *Deletion {
	if !d.at.Valid {
		return nil
	}
	return &Deletion{DeletedAt: d.at.Time, DeletedBy: ref(d.by, d.byName), Reason: d.reason.String, PreviousStatus: d.previous.String}
}
