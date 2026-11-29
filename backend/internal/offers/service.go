package offers

import (
	"context"

	"github.com/qurylys/qurylys/backend/internal/auth"
)

type Service struct {
	repo *Repository
}

func NewService(repo *Repository) *Service { return &Service{repo: repo} }

// ForProduct distinguishes "unknown product" (error) from "no offers" (empty list).
func (s *Service) ForProduct(ctx context.Context, productID int64) ([]Offer, error) {
	ok, err := s.repo.ProductVisible(ctx, productID)
	if err != nil {
		return nil, err
	}
	if !ok {
		return nil, errProductNotFound
	}
	return s.repo.ListByProduct(ctx, productID)
}

// Prices: wholesale levels for a member of a verified buyer company (N1).
func (s *Service) Prices(ctx context.Context, p auth.Principal, companyID, productID int64) (*Prices, error) {
	return s.repo.Prices(ctx, p, companyID, productID)
}
