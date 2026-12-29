import 'package:familymed/app/app.dart';
import 'package:familymed/app/router.dart';
import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/features/auth/data/auth_repository.dart';
import 'package:familymed/features/auth/data/google_identity_service.dart';
import 'package:familymed/features/auth/domain/auth_session.dart';
import 'package:familymed/features/auth/domain/current_user.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/today/data/today_repository.dart';
import 'package:familymed/features/today/domain/dose_projection.dart';
import 'package:familymed/features/today/domain/today_member_group.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../prescriptions/support/prescription_fakes.dart';

const currentUser = CurrentUser(
  id: 'user-id',
  name: 'Sifat',
  email: 'sifat@example.com',
  preferredLanguage: 'en',
  timezone: 'Asia/Dhaka',
);

const amma = FamilyMember(
  id: 'member-id',
  name: 'Amma',
  relationship: 'mother',
  preferredLanguage: 'bn',
  timezone: 'Asia/Dhaka',
);

class FakeTokenStore implements TokenStore {
  FakeTokenStore([this.tokens]);

  AuthTokens? tokens;

  @override
  Future<void> clear() async => tokens = null;

  @override
  Future<AuthTokens?> read() async => tokens;

  @override
  Future<void> write(AuthTokens value) async => tokens = value;
}

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    this.loginError,
    this.registerError,
    this.meError,
  });

  ApiError? loginError;
  ApiError? registerError;
  ApiError? meError;
  int loginCalls = 0;
  int registerCalls = 0;

  static const session = AuthSession(
    user: currentUser,
    tokens: AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
  );

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    loginCalls++;
    if (loginError != null) throw loginError!;
    return session;
  }

  @override
  Future<AuthSession> googleSignIn({
    required String idToken,
    String? language,
  }) async => session;

  @override
  Future<void> linkGoogle({required String idToken}) async {}

  @override
  Future<CurrentUser> me() async {
    if (meError != null) throw meError!;
    return currentUser;
  }

  @override
  Future<AuthSession> register({
    required String name,
    required String email,
    required String password,
    String? language,
  }) async {
    registerCalls++;
    if (registerError != null) throw registerError!;
    return session;
  }
}

class FakeGoogleIdentityService implements GoogleIdentityService {
  @override
  Future<String> getIdToken() async => 'test-google-token';

  @override
  Future<void> signOut() async {}
}

class _FailingGoogle extends FakeGoogleIdentityService {
  @override
  Future<String> getIdToken() async => throw StateError('no account');
}

class FakeFamilyRepository implements FamilyRepository {
  FakeFamilyRepository(this.members);

  final List<FamilyMember> members;

  @override
  Future<List<FamilyMember>> listMembers() async => members;

  @override
  Future<FamilyMember> createMember({
    required String name,
    required String relationship,
    DateTime? dateOfBirth,
    required String preferredLanguage,
    required String timezone,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<FamilyMember> getMember(String id) {
    throw UnimplementedError();
  }

  @override
  Future<FamilyMember> updateMember(
    String id, {
    String? name,
    String? relationship,
    DateTime? dateOfBirth,
    String? preferredLanguage,
    String? timezone,
  }) {
    throw UnimplementedError();
  }
}

class EmptyTodayRepository implements TodayRepository {
  @override
  Future<List<DoseProjection>> cachedReminderDoses() async => const [];

  @override
  Future<TodayLoadResult> loadToday() async => const TodayLoadResult(
        groups: <TodayMemberGroup>[],
        isOffline: false,
      );

  @override
  Future<List<DoseProjection>> loadReminderDoses({int days = 30}) async =>
      const [];
}

ProviderContainer makeContainer({
  FakeTokenStore? tokenStore,
  FakeAuthRepository? authRepository,
  List<FamilyMember> members = const [],
  bool googleEnabled = false,
  GoogleIdentityService? google,
}) {
  return ProviderContainer(
    overrides: [
      googleSignInEnabledProvider.overrideWithValue(googleEnabled),
      prescriptionImagePickerProvider.overrideWithValue(FakeImagePicker()),
      tokenStoreProvider.overrideWithValue(tokenStore ?? FakeTokenStore()),
      authRepositoryProvider.overrideWithValue(
        authRepository ?? FakeAuthRepository(),
      ),
      googleIdentityServiceProvider.overrideWithValue(
        google ?? FakeGoogleIdentityService(),
      ),
      familyRepositoryProvider.overrideWithValue(FakeFamilyRepository(members)),
      todayRepositoryProvider.overrideWithValue(EmptyTodayRepository()),
    ],
  );
}

Future<void> pumpApp(
  WidgetTester tester,
  ProviderContainer container,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 860);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const FamilyMedApp(locale: Locale('en')),
    ),
  );
  await tester.pumpAndSettle();
}

String currentPath(ProviderContainer container) {
  return container.read(routerProvider).state.uri.path;
}

Finder createAccountButton() => find.widgetWithText(FilledButton, 'Create account');
Finder signInButton() => find.widgetWithText(FilledButton, 'Sign in');

void main() {
  testWidgets('Google is offered only when a client ID is built in', (
    tester,
  ) async {
    final container = makeContainer(googleEnabled: false);
    addTearDown(container.dispose);
    await pumpApp(tester, container);
    expect(find.byKey(const Key('welcomeGoogle')), findsNothing);
    expect(find.byKey(const Key('welcomeStart')), findsOneWidget);
  });

  testWidgets('Google signs in at one tap', (tester) async {
    final container = makeContainer(googleEnabled: true);
    addTearDown(container.dispose);
    await pumpApp(tester, container);
    expect(find.byKey(const Key('welcomeEmail')), findsOneWidget);
    await tester.tap(find.byKey(const Key('welcomeGoogle')));
    await tester.pumpAndSettle();
    expect(container.read(authControllerProvider).user?.email, 'sifat@example.com');
    expect(currentPath(container), '/today');
  });

  testWidgets('Google is also offered beside the email forms', (tester) async {
    for (final page in ['welcomeEmail', 'welcomeLogin']) {
      final container = makeContainer(googleEnabled: true);
      addTearDown(container.dispose);
      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester, container);
      await tester.tap(find.byKey(Key(page)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('authGoogle')));
      await tester.pumpAndSettle();
      expect(currentPath(container), '/today', reason: page);
    }
  });

  testWidgets('a failed Google sign-in says so and changes nothing', (
    tester,
  ) async {
    final container = makeContainer(
      googleEnabled: true,
      google: _FailingGoogle(),
    );
    addTearDown(container.dispose);
    await pumpApp(tester, container);
    await tester.tap(find.byKey(const Key('welcomeGoogle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('authError')), findsOneWidget);
    expect(currentPath(container), '/welcome');
  });

  testWidgets('welcome actions navigate to register and login', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(currentPath(container), '/register');

    container.read(routerProvider).go('/welcome');
    await tester.pumpAndSettle();
    await tester.tap(find.text('I already have an account'));
    await tester.pumpAndSettle();
    expect(currentPath(container), '/login');
  });

  testWidgets('auth screens can switch flows and return to welcome', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(currentPath(container), '/register');
    expect(find.byKey(const Key('authBack')), findsOneWidget);

    final switchToLogin = find.widgetWithText(TextButton, 'I already have an account');
    await tester.ensureVisible(switchToLogin);
    await tester.tap(switchToLogin);
    await tester.pumpAndSettle();
    expect(currentPath(container), '/login');
    expect(find.byKey(const Key('authBack')), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Create account'));
    await tester.pumpAndSettle();
    expect(currentPath(container), '/register');

    await tester.tap(find.byKey(const Key('authBack')));
    await tester.pumpAndSettle();
    expect(currentPath(container), '/welcome');

    await tester.tap(find.text('I already have an account'));
    await tester.pumpAndSettle();
    expect(currentPath(container), '/login');

    await tester.tap(find.byKey(const Key('authBack')));
    await tester.pumpAndSettle();
    expect(currentPath(container), '/welcome');
  });

  testWidgets('Android system back returns from auth screens to welcome', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(currentPath(container), '/register');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(currentPath(container), '/welcome');

    await tester.tap(find.text('I already have an account'));
    await tester.pumpAndSettle();
    expect(currentPath(container), '/login');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(currentPath(container), '/welcome');
  });

  testWidgets('seven-character password blocks registration', (tester) async {
    final authRepository = FakeAuthRepository();
    final container = makeContainer(authRepository: authRepository);
    addTearDown(container.dispose);
    await pumpApp(tester, container);
    container.read(routerProvider).go('/register');
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('registerName')), 'Sifat');
    await tester.enterText(
      find.byKey(const Key('registerEmail')),
      'sifat@example.com',
    );
    await tester.enterText(find.byKey(const Key('registerPassword')), '1234567');
    await tester.tap(createAccountButton());
    await tester.pumpAndSettle();

    expect(find.text('Password must be 8–128 characters.'), findsOneWidget);
    expect(authRepository.registerCalls, 0);
  });

  testWidgets('failed login preserves form values and shows error', (tester) async {
    final authRepository = FakeAuthRepository(
      loginError: const ApiError(
        code: 'INVALID_CREDENTIALS',
        message: 'Invalid email or password.',
        statusCode: 401,
      ),
    );
    final container = makeContainer(authRepository: authRepository);
    addTearDown(container.dispose);
    await pumpApp(tester, container);
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('loginEmail')),
      'sifat@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('loginPassword')),
      'password123',
    );
    await tester.tap(signInButton());
    await tester.pumpAndSettle();

    expect(find.text('Email or password is incorrect.'), findsOneWidget);
    expect(find.text('sifat@example.com'), findsOneWidget);
    expect(find.text('password123'), findsOneWidget);
    expect(authRepository.loginCalls, 1);
  });

  testWidgets('register success opens home', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);
    container.read(routerProvider).go('/register');
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('registerName')), 'Sifat');
    await tester.enterText(
      find.byKey(const Key('registerEmail')),
      'sifat@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('registerPassword')),
      'password123',
    );
    await tester.tap(createAccountButton());
    await tester.pumpAndSettle();

    expect(currentPath(container), '/today');
  });

  testWidgets('login with no members opens home', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('loginEmail')),
      'sifat@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('loginPassword')),
      'password123',
    );
    await tester.tap(signInButton());
    await tester.pumpAndSettle();

    expect(currentPath(container), '/today');
  });

  testWidgets('login with an existing member routes to today', (tester) async {
    final container = makeContainer(members: const [amma]);
    addTearDown(container.dispose);
    await pumpApp(tester, container);
    container.read(routerProvider).go('/login');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('loginEmail')),
      'sifat@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('loginPassword')),
      'password123',
    );
    await tester.tap(signInButton());
    await tester.pumpAndSettle();

    expect(currentPath(container), '/today');
  });

  testWidgets('unauthenticated protected route redirects to the start', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    container.read(routerProvider).go('/family/x');
    await tester.pumpAndSettle();

    expect(currentPath(container), '/welcome');
  });

  testWidgets('restored authenticated session with no members opens home', (tester) async {
    final container = makeContainer(
      tokenStore: FakeTokenStore(
        const AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
      ),
    );
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    expect(currentPath(container), '/today');
  });

  testWidgets('restored authenticated session leaves welcome for today', (tester) async {
    final container = makeContainer(
      tokenStore: FakeTokenStore(
        const AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
      ),
      members: const [amma],
    );
    addTearDown(container.dispose);
    await pumpApp(tester, container);

    expect(currentPath(container), '/today');
  });
}
