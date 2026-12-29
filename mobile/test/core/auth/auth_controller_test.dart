import 'dart:async';

import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_controller.dart';
import 'package:familymed/core/auth/auth_state.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/session_events.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/features/auth/data/auth_repository.dart';
import 'package:familymed/features/auth/domain/auth_session.dart';
import 'package:familymed/features/auth/domain/current_user.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const user = CurrentUser(
  id: 'user-id',
  name: 'Sifat',
  email: 'sifat@example.com',
  preferredLanguage: 'en',
  timezone: 'Asia/Dhaka',
);

class FakeTokenStore implements TokenStore {
  FakeTokenStore([this.tokens]);

  AuthTokens? tokens;
  int clearCount = 0;

  @override
  Future<void> clear() async {
    clearCount++;
    tokens = null;
  }

  @override
  Future<AuthTokens?> read() async => tokens;

  @override
  Future<void> write(AuthTokens value) async {
    tokens = value;
  }
}

class FakeAuthRepository implements AuthRepository {
  @override
  Future<AuthSession> googleSignIn({
    required String idToken,
    String? language,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> linkGoogle({required String idToken}) =>
      throw UnimplementedError();

  FakeAuthRepository({this.meResult = user, this.meError});

  final CurrentUser meResult;
  final ApiError? meError;

  @override
  Future<CurrentUser> me() async {
    if (meError != null) throw meError!;
    return meResult;
  }

  @override
  Future<AuthSession> login({required String email, required String password}) async {
    return const AuthSession(
      user: user,
      tokens: AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
    );
  }

  @override
  Future<AuthSession> register({
    required String name,
    required String email,
    required String password,
    String? language,
  }) async {
    return const AuthSession(
      user: user,
      tokens: AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
    );
  }
}

void main() {
  test('restore without stored tokens becomes unauthenticated', () async {
    final store = FakeTokenStore();
    final events = SessionEvents();
    addTearDown(events.dispose);
    final controller = AuthController(
      repository: FakeAuthRepository(),
      tokenStore: store,
      sessionEvents: events,
    );
    addTearDown(controller.dispose);

    await controller.restore();

    expect(controller.state.status, AuthStatus.unauthenticated);
  });

  test('restore with valid stored tokens becomes authenticated', () async {
    final store = FakeTokenStore(
      const AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
    );
    final events = SessionEvents();
    addTearDown(events.dispose);
    final controller = AuthController(
      repository: FakeAuthRepository(),
      tokenStore: store,
      sessionEvents: events,
    );
    addTearDown(controller.dispose);

    await controller.restore();

    expect(controller.state.status, AuthStatus.authenticated);
    expect(controller.state.user, user);
  });

  test('invalid restored session clears tokens', () async {
    final store = FakeTokenStore(
      const AuthTokens(accessToken: 'expired', refreshToken: 'bad-refresh'),
    );
    final events = SessionEvents();
    addTearDown(events.dispose);
    final controller = AuthController(
      repository: FakeAuthRepository(
        meError: const ApiError(
          code: 'INVALID_TOKEN',
          message: 'Authentication is invalid or expired.',
          statusCode: 401,
        ),
      ),
      tokenStore: store,
      sessionEvents: events,
    );
    addTearDown(controller.dispose);

    await controller.restore();

    expect(controller.state.status, AuthStatus.unauthenticated);
    expect(store.tokens, isNull);
    expect(store.clearCount, 1);
  });

  test('login stores session and logout clears it', () async {
    final store = FakeTokenStore();
    final events = SessionEvents();
    addTearDown(events.dispose);
    final controller = AuthController(
      repository: FakeAuthRepository(),
      tokenStore: store,
      sessionEvents: events,
    );
    addTearDown(controller.dispose);

    await controller.login(email: 'sifat@example.com', password: 'password123');
    expect(controller.state.status, AuthStatus.authenticated);
    expect(store.tokens?.accessToken, 'access');

    await controller.logout();
    expect(controller.state.status, AuthStatus.unauthenticated);
    expect(store.tokens, isNull);
  });

  test('expired session event clears tokens and auth state', () async {
    final store = FakeTokenStore(
      const AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
    );
    final events = SessionEvents();
    addTearDown(events.dispose);
    final controller = AuthController(
      repository: FakeAuthRepository(),
      tokenStore: store,
      sessionEvents: events,
    );
    addTearDown(controller.dispose);
    await controller.restore();

    events.notifyExpired();
    await Future<void>.delayed(Duration.zero);

    expect(controller.state.status, AuthStatus.unauthenticated);
    expect(store.tokens, isNull);
  });

  group('server cannot be reached at start', () {
    const tokens = AuthTokens(accessToken: 'access', refreshToken: 'refresh');

    Future<AuthController> restore(
      _ProfileTokenStore store,
      FakeAuthRepository repository,
    ) async {
      final events = SessionEvents();
      addTearDown(events.dispose);
      final controller = AuthController(
        repository: repository,
        tokenStore: store,
        sessionEvents: events,
        restoreWait: const Duration(milliseconds: 20),
      );
      addTearDown(controller.dispose);
      await controller.restore();
      return controller;
    }

    test('offline or failing server keeps the user signed in', () async {
      for (final error in const [
        ApiError(code: 'NETWORK_ERROR', message: 'x'),
        ApiError(code: 'NETWORK_ERROR', message: 'x', statusCode: 503),
      ]) {
        final store = _ProfileTokenStore(tokens, user);
        final controller = await restore(
          store,
          FakeAuthRepository(meError: error),
        );
        expect(controller.state.status, AuthStatus.authenticated);
        expect(controller.state.user?.id, user.id);
        expect(store.tokens, isNotNull);
      }
    });

    test('a sleeping server does not hold the user on the splash', () async {
      final controller = await restore(
        _ProfileTokenStore(tokens, user),
        _HangingAuthRepository(),
      );
      expect(controller.state.status, AuthStatus.authenticated);
    });

    test('a rejected session still signs out and forgets the profile', () async {
      final store = _ProfileTokenStore(tokens, user);
      final controller = await restore(
        store,
        FakeAuthRepository(
          meError: const ApiError(
            code: 'INVALID_TOKEN',
            message: 'x',
            statusCode: 401,
          ),
        ),
      );
      expect(controller.state.status, AuthStatus.unauthenticated);
      expect(store.tokens, isNull);
      expect(store.profile, isNull);
    });
  });

  group('the phone cannot give back the saved session at start', () {
    Future<AuthController> restore(TokenStore store) async {
      final events = SessionEvents();
      addTearDown(events.dispose);
      final controller = AuthController(
        repository: FakeAuthRepository(),
        tokenStore: store,
        sessionEvents: events,
        storageWait: const Duration(milliseconds: 20),
      );
      addTearDown(controller.dispose);
      await controller.restore();
      return controller;
    }

    test('a lost key asks the user to sign in, and signing in works', () async {
      final store = _BrokenTokenStore(failures: 99);
      final controller = await restore(store);
      expect(controller.state.status, AuthStatus.unauthenticated);
      expect(store.clearCount, 1);

      await controller.login(email: 'a@example.com', password: 'password123');
      expect(controller.state.status, AuthStatus.authenticated);
    });

    test('it opens even when the storage cannot be cleared', () async {
      final store = _BrokenTokenStore(failures: 99, clearFails: true);
      final controller = await restore(store);
      expect(controller.state.status, AuthStatus.unauthenticated);
    });

    test('one failed read does not sign the user out', () async {
      final store = _BrokenTokenStore(failures: 1);
      final controller = await restore(store);
      expect(controller.state.status, AuthStatus.authenticated);
      expect(store.clearCount, 0);
    });

    test('storage that never answers is left alone but not waited for',
        () async {
      final store = _BrokenTokenStore(hangs: true);
      final controller = await restore(store);
      expect(controller.state.status, AuthStatus.unauthenticated);
      expect(store.clearCount, 0);
    });

    test('an answer that cannot be read still opens the app', () async {
      final events = SessionEvents();
      addTearDown(events.dispose);
      final controller = AuthController(
        repository: _UnreadableAuthRepository(),
        tokenStore: FakeTokenStore(
          const AuthTokens(accessToken: 'access', refreshToken: 'refresh'),
        ),
        sessionEvents: events,
      );
      addTearDown(controller.dispose);
      await controller.restore();
      expect(controller.state.status, AuthStatus.unauthenticated);
    });
  });
}

class _BrokenTokenStore extends FakeTokenStore {
  _BrokenTokenStore({
    this.failures = 0,
    this.hangs = false,
    this.clearFails = false,
  }) : super(const AuthTokens(accessToken: 'access', refreshToken: 'refresh'));

  int failures;
  final bool hangs;
  final bool clearFails;

  @override
  Future<AuthTokens?> read() async {
    if (hangs) return Completer<AuthTokens?>().future;
    if (failures-- > 0) throw PlatformException(code: 'BadPaddingException');
    return super.read();
  }

  @override
  Future<void> clear() async {
    if (clearFails) throw PlatformException(code: 'Exception encountered');
    await super.clear();
  }
}

class _UnreadableAuthRepository extends FakeAuthRepository {
  @override
  Future<CurrentUser> me() async => throw const FormatException('not a user');
}

class _HangingAuthRepository extends FakeAuthRepository {
  @override
  Future<CurrentUser> me() => Completer<CurrentUser>().future;
}

class _ProfileTokenStore extends FakeTokenStore implements SessionProfileStore {
  _ProfileTokenStore(super.tokens, this.profile);

  CurrentUser? profile;

  @override
  Future<void> clear() async {
    await super.clear();
    profile = null;
  }

  @override
  Future<CurrentUser?> readProfile() async => profile;

  @override
  Future<void> writeProfile(CurrentUser user) async => profile = user;
}
