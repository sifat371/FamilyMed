import 'dart:async';
import 'dart:io';

import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/ocr/prescription_text_reader.dart';
import 'package:familymed/features/prescriptions/presentation/process_prescription_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/prescription_fakes.dart';

class _Family implements FamilyRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<File> _photo(String name) async {
  final dir = Directory.systemTemp.createTempSync('rx_proc_');
  addTearDown(() => dir.deleteSync(recursive: true));
  return File('${dir.path}/$name')..writeAsBytesSync(onePixelPng);
}

Widget _app({
  required FakePrescriptionRepository repository,
  required PrescriptionScanInput input,
  FakeTextReader? reader,
  Locale locale = const Locale('en'),
}) {
  final router = GoRouter(
    initialLocation: '/start',
    routes: [
      GoRoute(
        path: '/start',
        builder: (context, state) => Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => context.push('/process', extra: input),
              child: const Text('GO'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/process',
        builder: (context, state) => ProcessPrescriptionScreen(
          memberId: 'member-1',
          input: state.extra! as PrescriptionScanInput,
        ),
      ),
      GoRoute(
        path: '/prescriptions/:prescriptionId/review',
        builder: (context, state) => const Scaffold(body: Text('REVIEW')),
      ),
      GoRoute(
        path: '/family/:memberId/medications/new',
        builder: (context, state) => const Scaffold(body: Text('MANUAL')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      prescriptionRepositoryProvider.overrideWithValue(repository),
      prescriptionTextReaderProvider.overrideWithValue(
        reader ?? FakeTextReader(),
      ),
      familyRepositoryProvider.overrideWithValue(_Family()),
      // Our temp store owns only files in the photo's own directory with the rx_ prefix.
      prescriptionTempStoreProvider.overrideWithValue(
        PrescriptionTempStore(() async => File(input.imagePath).parent),
      ),
    ],
    child: MaterialApp.router(
      locale: locale,
      routerConfig: router,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('bn')],
    ),
  );
}

/// Opens the processing screen with a known OCR result so reading is skipped.
Future<void> _start(
  WidgetTester tester,
  FakePrescriptionRepository repo, {
  String? ocr = 'Tab. Metformin 500 1+0+1',
  String creationId = 'scan-1',
  String? path,
}) async {
  final file = path == null ? await _photo('rx_p.jpg') : File(path);
  await tester.pumpWidget(
    _app(
      repository: repo,
      input: PrescriptionScanInput(
        imagePath: file.path,
        creationId: creationId,
        ocrText: ocr,
      ),
    ),
  );
  await tester.tap(find.text('GO'));
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('success uploads once then extracts on device and opens review', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await _start(tester, repo);

    expect(repo.uploadCreationIds, ['scan-1']);
    expect(repo.extractCalls.single.engine, 'on_device');
    expect(repo.extractCalls.single.ocrText, 'Tab. Metformin 500 1+0+1');
    expect(repo.extractCalls.single.cloudConsent, isFalse);
    expect(find.text('REVIEW'), findsOneWidget);
  });

  testWidgets('offline shows an offline state with Retry and Add manually', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository()
      ..uploadErrors.add(
        const ApiError(code: 'NETWORK_ERROR', message: 'Offline'),
      );
    await _start(tester, repo);

    expect(find.text('You seem to be offline'), findsOneWidget);
    expect(find.byKey(const Key('processingRetry')), findsOneWidget);
    expect(find.byKey(const Key('processingAddManually')), findsOneWidget);
  });

  testWidgets('retry after an upload failure reuses the same creation_id', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository(
      extractions: [extraction()],
    )..uploadErrors.add(const ApiError(code: 'UPLOAD_FAILED', message: 'Boom'));
    await _start(tester, repo, creationId: 'stable-42');

    expect(find.text("The photo didn't upload"), findsOneWidget);
    await _tapKey(tester, 'processingRetry');

    expect(repo.uploadCreationIds, ['stable-42', 'stable-42']);
    expect(find.text('REVIEW'), findsOneWidget);
  });

  testWidgets(
    'extraction in progress offers Refresh that only re-reads, never re-uploads or re-reads',
    (tester) async {
      final repo = FakePrescriptionRepository(extractions: [extraction()])
        ..extractErrors.add(
          const ApiError(
            code: 'EXTRACTION_IN_PROGRESS',
            message: 'busy',
            statusCode: 409,
          ),
        );
      await _start(tester, repo, creationId: 'busy-1');

      expect(find.byKey(const Key('processingRetry')), findsNothing);
      expect(find.byKey(const Key('processingRefresh')), findsOneWidget);
      final uploadsBefore = repo.uploadCreationIds.length;
      final extractsBefore = repo.extractCalls.length;

      await _tapKey(tester, 'processingRefresh');

      expect(
        repo.uploadCreationIds.length,
        uploadsBefore,
        reason: 'refresh never re-uploads',
      );
      expect(
        repo.extractCalls.length,
        extractsBefore,
        reason: 'refresh never re-runs extraction',
      );
      expect(find.text('REVIEW'), findsOneWidget);
    },
  );

  testWidgets('creation id conflict offers a new scan, never a Retry loop', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository(extractions: [extraction()])
      ..uploadErrors.add(
        const ApiError(
          code: 'CREATION_ID_CONFLICT',
          message: 'raw server text',
          statusCode: 409,
        ),
      );
    await _start(tester, repo, creationId: 'clash-1');

    expect(find.byKey(const Key('processingRetry')), findsNothing);
    expect(find.byKey(const Key('processingNewScan')), findsOneWidget);
    expect(find.textContaining('raw server text'), findsNothing);
  });

  testWidgets('extraction failure is distinct from upload failure', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository()
      ..extractErrors.add(
        const ApiError(code: 'EXTRACTION_FAILED', message: 'Boom'),
      );
    await _start(tester, repo);

    expect(find.text("We couldn't read this prescription"), findsOneWidget);
    expect(find.text("The photo didn't upload"), findsNothing);
    // No cloud is offered when the cloud capability is off.
    expect(find.byKey(const Key('readWithCloud')), findsNothing);
  });

  testWidgets('rate limit is its own state and never offers cloud', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository(cloud: true)
      ..extractErrors.add(
        const ApiError(code: 'EXTRACTION_RATE_LIMITED', message: 'Slow'),
      );
    await _start(tester, repo);

    expect(find.text('Please wait a little'), findsOneWidget);
    expect(find.byKey(const Key('readWithCloud')), findsNothing);
    expect(find.byKey(const Key('processingRetry')), findsOneWidget);
  });

  testWidgets('nothing found is a success state with Retry and Add manually', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository(extractions: const []);
    await _start(tester, repo);

    expect(find.text("We couldn't find any medicines"), findsOneWidget);
    expect(find.byKey(const Key('processingAddManually')), findsOneWidget);
    expect(find.text('REVIEW'), findsNothing);
  });

  testWidgets('cloud is offered after failure, and only runs after consent', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository(cloud: true, extractions: const []);
    await _start(tester, repo);

    expect(find.byKey(const Key('readWithCloud')), findsOneWidget);
    await _tapKey(tester, 'readWithCloud');
    expect(find.text('Send this photo to cloud AI?'), findsOneWidget);
    await _tapKey(tester, 'cloudConsentCancel');

    expect(repo.extractCalls.where((call) => call.engine == 'cloud'), isEmpty);
    expect(find.byKey(const Key('processingFailure')), findsOneWidget);
  });

  testWidgets('agreeing to cloud sends consent and no on-device text', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository(cloud: true, extractions: const []);
    await _start(tester, repo);

    await _tapKey(tester, 'readWithCloud');
    await _tapKey(tester, 'cloudConsentAgree');

    final cloud = repo.extractCalls
        .where((call) => call.engine == 'cloud')
        .single;
    expect(cloud.cloudConsent, isTrue);
    expect(cloud.ocrText, isNull);
    expect(repo.uploadCreationIds.length, 1, reason: 'no second upload');
  });

  testWidgets(
    'retry keeps the engine the user chose, never silently switches to on-device',
    (tester) async {
      final repo = FakePrescriptionRepository(
        cloud: true,
        extractions: const [],
      );
      await _start(tester, repo);

      await _tapKey(tester, 'readWithCloud');
      await _tapKey(tester, 'cloudConsentAgree');
      await _tapKey(tester, 'processingRetry');

      final engines = repo.extractCalls.map((call) => call.engine).toList();
      expect(engines, ['on_device', 'cloud', 'cloud']);
    },
  );

  testWidgets('retry cannot be double-tapped into a second request', (
    tester,
  ) async {
    final repo = FakePrescriptionRepository(extractions: const [])
      ..extractErrors.add(
        const ApiError(code: 'EXTRACTION_FAILED', message: 'Boom'),
      );
    await _start(tester, repo);
    expect(repo.extractCalls.length, 1);

    // Hold the retry in flight so the second tap lands while it is still running.
    final gate = Completer<void>();
    repo.extractGate = gate.future;
    await tester.tap(find.byKey(const Key('processingRetry')));
    await tester.pump();
    // While the retry runs, the controls are gone, so a second tap cannot start another request.
    expect(find.byKey(const Key('processingRetry')), findsNothing);
    expect(find.byKey(const Key('processingStage')), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();

    expect(repo.extractCalls.length, 2, reason: 'one original plus one retry');
  });

  testWidgets('temporary photo is deleted after success', (tester) async {
    final photo = await _photo('rx_done.jpg');
    final repo = FakePrescriptionRepository(extractions: [extraction()]);
    await _start(tester, repo, path: photo.path);

    expect(find.text('REVIEW'), findsOneWidget);
    expect(photo.existsSync(), isFalse);
  });
}
