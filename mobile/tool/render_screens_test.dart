// Draws the main screens to PNG files, to look at a design change in seconds:
//   flutter test tool/render_screens_test.dart
// Output: build/screens/. Not part of the test suite; it checks nothing.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:familymed/features/auth/data/google_identity_service.dart';
import 'package:familymed/features/family/data/sharing_repository.dart';
import 'package:familymed/features/family/domain/family_circle.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/prescriptions/domain/prescription.dart';
import 'package:familymed/features/schedules/domain/medication_schedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/features/prescriptions/support/prescription_fakes.dart';
import '../test/support/fake_family.dart';

Future<void> _loadFonts() async {
  // The test runner sits somewhere under <flutter>/bin/cache.
  var cache = File(Platform.resolvedExecutable).parent;
  while (cache.path.split('/').last != 'cache') {
    cache = cache.parent;
  }
  final icons = File(
    '${cache.path}/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  await (FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync()))))
      .load();
  final font = FontLoader('AnekBangla');
  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    font.addFont(rootBundle.load('assets/fonts/AnekBangla-$weight.ttf'));
  }
  await font.load();
}

enum _Day { due, late, calm, empty }

TestApp _app(String language, _Day day, {bool signedIn = true}) {
  final bn = language == 'bn';
  final family = FakeFamily(language: language);
  if (day != _Day.empty) {
    final amma = family.addMember(bn ? 'আম্মা' : 'Amma');
    final abba = family.addMember(
      bn ? 'আব্বা' : 'Abba',
      relationship: 'father',
    );
    final napa = family.addMedicine(
      amma,
      'Napa',
      strength: '500 mg',
      stock: MedicineStock(
        unit: 'tablet',
        left: 4,
        runsOutOn: DateTime.now().add(const Duration(days: 4)),
        buySoon: true,
      ),
    );
    final seclo = family.addMedicine(amma, 'Seclo', strength: '20 mg');
    final losartan = family.addMedicine(
      amma,
      'Losartan',
      strength: '50 mg',
      times: ['08:00', '20:00'],
      instruction: '1+0+1',
    );
    family.addMedicine(
      amma,
      'Alendronate',
      strength: '70 mg',
      status: 'paused',
      repeat: const ScheduleRepeat(kind: RepeatKind.weekdays, weekdays: {5}),
    );
    final his = family.addMedicine(abba, 'Ecosprin', strength: '75 mg');
    for (var back = 1; back < 7; back++) {
      family
        ..addDose(losartan, -1440 * back - 60, status: 'taken')
        ..addDose(
          napa,
          -1440 * back - 30,
          status: back == 2 || back == 5 ? 'missed' : 'taken',
        );
    }
    family
      ..addDose(losartan, -600, status: 'taken')
      ..addDose(his, -590, status: 'taken')
      ..addDose(losartan, 90, status: 'upcoming', localTime: '20:00')
      ..addDose(his, 1000, status: 'upcoming');
    final (at, status) = switch (day) {
      _Day.due => (-4, 'pending'),
      _Day.late => (-170, 'pending'),
      _ => (-240, 'taken'),
    };
    family
      ..addDose(napa, at, status: status, localTime: '14:00')
      ..addDose(seclo, at, status: day == _Day.late ? 'taken' : status);
  }
  return TestApp(
    family: family,
    signedIn: signedIn,
    picker: FakeImagePicker(capturePath: photoPath),
    overrides: [googleSignInEnabledProvider.overrideWithValue(true)],
    prescriptions: FakePrescriptionRepository(
      extractions: [
        extraction(readForm: 'Tablet'),
        extraction(
          id: 'e2',
          position: 1,
          readName: 'Seclo',
          readStrength: '20 mg',
          readForm: 'Capsule',
          rawInstruction: '1+0+1',
          mealRelation: 'before_food',
        ),
        extraction(
          id: 'e3',
          position: 2,
          confidence: 'uncertain',
          rawText: 'Tab. Losrtan 50',
          readName: 'Losrtan',
          readStrength: '50',
          candidates: const [
            ExtractionCandidate(
              id: 'c1',
              name: 'Losartan',
              strength: '50 mg',
              rank: 0,
              score: .9,
            ),
          ],
        ),
      ],
    ),
  );
}

typedef _Steps = Future<void> Function(WidgetTester tester, TestApp app);

Future<void> _open(WidgetTester tester, TestApp app, String page) async {
  app.go(page);
  await tester.pumpAndSettle();
}

Future<void> _simple(WidgetTester tester, TestApp app) async {
  // Amma's own phone: only she is on it.
  app.family
    ..myRole = 'self'
    ..members.removeLast();
  await tester.pump(const Duration(minutes: 1));
  await tester.pumpAndSettle();
}

void _share(TestApp app) {
  final bn = app.family.language == 'bn';
  final rafi = bn ? 'রাফি' : 'Rafi';
  final mitu = bn ? 'মিতু' : 'Mitu';
  final amma = bn ? 'আম্মা' : 'Amma';
  app.sharing
    ..families = [
      FamilyCircle(
        id: 'family-1',
        name: rafi,
        myRole: 'owner',
        people: [
          CirclePerson(userId: 'user-1', name: rafi, role: 'owner'),
          CirclePerson(userId: 'user-2', name: amma, role: 'self'),
          CirclePerson(userId: 'user-3', name: mitu, role: 'viewer'),
        ],
      ),
    ]
    ..invitation = InvitationPreview(
      familyName: rafi,
      invitedBy: rafi,
      role: 'self',
      people: [amma],
      seenBy: [rafi, mitu],
    );
  app.container.invalidate(circlesProvider);
}

final _screens = <String, (_Day, bool, _Steps)>{
  '01_welcome': (_Day.empty, false, (t, a) async {}),
  '02_login': (_Day.empty, false, (t, a) => _open(t, a, '/login')),
  '03_photo': (
    _Day.empty,
    true,
    (t, a) async {
      await _open(t, a, '/add');
      await t.tapKey('for-mother');
    },
  ),
  '04_reading': (
    _Day.empty,
    true,
    (t, a) async {
      a.prescriptions.extractGate = Completer<void>().future;
      await _open(t, a, '/add');
      await t.tapKey('for-mother');
      await t.tap(find.byKey(const Key('takePhoto')));
      await t.pump(const Duration(milliseconds: 600));
    },
  ),
  '05_unread': (
    _Day.empty,
    true,
    (t, a) async {
      a.prescriptions.extractions = [];
      await _open(t, a, '/add');
      await t.tapKey('for-mother');
      await t.tapKey('takePhoto');
    },
  ),
  '06_check': (
    _Day.empty,
    true,
    (t, a) async {
      await _open(t, a, '/add');
      await t.tapKey('for-mother');
      await t.tapKey('takePhoto');
    },
  ),
  '07_times': (
    _Day.empty,
    true,
    (t, a) async {
      await _open(t, a, '/add');
      await t.tapKey('for-mother');
      await t.tapKey('takePhoto');
      await t.tap(find.text('Seclo 20 mg'));
      await t.pumpAndSettle();
    },
  ),
  '08_name': (
    _Day.empty,
    true,
    (t, a) async {
      await _open(t, a, '/add');
      await t.tapKey('for-mother');
      await t.tapKey('typeName');
    },
  ),
  '10_home_due': (_Day.due, true, (t, a) async {}),
  '11_home_late': (_Day.late, true, (t, a) async {}),
  '12_home_late_no': (_Day.late, true, (t, a) => t.tapKey('lateNo')),
  '13_home_calm': (_Day.calm, true, (t, a) async {}),
  '14_home_empty': (_Day.empty, true, (t, a) => _open(t, a, '/today')),
  '15_account': (_Day.calm, true, (t, a) => t.tapKey('openAccount')),
  '16_medicines': (_Day.due, true, (t, a) => _open(t, a, '/medicines')),
  '17_family': (
    _Day.due,
    true,
    (t, a) async {
      _share(a);
      await _open(t, a, '/family');
    },
  ),
  '18_invite': (
    _Day.due,
    true,
    (t, a) async {
      await _open(t, a, '/families/family-1/invite');
      await t.tapKey('invite-member-1');
    },
  ),
  '18_invite_code': (
    _Day.due,
    true,
    (t, a) async {
      await _open(t, a, '/families/family-1/invite');
      await t.tapKey('invite-member-1');
      await t.tapKey('makeCode');
    },
  ),
  '19_join': (
    _Day.due,
    true,
    (t, a) async {
      _share(a);
      await _open(t, a, '/join');
      await t.enterText(find.byKey(const Key('joinCode')), 'K7QM-4TXH');
      await t.pump();
      await t.tapKey('lookAtInvitation');
    },
  ),
  '40_simple_due': (_Day.due, true, _simple),
  '41_simple_late': (_Day.late, true, _simple),
  '42_simple_calm': (_Day.calm, true, _simple),
  '20_person': (_Day.due, true, (t, a) => _open(t, a, '/family/member-1')),
  '21_medicine': (
    _Day.due,
    true,
    (t, a) => _open(t, a, '/family/member-1?medicine=med-1'),
  ),
  '22_medicine_more': (
    _Day.due,
    true,
    (t, a) async {
      await _open(t, a, '/family/member-1?medicine=med-3');
      await t.tapKey('planDetails');
    },
  ),
  '23_records': (
    _Day.due,
    true,
    (t, a) => _open(t, a, '/family/member-1/history'),
  ),
  '25_doctor': (
    _Day.due,
    true,
    (t, a) => _open(t, a, '/family/member-1/doctor'),
  ),
  '24_edit': (_Day.due, true, (t, a) => _open(t, a, '/family/member-1/edit')),
  '30_privacy': (_Day.calm, true, (t, a) => _open(t, a, '/account')),
  '31_reminder_help': (
    _Day.calm,
    true,
    (t, a) => _open(t, a, '/reminder-help'),
  ),
};

void main() {
  setUpAll(_loadFonts);

  for (final (language, small) in [
    ('en', false),
    ('bn', false),
    ('en', true),
    ('bn', true),
  ]) {
    // The small one is a 360x640 phone with text at 150%.
    final suffix = '$language${small ? '_small' : ''}';
    for (final MapEntry(key: name, value: (day, signedIn, steps))
        in _screens.entries) {
      testWidgets('$name $suffix', (tester) async {
        final app = _app(language, day, signedIn: signedIn);
        await app.pump(
          tester,
          size: small ? const Size(360, 640) : const Size(390, 844),
          textScale: small ? 1.5 : 1,
        );
        await tester.runAsync(() async {
          for (final element in find.byType(Image).evaluate()) {
            final image = (element.widget as Image).image;
            if (image is AssetImage) await precacheImage(image, element);
          }
        });
        await steps(tester, app);
        await tester.pump(const Duration(milliseconds: 300));
        final layer =
            tester.binding.renderViews.single.debugLayer! as OffsetLayer;
        final size = tester.view.physicalSize;
        await tester.runAsync(() async {
          final image = await layer.toImage(Offset.zero & size, pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('build/screens/$suffix/$name.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes!.buffer.asUint8List());
        });
      });
    }
  }
}
