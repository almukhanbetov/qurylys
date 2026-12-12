import '../l10n.dart';
import 'api_exception.dart';

/// A sentence for the person, in the interface language. Server messages are
/// English and technical, so they are never shown as they are.
String errorText(AppLocalizations l, Object error) {
  if (error is! ApiException) return l.errorGeneric;
  switch (error.code) {
    case 'invalid_credentials':
      return l.errInvalidCredentials;
    case 'invalid_code':
      return l.errInvalidCode;
    case 'wrong_password':
      return l.errWrongPassword;
    case 'invalid_password':
      return l.errInvalidPassword;
    case 'invalid_contact':
      return l.errInvalidContact;
    case 'channel_unavailable':
    case 'delivery_unavailable':
      return l.errChannelUnavailable;
    case 'too_many_requests':
    case 'too_many_requests_open':
      return l.errRateLimited;
    case 'company_context_mismatch':
      return l.errCompanyContext;
    case 'company_suspended':
      return l.errCompanySuspended;
    case 'bin_taken':
      return l.errBinTaken;
    case 'invalid_bin':
      return l.errInvalidBin;
    case 'document_required':
      return l.errDocumentRequired;
    case 'company_incomplete':
      return l.errCompanyIncomplete;
    case 'verification_not_editable':
    case 'verification_conflict':
    case 'verification_exists':
    case 'company_in_review':
      return l.errVerificationState;
    case 'offer_conflict':
    case 'catalog_request_conflict':
    case 'card_conflict':
      return l.errVersionConflict;
    case 'offer_exists':
      return l.errOfferExists;
    case 'seller_sku_taken':
      return l.errSkuTaken;
    case 'offer_not_publishable':
    case 'published_offer_incomplete':
      return l.errNotPublishable;
    case 'card_unavailable':
      return l.errCardUnavailable;
    case 'catalog_request_not_editable':
      return l.errRequestNotEditable;
    case 'gtin_exists':
      return l.errGtinExists;
    case 'not_supplier':
      return l.errNotSupplier;
    case 'brand_not_allowed':
      return l.errBrandNotAllowed;
    case 'already_member':
      return l.errAlreadyMember;
    case 'last_owner':
      return l.errLastOwner;
  }
  switch (error.failure) {
    case ApiFailure.offline:
      return l.offlineBody;
    case ApiFailure.unauthorized:
      return l.sessionExpiredBody;
    case ApiFailure.forbidden:
      return l.forbiddenBody;
    case ApiFailure.notFound:
      return l.notFoundBody;
    case ApiFailure.conflict:
      return l.errVersionConflict;
    case ApiFailure.rateLimited:
      return l.errRateLimited;
    case ApiFailure.invalid:
      if (error.code.startsWith('invalid_')) return l.errInvalidField(error.code.substring(8));
      return l.errInvalidInput;
    case ApiFailure.server:
      return l.errorGeneric;
  }
}
