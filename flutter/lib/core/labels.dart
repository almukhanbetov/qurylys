import 'l10n.dart';

/// Short unit names: "1 200 ₸ / м²".
String unitLabel(AppLocalizations l, String unit) => switch (unit) {
  'piece' => l.unitPiece,
  'kg' => l.unitKg,
  'tonne' => l.unitTonne,
  'bag' => l.unitBag,
  'm' => l.unitM,
  'm2' => l.unitM2,
  'm3' => l.unitM3,
  'litre' => l.unitLitre,
  'pack' => l.unitPack,
  'roll' => l.unitRoll,
  'sheet' => l.unitSheet,
  'pallet' => l.unitPallet,
  _ => unit,
};

String verificationLabel(AppLocalizations l, String status) => switch (status) {
  'draft' => l.verifDraft,
  'in_review' => l.verifInReview,
  'needs_changes' => l.verifNeedsChanges,
  'approved' => l.verifApproved,
  'rejected' => l.verifRejected,
  'reverification' => l.verifReverification,
  _ => l.verifNone,
};

String requestStatusLabel(AppLocalizations l, String status) => switch (status) {
  'draft' => l.reqDraft,
  'in_review' => l.reqInReview,
  'needs_changes' => l.reqNeedsChanges,
  'approved' => l.reqApproved,
  'rejected' => l.reqRejected,
  _ => status,
};

String offerReasonLabel(AppLocalizations l, String reason) => switch (reason) {
  'company_suspended' => l.reasonCompanySuspended,
  'company_not_supplier' => l.reasonCompanyNotSupplier,
  'company_not_verified' => l.reasonCompanyNotVerified,
  'card_inactive' => l.reasonCardInactive,
  'card_blocked' => l.reasonCardInactive,
  'card_demo' => l.reasonCardDemo,
  'card_needs_review' => l.reasonCardNeedsReview,
  'card_gtin_unconfirmed' => l.reasonCardGtin,
  'price_missing' => l.reasonPriceMissing,
  'seller_sku_missing' => l.reasonSkuMissing,
  'vat_missing' => l.reasonVatMissing,
  _ => reason,
};

String eventLabel(AppLocalizations l, String action) => switch (action) {
  'created' => l.evCreated,
  'submitted' => l.evSubmitted,
  'approved' => l.evApproved,
  'changes_requested' => l.evChangesRequested,
  'rejected' => l.evRejected,
  'verification_lost' => l.evVerificationLost,
  'gtin_confirmed' => l.evGtinConfirmed,
  _ => action,
};
