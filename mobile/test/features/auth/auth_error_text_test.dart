import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/auth/presentation/auth_error_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('known sign-in problems are not shown in English to a Bangla reader', () {
    final bn = lookupAppLocalizations(const Locale('bn'));
    for (final code in [
      'NETWORK_ERROR',
      'INVALID_CREDENTIALS',
      'EMAIL_ALREADY_REGISTERED',
      'TOO_MANY_ATTEMPTS',
    ]) {
      final text = authErrorText(ApiError(code: code, message: 'English'), bn);
      expect(text, isNot(contains(RegExp('[A-Za-z]'))), reason: code);
    }
  });
}
