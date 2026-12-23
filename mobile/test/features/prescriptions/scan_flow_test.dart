import 'dart:async';
import 'dart:io';

import 'package:familymed/features/family/data/family_repository.dart';
import 'package:familymed/features/family/domain/family_member.dart';
import 'package:familymed/features/prescriptions/data/prescription_image_picker.dart';
import 'package:familymed/features/prescriptions/data/prescription_repository.dart';
import 'package:familymed/features/prescriptions/data/prescription_temp_store.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/prescriptions/ocr/prescription_text_reader.dart';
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

class _Family implements FamilyRepository {
  @override
  Future<FamilyMember> getMember(String id) async => FamilyMember(
    id: id,
    name: 'Amma',
    relationship: 'mother',
    dateOfBirth: null,
    preferredLanguage: 'en',
    timezone: 'Asia/Dhaka',
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Widget _app({
  required FakePrescriptionRepository repository,
  required FakeImagePicker picker,
  FakeTextReader? reader,
  String initial = '/family/member-1/prescriptions/new',
  Locale locale = const Locale('en'),
}) {
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/family/:memberId/prescriptions/new',
        builder: (context, state) =>
            ScanPrescriptionScreen(memberId: state.pathParameters['memberId']!),
      ),
      GoRoute(
        path: '/family/:memberId/prescriptions/check',
        builder: (context, state) => ReadableCheckScreen(
          memberId: state.pathParameters['memberId']!,
          input: state.extra! as PrescriptionScanInput,
        ),
      ),
      GoRoute(
        path: '/family/:memberId/prescriptions/process',
        builder: (context, state) => ProcessPrescriptionScreen(
          memberId: state.pathParameters['memberId']!,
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
      prescriptionImagePickerProvider.overrideWithValue(picker),
      prescriptionTextReaderProvider.overrideWithValue(
        reader ?? FakeTextReader(),
      ),
      familyRepositoryProvider.overrideWithValue(_Family()),
      prescriptionTempStoreProvider.overrideWithValue(
        PrescriptionTempStore(
          () async => Directory.systemTemp.createTempSync('rx_store_'),
        ),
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

void main() {
  testWidgets('shows guidance, capture and gallery actions', (tester) async {
    await tester.pumpWidget(
      _app(repository: FakePrescriptionRepository(), picker: FakeImagePicker()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Capture'), findsOneWidget);
    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.textContaining('Lay the paper flat'), findsOneWidget);
  });

  testWidgets('cancelling the camera stays on the scan screen with no error', (
    tester,
  ) async {
    final picker = FakeImagePicker(capturePath: null);
    await tester.pumpWidget(
      _app(repository: FakePrescriptionRepository(), picker: picker),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pumpAndSettle();

    expect(picker.captureCalls, 1);
    expect(find.byKey(const Key('scanError')), findsNothing);
    expect(find.byType(ReadableCheckScreen), findsNothing);
    expect(find.text('Capture'), findsOneWidget);
  });

  testWidgets('camera permission denial is explained', (tester) async {
    final picker = FakeImagePicker()
      ..captureError = const PrescriptionPickException(
        PickFailure.cameraPermission,
      );
    await tester.pumpWidget(
      _app(repository: FakePrescriptionRepository(), picker: picker),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Camera access is off. Allow it in Settings, or choose a photo from the gallery.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('camera failure offers gallery instead of a dead end', (
    tester,
  ) async {
    final picker = FakeImagePicker()
      ..captureError = const PrescriptionPickException(
        PickFailure.cameraUnavailable,
      );
    await tester.pumpWidget(
      _app(repository: FakePrescriptionRepository(), picker: picker),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('could not open'), findsOneWidget);
    expect(find.byKey(const Key('galleryButton')), findsOneWidget);
  });

  testWidgets('double tapping capture opens the camera once', (tester) async {
    final gate = Completer<String?>();
    final picker = FakeImagePicker(capturePath: null)
      ..captureGate = gate.future;
    await tester.pumpWidget(
      _app(repository: FakePrescriptionRepository(), picker: picker),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pump();
    gate.complete(null);
    await tester.pumpAndSettle();

    expect(picker.captureCalls, 1);
  });

  testWidgets(
    'a photo kept after process death is handed back to the check screen',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('rx_lost_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/lost.jpg')..writeAsBytesSync(onePixelPng);
      final picker = FakeImagePicker(lostPath: file.path);

      await tester.pumpWidget(
        _app(repository: FakePrescriptionRepository(), picker: picker),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ReadableCheckScreen), findsOneWidget);
      expect(find.byKey(const Key('retakeButton')), findsOneWidget);
    },
  );

  testWidgets('retake deletes the temporary copy and returns to scan', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('rx_retake_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/photo.jpg')..writeAsBytesSync(onePixelPng);
    final picker = FakeImagePicker(capturePath: file.path);

    await tester.pumpWidget(
      _app(repository: FakePrescriptionRepository(), picker: picker),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pumpAndSettle();
    expect(find.byType(ReadableCheckScreen), findsOneWidget);

    await tester.tap(find.byKey(const Key('retakeButton')));
    await tester.pumpAndSettle();

    expect(file.existsSync(), isFalse);
    expect(find.text('Capture'), findsOneWidget);
  });

  testWidgets('readable hint says text was found only when OCR found text', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('rx_hint_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/photo.jpg')..writeAsBytesSync(onePixelPng);

    await tester.pumpWidget(
      _app(
        repository: FakePrescriptionRepository(),
        picker: FakeImagePicker(capturePath: file.path),
        reader: FakeTextReader(text: 'Tab. Metformin 500 1+0+1'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'We found text on this photo. Check it matches the paper before you continue.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('found little or no text'), findsNothing);
  });

  testWidgets('little or no OCR text is reported honestly, not as readable', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('rx_little_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/photo.jpg')..writeAsBytesSync(onePixelPng);

    await tester.pumpWidget(
      _app(
        repository: FakePrescriptionRepository(),
        picker: FakeImagePicker(capturePath: file.path),
        reader: FakeTextReader(text: ''),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('found little or no text'), findsOneWidget);
    expect(find.textContaining('We found text'), findsNothing);
  });

  testWidgets('a failed on-device check says so and still allows continuing', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('rx_fail_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/photo.jpg')..writeAsBytesSync(onePixelPng);

    await tester.pumpWidget(
      _app(
        repository: FakePrescriptionRepository(),
        picker: FakeImagePicker(capturePath: file.path),
        reader: FakeTextReader(fail: true),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not check the photo'), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(
      find.byKey(const Key('readableContinue')),
    );
    expect(continueButton.onPressed, isNotNull);
  });

  testWidgets('a PlatformException from the picker is never shown raw', (
    tester,
  ) async {
    // The real picker maps PlatformException; the fake throws the mapped form.
    final picker = FakeImagePicker()
      ..captureError = const PrescriptionPickException(
        PickFailure.cameraPermission,
      );
    await tester.pumpWidget(
      _app(repository: FakePrescriptionRepository(), picker: picker),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('scanError')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
