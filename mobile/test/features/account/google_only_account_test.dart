import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/auth_state.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/session_events.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/features/account/presentation/account_screen.dart';
import 'package:familymed/features/auth/data/auth_repository.dart';
import 'package:familymed/features/auth/data/google_identity_service.dart';
import 'package:familymed/features/auth/domain/auth_session.dart';
import 'package:familymed/features/auth/domain/current_user.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _googleOnlyUser = CurrentUser(
  id: 'user-g',
  name: 'Google Only',
  email: 'google-only@example.com',
  preferredLanguage: 'en',
  timezone: 'Asia/Dhaka',
  hasPassword: false,
  googleLinked: true,
);

class _NoTokens implements TokenStore {
  @override
  Future<void> clear() async {}
  @override
  Future<AuthTokens?> read() async => null;
  @override
  Future<void> write(AuthTokens tokens) async {}
}

class _UnusedAuthRepository implements AuthRepository {
  @override
  Future<AuthSession> googleSignIn({
    required String idToken,
    String? language,
  }) =>
      throw UnimplementedError();
  @override
  Future<void> linkGoogle({required String idToken}) =>
      throw UnimplementedError();
  @override
  Future<AuthSession> login({required String email, required String password}) =>
      throw UnimplementedError();
  @override
  Future<CurrentUser> me() async => _googleOnlyUser;
  @override
  Future<AuthSession> register({
    required String name,
    required String email,
    required String password,
    String? language,
  }) =>
      throw UnimplementedError();
}

class _SignedInAuth extends AuthController {
  _SignedInAuth()
      : super(
          repository: _UnusedAuthRepository(),
          tokenStore: _NoTokens(),
          sessionEvents: SessionEvents(),
        ) {
    state = const AuthState.authenticated(_googleOnlyUser);
  }
}

void main() {
  testWidgets(
      'Google-only user without a client ID is pointed to deletion help, not a dead Google flow',
      (tester) async {
    // Tall viewport so the whole lazy list is built; no scrolling needed.
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          googleSignInEnabledProvider.overrideWithValue(false),
          authControllerProvider.overrideWith((ref) => _SignedInAuth()),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AccountScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Account-deletion help stays reachable for everyone.
    expect(find.byKey(const Key('accountDeletionHelpButton')), findsOneWidget);
    // No Google link button in a build without a client ID.
    expect(find.byKey(const Key('linkGoogleButton')), findsNothing);

    final deleteButton = find.byKey(const Key('deleteAccountButton'));
    // Invoke the button's own handler: a hit-test on a scrolled ListView row
    // is not what this test is about.
    final button = tester.widget<TextButton>(deleteButton);
    expect(button.onPressed, isNotNull);
    button.onPressed!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    // The message sits above the delete button in a lazy list: scroll to it.
    expect(find.text(l10n.ctGoogleOnlyDeleteUnavailable), findsOneWidget);
    final gap =
        tester.getTopLeft(deleteButton).dy -
        tester.getBottomLeft(find.byKey(const Key('accountActionError'))).dy;
    expect(gap, inInclusiveRange(0, 40));
    expect(tester.takeException(), isNull);
  });
}
