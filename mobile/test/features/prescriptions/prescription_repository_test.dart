import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:familymed/core/api/api_client.dart';
import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/core/auth/auth_tokens.dart';
import 'package:familymed/core/auth/session_events.dart';
import 'package:familymed/core/auth/token_store.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

class _MemoryTokens implements TokenStore {
  @override
  Future<void> clear() async {}

  @override
  Future<AuthTokens?> read() async => AuthTokens(
        accessToken: 'access',
        refreshToken: 'refresh',
      );

  @override
  Future<void> write(AuthTokens value) async {}
}

const _rxJson = {
  'id': 'rx-1',
  'family_member_id': 'member-1',
  'status': 'needs_review',
  'prescription_date': null,
  'doctor_name': null,
  'facility_name': null,
  'engine': 'on_device',
  'created_at': '2026-12-23T10:00:00Z',
  'medicine_count': 0,
};

void main() {
  late Dio dio;
  late DioAdapter adapter;
  late ApiPrescriptionRepository repository;

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'));
    adapter = DioAdapter(dio: dio);
    final client = ApiClient(
      tokenStore: _MemoryTokens(),
      sessionEvents: SessionEvents(),
      dio: dio,
      refreshDio: Dio(BaseOptions(baseUrl: 'https://api.test/api/v1')),
    );
    repository = ApiPrescriptionRepository(client);
  });

  test('capabilities falls back to cloud unavailable on failure', () async {
    adapter.onGet('/capabilities', (server) => server.throws(
          500,
          DioException(requestOptions: RequestOptions(path: '/capabilities')),
        ));

    final caps = await repository.capabilities();
    expect(caps.cloudExtraction, isFalse);
  });

  test('capabilities reads cloud_extraction', () async {
    adapter.onGet(
      '/capabilities',
      (server) => server.reply(200, {'cloud_extraction': true}),
    );

    expect((await repository.capabilities()).cloudExtraction, isTrue);
  });

  test('upload sends creation_id and the image as multipart', () async {
    final dir = await Directory.systemTemp.createTemp('rx_test_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/rx.jpg')..writeAsBytesSync(Uint8List(64));

    late FormData sent;
    adapter.onPost(
      '/family-members/member-1/prescriptions',
      (server) => server.reply(201, _rxJson), data: Matchers.any);
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      sent = options.data as FormData;
      handler.next(options);
    }));

    final prescription = await repository.upload(
      'member-1',
      imagePath: file.path,
      creationId: 'creation-abc',
    );

    expect(prescription.id, 'rx-1');
    expect(sent.fields.single.key, 'creation_id');
    expect(sent.fields.single.value, 'creation-abc');
    expect(sent.files.single.key, 'image');
  });

  test('upload refuses an oversized photo before sending anything', () async {
    final dir = await Directory.systemTemp.createTemp('rx_big_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/big.jpg')
      ..writeAsBytesSync(Uint8List(maxPrescriptionUploadBytes + 1));

    await expectLater(
      repository.upload('member-1', imagePath: file.path, creationId: 'c'),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'IMAGE_TOO_LARGE')),
    );
  });

  test('extract sends engine, ocr text and consent; empty result is a success', () async {
    late Map<String, dynamic> body;
    adapter.onPost(
      '/prescriptions/rx-1/extract',
      (server) => server.reply(200, {..._rxJson, 'extractions': <dynamic>[]}), data: Matchers.any);
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      body = Map<String, dynamic>.from(options.data as Map);
      handler.next(options);
    }));

    final prescription = await repository.extract(
      'rx-1',
      engine: 'on_device',
      ocrText: 'Tab. Metformin 500 1+0+1',
    );

    expect(body['engine'], 'on_device');
    expect(body['ocr_text'], 'Tab. Metformin 500 1+0+1');
    expect(body['cloud_consent'], isFalse);
    expect(prescription.extractions, isEmpty);
  });

  test('extraction failure codes surface as ApiError', () async {
    adapter.onPost(
      '/prescriptions/rx-1/extract',
      (server) => server.reply(429, {
        'error': {'code': 'EXTRACTION_RATE_LIMITED', 'message': 'Slow down.'},
      }), data: Matchers.any);

    await expectLater(
      repository.extract('rx-1', engine: 'cloud', cloudConsent: true),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'EXTRACTION_RATE_LIMITED')),
    );
  });

  test('confirm sends creation_id and parses extraction and medication', () async {
    late Map<String, dynamic> body;
    adapter.onPost(
      '/extractions/ext-1/confirm',
      (server) => server.reply(200, {
        'extraction': {
          'id': 'ext-1',
          'prescription_id': 'rx-1',
          'position': 0,
          'raw_text': 'Tab. Metformin 500',
          'confidence': 'likely',
          'status': 'confirmed',
          'candidates': <dynamic>[],
        },
        'medication': {
          'id': 'med-1',
          'family_member_id': 'member-1',
          'medicine_master_id': null,
          'display_name': 'Metformin',
          'strength': '500 mg',
          'dosage_form': 'tablet',
          'status': 'draft',
          'start_date': '2026-12-23',
          'end_date': '2027-01-22',
          'prescription_id': 'rx-1',
          'extraction_id': 'ext-1',
        },
      }), data: Matchers.any);
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      body = Map<String, dynamic>.from(options.data as Map);
      handler.next(options);
    }));

    final result = await repository.confirm(
      'ext-1',
      creationId: 'confirm-1',
      displayName: ' Metformin ',
      strength: '500 mg',
      startDate: DateTime(2026, 12, 23),
      endDate: DateTime(2027, 1, 22),
    );

    expect(body['creation_id'], 'confirm-1');
    expect(body['display_name'], 'Metformin');
    expect(body['start_date'], '2026-12-23');
    expect(body['end_date'], '2027-01-22');
    expect(result.extraction.isConfirmed, isTrue);
    expect(result.medicationId, 'med-1');
    expect(result.medicationStatus, 'draft');
  });

  test('image bytes are fetched into memory', () async {
    adapter.onGet(
      '/prescriptions/rx-1/image',
      (server) => server.reply(200, 'abc'),
    );

    final bytes = await repository.fetchImageBytes('rx-1');
    expect(String.fromCharCodes(bytes), contains('abc'));
  });

  test('delete calls the endpoint', () async {
    var called = false;
    adapter.onDelete('/prescriptions/rx-1', (server) {
      called = true;
      return server.reply(204, null);
    });

    await repository.delete('rx-1');
    expect(called, isTrue);
  });
}
