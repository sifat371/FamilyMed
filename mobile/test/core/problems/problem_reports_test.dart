import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:familymed/core/problems/problem_reports.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory folder;
  late File file;
  late List<Map<String, Object>> sent;
  Object? failure;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('problems');
    file = File('${folder.path}/problems.json');
    sent = [];
    failure = null;
  });
  tearDown(() => folder.deleteSync(recursive: true));

  ProblemReports reports() => ProblemReports(
    file: () async => file,
    version: '1.0.0+2',
    send: (report) async {
      if (failure case final Object error) throw error;
      sent.add(report);
    },
  );

  final offline = DioException(requestOptions: RequestOptions());
  final stack = StackTrace.fromString('''
#0      _HomeState.save.<anonymous closure> (package:familymed/home.dart:12:3)
Napa 500 mg
#1      Amma's note (file:///home/amma/secret.dart:1:1)
<asynchronous suspension>
#2      _rootRun (dart:async/zone.dart:1525:13)
''');

  test('the words of an error never leave the phone', () async {
    await reports().add(StateError('Amma could not save Napa 500 mg'), stack);
    expect(sent.single, {
      'app_version': '1.0.0+2',
      'kind': 'StateError',
      'stack': [
        '_HomeState.save.<anonymous closure> (package:familymed/home.dart:12:3)',
        '_rootRun (dart:async/zone.dart:1525:13)',
      ],
      'times': 1,
    });
    expect(file.existsSync(), isFalse);
  });

  test('without a connection it is kept, counted and sent next time', () async {
    failure = offline;
    final first = reports();
    await first.add(StateError('a'), stack);
    await first.add(StateError('b'), stack);
    expect(file.readAsStringSync(), isNot(contains('Napa')));
    failure = null;
    await reports().start();
    expect(sent.single['times'], 2);
    expect(file.existsSync(), isFalse);
  });

  test('a failure in a loop stays small', () async {
    failure = offline;
    final all = reports();
    for (var i = 0; i < 60; i++) {
      await all.add(
        StateError(''),
        StackTrace.fromString('#0      f$i (package:familymed/a.dart:1:1)'),
      );
    }
    expect(jsonDecode(file.readAsStringSync()), hasLength(20));
  });

  test('a refused report and a broken file are let go', () async {
    failure = DioException(
      requestOptions: RequestOptions(),
      response: Response(requestOptions: RequestOptions(), statusCode: 422),
    );
    await reports().add(StateError(''), stack);
    expect(file.existsSync(), isFalse);
    file.writeAsStringSync('[{"kind": "Sta');
    await reports().start();
    expect(file.existsSync(), isFalse);
  });

  test(
    'it hears what nobody caught, and the usual handler still runs',
    () async {
      final flutterBefore = FlutterError.onError;
      final platformBefore = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = flutterBefore;
        PlatformDispatcher.instance.onError = platformBefore;
      });
      var usual = 0;
      FlutterError.onError = (_) => usual++;
      reports().listen();
      FlutterError.onError!(
        FlutterErrorDetails(exception: StateError(''), stack: stack),
      );
      expect(
        PlatformDispatcher.instance.onError!(ArgumentError(), stack),
        false,
      );
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(usual, 1);
      expect(sent.map((report) => report['kind']), [
        'StateError',
        'ArgumentError',
      ]);
    },
  );
}
