import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/features/auth/domain/current_user.dart';

abstract interface class TokenStore {
  Future<AuthTokens?> read();
  Future<void> write(AuthTokens tokens);
  Future<void> clear();
}

/// The signed-in user's own profile, kept beside the tokens so the app opens
/// without a network. It is never proof of a session: the server decides that.
/// Clearing the tokens clears it too.
abstract interface class SessionProfileStore {
  Future<CurrentUser?> readProfile();
  Future<void> writeProfile(CurrentUser user);
}
