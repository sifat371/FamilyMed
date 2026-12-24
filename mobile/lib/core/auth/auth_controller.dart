import 'dart:async';

import 'package:familymed/core/api/api_client.dart';
import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_state.dart';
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
  }) : _repository = repository,
       _restoreWait = restoreWait,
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
  late final StreamSubscription<void> _expiredSubscription;

  Future<void> restore() async {
    state = const AuthState.loading();
    final tokens = await _tokenStore.read();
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
        await _tokenStore.clear();
      }
      if (mounted) state = AuthState.unauthenticated(error.message);
    }
  }

  Future<CurrentUser?> _readProfile() async {
    final store = _tokenStore;
    return store is SessionProfileStore
        ? (store as SessionProfileStore).readProfile()
        : null;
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
    await _tokenStore.clear();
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
