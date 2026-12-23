import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/l10n/app_localizations.dart';

const _notFoundCodes = {
  'CANDIDATE_NOT_FOUND',
  'PRESCRIPTION_NOT_FOUND',
  'EXTRACTION_NOT_FOUND',
  'PRESCRIPTION_IMAGE_NOT_FOUND',
};

const _imageTooLargeCodes = {'IMAGE_TOO_LARGE', 'IMAGE_TOO_LARGE_DIMENSIONS'};

/// Friendly, localized text for prescription API errors. Raw server text is never shown.
String prescriptionErrorMessage(AppLocalizations l10n, Object error) {
  if (error is! ApiError) return l10n.rxErrorGeneric;
  final code = error.code;
  if (code == 'NETWORK_ERROR') return l10n.networkError;
  if (_notFoundCodes.contains(code) || error.statusCode == 404) {
    return l10n.rxErrorNotFound;
  }
  if (code == 'IMAGE_TOO_LARGE_DIMENSIONS') return l10n.rxErrorImageDimensions;
  if (_imageTooLargeCodes.contains(code) || error.statusCode == 413) {
    return l10n.rxErrorImageTooLarge;
  }
  return switch (code) {
    'IMAGE_UNSUPPORTED_TYPE' => l10n.rxErrorImageType,
    'IMAGE_UNREADABLE' => l10n.rxErrorImageUnreadable,
    'IMAGE_EMPTY' => l10n.rxErrorImageEmpty,
    'CREATION_ID_CONFLICT' => l10n.rxErrorCreationConflict,
    'EXTRACTION_IN_PROGRESS' => l10n.rxErrorInProgress,
    'EXTRACTION_ALREADY_RESOLVED' => l10n.rxErrorAlreadyResolved,
    'CLOUD_EXTRACTION_UNAVAILABLE' ||
    'CLOUD_CONSENT_REQUIRED' => l10n.rxErrorCloud,
    'EXTRACTION_RATE_LIMITED' => l10n.rxFailureRateLimitBody,
    _ => l10n.rxErrorGeneric,
  };
}
