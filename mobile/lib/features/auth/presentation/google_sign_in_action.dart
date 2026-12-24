import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/features/auth/data/google_identity_service.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Null when signed in, empty when the user changed their mind, otherwise what
/// to tell them.
Future<String?> signInWithGoogle(WidgetRef ref, AppLocalizations l10n) async {
  final identity = ref.read(googleIdentityServiceProvider);
  final auth = ref.read(authControllerProvider.notifier);
  try {
    await auth.googleSignIn(
      idToken: await identity.getIdToken(),
      language: l10n.localeName,
    );
    return null;
  } on GoogleSignInException catch (error) {
    return error.code == GoogleSignInExceptionCode.canceled
        ? ''
        : l10n.googleSignInFailed;
  } on ApiError catch (error) {
    return error.code == 'NETWORK_ERROR'
        ? l10n.networkError
        : l10n.googleSignInFailed;
  } on Object {
    return l10n.googleSignInFailed;
  }
}
