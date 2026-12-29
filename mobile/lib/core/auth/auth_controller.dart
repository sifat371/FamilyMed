import 'dart:async';

import 'package:familymed/core/api/api_client.dart';
import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_state.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/session_events.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/core/storage/secure_token_store.dart';
import 'package:familymed/core/sync/api_activity_events.dart';
import 'package:familymed/features/auth/data/auth_repository.dart';
import 'package:familymed/features/auth/domain/current_user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AuthController extends StateNotifier<AuthState> {
  AuthController({
    required AuthRepository repository,
    required TokenStore tokenStore,
    required SessionEvents sessionEvents,
    Duration restoreWait = const Duration(seconds: 6),
    Duration storageWait = const Duration(seconds: 5),
  }) : _repository = repository,
       _restoreWait = restoreWait,
       _storageWait = storageWait,
       _tokenStore = tokenStore,
       _sessionEvents = sessionEvents,
       super(const AuthState.loading()) {
    _expiredSubscription = _sessionEvents.expired.listen((_) {
      unawaited(_expireSession());
    });
  }

  final AuthRepository _repository;
  final TokenStore _tokenStore;
  final SessionEvents _sessionEvents;

  /// How long to wait for a slow server before opening with the saved profile.
  final Duration _restoreWait;

  /// How long the phone's secure storage may take to answer.
  final Duration _storageWait;
  late final StreamSubscription<void> _expiredSubscription;

  Future<void> restore() async {
    state = const AuthState.loading();
    final tokens = await _readTokens();
    if (!mounted) return;
    if (tokens == null) {
      state = const AuthState.unauthenticated();
      return;
    }

    final saved = await _readProfile();
    if (!mounted) return;
    final check = _checkSession(saved);
    if (saved == null) return check;
    await Future.any([check, Future<void>.delayed(_restoreWait)]);
    if (mounted && state.status == AuthStatus.loading) {
      state = AuthState.authenticated(saved);
    }
  }

  /// A phone can lose the key to its secure storage, for example after an
  /// update. The saved session is then gone, and the way on is to sign in.
  Future<AuthTokens?> _readTokens() async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        return await _tokenStore.read().timeout(_storageWait);
      } on TimeoutException {
        return null; // May be readable next time, so nothing is removed.
      } on Object {
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
    }
    await _forgetSession();
    return null;
  }

  /// Never throws: storage that cannot be cleared must not hold up the app.
  Future<void> _forgetSession() async {
    try {
      await _tokenStore.clear().timeout(_storageWait);
    } on Object {
      return;
    }
  }

  Future<void> _checkSession(CurrentUser? saved) async {
    try {
      final user = await _repository.me();
      // The user may have signed out while a slow check was running.
      if (!mounted || state.status == AuthStatus.unauthenticated) return;
      final current = state.user;
      if (current != null && current.id != user.id) return;
      state = AuthState.authenticated(user);
      await _saveProfile(user);
    } on ApiError catch (error) {
      if (!mounted) return;
      if (saved != null && _serverUnreachable(error)) {
        // Offline is not signed out: cached doses and queued actions still work.
        if (state.status == AuthStatus.loading) {
          state = AuthState.authenticated(saved);
        }
        return;
      }
      if (error.code == 'INVALID_TOKEN') {
        await _forgetSession();
      }
      if (mounted) state = AuthState.unauthenticated(error.message);
    } on Object {
      // An answer this version cannot read. Opening beats waiting forever.
      if (!mounted || state.status != AuthStatus.loading) return;
      state = saved == null
          ? const AuthState.unauthenticated()
          : AuthState.authenticated(saved);
    }
  }

  Future<CurrentUser?> _readProfile() async {
    final store = _tokenStore;
    if (store is! SessionProfileStore) return null;
    try {
      return await (store as SessionProfileStore).readProfile().timeout(
        _storageWait,
      );
    } on Object {
      return null; // Only a copy: the server knows who this is.
    }
  }

  Future<void> _saveProfile(CurrentUser user) async {
    final store = _tokenStore;
    if (store is! SessionProfileStore) return;
    try {
      await (store as SessionProfileStore).writeProfile(user);
    } on Object {
      return; // Signing in must not fail because of this copy.
    }
  }

  static bool _serverUnreachable(ApiError error) {
    final status = error.statusCode;
    return status == null
        ? error.code == 'NETWORK_ERROR'
        : status >= 500 || status == 429;
  }

  /// [language] is what the person was reading; a new account keeps it.
  Future<CurrentUser> register({
    required String name,
    required String email,
    required String password,
    String? language,
  }) async {
    try {
      final session = await _repository.register(
        name: name,
        email: email,
        password: password,
        language: language,
      );
      await _tokenStore.write(session.tokens);
      await _saveProfile(session.user);
      state = AuthState.authenticated(session.user);
      return session.user;
    } on ApiError catch (error) {
      state = AuthState.unauthenticated(error.message);
      rethrow;
    }
  }

  Future<CurrentUser> login({
    required String email,
    required String password,
  }) async {
    try {
      final session = await _repository.login(email: email, password: password);
      await _tokenStore.write(session.tokens);
      await _saveProfile(session.user);
      state = AuthState.authenticated(session.user);
      return session.user;
    } on ApiError catch (error) {
      state = AuthState.unauthenticated(error.message);
      rethrow;
    }
  }

  Future<CurrentUser> googleSignIn({
    required String idToken,
    String? language,
  }) async {
    try {
      final session = await _repository.googleSignIn(
        idToken: idToken,
        language: language,
      );
      await _tokenStore.write(session.tokens);
      await _saveProfile(session.user);
      state = AuthState.authenticated(session.user);
      return session.user;
    } on ApiError catch (error) {
      state = AuthState.unauthenticated(error.message);
      rethrow;
    }
  }

  Future<void> logout() async {
    await _tokenStore.clear();
    state = const AuthState.unauthenticated();
  }

  void updateCurrentUser(CurrentUser user) {
    if (state.user?.id != user.id) return;
    state = AuthState.authenticated(user);
    unawaited(_saveProfile(user));
  }

  Future<void> _expireSession() async {
    await _forgetSession();
    if (!mounted) return;
    state = const AuthState.unauthenticated();
  }

  @override
  void dispose() {
    _expiredSubscription.cancel();
    super.dispose();
  }
}

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

final sessionEventsProvider = Provider<SessionEvents>((ref) {
  final events = SessionEvents();
  ref.onDispose(events.dispose);
  return events;
});

final apiActivityEventsProvider = Provider<ApiActivityEvents>((ref) {
  final events = ApiActivityEvents();
  ref.onDispose(events.dispose);
  return events;
});

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    tokenStore: ref.watch(tokenStoreProvider),
    sessionEvents: ref.watch(sessionEventsProvider),
    activityEvents: ref.watch(apiActivityEventsProvider),
  );
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return ApiAuthRepository(ref.watch(apiClientProvider));
});

final authControllerProvider = StateNotifierProvider<AuthController, AuthState>(
  (ref) {
    final controller = AuthController(
      repository: ref.watch(authRepositoryProvider),
      tokenStore: ref.watch(tokenStoreProvider),
      sessionEvents: ref.watch(sessionEventsProvider),
    );
    unawaited(controller.restore());
    return controller;
  },
);
