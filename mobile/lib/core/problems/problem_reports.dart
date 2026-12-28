import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:familymed/core/api/api_config.dart';
import 'package:familymed/core/app_info.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef SendProblem = Future<void> Function(Map<String, Object> report);

/// Tells the developer where the app failed, and nothing else.
///
/// The text of an error is never kept: it can hold a name or a medicine. Only
/// its kind and the places in the program are.
class ProblemReports {
  ProblemReports({
    Future<File> Function()? file,
    SendProblem? send,
    this.version = '$appVersionName+$appBuildNumber',
  }) : _file = file ?? _ownFile,
       _send = send ?? _post;

  /// A failure in a loop must not fill the phone or the server.
  static const mostKinds = 20;
  static const mostTimes = 1000;
  static const mostFrames = 30;

  final Future<File> Function() _file;
  final SendProblem _send;
  final String version;

  final Map<String, Map<String, Object>> _waiting = {};
  Future<void> _work = Future.value();

  void listen() {
    final before = FlutterError.onError;
    FlutterError.onError = (details) {
      before?.call(details);
      if (!details.silent) unawaited(add(details.exception, details.stack));
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(add(error, stack));
      return false; // Still written to the phone's own log.
    };
  }

  /// Sends what an earlier run of the app left behind.
  Future<void> start() => _next(() async {
    for (final report in await _read()) {
      _merge(report);
    }
    await _sendAll();
  });

  Future<void> add(Object error, StackTrace? stack) => _next(() async {
    _merge(describe(error, stack));
    // Saved first: the app may not live long enough to send it.
    await _write();
    await _sendAll();
  });

  @visibleForTesting
  Map<String, Object> describe(Object error, StackTrace? stack) {
    final kind = error.runtimeType.toString().replaceAll(
      RegExp('[^A-Za-z0-9_\$<>, ?]'),
      '_',
    );
    return {
      'app_version': version,
      'kind': kind.length > 80 ? kind.substring(0, 80) : kind,
      'stack': [
        for (final line in const LineSplitter().convert('${stack ?? ''}'))
          if (_place.firstMatch(line) case final match?)
            '${match[1]!.trim()} (${match[2]})',
      ].take(mostFrames).toList(),
      'times': 1,
    };
  }

  static final _place = RegExp(
    r'^#\d+\s+([A-Za-z0-9_$<>.,=\[\]+*/%~&|^ -]{1,120}) '
    r'\(((?:package|dart):[A-Za-z0-9_./-]{1,100}(?::\d+){0,2})\)$',
  );

  void _merge(Map<String, Object> report) {
    final key = jsonEncode([
      report['app_version'],
      report['kind'],
      report['stack'],
    ]);
    final known = _waiting[key];
    if (known == null && _waiting.length >= mostKinds) return;
    final times = (known?['times'] as int? ?? 0) + (report['times']! as int);
    _waiting[key] = {...report, 'times': times > mostTimes ? mostTimes : times};
  }

  Future<void> _sendAll() async {
    for (final key in _waiting.keys.toList()) {
      try {
        await _send(_waiting[key]!);
      } on DioException catch (error) {
        // Refused for good: asking again would not help. Anything else waits.
        if (error.response?.statusCode != 422) return;
      }
      _waiting.remove(key);
      await _write();
    }
  }

  /// One after the other, and never a failure of its own.
  Future<void> _next(Future<void> Function() job) =>
      _work = _work.then((_) async {
        try {
          await job();
        } on Object {
          // There is nobody left to tell.
        }
      });

  Future<List<Map<String, Object>>> _read() async {
    final file = await _file();
    if (!file.existsSync()) return const [];
    try {
      return [
        for (final item in jsonDecode(await file.readAsString()) as List)
          Map<String, Object>.from(item as Map),
      ];
    } on Object {
      await file.delete(); // Half written when the app was stopped.
      return const [];
    }
  }

  Future<void> _write() async {
    final file = await _file();
    if (_waiting.isEmpty) {
      if (file.existsSync()) await file.delete();
    } else {
      await file.writeAsString(
        jsonEncode(_waiting.values.toList()),
        flush: true,
      );
    }
  }

  static Future<File> _ownFile() async => File(
    p.join((await getApplicationSupportDirectory()).path, 'problems.json'),
  );

  /// Without the account: the report belongs to nobody.
  static Future<void> _post(Map<String, Object> report) => Dio(
    BaseOptions(
      baseUrl: apiBaseUrl,
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 60),
    ),
  ).post<void>('/problems', data: report);
}
