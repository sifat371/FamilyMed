import 'dart:convert';

import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/features/auth/domain/current_user.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureTokenStore implements TokenStore, SessionProfileStore {
  SecureTokenStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _accessKey = 'familymed.access_token';
  static const _refreshKey = 'familymed.refresh_token';
  static const _profileKey = 'familymed.session_profile';

  /// Secure storage on some phones never answers.
  static const _wait = Duration(seconds: 5);

  final FlutterSecureStorage _storage;

  /// Tokens the phone refused to save. Signing in still works until the app
  /// closes, instead of failing on a phone with broken secure storage.
  AuthTokens? _unsaved;

  @override
  Future<AuthTokens?> read() async {
    final unsaved = _unsaved;
    if (unsaved != null) return unsaved;
    final values = await Future.wait([
      _storage.read(key: _accessKey),
      _storage.read(key: _refreshKey),
    ]);
    final accessToken = values[0];
    final refreshToken = values[1];
    if (accessToken == null || refreshToken == null) {
      if (accessToken != null || refreshToken != null) {
        await clear();
      }
      return null;
    }
    return AuthTokens(accessToken: accessToken, refreshToken: refreshToken);
  }

  @override
  Future<void> write(AuthTokens tokens) async {
    try {
      await Future.wait([
        _storage.write(key: _accessKey, value: tokens.accessToken),
        _storage.write(key: _refreshKey, value: tokens.refreshToken),
      ]).timeout(_wait);
      _unsaved = null;
    } on Object {
      try {
        await clear().timeout(_wait); // Never leave half of one session beside another.
      } on Object {
        // Nothing more can be done with this storage.
      }
      _unsaved = tokens;
    }
  }

  @override
  Future<void> clear() async {
    _unsaved = null;
    await Future.wait([
      _storage.delete(key: _accessKey),
      _storage.delete(key: _refreshKey),
      _storage.delete(key: _profileKey),
    ]);
  }

  @override
  Future<CurrentUser?> readProfile() async {
    try {
      final raw = await _storage.read(key: _profileKey);
      if (raw == null) return null;
      return CurrentUser.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } on Object {
      return null; // Unreadable: the app only needs a network at this start.
    }
  }

  @override
  Future<void> writeProfile(CurrentUser user) =>
      _storage.write(key: _profileKey, value: jsonEncode(user.toJson()));
}
