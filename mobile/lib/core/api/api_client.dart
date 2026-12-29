import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:familymed/core/api/api_config.dart';
import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/session_events.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/core/sync/api_activity_events.dart';

class ApiClient {
  ApiClient({
    required this.tokenStore,
    required this.sessionEvents,
    this.activityEvents,
    Dio? dio,
    Dio? refreshDio,
  }) : _dio = dio ?? Dio(_defaultOptions),
       _refreshDio = refreshDio ?? Dio(_defaultOptions) {
    _dio.interceptors.add(
      InterceptorsWrapper(onRequest: _onRequest, onError: _onError),
    );
  }

  final TokenStore tokenStore;
  final SessionEvents sessionEvents;
  final ApiActivityEvents? activityEvents;
  final Dio _dio;
  final Dio _refreshDio;
  Future<void>? _refreshFuture;

  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool skipAuth = false,
  }) async {
    try {
      final response = await _dio.get<T>(
        path,
        queryParameters: queryParameters,
        options: Options(extra: {'skipAuth': skipAuth}),
      );
      activityEvents?.notifySuccess();
      return response;
    } on DioException catch (error) {
      throw ApiError.fromDio(error);
    }
  }

  /// Bounded so a dead connection falls back to saved data. The long receive
  /// time covers a sleeping free server and the optional cloud reading.
  static final _defaultOptions = BaseOptions(
    baseUrl: apiBaseUrl,
    connectTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 120),
  );

  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    bool skipAuth = false,
  }) async {
    try {
      final response = await _dio.post<T>(
        path,
        data: data,
        options: Options(extra: {'skipAuth': skipAuth}),
      );
      activityEvents?.notifySuccess();
      return response;
    } on DioException catch (error) {
      throw ApiError.fromDio(error);
    }
  }

  Future<Uint8List> getBytes(String path) async {
    try {
      final response = await _dio.get<List<int>>(
        path,
        options: Options(
          responseType: ResponseType.bytes,
          extra: {'skipAuth': false},
        ),
      );
      activityEvents?.notifySuccess();
      return Uint8List.fromList(response.data ?? const <int>[]);
    } on DioException catch (error) {
      throw ApiError.fromDio(error);
    }
  }

  Future<Response<T>> delete<T>(String path) async {
    try {
      final response = await _dio.delete<T>(
        path,
        options: Options(extra: {'skipAuth': false}),
      );
      activityEvents?.notifySuccess();
      return response;
    } on DioException catch (error) {
      throw ApiError.fromDio(error);
    }
  }

  Future<Response<T>> put<T>(String path, {Object? data}) async {
    try {
      final response = await _dio.put<T>(
        path,
        data: data,
        options: Options(extra: {'skipAuth': false}),
      );
      activityEvents?.notifySuccess();
      return response;
    } on DioException catch (error) {
      throw ApiError.fromDio(error);
    }
  }

  Future<Response<T>> patch<T>(
    String path, {
    Object? data,
    bool skipAuth = false,
  }) async {
    try {
      final response = await _dio.patch<T>(
        path,
        data: data,
        options: Options(extra: {'skipAuth': skipAuth}),
      );
      activityEvents?.notifySuccess();
      return response;
    } on DioException catch (error) {
      throw ApiError.fromDio(error);
    }
  }

  Future<void> _onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.extra['skipAuth'] != true && !_isPublicAuthPath(options.path)) {
      final AuthTokens? tokens;
      try {
        tokens = await tokenStore.read();
      } on Object {
        // Uncaught here, the request would never finish.
        handler.reject(
          DioException(
            requestOptions: options,
            error: const ApiError(
              code: 'NETWORK_ERROR',
              message: 'Could not connect. Try again.',
            ),
          ),
        );
        return;
      }
      if (tokens != null) {
        options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
      }
    }
    handler.next(options);
  }

  Future<void> _onError(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final request = error.requestOptions;
    final canRefresh =
        error.response?.statusCode == 401 &&
        request.extra['skipAuth'] != true &&
        request.extra['authRetried'] != true &&
        !_isPublicAuthPath(request.path);
    if (!canRefresh) {
      handler.next(error);
      return;
    }

    try {
      final before = await tokenStore.read();
      if (before == null) {
        await _expireSession();
        throw _invalidToken();
      }

      final failedAuthorization = request.headers['Authorization']?.toString();
      if (failedAuthorization == 'Bearer ${before.accessToken}') {
        await _refreshOnce();
      }

      final latest = await tokenStore.read();
      if (latest == null) {
        throw _invalidToken();
      }

      request.headers['Authorization'] = 'Bearer ${latest.accessToken}';
      request.extra['authRetried'] = true;
      final response = await _dio.fetch<dynamic>(request);
      handler.resolve(response);
    } on ApiError catch (apiError) {
      handler.reject(
        DioException(
          requestOptions: request,
          response: error.response,
          type: DioExceptionType.badResponse,
          error: apiError,
        ),
      );
    } on Object {
      handler.reject(
        DioException(
          requestOptions: request,
          response: error.response,
          type: DioExceptionType.badResponse,
          error: _invalidToken(),
        ),
      );
    }
  }

  Future<void> _refreshOnce() {
    return _refreshFuture ??= _performRefresh().whenComplete(() {
      _refreshFuture = null;
    });
  }

  Future<void> _performRefresh() async {
    final tokens = await tokenStore.read();
    if (tokens == null) {
      await _expireSession();
      throw _invalidToken();
    }

    try {
      final response = await _refreshDio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refresh_token': tokens.refreshToken},
      );
      final accessToken = response.data?['access_token'] as String?;
      if (accessToken == null || accessToken.isEmpty) {
        throw _invalidToken();
      }
      // Signing out also ends the reminders, so a phone in use never has to.
      await tokenStore.write(
        tokens.copyWith(
          accessToken: accessToken,
          refreshToken: response.data?['refresh_token'] as String?,
        ),
      );
    } on Object catch (error) {
      if (error is DioException) {
        final status = error.response?.statusCode;
        // Only the server can end a session. A dropped connection, a sleeping
        // server or a rate limit must not sign the user out.
        if (status == null || status >= 500 || status == 429) {
          throw ApiError(
            code: 'NETWORK_ERROR',
            message: 'Could not connect. Try again.',
            statusCode: status ?? 503,
          );
        }
      }
      await _expireSession();
      if (error is ApiError) rethrow;
      throw _invalidToken();
    }
  }

  Future<void> _expireSession() async {
    await tokenStore.clear();
    sessionEvents.notifyExpired();
  }

  bool _isPublicAuthPath(String path) {
    return path.endsWith('/auth/register') ||
        path.endsWith('/auth/login') ||
        path.endsWith('/auth/refresh') ||
        path == '/auth/register' ||
        path == '/auth/login' ||
        path == '/auth/refresh';
  }

  ApiError _invalidToken() {
    return const ApiError(
      code: 'INVALID_TOKEN',
      message: 'Authentication is invalid or expired.',
      statusCode: 401,
    );
  }
}
