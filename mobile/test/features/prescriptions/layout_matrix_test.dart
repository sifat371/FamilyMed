import 'dart:io';

import 'package:familymed/core/api/api_error.dart';
import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/ocr/prescription_text_reader.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_detail_screen.dart';
import 'package:familymed/features/prescriptions/presentation/prescription_list_screen.dart';
import 'package:familymed/features/prescriptions/presentation/process_prescription_screen.dart';
import 'package:familymed/features/prescriptions/presentation/readable_check_screen.dart';
import 'package:familymed/features/prescriptions/presentation/scan_prescription_screen.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'support/prescription_fakes.dart';

/// Layout matrix: every prescription screen at 360x640 with 1.5x text, in English and Bangla.
/// Any RenderFlex overflow fails the test automatically.

class _Family implements FamilyRepository {
  @override
  Future<FamilyMember> getMember(String id) async => FamilyMember(
    id: id,
    name: 'Rahim',
    relationship: 'father',
    preferredLanguage: 'en',
    timezone: 'Asia/Dhaka',
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _History extends FakePrescriptionRepository {
  _History(this.items);

  final List<Prescription> items;

  @override
  Future<List<Prescription>> listForMember(String memberId) async => items;
}

void _size(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _app({
  required PrescriptionRepository repository,
  required String initial,
  PrescriptionScanInput? input,
  Locale locale = const Locale('en'),
  FakeImagePicker? picker,
}) {
  final store = PrescriptionTempStore(
    () async => Directory.systemTemp.createTempSync('rx_layout_'),
  );
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/family/:memberId/prescriptions',
        builder: (context, state) =>
            PrescriptionListScreen(memberId: state.pathParameters['memberId']!),
      ),
      GoRoute(
        path: '/family/:memberId/prescriptions/new',
        builder: (context, state) =>
            ScanPrescriptionScreen(memberId: state.pathParameters['memberId']!),
      ),
      GoRoute(
        path: '/family/:memberId/prescriptions/check',
        builder: (context, state) => ReadableCheckScreen(
          memberId: state.pathParameters['memberId']!,
          input: input ?? state.extra! as PrescriptionScanInput,
        ),
      ),
      GoRoute(
        path: '/family/:memberId/prescriptions/process',
        builder: (context, state) => ProcessPrescriptionScreen(
          memberId: state.pathParameters['memberId']!,
          input: input ?? state.extra! as PrescriptionScanInput,
        ),
      ),
      GoRoute(
        path: '/prescriptions/:prescriptionId',
        builder: (context, state) => PrescriptionDetailScreen(
          prescriptionId: state.pathParameters['prescriptionId']!,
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
      prescriptionImagePickerProvider.overrideWithValue(
        picker ?? FakeImagePicker(),
      ),
      prescriptionTextReaderProvider.overrideWithValue(FakeTextReader()),
      familyRepositoryProvider.overrideWithValue(_Family()),
      prescriptionTempStoreProvider.overrideWithValue(store),
    ],
    child: MaterialApp.router(
      locale: locale,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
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

PrescriptionScanInput _input() {
  final dir = Directory.systemTemp.createTempSync('rx_layout_photo_');
  final file = File('${dir.path}/rx_layout.jpg')..writeAsBytesSync(onePixelPng);
  return PrescriptionScanInput(imagePath: file.path, creationId: 'cid-layout');
}

const _locales = [Locale('en'), Locale('bn')];

void main() {
  for (final locale in _locales) {
    final tag = locale.languageCode;

    testWidgets('[$tag] scan screen fits at 360x640 with 1.5x text', (
      tester,
    ) async {
      _size(tester);
      await tester.pumpWidget(
        _app(
          repository: FakePrescriptionRepository(),
          initial: '/family/member-1/prescriptions/new',
          locale: locale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('[$tag] readable check fits at 360x640 with 1.5x text', (
      tester,
    ) async {
      _size(tester);
      await tester.pumpWidget(
        _app(
          repository: FakePrescriptionRepository(),
          initial: '/family/member-1/prescriptions/check',
          input: _input(),
          locale: locale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    final failures = <String, ({Object? uploadError, Object? extractError})>{
      'offline': (
        uploadError: const ApiError(code: 'NETWORK_ERROR', message: 'x'),
        extractError: null,
      ),
      'image too large': (
        uploadError: const ApiError(
          code: 'IMAGE_TOO_LARGE',
          message: 'x',
          statusCode: 413,
        ),
        extractError: null,
      ),
      'image dimensions': (
        uploadError: const ApiError(
          code: 'IMAGE_TOO_LARGE_DIMENSIONS',
          message: 'x',
          statusCode: 422,
        ),
        extractError: null,
      ),
      'image type': (
        uploadError: const ApiError(
          code: 'IMAGE_UNSUPPORTED_TYPE',
          message: 'x',
          statusCode: 422,
        ),
        extractError: null,
      ),
      'image unreadable': (
        uploadError: const ApiError(
          code: 'IMAGE_UNREADABLE',
          message: 'x',
          statusCode: 422,
        ),
        extractError: null,
      ),
      'image empty': (
        uploadError: const ApiError(
          code: 'IMAGE_EMPTY',
          message: 'x',
          statusCode: 422,
        ),
        extractError: null,
      ),
      'creation conflict': (
        uploadError: const ApiError(
          code: 'CREATION_ID_CONFLICT',
          message: 'x',
          statusCode: 409,
        ),
        extractError: null,
      ),
      'extraction failed': (
        uploadError: null,
        extractError: const ApiError(code: 'EXTRACTION_FAILED', message: 'x'),
      ),
      'rate limited': (
        uploadError: null,
        extractError: const ApiError(
          code: 'EXTRACTION_RATE_LIMITED',
          message: 'x',
        ),
      ),
      'extraction in progress': (
        uploadError: null,
        extractError: const ApiError(
          code: 'EXTRACTION_IN_PROGRESS',
          message: 'x',
          statusCode: 409,
        ),
      ),
      'already resolved': (
        uploadError: null,
        extractError: const ApiError(
          code: 'EXTRACTION_ALREADY_RESOLVED',
          message: 'x',
          statusCode: 409,
        ),
      ),
      'not found': (
        uploadError: const ApiError(
          code: 'PRESCRIPTION_NOT_FOUND',
          message: 'x',
          statusCode: 404,
        ),
        extractError: null,
      ),
    };
    for (final entry in failures.entries) {
      testWidgets(
        '[$tag] processing: ${entry.key} fits at 360x640 with 1.5x text',
        (tester) async {
          _size(tester);
          final repo = FakePrescriptionRepository();
          if (entry.value.uploadError != null) {
            repo.uploadErrors.add(entry.value.uploadError!);
          }
          if (entry.value.extractError != null) {
            repo.extractErrors.add(entry.value.extractError!);
          }
          await tester.pumpWidget(
            _app(
              repository: repo,
              initial: '/family/member-1/prescriptions/process',
              input: _input(),
              locale: locale,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byKey(const Key('processingFailure')), findsOneWidget);
        },
      );
    }

    testWidgets(
      '[$tag] processing: nothing found fits at 360x640 with 1.5x text',
      (tester) async {
        _size(tester);
        await tester.pumpWidget(
          _app(
            repository: FakePrescriptionRepository(),
            initial: '/family/member-1/prescriptions/process',
            input: _input(),
            locale: locale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('processingFailure')), findsOneWidget);
      },
    );

    testWidgets('[$tag] history list fits at 360x640 with 1.5x text', (
      tester,
    ) async {
      _size(tester);
      final rx = prescriptionWith(const []);
      await tester.pumpWidget(
        _app(
          repository: _History([rx, rx]),
          initial: '/family/member-1/prescriptions',
          locale: locale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('[$tag] detail screen fits at 360x640 with 1.5x text', (
      tester,
    ) async {
      _size(tester);
      final repo = FakePrescriptionRepository(
        extractions: [
          extraction(
            id: 'ext-1',
            memberMedicationId: 'med-1',
            status: 'confirmed',
          ),
          extraction(id: 'ext-2', position: 1, status: 'pending'),
        ],
      );
      await tester.pumpWidget(
        _app(repository: repo, initial: '/prescriptions/rx-1', locale: locale),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
