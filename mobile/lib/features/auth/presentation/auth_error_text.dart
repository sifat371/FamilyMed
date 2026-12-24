import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/l10n/app_localizations.dart';

/// Why signing in or up did not work, in the reader's language.
String authErrorText(ApiError error, AppLocalizations l10n) =>
    switch (error.code) {
      'NETWORK_ERROR' => l10n.networkError,
      'INVALID_CREDENTIALS' => l10n.wrongCredentials,
      'EMAIL_ALREADY_REGISTERED' => l10n.emailTaken,
      'TOO_MANY_ATTEMPTS' => l10n.tooManyAttempts,
      _ => error.message,
    };
