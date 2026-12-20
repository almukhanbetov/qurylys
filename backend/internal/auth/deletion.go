package auth

import (
	"context"
	"database/sql"
	"errors"

	"github.com/qurylys/qurylys/backend/internal/audit"
	"github.com/qurylys/qurylys/backend/internal/database"
	"github.com/qurylys/qurylys/backend/internal/validate"
)

// statusDeleted marks a logically deleted account (migration 00021). Every
// check that admits only "active" keeps it out: sign-in, sessions, codes,
// the last-SA trigger. Nothing of the account is removed.
const statusDeleted = "deleted"

// MaxReasonLength bounds the reason of a deletion (CHECK in 00021).
const MaxReasonLength = 500

// lockUser locks the account row and returns its status.
func lockUser(ctx context.Context, tx *sql.Tx, userID int64) (string, error) {
	var status string
	err := tx.QueryRowContext(ctx, `SELECT status FROM users WHERE id = $1 FOR UPDATE`, userID).Scan(&status)
	if errors.Is(err, sql.ErrNoRows) {
		return "", errNotFound
	}
	return status, err
}

// soleOwnerSQL is true when user $1 is the only owner (among accounts that
// are not deleted) of a company that is not deleted. The companies are
// locked first, in id order, like companies.keepOwner does for membership
// changes, so a concurrent change of owners waits for this check.
const soleOwnerSQL = `
	SELECT EXISTS (
		SELECT 1 FROM company_members m JOIN companies c ON c.id = m.company_id
		WHERE m.user_id = $1 AND m.role = 'owner' AND c.status <> 'deleted'
			AND NOT EXISTS (
				SELECT 1 FROM company_members o JOIN users ou ON ou.id = o.user_id
				WHERE o.company_id = m.company_id AND o.role = 'owner' AND o.user_id <> $1 AND ou.status <> 'deleted'))`

// deleteUser logically deletes an account: status "deleted" with when, who and
// why; sessions end and outstanding codes stop working at once. Roles,
// permissions, memberships and everything the account did stay. Refused for
// oneself, for the last active super administrator (trigger) and for the only
// owner of a company that is not deleted.
func (r *Repository) deleteUser(ctx context.Context, actorID, userID int64, reason string) error {
	if actorID == userID {
		return errSelf
	}
	reason, err := validate.Text("reason", reason, MaxReasonLength)
	if err != nil {
		return err
	}
	err = database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		status, err := lockUser(ctx, tx, userID)
		if err != nil {
			return err
		}
		if status == statusDeleted {
			return nil // already deleted
		}
		if _, err := tx.ExecContext(ctx, `
			SELECT c.id FROM companies c JOIN company_members m ON m.company_id = c.id
			WHERE m.user_id = $1 AND m.role = 'owner' ORDER BY c.id FOR UPDATE OF c`, userID); err != nil {
			return err
		}
		var sole bool
		if err := tx.QueryRowContext(ctx, soleOwnerSQL, userID).Scan(&sole); err != nil {
			return err
		}
		if sole {
			return errLastOwner
		}
		// status_before_delete takes the old value: SET sees the row before the update.
		if _, err := tx.ExecContext(ctx, `
			UPDATE users SET status = 'deleted', status_before_delete = status, deleted_at = now(),
				deleted_by = NULLIF($2, 0), delete_reason = $3
			WHERE id = $1`, userID, actorID, reason); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `DELETE FROM sessions WHERE user_id = $1`, userID); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, `UPDATE auth_challenges SET consumed_at = now() WHERE user_id = $1 AND consumed_at IS NULL`, userID); err != nil {
			return err
		}
		if err := cancelUserLinks(ctx, tx, userID); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, TargetUserID: userID, Action: "user.deleted",
			Details: map[string]any{"reason": reason, "previous_status": status}})
	})
	return lastSA(err)
}

// restoreUser returns a deleted account to the status it had before (active
// or blocked). Old sessions do not come back: they were ended at deletion.
func (r *Repository) restoreUser(ctx context.Context, actorID, userID int64) error {
	return database.WithTx(ctx, r.db, func(tx *sql.Tx) error {
		if err := stillSA(ctx, tx, actorID); err != nil {
			return err
		}
		status, err := lockUser(ctx, tx, userID)
		if err != nil {
			return err
		}
		if status != statusDeleted {
			return nil // nothing to restore
		}
		var restored string
		if err := tx.QueryRowContext(ctx, `
			UPDATE users SET status = status_before_delete, status_before_delete = NULL,
				deleted_at = NULL, deleted_by = NULL, delete_reason = NULL
			WHERE id = $1 RETURNING status`, userID).Scan(&restored); err != nil {
			return err
		}
		return audit.Write(ctx, tx, audit.Event{ActorID: actorID, TargetUserID: userID, Action: "user.restored",
			Details: map[string]any{"restored_status": restored}})
	})
}
