import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:familymed/core/api/api_client.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/session_events.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/core/database/app_database.dart';
import 'package:familymed/core/notifications/notification_scheduler.dart';
import 'package:familymed/features/family/data/care_inbox.dart';
import 'package:familymed/features/family/domain/care_event.dart';
import 'package:flutter_test/flutter_test.dart';

class _Tokens implements TokenStore {
  @override
  Future<void> clear() async {}

  @override
  Future<AuthTokens?> read() async =>
      const AuthTokens(accessToken: 'access', refreshToken: 'refresh');

  @override
  Future<void> write(AuthTokens value) async {}
}

/// Keeps every event until the phone says it was heard.
class _Server implements HttpClientAdapter {
  List<Map<String, dynamic>> events = [];
  String stamp = 'a';
  bool loseReceipt = false;
  final received = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object? body;
    if (options.path.endsWith('/received')) {
      if (loseReceipt) {
        throw DioException.connectionError(
          requestOptions: options,
          reason: 'gone',
        );
      }
      final ids = ((options.data as Map)['ids'] as List).cast<String>();
      received.addAll(ids);
      events.removeWhere((event) => ids.contains(event['id']));
    } else if (options.path.endsWith('/plan-stamp')) {
      body = {'stamp': stamp};
    } else {
      body = events;
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _Phone implements CareNotifier {
  bool allowed = true;
  final shown = <String>[];

  @override
  Future<bool> showCareNotice(
    String eventId, {
    required String title,
    required String body,
  }) async {
    if (allowed) shown.add('$title. $body');
    return allowed;
  }
}

Map<String, dynamic> _missed(String id, {String status = 'missed'}) => {
  'id': id,
  'kind': 'dose_not_marked',
  'created_at': '2026-12-28T03:00:00Z',
  'family_name': 'Home',
  'family_member_name': 'Amma',
  'actor_name': null,
  'doses': [
    {'medication_name': 'Napa', 'status': status},
  ],
};

void main() {
  late _Server server;
  late _Phone phone;
  late AppDatabase database;
  late int refreshed;
  late CareInbox inbox;

  setUp(() {
    server = _Server();
    phone = _Phone();
    database = AppDatabase.forTesting(NativeDatabase.memory());
    refreshed = 0;
    final dio = Dio(BaseOptions(baseUrl: 'https://test.local'))
      ..httpClientAdapter = server;
    inbox = CareInbox(
      client: ApiClient(
        tokenStore: _Tokens(),
        sessionEvents: SessionEvents(),
        dio: dio,
        refreshDio: dio,
      ),
      database: database,
      notifier: phone,
      userId: 'user-1',
      refreshReminders: () async => refreshed++,
      languageCode: () => 'en',
    );
  });
  tearDown(() => database.close());

  test('an unmarked medicine is told once, and never called "missed"', () async {
    server.events = [_missed('e1')];
    await inbox.check();
    await inbox.check();
    expect(phone.shown, hasLength(1));
    expect(phone.shown.single, contains('has not marked'));
    expect(phone.shown.single.toLowerCase(), isNot(contains('missed')));
    expect(server.received, ['e1']);
  });

  test('a lost receipt does not make the phone say it twice', () async {
    server
      ..events = [_missed('e1')]
      ..loseReceipt = true;
    await inbox.check();
    server.loseReceipt = false;
    await inbox.check();
    expect(phone.shown, hasLength(1));
    expect(server.received, ['e1']);
  });

  test('a phone that blocks notifications has not heard it', () async {
    server.events = [_missed('e1')];
    phone.allowed = false;
    await inbox.check();
    expect(server.received, isEmpty);
    phone.allowed = true;
    await inbox.check();
    expect(phone.shown, hasLength(1));
  });

  test('a medicine marked meanwhile alarms nobody', () async {
    server.events = [_missed('e1', status: 'taken')];
    await inbox.check();
    expect(phone.shown, isEmpty);
    expect(server.received, ['e1']);
  });

  test('reminders follow a change on another phone, once', () async {
    expect(await inbox.check(), isTrue);
    expect(await inbox.check(), isFalse);
    server.stamp = 'b';
    expect(await inbox.check(), isTrue);
    expect(refreshed, 2);
  });

  test('every notice exists in Bangla without English words', () {
    for (final kind in [
      'dose_not_marked',
      'person_joined',
      'person_left',
      'removed',
    ]) {
      final event = CareEvent(
        id: 'e',
        kind: kind,
        createdAt: DateTime.utc(2026, 12, 28),
        familyName: 'বাড়ি',
        memberName: 'আম্মা',
        actorName: 'মিতু',
        doses: const [(medicine: 'নাপা', status: 'missed')],
      );
      final notice = event.notice('bn')!;
      expect(notice.title + notice.body, isNot(matches('[A-Za-z]')));
      expect(event.notice('en'), isNotNull);
    }
  });
}
